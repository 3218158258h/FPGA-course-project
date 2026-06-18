#!/usr/bin/env python3
"""Print simple statistics for ASCII PGM P2 images."""

from __future__ import annotations

import argparse
from pathlib import Path


def read_pgm_p2(path: Path) -> tuple[int, int, list[int]]:
    tokens: list[str] = []
    for line in path.read_text(encoding="ascii").splitlines():
        line = line.split("#", 1)[0]
        tokens.extend(line.split())

    if len(tokens) < 4 or tokens[0] != "P2":
        raise SystemExit(f"{path}: expected ASCII PGM P2 format")

    width = int(tokens[1])
    height = int(tokens[2])
    max_value = int(tokens[3])
    pixels = [int(item) for item in tokens[4:]]
    expected = width * height

    if len(pixels) != expected:
        raise SystemExit(f"{path}: expected {expected} pixels, got {len(pixels)}")

    if max_value <= 0:
        raise SystemExit(f"{path}: invalid max value {max_value}")

    return width, height, pixels


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("pgm", type=Path)
    parser.add_argument("--label", default="")
    args = parser.parse_args()

    width, height, pixels = read_pgm_p2(args.pgm)
    total = width * height
    nonzero = sum(1 for value in pixels if value > 0)
    white = sum(1 for value in pixels if value >= 255)
    maximum = max(pixels) if pixels else 0
    average = sum(pixels) / total if total else 0.0
    label = f"{args.label}: " if args.label else ""

    print(
        f"{label}{args.pgm} size={width}x{height} "
        f"nonzero={nonzero} white={white} max={maximum} avg={average:.2f}"
    )


if __name__ == "__main__":
    main()
