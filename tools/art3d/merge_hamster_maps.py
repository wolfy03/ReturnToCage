"""Joins the per-part bakes of the hamster into its three textures.

    python tools/art3d/merge_hamster_maps.py <bake folder>   (Pillow, numpy)
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

SOURCE = Path(sys.argv[1])
OUT = Path(__file__).resolve().parents[2] / "assets" / "park3d"
PARTS = ["Body", "TailPuff", "ArmL", "ArmR", "EarL", "EarR", "LegL", "LegR"]
SIDES = ((0, 1), (0, -1), (1, 1), (1, -1))


def load(folder, part, kind):
    return np.asarray(Image.open(SOURCE / folder / f"CH_Hamster_{part}_{kind}.png").convert("RGB")).astype(np.float32) / 255


def merge(folder, kind):
    result, cover = None, None
    for part in PARTS:
        mask = load(folder, part, "basecolor").max(2) > .02
        for _ in range(2):          # rays at an island's rim may miss
            for axis, d in SIDES:
                mask = mask & np.roll(mask, d, axis)
        a = load(folder, part, kind)
        if result is None:
            result, cover = np.zeros_like(a), np.zeros(mask.shape, bool)
        result[mask] = a[mask]
        cover |= mask
    return result, cover


def save(a, cover, name):
    a, filled = a.copy(), cover.copy()
    for _ in range(16):
        for axis, d in SIDES:
            shifted, known = np.roll(a, d, axis), np.roll(filled, d, axis)
            new = known & ~filled
            a[new] = shifted[new]
            filled |= new
    a[~filled] = a[cover].mean(0)
    image = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8))
    image.resize((1024, 1024), Image.LANCZOS).save(OUT / name, optimize=True)


ao, _ = merge("orange", "ao")
# Fully dark texels are skin inside another part; a swinging arm shows them.
shade = np.where(ao < .12, .93, .84 + .16 * ao)
for name, folder in (("hero_orange.png", "orange"), ("hero_banded.png", "banded")):
    color, cover = merge(folder, "basecolor")
    save(color * shade, cover, name)
normal, cover = merge("orange", "normal")
save(normal, cover, "hero_normal.png")
