"""Clean a generated transparent asset and export the game-size copy (art-direction.md §6, §7.1).

Steps (all at source resolution, then one premultiplied resize):
1. Alpha normalise: the built-in image tool leaves the subject slightly translucent (~250), so the
   interior level becomes 255.
2. Speck removal: connected parts smaller than --keep-frac of the largest part, and the faint haze
   (alpha < --min-alpha) that is not touching a kept part, are dropped.
3. Soft edge: the kept silhouette is rebuilt as a smooth anti-aliased edge (Gaussian of the binary
   mask, sigma --feather px, then a smoothstep). The generated edge is only 1-2 px wide, which looks
   jagged after downscaling.
4. Defringe: pixels on and near the edge take the colour of the nearest solid interior pixel, so no
   dark or reddish halo from the generator's background shows on cream or sea backgrounds.
5. Resize with premultiplied alpha (Lanczos) so the edge does not pick up black from transparent
   pixels.

Run: python -I tools/clean_alpha.py <src.png> <dst.png> --size 256
"""
import argparse

import numpy as np
from PIL import Image
from scipy import ndimage


def keep_mask(alpha, min_alpha, keep_frac):
    solid = alpha >= min_alpha
    labels, n = ndimage.label(solid)
    if not n:
        return np.zeros_like(solid), 0
    areas = ndimage.sum(np.ones_like(alpha), labels, index=np.arange(1, n + 1))
    keep_ids = np.nonzero(areas >= areas.max() * keep_frac)[0] + 1
    keep = np.isin(labels, keep_ids)
    return keep, n


def soft_alpha(keep, feather):
    if feather <= 0:
        return keep.astype(np.float32)
    g = ndimage.gaussian_filter(keep.astype(np.float32), feather)
    # smoothstep centred on 0.5 keeps the silhouette where it was and only softens the edge
    t = np.clip((g - 0.15) / 0.7, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def defringe(rgb, interior_alpha, width):
    interior = ndimage.binary_erosion(interior_alpha >= 0.98, iterations=width)
    if not interior.any():
        return rgb
    _, (iy, ix) = ndimage.distance_transform_edt(~interior, return_indices=True)
    out = rgb.copy()
    edge = ~interior
    out[edge] = rgb[iy[edge], ix[edge]]
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("dst")
    ap.add_argument("--size", type=int, default=256)
    ap.add_argument("--min-alpha", type=int, default=48)
    ap.add_argument("--keep-frac", type=float, default=0.02)
    ap.add_argument("--feather", type=float, default=1.6, help="edge softness in source px (0 = off)")
    ap.add_argument("--defringe", type=int, default=2, help="px of edge colour to replace (0 = off)")
    a = ap.parse_args()

    im = np.array(Image.open(a.src).convert("RGBA")).astype(np.float32)
    rgb, alpha = im[:, :, :3], im[:, :, 3]

    level = np.percentile(alpha[alpha >= 128], 50) if (alpha >= 128).any() else 255.0
    alpha_n = np.clip(alpha / max(level, 1.0), 0.0, 1.0)

    keep, parts = keep_mask(alpha, a.min_alpha, a.keep_frac)
    removed = int(((alpha > 0) & ~keep).sum())
    # silhouette = kept parts where the (normalised) subject is at least half opaque
    sil = keep & (alpha_n >= 0.5)
    a_out = soft_alpha(sil, a.feather)

    if a.defringe > 0:
        rgb = defringe(rgb, alpha_n * keep, a.defringe)

    out = np.dstack([rgb, a_out * 255.0])
    out[a_out <= 0] = 0
    img = Image.fromarray(np.clip(out + 0.5, 0, 255).astype(np.uint8), "RGBA")
    if a.size:
        img = img.convert("RGBa").resize((a.size, a.size), Image.LANCZOS).convert("RGBA")
    img.save(a.dst, optimize=True)
    print("%s -> %s  parts %d, removed %d px, alpha level %.0f" % (a.src, a.dst, parts, removed, level))


if __name__ == "__main__":
    main()
