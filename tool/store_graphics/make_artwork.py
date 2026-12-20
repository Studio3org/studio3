"""Original artwork for the store screenshots.

Every picture here is drawn by this script (no stock photos, no other artists' work), so the
store screenshots can show a lively feed without borrowing anyone's art. The same seed always
draws the same picture.

    python tool/store_graphics/make_artwork.py

Writes JPEGs into tool/store_graphics/art/.
"""

from __future__ import annotations

import math
import random
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parent / "art"


# --- helpers -------------------------------------------------------------------------------

def hexc(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))  # type: ignore[return-value]


def canvas_texture(img: Image.Image, rng: random.Random, strength: int = 14) -> Image.Image:
    """Linen weave and grain, so flat colour reads as paint on canvas."""
    w, h = img.size
    noise = Image.effect_noise((w, h), 40).convert("L")
    weave = Image.new("L", (w, h), 128)
    d = ImageDraw.Draw(weave)
    for x in range(0, w, 3):
        d.line([(x, 0), (x, h)], fill=128 + rng.randint(-6, 6))
    for y in range(0, h, 3):
        d.line([(0, y), (w, y)], fill=128 + rng.randint(-6, 6))
    tex = ImageChops.blend(noise, weave, 0.5).filter(ImageFilter.GaussianBlur(0.6))
    return _apply_offset(img, tex, strength)


def _apply_offset(img: Image.Image, tex: Image.Image, strength: int) -> Image.Image:
    """Lightens where [tex] is above mid-grey and darkens where it is below."""
    lighten = tex.point(lambda v: max(0, v - 128) * strength // 32)
    darken = tex.point(lambda v: max(0, 128 - v) * strength // 32)
    img = ImageChops.add(img, Image.merge("RGB", (lighten,) * 3))
    return ImageChops.subtract(img, Image.merge("RGB", (darken,) * 3))


def soft_rect(img: Image.Image, box, color, blur: float, alpha: int = 255) -> None:
    layer = Image.new("RGB", img.size, color)
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rectangle(box, fill=alpha)
    mask = mask.filter(ImageFilter.GaussianBlur(blur))
    img.paste(layer, (0, 0), mask)


def brush_stroke(img: Image.Image, rng: random.Random, pts, color, width: int, alpha: int = 230) -> None:
    """A stroke built from many thin hairs, so it has bristle texture."""
    layer = Image.new("RGB", img.size, color)
    mask = Image.new("L", img.size, 0)
    d = ImageDraw.Draw(mask)
    # The loaded body of paint, then bristle marks over it.
    d.line(pts, fill=int(alpha * 0.8), width=int(width * 0.85), joint="curve")
    hairs = max(6, width // 3)
    for _ in range(hairs):
        off = rng.uniform(-width / 2, width / 2)
        a = int(alpha * rng.uniform(0.45, 1.0))
        path = []
        for i, (x, y) in enumerate(pts):
            # normal offset approximated by perpendicular to segment direction
            if i < len(pts) - 1:
                nx, ny = pts[i + 1][0] - x, pts[i + 1][1] - y
            else:
                nx, ny = x - pts[i - 1][0], y - pts[i - 1][1]
            ln = math.hypot(nx, ny) or 1
            px, py = -ny / ln, nx / ln
            path.append((x + px * off + rng.uniform(-1, 1), y + py * off + rng.uniform(-1, 1)))
        d.line(path, fill=a, width=rng.randint(1, 3), joint="curve")
    mask = mask.filter(ImageFilter.GaussianBlur(0.8))
    img.paste(layer, (0, 0), mask)


def bezier(p0, p1, p2, p3, n=60):
    out = []
    for i in range(n + 1):
        t = i / n
        mt = 1 - t
        x = mt ** 3 * p0[0] + 3 * mt * mt * t * p1[0] + 3 * mt * t * t * p2[0] + t ** 3 * p3[0]
        y = mt ** 3 * p0[1] + 3 * mt * mt * t * p1[1] + 3 * mt * t * t * p2[1] + t ** 3 * p3[1]
        out.append((x, y))
    return out


def vgradient(size, top, bottom) -> Image.Image:
    w, h = size
    g = Image.new("RGB", (1, h))
    for y in range(h):
        t = y / max(1, h - 1)
        g.putpixel((0, y), tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    return g.resize((w, h))


# --- styles --------------------------------------------------------------------------------

def color_field(seed, size, palette):
    rng = random.Random(seed)
    w, h = size
    img = Image.new("RGB", size, hexc(palette[0]))
    bands = rng.choice([2, 3])
    margin = int(w * 0.08)
    top = int(h * 0.07)
    avail = h - top * 2
    gap = int(h * 0.035)
    bh = (avail - gap * (bands - 1)) // bands
    for i in range(bands):
        y0 = top + i * (bh + gap)
        soft_rect(img, (margin, y0, w - margin, y0 + bh), hexc(palette[1 + i % (len(palette) - 1)]), blur=w * 0.012)
    # a glaze over everything for depth
    glaze = vgradient(size, (255, 240, 220), (40, 20, 10))
    img = Image.blend(img, glaze, 0.08)
    return canvas_texture(img, rng, 18)


def hard_edge(seed, size, palette):
    rng = random.Random(seed)
    w, h = size
    img = Image.new("RGB", size, hexc(palette[0]))
    d = ImageDraw.Draw(img)
    # big arc, half disc, stripes
    r = int(min(w, h) * rng.uniform(0.32, 0.45))
    cx, cy = int(w * rng.uniform(0.3, 0.7)), int(h * rng.uniform(0.35, 0.65))
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=hexc(palette[1]))
    d.pieslice((cx - r, cy - r, cx + r, cy + r), 0, 180, fill=hexc(palette[2]))
    sw = int(w * 0.05)
    for i in range(4):
        x = int(w * 0.08) + i * sw * 2
        d.rectangle((x, int(h * 0.72), x + sw, h), fill=hexc(palette[3 % len(palette)]))
    d.rectangle((int(w * 0.6), 0, w, int(h * 0.12)), fill=hexc(palette[-1]))
    r2 = r // 3
    d.ellipse((cx + r - r2, cy - r - r2 // 2, cx + r + r2, cy - r + r2 * 1.5), fill=hexc(palette[-1]))
    return canvas_texture(img, rng, 12)


def gestural(seed, size, palette):
    rng = random.Random(seed)
    w, h = size
    img = vgradient(size, hexc(palette[0]), hexc(palette[1]))
    for i in range(rng.randint(14, 22)):
        x0, y0 = rng.uniform(-0.1, 1.1) * w, rng.uniform(0, 1) * h
        x3, y3 = rng.uniform(-0.1, 1.1) * w, rng.uniform(0, 1) * h
        pts = bezier((x0, y0), (rng.uniform(0, w), rng.uniform(0, h)),
                     (rng.uniform(0, w), rng.uniform(0, h)), (x3, y3))
        brush_stroke(img, rng, pts, hexc(rng.choice(palette[2:])), rng.randint(int(w * 0.03), int(w * 0.09)))
    return canvas_texture(img, rng, 16)


def landscape(seed, size, palette):
    rng = random.Random(seed)
    w, h = size
    img = vgradient(size, hexc(palette[0]), hexc(palette[1]))
    d = ImageDraw.Draw(img)
    sr = int(w * rng.uniform(0.09, 0.14))
    sx, sy = int(w * rng.uniform(0.25, 0.75)), int(h * rng.uniform(0.2, 0.35))
    sun = Image.new("L", size, 0)
    ImageDraw.Draw(sun).ellipse((sx - sr, sy - sr, sx + sr, sy + sr), fill=255)
    img.paste(Image.new("RGB", size, hexc(palette[2])), (0, 0), sun.filter(ImageFilter.GaussianBlur(2)))
    horizon = h * rng.uniform(0.5, 0.6)
    for layer in range(4):
        col = hexc(palette[3 + layer % (len(palette) - 3)])
        base = horizon + layer * h * 0.09
        pts = [(0, h)]
        amp = h * (0.05 + 0.02 * layer)
        ph = rng.uniform(0, math.tau)
        for x in range(0, w + 20, 20):
            pts.append((x, base + math.sin(x / w * math.tau * rng.uniform(0.6, 1.4) + ph) * amp
                        + rng.uniform(-3, 3)))
        pts.append((w, h))
        d.polygon(pts, fill=col)
    img = img.filter(ImageFilter.GaussianBlur(1.2))
    return canvas_texture(img, rng, 14)


def ink(seed, size, palette):
    rng = random.Random(seed)
    w, h = size
    img = Image.new("RGB", size, hexc(palette[0]))
    for _ in range(rng.randint(5, 9)):
        layer = Image.new("L", size, 0)
        d = ImageDraw.Draw(layer)
        cx, cy = rng.uniform(0.15, 0.85) * w, rng.uniform(0.15, 0.85) * h
        for _ in range(40):
            r = rng.uniform(0.02, 0.14) * w
            ox, oy = rng.gauss(0, w * 0.06), rng.gauss(0, h * 0.06)
            d.ellipse((cx + ox - r, cy + oy - r, cx + ox + r, cy + oy + r), fill=rng.randint(60, 200))
        layer = layer.filter(ImageFilter.GaussianBlur(w * 0.02))
        img.paste(Image.new("RGB", size, hexc(rng.choice(palette[1:]))), (0, 0), layer)
    # a confident brush line
    pts = bezier((w * 0.1, h * 0.8), (w * 0.4, h * 0.2), (w * 0.7, h * 0.95), (w * 0.92, h * 0.3))
    brush_stroke(img, rng, pts, hexc(palette[1]), int(w * 0.025), 250)
    paper = Image.effect_noise(size, 18).convert("L").filter(ImageFilter.GaussianBlur(0.5))
    return _apply_offset(img, paper, 6)


def grid_weave(seed, size, palette):
    rng = random.Random(seed)
    w, h = size
    img = Image.new("RGB", size, hexc(palette[0]))
    d = ImageDraw.Draw(img)
    cols, rows = rng.choice([(5, 7), (6, 8), (4, 6)])
    cw, ch = w / cols, h / rows
    for c in range(cols):
        for r in range(rows):
            col = hexc(rng.choice(palette[1:]))
            inset = rng.uniform(0.06, 0.16)
            x0, y0 = c * cw + cw * inset, r * ch + ch * inset
            x1, y1 = (c + 1) * cw - cw * inset, (r + 1) * ch - ch * inset
            if rng.random() < 0.35:
                d.ellipse((x0, y0, x1, y1), fill=col)
            else:
                d.rectangle((x0, y0, x1, y1), fill=col)
    img = img.filter(ImageFilter.GaussianBlur(0.8))
    return canvas_texture(img, rng, 14)


def photo_dusk(seed, size, palette):
    """A long-exposure 'photograph': soft gradient sky, a lit horizon, grain."""
    rng = random.Random(seed)
    w, h = size
    img = vgradient(size, hexc(palette[0]), hexc(palette[1]))
    glow = Image.new("L", size, 0)
    ImageDraw.Draw(glow).ellipse((-w * 0.2, h * 0.45, w * 1.2, h * 0.85), fill=200)
    img.paste(Image.new("RGB", size, hexc(palette[2])), (0, 0), glow.filter(ImageFilter.GaussianBlur(w * 0.12)))
    d = ImageDraw.Draw(img)
    hz = int(h * 0.66)
    d.rectangle((0, hz, w, h), fill=hexc(palette[3]))
    # streaks of light on water
    for _ in range(60):
        y = rng.uniform(hz + 4, h)
        x = rng.uniform(0, w)
        ln = rng.uniform(w * 0.05, w * 0.3) * (1 - (y - hz) / (h - hz) * 0.5)
        d.line((x, y, x + ln, y), fill=hexc(palette[2]), width=rng.randint(1, 3))
    img = img.filter(ImageFilter.GaussianBlur(1.5))
    grain = Image.effect_noise(size, 30).convert("L")
    return _apply_offset(img, grain, 8)


STYLES = {
    "field": color_field,
    "hard": hard_edge,
    "gesture": gestural,
    "land": landscape,
    "ink": ink,
    "grid": grid_weave,
    "photo": photo_dusk,
}

# name, style, seed, (w, h), palette (first is ground)
WORKS = [
    ("bodies_in_color", "gesture", 11, (960, 1280), ["#1d3b3a", "#0f2524", "#e0745a", "#f2c29b", "#2f8f8a", "#f6e7d3", "#9c3d2e"]),
    ("harmattan", "field", 3, (960, 1280), ["#d9c3a0", "#c4572f", "#e8a646", "#7a2e1c"]),
    ("red_earth", "land", 5, (1280, 960), ["#f1c27d", "#e98b5a", "#fff1c9", "#b5482c", "#8c3320", "#5e2516", "#3b170d"]),
    ("salt_road", "ink", 8, (960, 1200), ["#f3efe6", "#1f2a36", "#5b6f82", "#b8a58c"]),
    ("tide_table", "hard", 21, (1080, 1080), ["#efe6d6", "#1d4e89", "#f2b134", "#d1495b", "#00798c"]),
    ("lagos_after_rain", "photo", 13, (960, 1280), ["#20223b", "#6d4c7d", "#f6a66b", "#141526"]),
    ("indigo_study", "grid", 34, (960, 1200), ["#f4efe4", "#253d7a", "#5f7fc4", "#d8a24a", "#1b1b2f"]),
    ("morning_field", "field", 41, (960, 1280), ["#e9e2d0", "#8fb3a3", "#dbe7c9", "#4d7c6f"]),
    ("kente_memory", "grid", 52, (1080, 1080), ["#141414", "#f2b705", "#d92b04", "#0b7a3e", "#f2e8cf"]),
    ("blue_hour", "land", 61, (960, 1280), ["#1f3b73", "#7fa7d9", "#f4e3b5", "#2a4a7f", "#1c335c", "#13243f", "#0a1628"]),
    ("small_fires", "gesture", 72, (1080, 1080), ["#f4ede1", "#efe2cc", "#e4572e", "#f3a712", "#29335c", "#a8c686"]),
    ("still_water", "photo", 83, (1280, 960), ["#9db7c9", "#e7d2c0", "#fff4e0", "#4b5d67"]),
    ("garden_wall", "hard", 94, (960, 1280), ["#f6f0e6", "#2d6a4f", "#e9c46a", "#e76f51", "#264653"]),
    ("night_market", "ink", 105, (1080, 1080), ["#f5efe3", "#b23a48", "#2e294e", "#e0a458"]),
    ("copper_line", "field", 116, (960, 1200), ["#2b2522", "#b76e45", "#3f5a54", "#d9b48f"]),
    ("weekend_studio", "gesture", 127, (960, 1280), ["#efe9df", "#e3dccf", "#1d3557", "#e63946", "#a8dadc", "#457b9d"]),
]

AVATARS = [
    ("avatar_amara", ["#e0745a", "#2f8f8a"]),
    ("avatar_kofi", ["#1d4e89", "#f2b134"]),
    ("avatar_ama", ["#6d4c7d", "#f6a66b"]),
    ("avatar_esi", ["#2d6a4f", "#e9c46a"]),
    ("avatar_yaw", ["#b23a48", "#2e294e"]),
    ("avatar_jordan", ["#457b9d", "#e3dccf"]),
    ("avatar_nana", ["#b76e45", "#3f5a54"]),
]


def avatar(name, cols):
    rng = random.Random(name)
    size = (400, 400)
    img = vgradient(size, hexc(cols[0]), hexc(cols[1]))
    for _ in range(5):
        pts = bezier(*[(rng.uniform(-50, 450), rng.uniform(-50, 450)) for _ in range(4)])
        brush_stroke(img, rng, pts, hexc(rng.choice(cols)), rng.randint(30, 70), 160)
    return img.filter(ImageFilter.GaussianBlur(1))


def gallery_cover(works: dict[str, Image.Image]) -> Image.Image:
    """An exhibition photo: pale wall, wood floor, a few of the works hung at eye height."""
    w, h = 1600, 1000
    img = vgradient((w, h), (238, 235, 229), (222, 218, 210))
    d = ImageDraw.Draw(img)
    floor_y = int(h * 0.78)
    floor = vgradient((w, h - floor_y), (168, 128, 92), (120, 86, 58))
    img.paste(floor, (0, floor_y))
    for x in range(0, w, 140):
        d.line((x, floor_y, x - 60, h), fill=(110, 80, 55), width=2)
    d.line((0, floor_y, w, floor_y), fill=(250, 250, 248), width=6)
    hang = [("harmattan", 220, 360), ("tide_table", 300, 300), ("blue_hour", 220, 300)]
    xs = [int(w * 0.16), int(w * 0.5), int(w * 0.84)]
    for (name, tw, th), cx in zip(hang, xs):
        art = works[name].copy()
        art.thumbnail((tw, th * 2))
        aw, ah = art.size
        x0, y0 = cx - aw // 2, int(h * 0.40) - ah // 2
        shadow = Image.new("L", (w, h), 0)
        ImageDraw.Draw(shadow).rectangle((x0 + 10, y0 + 16, x0 + aw + 10, y0 + ah + 16), fill=110)
        img.paste((70, 60, 50), (0, 0), shadow.filter(ImageFilter.GaussianBlur(14)))
        img.paste(art, (x0, y0))
    # spotlights
    light = Image.new("L", (w, h), 0)
    for cx in xs:
        ImageDraw.Draw(light).ellipse((cx - 260, -200, cx + 260, int(h * 0.75)), fill=40)
    img.paste((255, 250, 235), (0, 0), light.filter(ImageFilter.GaussianBlur(90)))
    grain = Image.effect_noise((w, h), 20).convert("L")
    return _apply_offset(img, grain, 5)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    works = {}
    for name, style, seed, size, palette in WORKS:
        img = STYLES[style](seed, size, palette)
        works[name] = img
        img.save(OUT / f"{name}.jpg", quality=88)
    for name, cols in AVATARS:
        avatar(name, cols).save(OUT / f"{name}.jpg", quality=88)
    gallery_cover(works).save(OUT / "event_cover.jpg", quality=88)
    print(f"wrote {len(WORKS) + len(AVATARS) + 1} images to {OUT}")


if __name__ == "__main__":
    main()
