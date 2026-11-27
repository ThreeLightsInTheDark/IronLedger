#!/usr/bin/env python3
"""Builds the addon's icon from Media/icon.svg (which embeds the icon's picture): Media/icon.png (for the project pages, not packaged) and
Media/icon.tga (what the .toc's IconTexture loads). Needs rsvg-convert.

Usage: tools/gen_icon.py
"""
import struct
import subprocess
import zlib
from pathlib import Path

MEDIA = Path(__file__).resolve().parent.parent / "Media"
SIZE = 256


def pixels(png):
    """The rows of an 8-bit RGBA, non-interlaced PNG (what rsvg-convert writes), top row first."""
    assert png[:8] == b"\x89PNG\r\n\x1a\n"
    pos, data, header = 8, b"", None
    while pos < len(png):
        length, kind = struct.unpack(">I4s", png[pos:pos + 8])
        body = png[pos + 8:pos + 8 + length]
        if kind == b"IHDR":
            header = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            data += body
        pos += 12 + length
    width, height, depth, color, _, _, interlace = header
    assert (depth, color, interlace) == (8, 6, 0), header
    raw, stride, rows, prev = zlib.decompress(data), width * 4, [], bytearray(width * 4)
    for y in range(height):
        start = y * (stride + 1)
        kind, row = raw[start], bytearray(raw[start + 1:start + 1 + stride])
        for i in range(stride):
            left = row[i - 4] if i >= 4 else 0
            up, corner = prev[i], prev[i - 4] if i >= 4 else 0
            if kind == 1:
                row[i] = (row[i] + left) & 255
            elif kind == 2:
                row[i] = (row[i] + up) & 255
            elif kind == 3:
                row[i] = (row[i] + (left + up) // 2) & 255
            elif kind == 4:
                p = left + up - corner
                pa, pb, pc = abs(p - left), abs(p - up), abs(p - corner)
                row[i] = (row[i] + (left if pa <= pb and pa <= pc else up if pb <= pc else corner)) & 255
        rows.append(row)
        prev = row
    return width, height, rows


def main():
    png = MEDIA / "icon.png"
    subprocess.run(["rsvg-convert", "-w", str(SIZE), "-h", str(SIZE), "-o", str(png), str(MEDIA / "icon.svg")], check=True)
    width, height, rows = pixels(png.read_bytes())
    # Uncompressed 32-bit TGA, bottom row first, BGRA.
    out = bytearray(struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, width, height, 32, 0x08))
    for row in reversed(rows):
        for x in range(0, len(row), 4):
            out += bytes((row[x + 2], row[x + 1], row[x], row[x + 3]))
    (MEDIA / "icon.tga").write_bytes(out)
    print(f"Media/icon.png and Media/icon.tga written ({width}x{height})")


if __name__ == "__main__":
    main()
