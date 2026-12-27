"""Puts simulator screenshots (1206 px wide) into a phone frame, for the README and the website.

uv run --with pillow assets/scripts/frame_screenshots.py <shot.png> <framed.png or .webp> [height]
Landscape shots arrive upright from XCTest; pass them through as they are, a wide screen is turned.
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw

BEZEL, RADIUS, SCALE = 34, 170, 2


def rounded(size: tuple[int, int], radius: int) -> Image.Image:
    """An antialiased rounded rectangle mask."""
    big = Image.new("L", (size[0] * SCALE, size[1] * SCALE), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, big.width - 1, big.height - 1), radius * SCALE, fill=255)
    return big.resize(size, Image.LANCZOS)


def frame(shot: Image.Image) -> Image.Image:
    size = (shot.width + 2 * BEZEL, shot.height + 2 * BEZEL)
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    out.paste((74, 74, 80, 255), (0, 0), rounded(size, RADIUS + BEZEL))  # the metal edge
    inner = (size[0] - 12, size[1] - 12)
    out.paste((8, 8, 10, 255), (6, 6), rounded(inner, RADIUS + BEZEL - 6))
    out.paste(shot.convert("RGBA"), (BEZEL, BEZEL), rounded(shot.size, RADIUS))
    return out


if __name__ == "__main__":
    source, target = Path(sys.argv[1]), Path(sys.argv[2])
    height = int(sys.argv[3]) if len(sys.argv) > 3 else 1000
    image = frame(Image.open(source))
    image = image.resize((round(image.width * height / image.height), height), Image.LANCZOS)
    image.save(target, **({"quality": 86} if target.suffix == ".webp" else {"optimize": True}))
