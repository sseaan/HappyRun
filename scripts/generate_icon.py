#!/usr/bin/env python3
"""Generate HappyRun's self-made launcher icons.

The artwork is drawn from scratch with plain geometry (rounded square + cup),
so no APK asset, logo or device photo is reused. Run from the repo root:

    python3 scripts/generate_icon.py
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw

SIZE = 512
ACCENT = (196, 112, 60, 255)      # AppTheme.ACCENT #C4703C
CREAM = (255, 248, 242, 255)
WHITE = (255, 255, 255, 255)

ROOT = Path(__file__).resolve().parent.parent


def rounded_mask() -> Image.Image:
    mask = Image.new("L", (SIZE, SIZE), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, SIZE - 1, SIZE - 1), radius=118, fill=255)
    return mask


def draw_steam(draw: ImageDraw.ImageDraw) -> None:
    for index, x in enumerate((212, 256, 300)):
        height = 34 if index == 1 else 26
        top = 128 - height
        draw.rounded_rectangle((x - 7, top, x + 7, 128), radius=7, fill=WHITE)


def draw_handle(draw: ImageDraw.ImageDraw) -> None:
    """Ring on the right; the cup body drawn afterwards hides the inner overlap."""
    draw.ellipse((306, 236, 420, 324), outline=WHITE, width=22)


def draw_cup(draw: ImageDraw.ImageDraw) -> None:
    # Cup body: a slightly tapered mug, wider at the top.
    top_y, bottom_y = 196, 356
    top_half, bottom_half = 96, 78
    body = []
    steps = 24
    for step in range(steps + 1):
        ratio = step / steps
        y = top_y + (bottom_y - top_y) * ratio
        half = top_half + (bottom_half - top_half) * ratio
        body.append((256 - half, y))
    for step in range(steps + 1):
        ratio = 1 - step / steps
        y = top_y + (bottom_y - top_y) * ratio
        half = top_half + (bottom_half - top_half) * ratio
        body.append((256 + half, y))
    draw.polygon(body, fill=WHITE)
    draw.rounded_rectangle((256 - bottom_half, bottom_y - 52, 256 + bottom_half, bottom_y),
                           radius=34, fill=WHITE)

    # Saucer.
    draw.rounded_rectangle((150, 380, 362, 402), radius=11, fill=WHITE)


def build_icon(background: bool) -> Image.Image:
    image = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    if background:
        draw.rectangle((0, 0, SIZE - 1, SIZE - 1), fill=ACCENT)
        # Soft highlight in the top-left corner for a light, native feel.
        highlight = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
        ImageDraw.Draw(highlight).ellipse((-140, -200, 330, 260), fill=(255, 255, 255, 34))
        image = Image.alpha_composite(image, highlight)
        draw = ImageDraw.Draw(image)
        draw_steam(draw)
        draw_handle(draw)
        draw_cup(draw)
        image.putalpha(rounded_mask())
    else:
        draw.ellipse((40, 40, SIZE - 40, SIZE - 40), fill=ACCENT)
        draw_steam(draw)
        draw_handle(draw)
        draw_cup(draw)
    return image


def main() -> None:
    app_icon = build_icon(background=True)
    targets = [
        ROOT / "AppScope/resources/base/media/app_icon.png",
        ROOT / "entry/src/main/resources/base/media/icon.png",
        ROOT / "entry/src/main/resources/base/media/startIcon.png",
    ]
    for target in targets:
        target.parent.mkdir(parents=True, exist_ok=True)
        app_icon.save(target, format="PNG", optimize=True)
        print(f"wrote {target.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
