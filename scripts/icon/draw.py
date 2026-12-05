# Draws CraftPeep's app icon (a lens over headlines) and the menu bar template image.
# Development tool only; needs Pillow. Writes into the given asset catalogue:
#   python3 scripts/icon/draw.py App/CraftPeep/CraftPeep/Assets.xcassets
import json, os, sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops
S = 2048
K = S / 1024
def k(v): return int(round(v * K))

def squircle_mask(size, box, radius):
    m = Image.new('L', (size, size), 0)
    ImageDraw.Draw(m).rounded_rectangle(box, radius=radius, fill=255)
    return m

def bar(d, x, y, w, h, fill):
    d.rounded_rectangle((k(x), k(y), k(x + w), k(y + h)), radius=k(h / 2), fill=fill)

def icon():
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    box = (k(100), k(100), k(924), k(924))
    mask = squircle_mask(S, box, k(186))
    # Soft shadow under the tile, as macOS icons have.
    shadow = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    sm = squircle_mask(S, (k(100), k(112), k(924), k(936)), k(186)).filter(ImageFilter.GaussianBlur(k(18)))
    shadow.putalpha(sm.point(lambda v: v * 0.35))
    img.alpha_composite(shadow)
    # Indigo tile, lighter at the top.
    grad = Image.new('RGBA', (S, S))
    gd = ImageDraw.Draw(grad)
    top, bottom = (72, 62, 168), (30, 25, 78)
    for y in range(S):
        t = min(max((y - box[1]) / (box[3] - box[1]), 0), 1)
        gd.line([(0, y), (S, y)], fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)) + (255,))
    tile = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    tile.paste(grad, (0, 0), mask)
    img.alpha_composite(tile)

    d = ImageDraw.Draw(img)
    line = (120, 110, 222, 255)
    # Headlines on the page.
    bar(d, 228, 300, 400, 42, line)
    bar(d, 228, 382, 380, 42, line)
    bar(d, 228, 464, 440, 42, line)
    bar(d, 228, 546, 300, 42, line)
    bar(d, 228, 628, 360, 42, line)

    # The lens: a lighter disc that magnifies two headlines, one picked out in amber.
    cx, cy, r = 560, 470, 178
    lens = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    ld = ImageDraw.Draw(lens)
    ld.ellipse((k(cx - r), k(cy - r), k(cx + r), k(cy + r)), fill=(92, 82, 196, 255))
    bar(ld, 420, 402, 300, 60, (250, 199, 117, 255))
    bar(ld, 420, 496, 220, 60, (238, 237, 254, 255))
    lmask = Image.new('L', (S, S), 0)
    ImageDraw.Draw(lmask).ellipse((k(cx - r), k(cy - r), k(cx + r), k(cy + r)), fill=255)
    clipped = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    clipped.paste(lens, (0, 0), lmask)
    img.alpha_composite(clipped)

    ring = (238, 237, 254, 255)
    w = 40
    d.ellipse((k(cx - r - w / 2), k(cy - r - w / 2), k(cx + r + w / 2), k(cy + r + w / 2)), outline=ring, width=k(w))
    # Handle, down and to the right at 45 degrees.
    import math
    a = math.radians(45)
    sx, sy = cx + (r + w / 2) * math.cos(a), cy + (r + w / 2) * math.sin(a)
    ex, ey = sx + 150 * math.cos(a), sy + 150 * math.sin(a)
    d.line((k(sx), k(sy), k(ex), k(ey)), fill=ring, width=k(64))
    d.ellipse((k(ex - 32), k(ey - 32), k(ex + 32), k(ey + 32)), fill=ring)
    return img

def menubar(px):
    # Template image: black on clear; macOS tints it. Lens and three lines.
    s = px * 8
    img = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    u = s / 18
    for i, wd in enumerate([10, 7, 9]):
        d.rounded_rectangle((1 * u, (3 + i * 4) * u, (1 + wd) * u, (4.6 + i * 4) * u), radius=0.8 * u, fill=(0, 0, 0, 255))
    cx, cy, r = 11.5 * u, 8 * u, 4.6 * u
    d.ellipse((cx - r - 0.9 * u, cy - r - 0.9 * u, cx + r + 0.9 * u, cy + r + 0.9 * u), fill=(0, 0, 0, 0))
    img2 = Image.new('RGBA', (s, s), (0, 0, 0, 0)); d2 = ImageDraw.Draw(img2)
    # clear a gap around the lens so lines do not touch it
    gap = Image.new('L', (s, s), 255); ImageDraw.Draw(gap).ellipse((cx - r - 1.2 * u, cy - r - 1.2 * u, cx + r + 1.2 * u, cy + r + 1.2 * u), fill=0)
    img.putalpha(ImageChops.multiply(img.getchannel('A'), gap))
    d = ImageDraw.Draw(img)
    d.ellipse((cx - r, cy - r, cx + r, cy + r), outline=(0, 0, 0, 255), width=int(1.6 * u))
    import math
    a = math.radians(45)
    d.line((cx + r * math.cos(a), cy + r * math.sin(a), cx + (r + 4.2 * u) * math.cos(a), cy + (r + 4.2 * u) * math.sin(a)), fill=(0, 0, 0, 255), width=int(2 * u))
    return img.resize((px, px), Image.LANCZOS)

out = sys.argv[1]
appicon = os.path.join(out, 'AppIcon.appiconset'); os.makedirs(appicon, exist_ok=True)
big = icon()
big.resize((1024, 1024), Image.LANCZOS).save('/tmp/craftpeep-icon-preview.png')
images = []
for pt in [16, 32, 128, 256, 512]:
    for scale in [1, 2]:
        px = pt * scale
        name = f'icon_{pt}x{pt}{"@2x" if scale == 2 else ""}.png'
        big.resize((px, px), Image.LANCZOS).save(os.path.join(appicon, name))
        images.append({'idiom': 'mac', 'scale': f'{scale}x', 'size': f'{pt}x{pt}', 'filename': name})
json.dump({'images': images, 'info': {'author': 'xcode', 'version': 1}}, open(os.path.join(appicon, 'Contents.json'), 'w'), indent=2)
mb = os.path.join(out, 'MenuBarIcon.imageset'); os.makedirs(mb, exist_ok=True)
menubar(18).save(os.path.join(mb, 'menubar.png')); menubar(36).save(os.path.join(mb, 'menubar@2x.png'))
json.dump({'images': [{'idiom': 'universal', 'scale': '1x', 'filename': 'menubar.png'}, {'idiom': 'universal', 'scale': '2x', 'filename': 'menubar@2x.png'}],
           'info': {'author': 'xcode', 'version': 1}, 'properties': {'template-rendering-intent': 'template'}},
          open(os.path.join(mb, 'Contents.json'), 'w'), indent=2)
menubar(36).resize((144,144), Image.NEAREST).save('/tmp/craftpeep-icon-menubar-preview.png')
