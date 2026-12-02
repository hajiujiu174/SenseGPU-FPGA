#!/usr/bin/env python3
"""Pure-Python PPM (P3) to PNG converter + 2x2 montage builder (no external deps)."""
import struct
import sys
import zlib
from pathlib import Path


def read_ppm(path: Path):
    tokens = path.read_text().split()
    assert tokens[0] == "P3", f"Unsupported PPM format: {tokens[0]}"
    w, h, maxv = int(tokens[1]), int(tokens[2]), int(tokens[3])
    vals = [int(x) for x in tokens[4 : 4 + w * h * 3]]
    return w, h, bytes(vals)


def write_png(path: Path, w: int, h: int, rgb: bytes):
    def chunk(tag: bytes, data: bytes) -> bytes:
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    raw = bytearray()
    stride = w * 3
    for y in range(h):
        raw.append(0)  # filter type 0
        raw.extend(rgb[y * stride : (y + 1) * stride])

    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(bytes(raw), 6))
        + chunk(b"IEND", b"")
    )
    path.write_bytes(png)


def make_montage(paths, out_path: Path):
    imgs = [read_ppm(Path(p)) for p in paths]
    w, h, _ = imgs[0]
    mw, mh = w * 2, h * 2
    buf = bytearray(mw * mh * 3)
    positions = [(0, 0), (w, 0), (0, h), (w, h)]
    for (ox, oy), (_, _, rgb) in zip(positions, imgs):
        for y in range(h):
            src_off = y * w * 3
            dst_off = ((oy + y) * mw + ox) * 3
            buf[dst_off : dst_off + w * 3] = rgb[src_off : src_off + w * 3]
    write_png(out_path, mw, mh, bytes(buf))


if __name__ == "__main__":
    args = sys.argv[1:]
    if len(args) >= 2 and args[0] == "--montage":
        out = Path(args[1])
        make_montage(args[2:], out)
        print(f"Wrote montage: {out}")
    else:
        for p in args:
            src = Path(p)
            dst = src.with_suffix(".png")
            w, h, rgb = read_ppm(src)
            write_png(dst, w, h, rgb)
            print(f"Converted {src} -> {dst}")
