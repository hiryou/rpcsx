#!/usr/bin/env python3

import sys
from pathlib import Path

import numpy as np
from PIL import Image

# Library view exposes three fixed tile slots at 1920x1080.
SLOT_BOXES = [
    (0, 329, 274, 471),
    (274, 329, 549, 471),
    (549, 329, 824, 471),
]


def load_rgb(path: Path) -> Image.Image:
    return Image.open(path).convert("RGB")


def downsample(image: Image.Image, size: tuple[int, int]) -> np.ndarray:
    return np.asarray(image.resize(size), dtype=np.float32)


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: find_fat_princess_slot.py <library.png> <template.png>", file=sys.stderr)
        return 2

    library_path = Path(sys.argv[1])
    template_path = Path(sys.argv[2])

    library = load_rgb(library_path)
    template = load_rgb(template_path)
    sample_size = (96, 48)
    template_arr = downsample(template, sample_size)

    scores: list[tuple[float, int, int, int]] = []

    for slot_index, box in enumerate(SLOT_BOXES):
        crop = library.crop(box)
        crop_arr = downsample(crop, sample_size)
        mse = float(np.mean((crop_arr - template_arr) ** 2))
        x1, y1, x2, y2 = box
        center_x = (x1 + x2) // 2
        center_y = (y1 + y2) // 2
        scores.append((mse, slot_index, center_x, center_y))

    best_score, best_slot, center_x, center_y = min(scores, key=lambda item: item[0])
    print(f"{best_slot} {center_x} {center_y} {best_score:.4f}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
