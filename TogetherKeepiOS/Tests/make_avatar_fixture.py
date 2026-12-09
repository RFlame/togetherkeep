"""Create a 640×480 PNG that exceeds the profile upload limit."""

import random
import struct
import sys
import zlib
from pathlib import Path


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def main():
    width, height = 640, 480
    generator = random.Random(42)
    # An orange disk on a textured navy background is recognizable at avatar size.
    # The texture makes the PNG large enough to exercise optimization.
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        noise = generator.randbytes(width * 3)
        for x in range(width):
            inside_disk = (x - 320) ** 2 + (y - 240) ** 2 < 142 ** 2
            palette = (176, 86, 12) if inside_disk else (8, 27, 77)
            offset = x * 3
            rows.extend(channel + noise[offset + index] // 4 for index, channel in enumerate(palette))
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    image = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")
    assert len(image) > 256 * 1024
    Path(sys.argv[1]).write_bytes(image)
    print(f"Imported fixture: {width}x{height} PNG, {len(image)} bytes")


if __name__ == "__main__":
    main()
