#!/usr/bin/env python3
"""Pure-stdlib PNG & Windows ICO icon generator for DaliHub (zero external deps)."""
import math
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def png_chunk(ctype: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(ctype + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", crc)


def make_png(size: int, rgba: bytearray) -> bytes:
    raw = bytearray()
    stride = size * 4
    for y in range(size):
        raw.append(0)  # filter None
        raw.extend(rgba[y * stride : (y + 1) * stride])
    sig = b"\x89PNG\r\n\x1a\n"
    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    return (
        sig
        + png_chunk(b"IHDR", ihdr)
        + png_chunk(b"IDAT", zlib.compress(bytes(raw), 9))
        + png_chunk(b"IEND", b"")
    )


def clamp(v: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return lo if v < lo else (hi if v > hi else v)


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    t = clamp((x - edge0) / (edge1 - edge0))
    return t * t * (3.0 - 2.0 * t)


def sd_rounded_box(px: float, py: float, bx: float, by: float, r: float) -> float:
    qx = abs(px) - bx + r
    qy = abs(py) - by + r
    return math.hypot(max(qx, 0.0), max(qy, 0.0)) + min(max(qx, qy), 0.0) - r


def sd_d_shape(px: float, py: float) -> float:
    """Signed distance to bold geometric capital 'D' centered near (0,0)."""
    # Vertical left stem: x in [-0.35, -0.22], y in [-0.40, 0.40]
    stem = sd_rounded_box(px + 0.285, py, 0.072, 0.40, 0.03)
    # Right semicircle arc centered at (-0.06, 0), outer R=0.40, thickness=0.145
    ax = px + 0.06
    ay = py
    if ax >= 0.0:
        arc = abs(math.hypot(ax, ay) - 0.328) - 0.072
    else:
        top_bar = sd_rounded_box(px + 0.17, py + 0.328, 0.14, 0.072, 0.02)
        bot_bar = sd_rounded_box(px + 0.17, py - 0.328, 0.14, 0.072, 0.02)
        arc = min(top_bar, bot_bar)
    return min(stem, arc)


def render_icon(size: int) -> bytearray:
    buf = bytearray(size * size * 4)
    aa = 2.2 / size
    for y in range(size):
        ny = (y + 0.5) / size * 2.0 - 1.0
        for x in range(size):
            nx = (x + 0.5) / size * 2.0 - 1.0

            # Outer rounded-square clip
            outer = sd_rounded_box(nx, ny, 0.94, 0.94, 0.40)
            alpha_bg = 1.0 - smoothstep(-aa, aa, outer)
            if alpha_bg <= 0.001:
                continue

            # Obsidian gradient background + subtle crimson ambient glow
            g_t = clamp((nx + ny + 2.0) / 4.0)
            r = 22 * (1 - g_t) + 6 * g_t
            g = 22 * (1 - g_t) + 6 * g_t
            b = 36 * (1 - g_t) + 12 * g_t

            glow = math.exp(-((nx + 0.25) ** 2 + (ny + 0.25) ** 2) * 2.4)
            r += glow * 42
            g += glow * 8
            b += glow * 22

            # Gradient frame ring (#f43f5e -> #fbbf24)
            ring_sdf = abs(sd_rounded_box(nx, ny, 0.80, 0.80, 0.32)) - 0.036
            ring_a = 1.0 - smoothstep(-aa, aa, ring_sdf)
            if ring_a > 0:
                rr = 244 * (1 - g_t) + 251 * g_t
                rg = 63 * (1 - g_t) + 191 * g_t
                rb = 94 * (1 - g_t) + 36 * g_t
                r = r * (1 - ring_a) + rr * ring_a
                g = g * (1 - ring_a) + rg * ring_a
                b = b * (1 - ring_a) + rb * ring_a

            # Bold white 'D'
            d_sdf = sd_d_shape(nx * 1.18, ny * 1.18)
            d_a = 1.0 - smoothstep(-aa * 1.2, aa * 1.2, d_sdf)
            if d_a > 0:
                r = r * (1 - d_a) + 250 * d_a
                g = g * (1 - d_a) + 250 * d_a
                b = b * (1 - d_a) + 255 * d_a

            # Crimson-gold iris core inside the D
            iris_d = math.hypot(nx + 0.02, ny) - 0.115
            iris_a = 1.0 - smoothstep(-aa, aa, iris_d)
            if iris_a > 0:
                ir = 244 * (1 - g_t) + 251 * g_t
                ig = 63 * (1 - g_t) + 165 * g_t
                ib = 94 * (1 - g_t) + 60 * g_t
                r = r * (1 - iris_a) + ir * iris_a
                g = g * (1 - iris_a) + ig * iris_a
                b = b * (1 - iris_a) + ib * iris_a

            idx = (y * size + x) * 4
            buf[idx] = int(clamp(r / 255.0) * 255)
            buf[idx + 1] = int(clamp(g / 255.0) * 255)
            buf[idx + 2] = int(clamp(b / 255.0) * 255)
            buf[idx + 3] = int(clamp(alpha_bg) * 255)
    return buf


def write_ico(path: str, png_blobs: list[tuple[int, bytes]]) -> None:
    count = len(png_blobs)
    header = struct.pack("<HHH", 0, 1, count)
    offset = 6 + count * 16
    entries = bytearray()
    for sz, blob in png_blobs:
        w = 0 if sz >= 256 else sz
        entries.extend(struct.pack("<BBBBHHII", w, w, 0, 0, 1, 32, len(blob), offset))
        offset += len(blob)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(header)
        f.write(entries)
        for _, blob in png_blobs:
            f.write(blob)


def main() -> None:
    android_sizes = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, sz in android_sizes.items():
        out = os.path.join(ROOT, "android", "app", "src", "main", "res", folder, "ic_launcher.png")
        os.makedirs(os.path.dirname(out), exist_ok=True)
        with open(out, "wb") as f:
            f.write(make_png(sz, render_icon(sz)))
        print(f"Wrote {out} ({sz}x{sz})")

    ico_blobs = [(sz, make_png(sz, render_icon(sz))) for sz in (16, 32, 48, 64, 128, 256)]
    ico_out = os.path.join(ROOT, "windows", "runner", "resources", "app_icon.ico")
    write_ico(ico_out, ico_blobs)
    print(f"Wrote {ico_out}")


if __name__ == "__main__":
    main()
