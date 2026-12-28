"""Draws the PlusOne app icon (a lime plus and a white 1 on ultraviolet) and
writes every size the iOS asset catalogue lists. No transparency, as the App
Store requires.

Usage, from apps/Tracker:  python3 tool/make_icon.py
"""
import json
from pathlib import Path

from PIL import Image, ImageDraw

# The first two are Tokens.hero and Tokens.accent.
BG = (74, 31, 209)
PLUS = (217, 255, 46)
ONE = (255, 255, 255)

SIZE = 1024
SCALE = 2  # draw at 2x, then shrink for smooth edges


def draw_master() -> Image.Image:
    s = SIZE * SCALE
    img = Image.new("RGB", (s, s), BG)
    d = ImageDraw.Draw(img)

    def rect(left, top, right, bottom, fill):
        d.rounded_rectangle(
            [left * SCALE, top * SCALE, right * SCALE, bottom * SCALE],
            radius=12 * SCALE, fill=fill)

    rect(280, 388, 420, 720, PLUS)   # plus, upright
    rect(184, 484, 516, 624, PLUS)   # plus, across
    rect(588, 240, 840, 424, ONE)    # 1, flag
    rect(652, 240, 840, 784, ONE)    # 1, stem
    return img.resize((SIZE, SIZE), Image.LANCZOS)


def main() -> None:
    folder = Path(__file__).resolve().parent.parent / (
        "ios/Runner/Assets.xcassets/AppIcon.appiconset")
    master = draw_master()
    contents = json.loads((folder / "Contents.json").read_text())
    for item in contents["images"]:
        points = float(item["size"].split("x")[0])
        pixels = round(points * int(item["scale"].rstrip("x")))
        out = folder / item["filename"]
        master.resize((pixels, pixels), Image.LANCZOS).save(out, "PNG")
        print("wrote", out.name, pixels)


if __name__ == "__main__":
    main()
