"""The app icon: python tools/make_icon.py
A brown square of card with a dashed line across it where it folds, into
icon.png and the Android adaptive layers icon_fg.png / icon_bg.png."""
import os
from PIL import Image, ImageDraw

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + '/'
CARD = (0xc4, 0x9a, 0x6c, 255)
LINE = (0x5a, 0x3f, 0x26, 255)


def dashes(size, inset):
    """The fold line, corner to corner, dashed, on a clear layer."""
    k = 4  # drawn big then shrunk, for smooth edges
    s = size * k
    im = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    a, b = inset * k, s - inset * k
    n = 7
    for i in range(n):
        t0 = i / n
        t1 = t0 + 0.55 / n
        x0 = a + (b - a) * t0
        x1 = a + (b - a) * t1
        d.line([(x0, b - (x0 - a)), (x1, b - (x1 - a))], fill=LINE, width=int(size * 0.055 * k))
    return im.resize((size, size), Image.LANCZOS)


icon = Image.new('RGBA', (192, 192), CARD)
icon.alpha_composite(dashes(192, 38))
icon.save(R + 'icon.png')
dashes(432, 130).save(R + 'icon_fg.png')
Image.new('RGBA', (432, 432), CARD).save(R + 'icon_bg.png')
