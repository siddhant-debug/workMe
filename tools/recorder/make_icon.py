"""Writes a plain 1024x1024 placeholder app icon (no transparency) for both targets.

Usage: python3 make_icon.py
"""
import struct
import zlib
from pathlib import Path

SIZE = 1024
BACKGROUND = (22, 101, 52)   # dark green
DOT = (255, 255, 255)        # white record dot
CENTER = SIZE // 2
RADIUS = 260


def png_bytes() -> bytes:
    rows = []
    for y in range(SIZE):
        row = bytearray([0])  # filter type 0
        for x in range(SIZE):
            inside = (x - CENTER) ** 2 + (y - CENTER) ** 2 <= RADIUS ** 2
            row += bytes(DOT if inside else BACKGROUND)
        rows.append(bytes(row))
    raw = b"".join(rows)

    def chunk(tag: bytes, data: bytes) -> bytes:
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    header = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0)  # 8-bit RGB, no alpha
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


def main():
    here = Path(__file__).parent
    data = png_bytes()
    for target in ("Phone", "Watch"):
        out = here / target / "Assets.xcassets" / "AppIcon.appiconset" / "icon-1024.png"
        out.write_bytes(data)
        print("wrote", out)


if __name__ == "__main__":
    main()
