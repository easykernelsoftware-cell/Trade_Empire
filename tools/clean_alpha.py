"""Clean a generated transparent asset and export the game-size copy (art-direction.md §6).

- Pixels with alpha below --min-alpha become fully transparent.
- Only connected parts of at least --keep-frac of the largest part's area are kept (removes stray specks).
- Colour of fully transparent pixels is zeroed; the result is resized (Lanczos) to --size x --size.

Run: python -I tools/clean_alpha.py <src.png> <dst.png> --size 256
"""
import argparse

import numpy as np
from PIL import Image
from scipy import ndimage


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("dst")
    ap.add_argument("--size", type=int, default=256)
    ap.add_argument("--min-alpha", type=int, default=48)
    ap.add_argument("--keep-frac", type=float, default=0.02)
    a = ap.parse_args()
    im = np.array(Image.open(a.src).convert("RGBA"))
    alpha = im[:, :, 3]
    solid = alpha >= a.min_alpha
    labels, n = ndimage.label(solid)
    if n:
        areas = ndimage.sum(np.ones_like(alpha), labels, index=np.arange(1, n + 1))
        keep_ids = np.nonzero(areas >= areas.max() * a.keep_frac)[0] + 1
        keep = np.isin(labels, keep_ids)
        # keep the soft anti-aliased rim next to kept parts
        keep = ndimage.binary_dilation(keep, iterations=3) & (alpha > 0)
        removed = int(((alpha > 0) & ~keep).sum())
    else:
        keep = np.zeros_like(solid)
        removed = 0
    im[~keep] = 0
    out = Image.fromarray(im, "RGBA")
    if a.size:
        out = out.resize((a.size, a.size), Image.LANCZOS)
    out.save(a.dst, optimize=True)
    print("%s -> %s  parts %d, removed %d px" % (a.src, a.dst, n, removed))


if __name__ == "__main__":
    main()
