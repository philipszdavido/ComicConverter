#!/usr/bin/env python3
"""Generates AppIcon.png (1024x1024) for Comic Converter. Requires Pillow."""
from PIL import Image, ImageDraw, ImageFilter

S = 2048  # draw at 2x, downscale to 1024


def rounded_mask(box, radius):
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).rounded_rectangle(box, radius=radius, fill=255)
    return m


def shadow(box, radius, offset=(0, 24), blur=40, alpha=90):
    m = Image.new("L", (S, S), 0)
    x0, y0, x1, y1 = box
    ImageDraw.Draw(m).rounded_rectangle(
        (x0 + offset[0], y0 + offset[1], x1 + offset[0], y1 + offset[1]),
        radius=radius, fill=alpha)
    m = m.filter(ImageFilter.GaussianBlur(blur))
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    layer.putalpha(m)
    return layer


def round_line(d, p0, p1, width, fill):
    d.line([p0, p1], fill=fill, width=width)
    r = width // 2
    for x, y in (p0, p1):
        d.ellipse((x - r, y - r, x + r, y + r), fill=fill)


img = Image.new("RGBA", (S, S), (0, 0, 0, 0))

# --- Background tile (macOS icon grid: ~824/1024 with soft shadow)
tile = (200, 200, 1848, 1848)
tile_r = 370
img = Image.alpha_composite(img, shadow(tile, tile_r, offset=(0, 30), blur=45, alpha=110))

grad = Image.new("RGBA", (S, S))
gd = ImageDraw.Draw(grad)
top, bot = (66, 82, 204), (22, 28, 88)
for y in range(S):
    t = max(0, min(1, (y - 200) / 1648))
    c = tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3)) + (255,)
    gd.line([(0, y), (S, y)], fill=c)
tile_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
tile_layer.paste(grad, (0, 0), rounded_mask(tile, tile_r))
img = Image.alpha_composite(img, tile_layer)

# --- Page
page = (624, 500, 1424, 1520)
page_r = 64
img = Image.alpha_composite(img, shadow(page, page_r, offset=(0, 26), blur=34, alpha=80))
d = ImageDraw.Draw(img)
d.rounded_rectangle(page, radius=page_r, fill=(250, 251, 255, 255))

# --- Comic panels
panel = (206, 214, 244, 255)
r = 26
d.rounded_rectangle((694, 570, 1006, 980), radius=r, fill=panel)
d.rounded_rectangle((1042, 570, 1354, 980), radius=r, fill=panel)
d.rounded_rectangle((694, 1016, 1354, 1450), radius=r, fill=panel)

# --- Accent badge with down arrow
cx, cy, br = 1398, 1486, 196
img = Image.alpha_composite(
    img, shadow((cx - br, cy - br, cx + br, cy + br), br, offset=(0, 18), blur=26, alpha=110))
d = ImageDraw.Draw(img)
d.ellipse((cx - br, cy - br, cx + br, cy + br), fill=(255, 107, 87, 255))
white = (255, 255, 255, 255)
round_line(d, (cx, cy - 88), (cx, cy + 72), 56, white)
round_line(d, (cx - 72, cy + 4), (cx, cy + 78), 56, white)
round_line(d, (cx + 72, cy + 4), (cx, cy + 78), 56, white)

img = img.resize((1024, 1024), Image.LANCZOS)
img.save("AppIcon.png")
print("Wrote AppIcon.png")
