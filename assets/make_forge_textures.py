"""Draws the small textures of the Forge look (Core/Theme.lua) into Textures/Forge/.

Run from the repo root:  python3 assets/make_forge_textures.py
Needs Pillow. The files are 32-bit uncompressed TGAs with power-of-two sizes, which is
what WoW loads. Shapes are drawn at 8x and scaled down so the edges are smooth.
This folder (assets/) is not packaged; the textures in Textures/ are.
"""
from PIL import Image, ImageDraw
import math, os

OUT = os.path.join(os.path.dirname(__file__), "..", "Textures", "Forge")
SS = 8


def canvas(w, h):
    return Image.new("RGBA", (w * SS, h * SS), (0, 0, 0, 0))


def save(img, name, w, h):
    img = img.resize((w, h), Image.LANCZOS)
    os.makedirs(OUT, exist_ok=True)
    img.save(os.path.join(OUT, name + ".tga"))


def tab():
    # A white trapezoid, slanted on both sides; the addon tints it per state.
    w, h = 128, 32
    im = canvas(w, h)
    d = ImageDraw.Draw(im)
    s, inset = SS, 12
    d.polygon([(inset * s, 0), ((w - inset) * s, 0), (w * s, h * s), (0, h * s)], fill=(255, 255, 255, 255))
    save(im, "tab", w, h)


def box(name, fill, border, border_w, radius=5):
    w = h = 32
    im = canvas(w, h)
    d = ImageDraw.Draw(im)
    s = SS
    pad = 3 * s
    d.rounded_rectangle([pad, pad, (w - 3) * s - 1, (h - 3) * s - 1], radius=radius * s, fill=border)
    d.rounded_rectangle([pad + border_w * s, pad + border_w * s, (w - 3) * s - 1 - border_w * s,
                         (h - 3) * s - 1 - border_w * s], radius=(radius - 1) * s, fill=fill)
    save(im, name, w, h)


def tick(name, color):
    w = h = 32
    im = canvas(w, h)
    d = ImageDraw.Draw(im)
    s = SS
    pts = [(9 * s, 17 * s), (14 * s, 22 * s), (23 * s, 10 * s)]
    d.line(pts, fill=color, width=int(3.4 * s), joint="curve")
    for x, y in (pts[0], pts[2]):
        r = 1.7 * s
        d.ellipse([x - r, y - r, x + r, y + r], fill=color)
    save(im, name, w, h)


def rivet():
    w = h = 16
    im = canvas(w, h)
    px = im.load()
    cx = cy = w * SS / 2
    R = w * SS / 2 - SS
    for y in range(h * SS):
        for x in range(w * SS):
            dx, dy = x - cx, y - cy
            r = math.hypot(dx, dy)
            if r <= R:
                # light from the upper left
                t = max(0.0, 1 - math.hypot(dx + R * 0.35, dy + R * 0.4) / (R * 1.5))
                c = (int(107 + (224 - 107) * t), int(69 + (178 - 69) * t), int(36 + (122 - 36) * t), 255)
                px[x, y] = c
    save(im, "rivet", w, h)


if __name__ == "__main__":
    tab()
    box("check_box", (36, 24, 16, 255), (107, 74, 43, 255), 2)
    box("check_glow", (255, 255, 255, 60), (255, 255, 255, 90), 1)
    tick("check_on", (255, 138, 61, 255))
    tick("check_off", (122, 106, 88, 255))
    rivet()
    print("wrote", sorted(os.listdir(OUT)))
