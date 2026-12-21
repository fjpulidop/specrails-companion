#!/usr/bin/env python3
"""Makes the staging build's web icons: the app's icons with a STAGING band.

    python3 tool/brand/staging-icons.py

Reads web/ (favicon, Home Screen and manifest icons) and writes the same files
under tool/brand/staging-web/, which scripts/build-web.mjs puts in a staging
build. Run it again when the icons in web/ change. Needs Pillow and a bold
system font (the output is committed, so only whoever regenerates needs them).
"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'web'
OUT = ROOT / 'tool' / 'brand' / 'staging-web'
ICONS = ['favicon.png', 'apple-touch-icon.png', 'apple-touch-icon-precomposed.png', 'icons/Icon-192.png', 'icons/Icon-512.png', 'icons/Icon-maskable-192.png', 'icons/Icon-maskable-512.png']
BAND = (183, 28, 28)  # the red of the STAGING ribbon inside the app
FONTS = ['/System/Library/Fonts/Supplemental/Arial Bold.ttf', '/Library/Fonts/Arial Bold.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf']


def font(size: int) -> ImageFont.FreeTypeFont:
    for path in FONTS:
        if Path(path).exists():
            return ImageFont.truetype(path, size)
    raise SystemExit('No bold font found: add one to FONTS')


def stage(name: str) -> None:
    icon = Image.open(SOURCE / name).convert('RGBA')
    side = icon.width
    # Tiny icons (the browser tab) get a taller band and a short word that stays legible.
    small = side < 100
    word = 'STG' if small else 'STAGING'
    # Inside the safe area of a maskable icon (the middle 80%), so no launcher crops it.
    top, bottom = (round(side * 0.62), round(side * 0.97)) if small else (round(side * 0.62), round(side * 0.82))
    draw = ImageDraw.Draw(icon)
    draw.rectangle([0, top, side, bottom], fill=BAND + (255,))
    height = bottom - top
    size = round(height * (0.74 if small else 0.62))
    face = font(size)
    # Fit the word to the part of the band every launcher shows.
    while draw.textlength(word, font=face) > side * (0.92 if small else 0.74) and size > 4:
        size -= 1
        face = font(size)
    draw.text((side / 2, top + height / 2), word, font=face, fill=(255, 255, 255, 255), anchor='mm')
    original = Image.open(SOURCE / name)
    target = OUT / name
    target.parent.mkdir(parents=True, exist_ok=True)
    (icon if original.mode == 'RGBA' else icon.convert('RGB')).save(target, optimize=True)


for icon_name in ICONS:
    stage(icon_name)
print(f'{len(ICONS)} staging icons written to {OUT.relative_to(ROOT)}')
