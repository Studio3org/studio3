"""Builds the App Store and Google Play listing graphics into graphics/.

    python tool/store_graphics/make_artwork.py                                   # once
    STORE_SHOTS=1 flutter test --no-pub test/store_graphics/store_screens_test.dart
    python tool/store_graphics/compose.py

The screens are the real app (rendered by the test above into build/store_graphics/raw/);
this script adds a headline, a device outline and a status bar, and writes every size each
store asks for. Every output is an opaque PNG (no alpha), as both stores require.
"""

from __future__ import annotations

import shutil
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / "build" / "store_graphics" / "raw"
ART = Path(__file__).resolve().parent / "art"
OUT = ROOT / "graphics"
FONTS = ROOT / "assets" / "google_fonts"

INK = (10, 10, 10)
CREAM = (244, 241, 234)
SUB = (88, 84, 77)

FONT_HEAD = FONTS / "Geist-SemiBold.ttf"
FONT_SUB = FONTS / "Geist-Regular.ttf"
FONT_STATUS = FONTS / "Geist-SemiBold.ttf"

# The order a store shows them in, and what each says. Phones lead with the feed; tablets
# lead with Explore, which uses the wide screen best.
SHOTS = {
    "01_home": ("Original art, straight from the artist", "New work from the artists you follow"),
    "02_piece": ("Every piece comes with its story", "See the details, then collect it in the app"),
    "03_explore": ("Discover art you'll love", "Painting, ink, photography and more"),
    "04_event": ("Find art shows near you", "Get your ticket right in the app"),
    "05_profile": ("Follow artists you love", "Their series, new pieces and shows in one place"),
    "06_chat": ("Talk to the artist", "Ask about a piece before you collect it"),
}
PHONE_ORDER = ["01_home", "02_piece", "03_explore", "04_event", "05_profile", "06_chat"]
# The chat is left out on tablets: at that width the conversation reads as an empty screen.
TABLET_ORDER = ["03_explore", "02_piece", "04_event", "05_profile", "01_home"]

# raw device → logical points per pixel, and its status bar height in points.
RAW_INFO = {
    "phone": {"dpr": 3, "bar": 54, "corner": 55},
    "ipad": {"dpr": 2, "bar": 24, "corner": 18},
    "tablet": {"dpr": 2, "bar": 28, "corner": 16},
}


def font(path: Path, size: float) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(path), int(round(size)))


# --- status bar ----------------------------------------------------------------------------

def draw_status_bar(screen: Image.Image, kind: str, notch: str) -> Image.Image:
    """Time on the left, signal / wi-fi / battery on the right, in a colour that reads on
    whatever the page shows under it."""
    info = RAW_INFO[kind]
    s = info["dpr"]
    bar = info["bar"] * s
    top = screen.crop((0, 0, screen.width, bar)).convert("L").resize((1, 1)).getpixel((0, 0))
    col = INK if top > 140 else (255, 255, 255)
    img = screen.copy()
    d = ImageDraw.Draw(img)
    if kind == "phone":
        cy = 31 * s if notch == "island" else 24 * s
        size = 17 * s
        tx = 52 * s if notch == "island" else 24 * s
        right = screen.width - (34 * s if notch == "island" else 22 * s)
    else:
        cy = info["bar"] * s / 2
        size = 13 * s
        tx = 20 * s
        right = screen.width - 20 * s
    f = font(FONT_STATUS, size)
    label = "9:41" if kind != "ipad" else "9:41   Tue Dec 22"
    anchor_x = tx if (kind != "phone" or notch != "island") else tx
    d.text((anchor_x, cy), label, font=f, fill=col, anchor="lm")
    u = s * (1 if kind == "phone" else 0.8)
    # battery
    bw, bh = 25 * u, 12 * u
    bx1 = right
    bx0 = bx1 - bw
    d.rounded_rectangle((bx0, cy - bh / 2, bx1, cy + bh / 2), radius=3.5 * u, outline=col, width=max(1, int(1.2 * u)))
    d.rounded_rectangle((bx0 + 2 * u, cy - bh / 2 + 2 * u, bx1 - 5 * u, cy + bh / 2 - 2 * u), radius=2 * u, fill=col)
    d.rounded_rectangle((bx1 + 1 * u, cy - 2.5 * u, bx1 + 2.6 * u, cy + 2.5 * u), radius=1 * u, fill=col)
    # wi-fi: three arcs
    wx = bx0 - 15 * u
    for i, r in enumerate((10 * u, 6.5 * u, 3 * u)):
        box = (wx - r, cy + 4 * u - r, wx + r, cy + 4 * u + r)
        if i < 2:
            d.arc(box, 225, 315, fill=col, width=max(1, int(2.2 * u)))
        else:
            d.pieslice(box, 225, 315, fill=col)
    # signal: four bars
    sx = wx - 16 * u - 18 * u
    for i in range(4):
        h = (4 + i * 2.6) * u
        x = sx + i * 4.6 * u
        d.rounded_rectangle((x, cy + 5 * u - h, x + 3 * u, cy + 5 * u), radius=1 * u, fill=col)
    return img


# --- device ---------------------------------------------------------------------------------

def rounded(img: Image.Image, radius: int) -> Image.Image:
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, img.width - 1, img.height - 1), radius=radius, fill=255)
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out


def device(screen: Image.Image, kind: str, notch: str, width: int) -> Image.Image:
    """The screen in a thin dark bezel with soft corners, at [width] pixels wide."""
    info = RAW_INFO[kind]
    scale = width / screen.width
    w, h = width, round(screen.height * scale)
    scr = screen.resize((w, h), Image.LANCZOS)
    pt = scale * info["dpr"]  # pixels per logical point at this size
    bezel = round((5 if kind == "phone" else 9) * pt)
    corner = round(info["corner"] * pt)
    body = Image.new("RGBA", (w + bezel * 2, h + bezel * 2), (0, 0, 0, 0))
    ImageDraw.Draw(body).rounded_rectangle(
        (0, 0, body.width - 1, body.height - 1), radius=corner + bezel, fill=(18, 18, 18, 255))
    body.alpha_composite(rounded(scr, corner), (bezel, bezel))
    d = ImageDraw.Draw(body)
    if notch == "island":
        iw, ih = 124 * pt, 36 * pt
        cx, top = body.width / 2, bezel + 11 * pt
        d.rounded_rectangle((cx - iw / 2, top, cx + iw / 2, top + ih), radius=ih / 2, fill=(0, 0, 0, 255))
    elif notch == "punch":
        r = 6 * pt
        cx, cy = body.width / 2, bezel + 22 * pt
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(0, 0, 0, 255))
    return body


def with_shadow(canvas: Image.Image, obj: Image.Image, xy: tuple[int, int]) -> None:
    pad = int(obj.width * 0.08)
    sh = Image.new("RGBA", (obj.width + pad * 2, obj.height + pad * 2), (0, 0, 0, 0))
    alpha = obj.getchannel("A").point(lambda a: int(a * 0.28))
    sh.paste((0, 0, 0, 255), (pad, pad), alpha)
    sh = sh.filter(ImageFilter.GaussianBlur(pad / 2.5))
    canvas.alpha_composite(sh, (xy[0] - pad, xy[1] - pad + int(pad * 0.35)))
    canvas.alpha_composite(obj, xy)


# --- text -----------------------------------------------------------------------------------

def wrap(d: ImageDraw.ImageDraw, text: str, f: ImageFont.FreeTypeFont, max_w: int) -> list[str]:
    words, lines, cur = text.split(), [], ""
    for w in words:
        trial = (cur + " " + w).strip()
        if d.textlength(trial, font=f) <= max_w or not cur:
            cur = trial
        else:
            lines.append(cur)
            cur = w
    if cur:
        lines.append(cur)
    return lines


def headline(canvas: Image.Image, head: str, sub: str, top: int, size: float, max_w: int) -> int:
    """Centred headline and subline from [top]; returns where the text ends."""
    d = ImageDraw.Draw(canvas)
    fh, fs = font(FONT_HEAD, size), font(FONT_SUB, size * 0.5)
    y = top
    for line in wrap(d, head, fh, max_w):
        d.text((canvas.width / 2, y), line, font=fh, fill=INK, anchor="ma")
        y += int(size * 1.12)
    y += int(size * 0.32)
    for line in wrap(d, sub, fs, max_w):
        d.text((canvas.width / 2, y), line, font=fs, fill=SUB, anchor="ma")
        y += int(size * 0.66)
    return y


# --- one listing image ----------------------------------------------------------------------

def text_layout(raw_kind: str, size: tuple[int, int]) -> tuple[int, float, int]:
    """Where the headline starts, its size, and its width limit."""
    W, H = size
    tablet = raw_kind != "phone"
    return int(H * (0.045 if tablet else 0.05)), W * (0.050 if tablet else 0.068), int(W * 0.84)


def text_end_for(raw_kind: str, size: tuple[int, int], names: list[str]) -> int:
    """The lowest any headline in the set reaches, so every device in a set sits at the same
    place whether its headline takes one line or two."""
    top, head_size, max_w = text_layout(raw_kind, size)
    scratch = Image.new("RGBA", size)
    return max(headline(scratch, *SHOTS[n], top, head_size, max_w) for n in names)


def shot(raw_kind: str, name: str, size: tuple[int, int], notch: str, text_end: int) -> Image.Image:
    W, H = size
    canvas = Image.new("RGBA", size, CREAM + (255,))
    head, sub = SHOTS[name]
    tablet = raw_kind != "phone"
    top, head_size, max_w = text_layout(raw_kind, size)
    headline(canvas, head, sub, top, head_size, max_w)
    screen = draw_status_bar(Image.open(RAW / raw_kind / f"{name}.png").convert("RGB"), raw_kind, notch)
    gap = int(H * 0.03)
    bottom_margin = int(H * 0.04)
    avail_h = H - text_end - gap - bottom_margin
    max_w = int(W * (0.80 if tablet else 0.82))
    # Size by height first; narrow canvases are bounded by width instead.
    probe = device(screen, raw_kind, notch, 1000)
    ratio = probe.height / probe.width
    dev_w = min(max_w, int(avail_h / ratio))
    dev = device(screen, raw_kind, notch, int(dev_w * 1000 / probe.width))
    x = (W - dev.width) // 2
    y = text_end + gap + (avail_h - dev.height) // 2
    with_shadow(canvas, dev, (x, y))
    return canvas.convert("RGB")


def save(img: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, optimize=True)


# --- feature graphic (Play) -----------------------------------------------------------------

def feature_graphic() -> Image.Image:
    """1024 × 500, the banner at the top of the Play listing. Wordmark and line on the left,
    a few pieces from the feed on the right; nothing important near the edges."""
    W, H = 1024, 500
    img = Image.new("RGBA", (W, H), INK + (255,))
    # a soft glow behind the art
    glow = Image.new("L", (W, H), 0)
    ImageDraw.Draw(glow).ellipse((560, -40, 1100, 540), fill=60)
    img.paste((60, 56, 50, 255), (0, 0), glow.filter(ImageFilter.GaussianBlur(80)))
    logo = Image.open(ROOT / "assets" / "logo" / "logo_text_white.png").convert("RGBA")
    logo = logo.crop(logo.getbbox())
    lw = 300
    logo = logo.resize((lw, round(logo.height * lw / logo.width)), Image.LANCZOS)
    img.alpha_composite(logo, (88, 150))
    d = ImageDraw.Draw(img)
    y = 150 + logo.height + 34
    for line in ("Collect original art.", "Find art shows near you."):
        d.text((90, y), line, font=font(FONT_HEAD, 34), fill=CREAM)
        y += 46
    cards = [("harmattan", -8, (540, 100), 165), ("bodies_in_color", 4, (655, 78), 195), ("tide_table", 11, (795, 125), 155)]
    for name, angle, (x, y), w in cards:
        art = Image.open(ART / f"{name}.jpg").convert("RGB")
        art = art.resize((w, round(art.height * w / art.width)), Image.LANCZOS)
        framed = Image.new("RGBA", (art.width + 12, art.height + 12), (250, 248, 243, 255))
        framed.paste(art, (6, 6))
        rot = framed.rotate(angle, resample=Image.BICUBIC, expand=True)
        sh = Image.new("RGBA", rot.size, (0, 0, 0, 0))
        sh.paste((0, 0, 0, 150), (0, 0), rot.getchannel("A"))
        sh = sh.filter(ImageFilter.GaussianBlur(14))
        img.alpha_composite(sh, (x + 6, y + 14))
        img.alpha_composite(rot, (x, y))
    return img.convert("RGB")


# --- main -----------------------------------------------------------------------------------

def main() -> None:
    app, play = OUT / "app_store", OUT / "play_store"
    # Only the two store folders are rebuilt; graphics/README.md stays.
    for folder in (app, play):
        if folder.exists():
            shutil.rmtree(folder)

    # Icons. The App Store's comes from the build, but App Store Connect shows this one too;
    # Play's is uploaded at 512 (32-bit PNG). The 1024 master is the same file in both.
    icon = Image.open(ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png").convert("RGB")
    save(icon, app / "app_icon_1024x1024.png")
    save(icon, play / "app_icon_1024x1024.png")
    icon.resize((512, 512), Image.LANCZOS).convert("RGBA").save(play / "app_icon_512x512.png", optimize=True)

    save(feature_graphic(), play / "feature_graphic_1024x500.png")

    sets = [
        # (folder, canvas size, raw screens, notch, order)
        (app / "iphone_6.9in_1320x2868", (1320, 2868), "phone", "island", PHONE_ORDER),
        (app / "iphone_6.5in_1284x2778", (1284, 2778), "phone", "island", PHONE_ORDER),
        (app / "ipad_13in_2064x2752", (2064, 2752), "ipad", "none", TABLET_ORDER),
        (play / "phone_1080x1920", (1080, 1920), "phone", "punch", PHONE_ORDER),
        (play / "tablet_7in_1440x2560", (1440, 2560), "tablet", "none", TABLET_ORDER),
    ]
    for folder, size, raw, notch, order in sets:
        text_end = text_end_for(raw, size, order)
        for i, name in enumerate(order, 1):
            save(shot(raw, name, size, notch, text_end), folder / f"{i:02d}_{name[3:]}.png")
    # Play's 7" and 10" tablet slots take the same images (9:16, 1440 × 2560 fits both).
    shutil.copytree(play / "tablet_7in_1440x2560", play / "tablet_10in_1440x2560")
    print(f"wrote {sum(1 for _ in OUT.rglob('*.png'))} images to {OUT}")


if __name__ == "__main__":
    main()
