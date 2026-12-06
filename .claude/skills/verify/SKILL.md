---
name: verify
description: Run CraftPeep's pre-merge checks, the same ones CI runs (package tests, a fresh macOS Release compile, and migration or packaging checks when those paths changed), then report results and what is unverified. Use before merging or when asked to verify the branch.
---

# Verify before merging

CI (`.github/workflows/ci.yml`) and this skill run the same script, `scripts/verify.sh`. CI always runs `--all`; locally, pick the modes the change needs so a routine check stays quick. Do not substitute other commands; if the script is wrong, fix the script so CI changes too.

## 1. Pick the modes from what changed

Compare with the merge base of `master`, including uncommitted work:

```sh
git diff --name-only "$(git merge-base HEAD master)" ; git status --porcelain
```

| Changed paths | Add |
|---|---|
| `Packages/CraftPeepKit/Sources/Persistence/**` (schema, migrations, repositories) | `--migrations` |
| `scripts/**`, `App/CraftPeep/CraftPeep-Info.plist`, `*.entitlements`, `App/CraftPeep/CraftPeep.xcodeproj/**`, `Assets.xcassets/AppIcon*`, `Packages/CraftPeepUpdater/**` | `--packaging` |
| Both, or unsure | `--all` |

Package tests and the fresh Release compile always run.

## 2. Run it in the background

The Release compile takes several minutes. Run with `run_in_background` and wait for the notification; do not poll.

```sh
./scripts/verify.sh [--migrations] [--packaging]
```

The script runs every selected check even after a failure, prints a PASS/FAIL summary, and exits non-zero if anything failed. Logs stay in the work folder it prints.

## 3. Never, in routine verification

- Developer ID signing, notarisation, `scripts/release.sh`, appcast signing (it reads the Sparkle key from the Keychain).
- Pushing tags, `gh release`, or anything else that publishes.
- Live network suites (`CRAFTPEEP_LIVE=1`) unless the user asks: they depend on third-party feeds and are not in CI.

## 4. Report

- Each check that ran, PASS or FAIL, with the failing test names or compiler errors quoted.
- Warnings the script lists in CraftPeep's own sources, and whether this branch introduced them.
- What was not run (modes skipped and why) and what the checks cannot cover: anything on screen (use snapshot mode or say it is unchecked), the live feeds, the update path end to end.
- If a check could not run (missing Xcode, no tags for the migration comparison), say so plainly; do not report it as passing.

Fix failures caused by the branch before calling it ready; report failures that predate it rather than hiding them.
