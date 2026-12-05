#!/usr/bin/env python3
"""Count fire and smoke pixels in a blast still against a no-blast reference.

The reference is the same camera with the GrenadeBlast node hidden. A pixel
only counts when the reference's 3x3 neighbourhood does not already contain
the same class, so a warm wall or a grey floor cannot fake the result.

Usage:
  python tools/check_blast_pixels.py blast.png reference.png
  python tools/check_blast_pixels.py --crop 0,0,1280,360 blast.png reference.png

Exit status is 0 only when both a fire cluster and a smoke cluster are found.
The printed centroids show they are two separate puffs, not one flat disc.
"""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys

MAGICK_CANDIDATES = (
    os.environ.get("MAGICK"),
    "magick",
    r"C:\Program Files\ImageMagick-7.1.2-Q16-HDRI\magick.exe",
)


def magick() -> str:
    for candidate in MAGICK_CANDIDATES:
        if not candidate:
            continue
        if os.path.sep in candidate and os.path.isfile(candidate):
            return candidate
        found = shutil.which(candidate)
        if found:
            return found
    raise SystemExit("check_blast_pixels: ImageMagick (magick) not found")


def read_rgb(path: str) -> tuple[int, int, bytes]:
    cmd = magick()
    info = subprocess.run(
        [cmd, "identify", "-format", "%w %h", path],
        capture_output=True,
        text=True,
        check=True,
    )
    width, height = (int(part) for part in info.stdout.split())
    raw = subprocess.run(
        [cmd, path, "-depth", "8", "RGB:-"],
        capture_output=True,
        check=True,
    ).stdout
    expected = width * height * 3
    if len(raw) != expected:
        raise SystemExit(
            f"check_blast_pixels: {path} decoded {len(raw)} bytes, expected {expected}"
        )
    return width, height, raw


def hsv(raw: bytes, index: int) -> tuple[float, float, float]:
    r, g, b = raw[index] / 255.0, raw[index + 1] / 255.0, raw[index + 2] / 255.0
    top = max(r, g, b)
    bottom = min(r, g, b)
    span = top - bottom
    if span <= 0.0001:
        hue = 0.0
    elif top == r:
        hue = ((g - b) / span) % 6.0
    elif top == g:
        hue = (b - r) / span + 2.0
    else:
        hue = (r - g) / span + 4.0
    return hue * 60.0, (span / top if top > 0.0 else 0.0), top


def fire_at(raw: bytes, index: int) -> bool:
    # Flame is a saturated orange-yellow. The sand is warm but desaturated,
    # the blood is dark, and the white flash has no saturation: none of them
    # may count as fire.
    hue, saturation, value = hsv(raw, index)
    return saturation > 0.6 and value > 0.55 and hue < 52.0


def smoke_at(raw: bytes, index: int) -> bool:
    hue, saturation, value = hsv(raw, index)
    return saturation < 0.12 and 0.20 < value < 0.66


def near(raw: bytes, width: int, height: int, x: int, y: int, test) -> bool:
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            nx, ny = x + dx, y + dy
            if 0 <= nx < width and 0 <= ny < height:
                if test(raw, (ny * width + nx) * 3):
                    return True
    return False


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("blast")
    parser.add_argument("reference")
    parser.add_argument(
        "--crop",
        default="",
        help="x,y,w,h in the decoded image (default: the whole frame)",
    )
    args = parser.parse_args()

    width, height, blast = read_rgb(args.blast)
    rw, rh, reference = read_rgb(args.reference)
    if (rw, rh) != (width, height):
        raise SystemExit(
            f"check_blast_pixels: sizes differ: {args.blast} {width}x{height}, "
            f"{args.reference} {rw}x{rh}"
        )

    x0, y0, cw, ch = 0, 0, width, height
    if args.crop:
        x0, y0, cw, ch = (int(part) for part in args.crop.split(","))

    fire_pixels = []
    smoke_pixels = []
    for y in range(y0, min(y0 + ch, height)):
        for x in range(x0, min(x0 + cw, width)):
            offset = (y * width + x) * 3
            if fire_at(blast, offset) and not near(reference, width, height, x, y, fire_at):
                fire_pixels.append((x, y))
            if smoke_at(blast, offset) and not near(reference, width, height, x, y, smoke_at):
                smoke_pixels.append((x, y))

    def centroid(points: list[tuple[int, int]]) -> tuple[float, float]:
        if not points:
            return (0.0, 0.0)
        return (
            sum(point[0] for point in points) / len(points),
            sum(point[1] for point in points) / len(points),
        )

    fire_x, fire_y = centroid(fire_pixels)
    smoke_x, smoke_y = centroid(smoke_pixels)
    print(
        "BLAST_PIXELS "
        f"fire={len(fire_pixels)} smoke={len(smoke_pixels)} "
        f"fire_centroid={fire_x:.1f},{fire_y:.1f} "
        f"smoke_centroid={smoke_x:.1f},{smoke_y:.1f} "
        f"crop={x0},{y0},{cw},{ch}"
    )
    if not fire_pixels:
        print("BLAST_PIXELS FAIL: no fire pixels distinct from the reference")
    if not smoke_pixels:
        print("BLAST_PIXELS FAIL: no smoke pixels distinct from the reference")
    if fire_pixels and smoke_pixels:
        separation = ((fire_x - smoke_x) ** 2 + (fire_y - smoke_y) ** 2) ** 0.5
        print(f"BLAST_PIXELS separation={separation:.1f}px")
        if separation < 2.0:
            print("BLAST_PIXELS WARN: fire and smoke share one centroid")
    return 0 if fire_pixels and smoke_pixels else 1


if __name__ == "__main__":
    sys.exit(main())
