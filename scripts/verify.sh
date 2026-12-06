#!/usr/bin/env bash
# Pre-merge checks. CI runs this same script. From the repo root:
#   ./scripts/verify.sh                 package tests and a fresh macOS Release compile
#   ./scripts/verify.sh --migrations    also: upgrade tests, and no shipped migration edited
#   ./scripts/verify.sh --packaging     also: build the DMG and inspect what is inside it
#   ./scripts/verify.sh --all           everything
#
# Never signs with a Developer ID, notarises, signs an appcast or publishes. The Release build is
# signed ad hoc by Xcode, as every local build is, so the sandbox entitlements can be checked.
#
# Environment:
#   VERIFY_WORK_DIR   where build products and logs go, kept afterwards (default: a temporary
#                     folder, removed when every check passes and kept with its logs otherwise)
#   VERIFY_BASE       ref whose migrations count as shipped (default: the newest v* tag)
#
# Runs every selected check, prints a summary, and exits non-zero if any check failed.
set -euo pipefail

cd "$(dirname "$0")/.."

MIGRATIONS=0
PACKAGING=0
for arg in "$@"; do
  case "$arg" in
    --migrations) MIGRATIONS=1 ;;
    --packaging) PACKAGING=1 ;;
    --all) MIGRATIONS=1; PACKAGING=1 ;;
    -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $arg (try --help)" >&2; exit 2 ;;
  esac
done

APP_NAME="CraftPeep"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
PROJECT="App/${APP_NAME}/${APP_NAME}.xcodeproj"
WORK="${VERIFY_WORK_DIR:-}"
OWN_WORK=0
if [ -z "$WORK" ]; then
  WORK="$(mktemp -d -t craftpeep-verify)"
  OWN_WORK=1
fi
DERIVED="${WORK}/derived"
mkdir -p "$WORK"

RESULTS=()
FAILED=0

# A Release build is over a gigabyte; do not leave one behind in a temporary folder.
cleanup() {
  if [ "$OWN_WORK" -eq 1 ]; then
    if [ "$FAILED" -eq 0 ]; then
      # Building registers the app with Launch Services; forget it so Open With lists one CraftPeep.
      local app="${DERIVED}/Build/Products/Release/${APP_NAME}.app"
      [ -d "$app" ] && "$LSREGISTER" -u "$app" 2>/dev/null || true
      rm -rf "$WORK"
    else
      echo "Logs kept in ${WORK}" >&2
    fi
  fi
}
trap cleanup EXIT

# step <name> <command...>: runs a check, records PASS or FAIL, and carries on.
step() {
  local name="$1"; shift
  echo
  echo "==> ${name}"
  local started=$SECONDS
  if "$@"; then
    RESULTS+=("PASS  ${name} ($((SECONDS - started)) s)")
  else
    RESULTS+=("FAIL  ${name} ($((SECONDS - started)) s)")
    FAILED=1
  fi
}

package_tests() {
  (cd Packages/CraftPeepKit && swift test)
}

release_compile() {
  # Fresh: no derived data from an earlier run, packages pinned by the committed Package.resolved.
  rm -rf "$DERIVED"
  local log="${WORK}/release-build.log"
  local status=0
  xcodebuild -project "$PROJECT" -scheme "$APP_NAME" \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "$DERIVED" \
    -disableAutomaticPackageResolution \
    build >"$log" 2>&1 || status=$?
  # Warnings in our own sources, not in checked-out packages.
  local warnings
  warnings="$(grep -E '^/.*: warning: ' "$log" | grep -v '/SourcePackages/' | sort -u || true)"
  if [ -n "$warnings" ]; then
    echo "Warnings in CraftPeep sources: $(printf '%s\n' "$warnings" | wc -l | tr -d ' ')"
    printf '%s\n' "$warnings" | head -20
  else
    echo "No warnings in CraftPeep sources."
  fi
  if [ "$status" -ne 0 ]; then
    grep -E 'error:|\*\* BUILD FAILED' "$log" | sort -u | head -40 >&2 || true
    echo "Release compile failed; full log: $log" >&2
    return "$status"
  fi
  grep -E '\*\* BUILD SUCCEEDED' "$log" || true
}

migration_tests() {
  (cd Packages/CraftPeepKit && swift test --filter 'MigrationTests|DatabaseFileTests')
}

# A migration that has shipped must never change: installed copies have already run it.
shipped_migrations_unchanged() {
  local base="${VERIFY_BASE:-}"
  if [ -z "$base" ]; then
    base="$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true)"
  fi
  if [ -z "$base" ]; then
    echo "No v* tag found (in CI, check out with tags); cannot tell which migrations shipped." >&2
    return 1
  fi
  local file="Packages/CraftPeepKit/Sources/Persistence/AppDatabase.swift"
  echo "Comparing migrations with ${base}"
  python3 -I - "$file" <(git show "${base}:${file}") <<'PY'
import re, sys

def migrations(path):
    text = open(path, encoding="utf-8").read()
    # Each block runs from its registerMigration statement to the start of the next one, so adding a
    # migration after the last shipped one leaves that one's text unchanged.
    marks = list(re.finditer(r'\bmigrator\.registerMigration\("([^"]+)"\)', text))
    end = text.find("return migrator")
    blocks = {}
    for i, mark in enumerate(marks):
        stop = marks[i + 1].start() if i + 1 < len(marks) else end
        blocks[mark.group(1)] = text[mark.end():stop].strip()
    return [m.group(1) for m in marks], blocks

current_order, current = migrations(sys.argv[1])
shipped_order, shipped = migrations(sys.argv[2])
problems = []
for identifier in shipped_order:
    if identifier not in current:
        problems.append(f"{identifier}: removed")
    elif current[identifier] != shipped[identifier]:
        problems.append(f"{identifier}: changed after shipping")
if current_order[:len(shipped_order)] != shipped_order:
    problems.append("shipped migrations are no longer first and in their original order")
for problem in problems:
    print(problem, file=sys.stderr)
new = current_order[len(shipped_order):]
print(f"{len(shipped_order)} shipped migrations unchanged" if not problems else "Add a new migration instead.",
      f"; new since then: {', '.join(new)}" if new and not problems else "", sep="")
sys.exit(1 if problems else 0)
PY
}

package_dmg() {
  local dmg="${WORK}/${APP_NAME}.dmg"
  local log="${WORK}/build-dmg.log"
  # Reuses the Release build above; build-dmg.sh only wraps it.
  if ! BUILD_DIR="$DERIVED" DMG="$dmg" ./scripts/build-dmg.sh >"$log" 2>&1; then
    tail -30 "$log" >&2
    return 1
  fi
  local mount="${WORK}/mount"
  mkdir -p "$mount"
  hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$mount" "$dmg"
  local status=0
  inspect_app "$mount" || status=$?
  hdiutil detach -quiet "$mount" || hdiutil detach -quiet -force "$mount" || true
  return "$status"
}

inspect_app() {
  local mount="$1"
  local app="${mount}/${APP_NAME}.app"
  local plist="${app}/Contents/Info.plist"
  local ok=0
  check() { if eval "$2"; then echo "  ok    $1"; else echo "  FAIL  $1" >&2; ok=1; fi; }

  check "DMG holds ${APP_NAME}.app" '[ -d "$app" ]'
  check "DMG links to /Applications" '[ "$(readlink "${mount}/Applications")" = "/Applications" ]'
  check "version is set" '/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$plist" >/dev/null 2>&1'
  check "build number is set" '/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$plist" >/dev/null 2>&1'
  check "update feed is set" '/usr/libexec/PlistBuddy -c "Print :SUFeedURL" "$plist" 2>/dev/null | grep -q "^https://"'
  check "update signing key is set" '[ -n "$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" "$plist" 2>/dev/null)" ]'
  check "app icon is present" '[ -f "${app}/Contents/Resources/AppIcon.icns" ]'
  check "Sparkle framework is embedded" '[ -d "${app}/Contents/Frameworks/Sparkle.framework" ]'
  check "code signature is valid" 'codesign --verify --deep --strict "$app" 2>/dev/null'
  local entitlements
  entitlements="$(codesign -d --entitlements - --xml "$app" 2>/dev/null || true)"
  check "App Sandbox entitlement is on" 'printf "%s" "$entitlements" | python3 -I -c "import plistlib, sys; sys.exit(0 if plistlib.loads(sys.stdin.buffer.read()).get(\"com.apple.security.app-sandbox\") is True else 1)" 2>/dev/null'
  # Xcode adds get-task-allow when signing to run locally unless Release turns it off; it would let any
  # debugger attach to the shipped app.
  check "no debugger entitlement (get-task-allow)" 'printf "%s" "$entitlements" | python3 -I -c "import plistlib, sys; sys.exit(1 if \"com.apple.security.get-task-allow\" in plistlib.loads(sys.stdin.buffer.read()) else 0)" 2>/dev/null'
  return "$ok"
}

script_syntax() {
  local ok=0
  for script in scripts/*.sh; do
    bash -n "$script" || ok=1
  done
  [ "$ok" -eq 0 ] && echo "Shell scripts parse."
  return "$ok"
}

echo "CraftPeep verify: $(xcodebuild -version | head -1), $(swift --version 2>&1 | head -1)"
echo "Work folder: ${WORK}"

step "Package tests" package_tests
step "Release compile (fresh)" release_compile
if [ "$MIGRATIONS" -eq 1 ]; then
  step "Migration upgrade tests" migration_tests
  step "Shipped migrations unchanged" shipped_migrations_unchanged
fi
if [ "$PACKAGING" -eq 1 ]; then
  step "Script syntax" script_syntax
  step "DMG build and contents" package_dmg
fi

echo
echo "==> Summary"
printf '%s\n' "${RESULTS[@]}"
if [ "$MIGRATIONS" -eq 0 ] || [ "$PACKAGING" -eq 0 ]; then
  echo "Not run:$([ "$MIGRATIONS" -eq 0 ] && echo ' --migrations')$([ "$PACKAGING" -eq 0 ] && echo ' --packaging')"
fi
echo "Not part of verification: Developer ID signing, notarisation, appcast signing, publishing."
exit "$FAILED"
