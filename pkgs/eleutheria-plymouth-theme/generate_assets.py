#!/usr/bin/env python3
"""Generate the EleutheriaOS Plymouth theme raster assets with Pillow only.

Outputs, relative to the requested output directory:
  - background.png        2560x1440 diagonal gradient #1D267D -> #6B78F8
  - background-flash.png  2560x1440 brighter derivative of the same gradient
  - black.png             64x64 opaque black overlay tile
  - glyph-XX-<char>.png   one transparent glyph per character of "EleutheriaOS"

The font comes from the FONT_FILE environment variable. A deterministic
geometric fallback (white rounded rectangle) keeps unit tests runnable on
machines without DejaVu installed.
"""

from __future__ import annotations

import os
import pathlib

from PIL import Image, ImageDraw, ImageFilter, ImageFont

WIDTH = 2560
HEIGHT = 1440

COLOR_DEEP = (0x1D, 0x26, 0x7D)      # #1D267D deep indigo
COLOR_ELECTRIC = (0x6B, 0x78, 0xF8)  # #6B78F8 electric periwinkle

WORDMARK = "EleutheriaOS"
FONT_SIZE = 300
GLYPH_PADDING = 160
GLOW_RADIUS = 18


def _lerp(a: int, b: int, t: float) -> int:
    return int(a + (b - a) * t)


def _lerp_color(c1, c2, t: float):
    return tuple(_lerp(a, b, t) for a, b in zip(c1, c2))


def _diagonal_gradient(width: int, height: int, c1, c2, brighten: float = 0.0):
    """Diagonal/radial-feeling gradient via a rotated linear mask."""
    base = Image.new("RGB", (width, height), c1)
    top = Image.new("RGB", (width, height), c2)
    # PIL ships a 256x256 black->white diagonal linear gradient (top-left dark).
    mask = Image.linear_gradient("L").resize((width, height))
    gradient = Image.composite(top, base, mask)
    if brighten > 0.0:
        bright = gradient.point(lambda p: min(255, int(p * brighten + 32)))
        gradient = Image.blend(gradient, bright, brighten)
    return gradient


def _load_font() -> ImageFont.FreeTypeFont | None:
    font_file = os.environ.get("FONT_FILE")
    candidates = [font_file] if font_file else []
    candidates += [
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/dejavu/DejaVuSans-Bold.ttf",
        "C:/Windows/Fonts/arialbd.ttf",
    ]
    for candidate in candidates:
        if not candidate:
            continue
        try:
            if pathlib.Path(candidate).is_file():
                return ImageFont.truetype(candidate, FONT_SIZE)
        except OSError:
            continue
    return None


def _render_glyph(char: str, font) -> Image.Image:
    """Render one transparent glyph with a soft white glow."""
    probe = Image.new("RGBA", (10, 10))
    draw = ImageDraw.Draw(probe)
    if font is not None:
        bbox = draw.textbbox((0, 0), char, font=font, stroke_width=0)
    else:
        bbox = (0, 0, FONT_SIZE // 2, FONT_SIZE)

    w = bbox[2] - bbox[0] + GLYPH_PADDING * 2
    h = bbox[3] - bbox[1] + GLYPH_PADDING * 2

    text_layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    text_draw = ImageDraw.Draw(text_layer)
    white = (255, 255, 255, 255)
    if font is not None:
        text_draw.text(
            (GLYPH_PADDING - bbox[0], GLYPH_PADDING - bbox[1]),
            char,
            font=font,
            fill=white,
        )
    else:
        # Deterministic fallback: rounded white block keeps tests font-agnostic.
        text_draw.rounded_rectangle(
            [GLYPH_PADDING, GLYPH_PADDING, w - GLYPH_PADDING, h - GLYPH_PADDING],
            radius=40,
            fill=white,
        )

    glow = text_layer.filter(ImageFilter.GaussianBlur(GLOW_RADIUS))
    glow_draw = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    glow_draw = Image.alpha_composite(glow_draw, glow)
    glow_draw = Image.alpha_composite(glow_draw, glow)  # intensify the halo
    return Image.alpha_composite(glow_draw, text_layer)


def generate_assets(output_dir: pathlib.Path) -> None:
    """Render every Plymouth asset into output_dir (pure, no side effects)."""
    output_dir = pathlib.Path(output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)

    background = _diagonal_gradient(WIDTH, HEIGHT, COLOR_DEEP, COLOR_ELECTRIC)
    background.save(output_dir / "background.png")

    flash = _diagonal_gradient(
        WIDTH, HEIGHT, COLOR_DEEP, COLOR_ELECTRIC, brighten=0.25
    )
    flash.save(output_dir / "background-flash.png")

    black = Image.new("RGBA", (64, 64), (0, 0, 0, 255))
    black.save(output_dir / "black.png")

    font = _load_font()
    for char in dict.fromkeys(WORDMARK):  # unique characters, stable order
        glyph = _render_glyph(char, font)
        # Center on a square canvas so Plymouth can treat every glyph alike.
        side = max(glyph.size)
        square = Image.new("RGBA", (side, side), (0, 0, 0, 0))
        square.paste(glyph, ((side - glyph.width) // 2, (side - glyph.height) // 2))
        safe = char if char.isalnum() else "x"
        square.save(output_dir / f"glyph-{safe}.png")


if __name__ == "__main__":
    import sys

    target = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path(".")
    generate_assets(target)
