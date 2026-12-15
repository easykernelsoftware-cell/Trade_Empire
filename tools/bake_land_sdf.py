"""Bake the display land SDF texture for the globe (design.md §2.1).

Input : Natural Earth shapefiles (WGS84 lon/lat polygons), read with a small built-in .shp reader (no extra packages).
Output: data/baked/land_sdf_<size>.png, equirectangular (x = lon -180..180, y = lat 90..-90), RGB8:
          R = fine signed distance   d / FINE_RANGE   (coastline edge; 0.5 = coast, > 0.5 = land)
          G = coarse signed distance d / COARSE_RANGE (shelf / foam bands in the shader)
          B = 255 where the "display correction" grew a tiny island, else 0 (for review)
        Distances are in output pixels. tools/data_src/bake_report.txt lists the grown islands.
        Each size is also written as land_sdf_<size>_etc2.png (imported VRAM-compressed, for the M1 ETC2 comparison).

Display correction: land components smaller than MIN_ISLAND_PX (output pixels, area) are grown to at least
MIN_ISLAND_RADIUS so small islands with ports stay visible. The route mask (bake_land_mask, M2) must NOT use this.

Run:  python -I tools/bake_land_sdf.py tools/data_src/natural_earth data/baked [--sizes 4096,2048]
Needs numpy, scipy, Pillow.
"""
import argparse
import os
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

SUPERSAMPLE = 2          # rasterize at 2x the largest output size, then average down
FINE_RANGE = 4.0         # output px mapped to the full 0..255 range of R (+-4 px)
COARSE_RANGE = 32.0      # output px for G (+-32 px)
MIN_ISLAND_PX = 6.0      # components below this area (output px^2 at the largest size) get grown
MIN_ISLAND_RADIUS = 1.2  # output px
SOURCES = ["ne_50m_land.shp", "ne_10m_minor_islands.shp"]


def read_polygons(path):
    """Yields rings (lists of (lon, lat)) from a polygon shapefile (shape type 5)."""
    with open(path, "rb") as f:
        data = f.read()
    if struct.unpack(">i", data[0:4])[0] != 9994:
        raise ValueError("not a shapefile: " + path)
    shape_type = struct.unpack("<i", data[32:36])[0]
    if shape_type != 5:
        raise ValueError("expected polygon shapefile, got type %d: %s" % (shape_type, path))
    pos = 100
    while pos + 8 <= len(data):
        _num, length_words = struct.unpack(">ii", data[pos:pos + 8])
        content = data[pos + 8:pos + 8 + length_words * 2]
        pos += 8 + length_words * 2
        if struct.unpack("<i", content[0:4])[0] != 5:
            continue   # null shape
        num_parts, num_points = struct.unpack("<ii", content[36:44])
        parts = list(struct.unpack("<%di" % num_parts, content[44:44 + 4 * num_parts]))
        off = 44 + 4 * num_parts
        pts = np.frombuffer(content[off:off + 16 * num_points], dtype="<f8").reshape(-1, 2)
        parts.append(num_points)
        for a, b in zip(parts[:-1], parts[1:]):
            yield pts[a:b]


def rasterize(rings, w, h):
    """Even-odd fill of all rings (outer rings and holes alike) into a w x h bool mask."""
    mask = np.zeros((h, w), dtype=bool)
    for ring in rings:
        x = (ring[:, 0] + 180.0) / 360.0 * w
        y = (90.0 - ring[:, 1]) / 180.0 * h
        x0, x1 = int(max(0, np.floor(x.min()) - 1)), int(min(w, np.ceil(x.max()) + 2))
        y0, y1 = int(max(0, np.floor(y.min()) - 1)), int(min(h, np.ceil(y.max()) + 2))
        if x1 <= x0 or y1 <= y0:
            continue
        img = Image.new("1", (x1 - x0, y1 - y0), 0)
        ImageDraw.Draw(img).polygon(list(zip(x - x0, y - y0)), fill=1, outline=1)
        mask[y0:y1, x0:x1] ^= np.asarray(img, dtype=bool)
    return mask


def signed_distance(mask, pad):
    """Signed distance in mask pixels (> 0 inside land), wrapping across the antimeridian."""
    wrapped = np.concatenate([mask[:, -pad:], mask, mask[:, :pad]], axis=1)
    inside = ndimage.distance_transform_edt(wrapped).astype(np.float32)
    outside = ndimage.distance_transform_edt(~wrapped).astype(np.float32)
    sdf = np.where(wrapped, inside - 0.5, -(outside - 0.5))
    return sdf[:, pad:-pad]


def grow_small_islands(mask, sdf, scale, report):
    """Display correction: tiny land components get a minimum radius (in output px of the largest size)."""
    labels, n = ndimage.label(mask)
    if n == 0:
        return sdf, np.zeros_like(mask)
    areas = ndimage.sum(np.ones_like(mask, dtype=np.float32), labels, index=np.arange(1, n + 1))
    min_area = MIN_ISLAND_PX * scale * scale
    small_ids = np.nonzero(areas < min_area)[0] + 1
    small = np.isin(labels, small_ids)
    if not small.any():
        return sdf, np.zeros_like(mask)
    d_small = ndimage.distance_transform_edt(~small).astype(np.float32)
    grown = (MIN_ISLAND_RADIUS * scale) - d_small
    out = np.maximum(sdf, grown)
    flag = (grown > sdf) & (grown > 0)
    centers = ndimage.center_of_mass(small, labels, small_ids)
    h, w = mask.shape
    for (cy, cx) in centers:
        report.append("grown island  lon %8.3f  lat %7.3f" % (cx / w * 360.0 - 180.0, 90.0 - cy / h * 180.0))
    return out, flag


def encode(sdf_px, flag):
    r = np.clip(0.5 + sdf_px / (2.0 * FINE_RANGE), 0.0, 1.0)
    g = np.clip(0.5 + sdf_px / (2.0 * COARSE_RANGE), 0.0, 1.0)
    b = flag.astype(np.float32)
    rgb = np.stack([r, g, b], axis=-1)
    return Image.fromarray((rgb * 255.0 + 0.5).astype(np.uint8), "RGB")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("src_dir")
    ap.add_argument("out_dir")
    ap.add_argument("--sizes", default="4096,2048")
    args = ap.parse_args()
    sizes = sorted((int(s) for s in args.sizes.split(",")), reverse=True)
    w = sizes[0] * SUPERSAMPLE
    h = w // 2
    mask = None
    for name in SOURCES:   # even-odd within a source, OR between sources (minor islands may overlap the land layer)
        path = os.path.join(args.src_dir, name)
        if not os.path.exists(path):
            print("missing (skipped):", path)
            continue
        rings = list(read_polygons(path))
        print("%-28s %6d rings" % (name, len(rings)))
        m = rasterize(rings, w, h)
        mask = m if mask is None else (mask | m)
    if mask is None:
        sys.exit("no input polygons")
    print("land pixels: %.2f%%" % (100.0 * mask.mean()))
    pad = int(COARSE_RANGE * SUPERSAMPLE) + 4
    sdf = signed_distance(mask, pad)
    report = []
    sdf, flag = grow_small_islands(mask, sdf, SUPERSAMPLE, report)
    os.makedirs(args.out_dir, exist_ok=True)
    for size in sizes:
        k = w // size
        sdf_px = sdf.reshape(size // 2, k, size, k).mean(axis=(1, 3)) / k
        fl = flag.reshape(size // 2, k, size, k).max(axis=(1, 3))
        out = os.path.join(args.out_dir, "land_sdf_%dk.png" % (size // 1024))
        img = encode(sdf_px, fl)
        img.save(out, optimize=True)
        print("wrote", out, "%d bytes" % os.path.getsize(out))
        # Same data under a second name, imported as VRAM-compressed (ETC2 on Android) for the M1 device comparison.
        out_etc2 = out.replace(".png", "_etc2.png")
        img.save(out_etc2, optimize=True)
        print("wrote", out_etc2)
    rep = os.path.join(args.src_dir, "..", "bake_report.txt")
    with open(rep, "w", encoding="utf-8") as f:
        f.write("grown islands: %d\n" % len(report))
        f.write("\n".join(report) + "\n")
    print("grown islands:", len(report), "->", os.path.normpath(rep))


if __name__ == "__main__":
    main()
