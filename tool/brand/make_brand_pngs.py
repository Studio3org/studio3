"""Draws every "studio 3" logo image that can't be the app's SVG, from the same outlines.

The app's wordmark (assets/brand/wordmark_header_*.svg, tool/new_ui/make_wordmark.py) is
Outfit Bold set as "studio 3" with the Home top bar's letter-spacing (-0.4 px at 27 px). Places
that need a PNG drew their own instead, in another font: the website's logo files, and the
server's Apple / Google Wallet pass images (the Google circle was pale cream on white, so the
word was barely there). This draws them all from that font, glyph by glyph, at the same spacing:

    python -I tool/brand/make_brand_pngs.py [path/to/Studio3_backend]

Writes:
  app/public/logo/logo_text_{black,white}.png       website header and pages (same canvas
                                                     proportions as before, so layouts hold)
  assets/logo/logo_text_{black,white}.png           the app's unused copies of the same
and, in the backend repo (default: ../Studio3_backend next to this repo):
  src/modules/wallet/assets/logo{,@2x,@3x}.png       Apple Wallet: top left of the pass
  src/modules/wallet/assets/icon{,@2x,@3x}.png       Apple Wallet: lock screen and notifications
  src/modules/wallet/assets/google_logo.png          Google Wallet: the round logo
  src/modules/wallet/assets/google_wide_logo.png     Google Wallet: the card's wide logo
  src/modules/brand/assets/email_wordmark{,_dark}.png  the header of every email (light and
                                                     dark mail apps)
"""
import io
import os
import sys

from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
FONT = os.path.join(ROOT, 'assets', 'fonts', 'Outfit-VariableFont_wght.ttf')
APP_ICON = os.path.join(ROOT, 'assets', 'logo', 'app_icon.png')
BACKEND = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, '..', 'Studio3_backend'))

TEXT = 'studio 3'
TRACK_EM = -0.4 / 27  # the Home top bar's letter-spacing, as a share of the font size

INK = (0x11, 0x11, 0x11)    # StudioColors ink, the wordmark on light
IVORY = (0xFA, 0xFA, 0xF8)  # the wordmark on dark

_font = instantiateVariableFont(TTFont(FONT), {'wght': 700})
_upem = _font['head'].unitsPerEm
_cmap = _font.getBestCmap()
_hmtx = _font['hmtx']
_buf = io.BytesIO()
_font.save(_buf)
_TTF = _buf.getvalue()


def wordmark(ink_height: int, color) -> Image.Image:
    """The wordmark in `color` on transparent, cropped to its ink, `ink_height` px tall."""
    size = 1000  # draw large, then scale down once
    font = ImageFont.truetype(io.BytesIO(_TTF), size)
    width = int(sum(_hmtx[_cmap[ord(c)]][0] for c in TEXT) / _upem * size) + size
    im = Image.new('L', (width, size * 2), 0)
    draw = ImageDraw.Draw(im)
    x = size / 4
    for ch in TEXT:
        draw.text((x, size * 1.4), ch, font=font, fill=255, anchor='ls')
        x += _hmtx[_cmap[ord(ch)]][0] / _upem * size + TRACK_EM * size
    mask = im.crop(im.getbbox())
    scale = ink_height / mask.height
    mask = mask.resize((round(mask.width * scale), ink_height), Image.LANCZOS)
    out = Image.new('RGBA', mask.size, (*color, 0))
    out.putalpha(mask)
    return out


def place(canvas: Image.Image, mark: Image.Image, x=None, y=None) -> Image.Image:
    x = (canvas.width - mark.width) // 2 if x is None else x
    y = (canvas.height - mark.height) // 2 if y is None else y
    canvas.alpha_composite(mark, (x, y))
    return canvas


def save(im: Image.Image, path: str, mode='RGBA'):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    im.convert(mode).save(path, optimize=True)
    print(f'{os.path.relpath(path, os.path.dirname(ROOT))}: {im.width} x {im.height}')


def website():
    # The old files: 1182 x 318 with the ink 210 tall and 54 in from each edge. Same height
    # and margins, so every `height=` on the site shows the word at the same size.
    pad, ink = 54, 210
    for name, color in (('black', INK), ('white', IVORY)):
        mark = wordmark(ink, color)
        canvas = Image.new('RGBA', (mark.width + pad * 2, ink + pad * 2), (*color, 0))
        canvas = place(canvas, mark)
        save(canvas, os.path.join(ROOT, 'app', 'public', 'logo', f'logo_text_{name}.png'))
        # The app's old copies (no screen uses them; the app draws assets/brand/*.svg), kept
        # matching so no old wordmark is left to pick up.
        save(canvas, os.path.join(ROOT, 'assets', 'logo', f'logo_text_{name}.png'))


def wallet():
    assets = os.path.join(BACKEND, 'src', 'modules', 'wallet', 'assets')
    # Apple: logo.png is at most 160 x 50 pt, drawn top left on the dark pass; left aligned.
    for suffix, k in (('', 1), ('@2x', 2), ('@3x', 3)):
        canvas = Image.new('RGBA', (160 * k, 50 * k), (*IVORY, 0))
        save(place(canvas, wordmark(26 * k, IVORY), x=0), os.path.join(assets, f'logo{suffix}.png'))
    # Apple: the pass icon (29 pt) is the app's icon.
    icon = Image.open(APP_ICON).convert('RGBA')
    for suffix, k in (('', 1), ('@2x', 2), ('@3x', 3)):
        save(icon.resize((29 * k, 29 * k), Image.LANCZOS), os.path.join(assets, f'icon{suffix}.png'))
    # Google: the logo is masked to a circle (660 x 660). An opaque ivory ground with the ink
    # wordmark, like the light Home top bar; the word stays inside the circle.
    canvas = Image.new('RGBA', (660, 660), (*IVORY, 255))
    mark = wordmark(112, INK)
    save(place(canvas, mark), os.path.join(assets, 'google_logo.png'), mode='RGB')
    # Google: the wide logo (1280 x 400) replaces the round logo and name on the card. On the
    # pass's own #111111, ivory wordmark, left aligned like Apple's.
    canvas = Image.new('RGBA', (1280, 400), (*INK, 255))
    save(place(canvas, wordmark(180, IVORY), x=0), os.path.join(assets, 'google_wide_logo.png'), mode='RGB')


def email():
    # Shown 22 px tall (the ink of the 27 px Home wordmark is about that); drawn at 3x, on clear
    # so a dark-mode mail app shows no white box. The same email is read on light and on dark:
    # - email_wordmark.png, what every app shows: ink with a thin ivory edge, plain ink on a
    #   light page and still readable on a dark one (Gmail can't swap images);
    # - email_wordmark_dark.png: ivory, swapped in by apps that follow dark mode (Apple Mail,
    #   Outlook; email_service.with_brand_header).
    pad = 3  # room for the edge
    ink = wordmark(66, INK)
    alpha = Image.new('L', (ink.width + pad * 2, ink.height + pad * 2), 0)
    alpha.paste(ink.getchannel('A'), (pad, pad))
    edge = Image.new('RGBA', alpha.size, (*IVORY, 0))
    edge.putalpha(alpha.filter(ImageFilter.MaxFilter(pad * 2 + 1)))
    light = place(edge, ink)
    dark = place(Image.new('RGBA', light.size, (*IVORY, 0)), wordmark(66, IVORY))
    folder = os.path.join(BACKEND, 'src', 'modules', 'brand', 'assets')
    save(light, os.path.join(folder, 'email_wordmark.png'))
    save(dark, os.path.join(folder, 'email_wordmark_dark.png'))


if __name__ == '__main__':
    website()
    wallet()
    email()
