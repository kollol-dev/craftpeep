# Builds CraftPeep's app icon at every macOS size from scripts/icon/AppIcon-source.png (the owner's
# artwork, a transparent tile), and draws the matching menu bar template image: the "C" with its eye.
# Development tool only; needs Pillow.
#   python3 scripts/icon/draw.py App/CraftPeep/CraftPeep/Assets.xcassets
import json, math, os, sys
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
S = 2048

def icon():
    """The tile on Apple's grid: 824 of 1024 points, centred, with a soft shadow."""
    tile = Image.open(os.path.join(HERE, 'AppIcon-source.png')).convert('RGBA')
    side = int(S * 824 / 1024)
    scale = side / max(tile.size)
    tile = tile.resize((round(tile.width * scale), round(tile.height * scale)), Image.LANCZOS)
    canvas = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    x, y = (S - tile.width) // 2, (S - tile.height) // 2
    shadow = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    alpha = Image.new('L', (S, S), 0)
    alpha.paste(tile.getchannel('A'), (x, y + S // 85))
    shadow.putalpha(alpha.filter(ImageFilter.GaussianBlur(S // 56)).point(lambda v: int(v * 0.3)))
    canvas.alpha_composite(shadow)
    canvas.alpha_composite(tile, (x, y))
    return canvas

def menubar(px):
    """Template image, black on clear (macOS tints it): the C as a thick open arc, and the eye."""
    s = px * 8
    img = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    u = s / 18
    width = 2.3 * u
    box = (1.5 * u + width / 2, 2 * u + width / 2, 16.5 * u - width / 2, 16 * u - width / 2)
    d.arc(box, start=45, end=315, fill=(0, 0, 0, 255), width=int(width))
    # Round ends on the arc.
    cx, cy = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
    rx, ry = (box[2] - box[0]) / 2 - width / 2, (box[3] - box[1]) / 2 - width / 2
    for angle in (45, 315):
        a = math.radians(angle)
        ex, ey = cx + (rx + width / 2) * math.cos(a), cy + (ry + width / 2) * math.sin(a)
        d.ellipse((ex - width / 2, ey - width / 2, ex + width / 2, ey + width / 2), fill=(0, 0, 0, 255))
    r = 1.9 * u
    d.ellipse((cx + 0.8 * u - r, cy - r, cx + 0.8 * u + r, cy + r), fill=(0, 0, 0, 255))
    return img.resize((px, px), Image.LANCZOS)

out = sys.argv[1]
appicon = os.path.join(out, 'AppIcon.appiconset'); os.makedirs(appicon, exist_ok=True)
for name in os.listdir(appicon):
    if name.endswith('.png'): os.remove(os.path.join(appicon, name))
big = icon()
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
