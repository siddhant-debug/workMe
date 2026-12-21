"""Draws the Tracker app icon (a barbell on the app's dark background) and
writes every size the iOS asset catalogue lists. No transparency, as the App
Store requires.

Usage, from apps/Tracker:  python3 tool/make_icon.py
"""
import json
from pathlib import Path

from PIL import Image, ImageDraw

BG = (5, 7, 6)
GREEN = (107, 191, 152)
GREEN_DEEP = (43, 107, 79)
CORAL = (217, 96, 108)
BAR = (201, 214, 206)

SIZE = 1024
SCALE = 2  # draw at 2x, then shrink for smooth edges


def draw_master() -> Image.Image:
    s = SIZE * SCALE
    img = Image.new("RGB", (s, s), BG)
    d = ImageDraw.Draw(img)

    def rect(cx, cy, w, h, r, fill):
        d.rounded_rectangle(
            [(cx - w / 2) * SCALE, (cy - h / 2) * SCALE,
             (cx + w / 2) * SCALE, (cy + h / 2) * SCALE],
            radius=r * SCALE, fill=fill)

    c = SIZE / 2
    rect(c, c, 780, 44, 22, BAR)                 # the bar
    for side in (-1, 1):
        rect(c + side * 150, c, 92, 470, 30, GREEN)       # big plate
        rect(c + side * 150 + side * 4, c, 40, 470, 20, GREEN_DEEP)
        rect(c + side * 238, c, 70, 330, 26, CORAL)       # small plate
        rect(c + side * 326, c, 30, 130, 12, BAR)         # collar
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
