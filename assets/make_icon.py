"""Draws the addon icon (Icon.tga) and the minimap version (MinimapIcon.tga).

Run from the repo root:  python3 assets/make_icon.py [shield|helm] [outdir]
Needs cairocffi and Pillow. Without outdir the files are written into the repo root.
Icon.tga is a square on a dark background (the addon list shows it as is);
MinimapIcon.tga is the same picture without its own ring, cut to a circle with transparent corners.
The green arrow badge is the same one the slot buttons use (UpgradeArrow.tga).
"""
import math, os, sys
import cairocffi as cairo
from PIL import Image

SIZE = 256  # drawn at 256, saved at 128
BRONZE, BRONZE_HI, BRONZE_DK = (0.722, 0.525, 0.310), (0.878, 0.690, 0.439), (0.478, 0.322, 0.188)
BG, BG_RING = (0.114, 0.082, 0.063), (0.290, 0.196, 0.125)
GREEN_FILL, GREEN_RING, GREEN_ARROW = (0.043, 0.239, 0.110), (0.30, 0.90, 0.45), (0.63, 1.0, 0.67)


def rgb(c, a=1.0):
    return (c[0], c[1], c[2], a)


def shield(ctx):
    ctx.move_to(128, 34); ctx.line_to(196, 54); ctx.line_to(196, 112)
    ctx.curve_to(196, 160, 164, 190, 128, 210)
    ctx.curve_to(92, 190, 60, 160, 60, 112); ctx.line_to(60, 54); ctx.close_path()
    ctx.set_source_rgba(*rgb(BRONZE)); ctx.fill_preserve()
    ctx.set_source_rgba(*rgb(BRONZE_HI)); ctx.set_line_width(5); ctx.set_line_join(cairo.LINE_JOIN_ROUND); ctx.stroke()
    # inner line and a lit left half
    ctx.move_to(128, 50); ctx.line_to(180, 66); ctx.line_to(180, 112)
    ctx.curve_to(180, 150, 156, 176, 128, 192)
    ctx.curve_to(100, 176, 76, 150, 76, 112); ctx.line_to(76, 66); ctx.close_path()
    ctx.set_source_rgba(*rgb(BRONZE_DK)); ctx.set_line_width(3); ctx.stroke()
    ctx.move_to(128, 50); ctx.line_to(128, 192)
    ctx.curve_to(100, 176, 76, 150, 76, 112); ctx.line_to(76, 66); ctx.close_path()
    ctx.set_source_rgba(1, 1, 1, 0.12); ctx.fill()


def helm(ctx):
    ctx.move_to(62, 150); ctx.line_to(62, 100)
    ctx.curve_to(62, 52, 94, 34, 128, 34); ctx.curve_to(162, 34, 194, 52, 194, 100)
    ctx.line_to(194, 150); ctx.line_to(176, 176); ctx.line_to(80, 176); ctx.close_path()
    ctx.set_source_rgba(*rgb(BRONZE)); ctx.fill_preserve()
    ctx.set_source_rgba(*rgb(BRONZE_HI)); ctx.set_line_width(5); ctx.set_line_join(cairo.LINE_JOIN_ROUND); ctx.stroke()
    ctx.rectangle(84, 98, 88, 18); ctx.set_source_rgba(*rgb(BG, 1)); ctx.fill()  # visor slit
    ctx.move_to(128, 38); ctx.line_to(128, 98); ctx.set_source_rgba(*rgb(BRONZE_HI)); ctx.set_line_width(5); ctx.stroke()
    ctx.move_to(128, 116); ctx.line_to(128, 172); ctx.set_source_rgba(*rgb(BRONZE_DK)); ctx.set_line_width(4); ctx.stroke()
    ctx.move_to(128, 34); ctx.curve_to(94, 34, 62, 52, 62, 100); ctx.line_to(62, 150); ctx.line_to(128, 176); ctx.close_path()
    ctx.set_source_rgba(1, 1, 1, 0.10); ctx.fill()


def badge(ctx):
    cx, cy, r = 184, 184, 46
    ctx.arc(cx, cy, r + 5, 0, 2 * math.pi); ctx.set_source_rgba(*rgb(BG)); ctx.fill()
    ctx.arc(cx, cy, r, 0, 2 * math.pi)
    ctx.set_source_rgba(*rgb(GREEN_FILL)); ctx.fill_preserve()
    ctx.set_source_rgba(*rgb(GREEN_RING)); ctx.set_line_width(7); ctx.stroke()
    # up arrow
    ctx.move_to(cx, cy - 27); ctx.line_to(cx + 25, cy + 2); ctx.line_to(cx + 11, cy + 2)
    ctx.line_to(cx + 11, cy + 26); ctx.line_to(cx - 11, cy + 26); ctx.line_to(cx - 11, cy + 2)
    ctx.line_to(cx - 25, cy + 2); ctx.close_path()
    ctx.set_source_rgba(*rgb(GREEN_ARROW)); ctx.set_line_join(cairo.LINE_JOIN_ROUND); ctx.fill()


def render(variant, rings=True):
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, SIZE, SIZE)
    ctx = cairo.Context(surf)
    ctx.set_source_rgba(*rgb(BG)); ctx.paint()
    if rings:
        ctx.arc(128, 128, 120, 0, 2 * math.pi); ctx.set_source_rgba(*rgb(BRONZE_DK)); ctx.set_line_width(6); ctx.stroke()
        ctx.arc(128, 128, 108, 0, 2 * math.pi); ctx.set_source_rgba(*rgb(BG_RING)); ctx.set_line_width(2); ctx.stroke()
    # Without the ring the picture fills the circle, like other addons' minimap icons.
    ctx.save()
    if not rings:
        ctx.translate(128, 128); ctx.scale(1.18, 1.18); ctx.translate(-128, -128)
    (shield if variant == "shield" else helm)(ctx)
    ctx.restore()
    badge(ctx)
    data = bytes(surf.get_data())
    im = Image.frombuffer("RGBA", (SIZE, SIZE), data, "raw", "BGRA", 0, 1)  # premultiplied, but fully opaque here
    return im


if __name__ == "__main__":
    variant = sys.argv[1] if len(sys.argv) > 1 else "shield"
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(__file__), "..")
    os.makedirs(out, exist_ok=True)
    im = render(variant)
    icon = im.resize((128, 128), Image.LANCZOS)
    icon.save(os.path.join(out, "Icon.tga"))
    # Minimap: the same picture inside a circle, transparent outside it.
    # No ring of its own: the minimap button draws the game's gold ring around it, like
    # the other addons' buttons.
    mini = render(variant, rings=False).resize((128, 128), Image.LANCZOS)
    mask = Image.new("L", (512, 512), 0)
    from PIL import ImageDraw
    ImageDraw.Draw(mask).ellipse((8, 8, 503, 503), fill=255)
    mini.putalpha(mask.resize((128, 128), Image.LANCZOS))
    mini.save(os.path.join(out, "MinimapIcon.tga"))
    if len(sys.argv) > 2:
        icon.save(os.path.join(out, "preview.png"))
