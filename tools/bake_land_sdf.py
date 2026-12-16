"""Bake the display land SDF texture for the globe (design.md §2.1).

Input : Natural Earth shapefiles (WGS84 lon/lat polygons), read with a small built-in .shp reader (no extra packages).
Output: data/baked/land_sdf_<size>.png, equirectangular (x = lon -180..180, y = lat 90..-90), RGB8:
          R = fine signed distance   d / FINE_RANGE   (coastline edge; 0.5 = coast, > 0.5 = land)
          G = coarse signed distance d / COARSE_RANGE (shelf / foam bands in the shader)
          B = 255 where the "display correction" grew a tiny island, else 0 (for review)
        Distances are in output pixels. tools/data_src/bake_report.txt lists the grown islands.
        Each size is also written as land_sdf_<size>_etc2.png (imported VRAM-compressed, for the M1 ETC2 comparison).

Smoothing: the distance field comes from a raster mask, so it carries the pixel staircase. A small Gaussian blur
(SMOOTH_SIGMA, before the display correction so grown islands keep their size) rounds it into a clean curve.
G gets a further blur (COARSE_SMOOTH_SIGMA) so the shelf edge 9 px off the coast is round; R (the coast) does not.

Display correction: land components smaller than MIN_ISLAND_PX (output pixels, area) are grown to at least
MIN_ISLAND_RADIUS so small islands with ports stay visible. The route mask (bake_land_mask, M2) must NOT use this.

Port islands (M4): a port on an island missing from the 1:50m layer (Banda Neira) would sit in open sea. Rings of
ne_10m_land (--port-islands) are added only when the whole ring is small (bounding box at most PORT_ISLAND_MAX_DEG
on each side), one of its vertices lies within PORT_ISLAND_KM of a port anchorage in --ports, and it touches no land
already in the display layers (an island the 1:50m / minor-islands layers lack). Every other coast keeps its present
shape. The report lists every added ring.

Run:  python -I tools/bake_land_sdf.py tools/data_src/natural_earth data/baked [--sizes 4096,2048]
          [--ports data/ports.json] [--port-islands tools/data_src/ne10m_land/ne_10m_land.shp]
Needs numpy, scipy, Pillow.
"""
import argparse
import json
import math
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
SMOOTH_SIGMA = 0.75      # output px: Gaussian blur of the distance field, removes the raster staircase on the coast
COARSE_SMOOTH_SIGMA = 3.0  # output px: extra blur for G only (shelf band edge), so it draws as a round curve
SOURCES = ["ne_50m_land.shp", "ne_10m_minor_islands.shp"]
PORT_ISLAND_KM = 30.0     # a 1:10m ring is added when one of its vertices is this close to a port anchorage ...
PORT_ISLAND_MAX_DEG = 0.5  # ... and its bounding box is at most this many degrees on each side (small islands only)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def read_polygons(path, with_record=False):
    """Yields rings (lists of (lon, lat)) from a polygon shapefile (shape type 5); with_record: (record number, ring).
    Every header, record length and part offset is checked: a truncated or damaged file stops with a clear error."""
    with open(path, "rb") as f:
        data = f.read()
    if len(data) < 100 or struct.unpack(">i", data[0:4])[0] != 9994:
        raise ValueError("not a shapefile: " + path)
    shape_type = struct.unpack("<i", data[32:36])[0]
    if shape_type != 5:
        raise ValueError("expected polygon shapefile, got type %d: %s" % (shape_type, path))
    pos = 100
    while pos + 8 <= len(data):
        num, length_words = struct.unpack(">ii", data[pos:pos + 8])
        end = pos + 8 + length_words * 2
        if length_words < 2 or end > len(data):
            raise ValueError("%s: record %d is truncated (offset %d)" % (path, num, pos))
        content = data[pos + 8:end]
        pos = end
        if struct.unpack("<i", content[0:4])[0] != 5:
            continue   # null shape
        if len(content) < 44:
            raise ValueError("%s: record %d too short for a polygon" % (path, num))
        num_parts, num_points = struct.unpack("<ii", content[36:44])
        off = 44 + 4 * num_parts
        if num_parts < 1 or num_points < 0 or off + 16 * num_points > len(content):
            raise ValueError("%s: record %d has bad part/point counts (%d, %d)" % (path, num, num_parts, num_points))
        parts = list(struct.unpack("<%di" % num_parts, content[44:off]))
        parts.append(num_points)
        if parts[0] != 0 or any(b < a for a, b in zip(parts[:-1], parts[1:])):
            raise ValueError("%s: record %d has bad part offsets" % (path, num))
        pts = np.frombuffer(content[off:off + 16 * num_points], dtype="<f8").reshape(-1, 2)
        for a, b in zip(parts[:-1], parts[1:]):
            if b - a >= 3:
                yield (num, pts[a:b]) if with_record else pts[a:b]


def _signed_area(ring):
    x, y = ring[:, 0], ring[:, 1]
    return 0.5 * float(np.sum(x[:-1] * y[1:] - x[1:] * y[:-1]))


def port_island_rings(path, ports_path):
    """Small 1:10m islands near a port anchorage (see "Port islands" above): [(rings, report line)]. An island is
    an outer ring (clockwise in a shapefile) with the holes (counter-clockwise rings) of the same record that lie
    inside its bounding box, so they are judged and filled together."""
    with open(ports_path, encoding="utf-8") as f:
        ports = [(p["port_id"], float(p["anchorage"]["lat"]), float(p["anchorage"]["lon"])) for p in json.load(f)["ports"]]
    records = {}
    for num, ring in read_polygons(path, with_record=True):
        records.setdefault(num, []).append(ring)
    out = []
    for num in sorted(records):
        holes = [r for r in records[num] if _signed_area(r) > 0.0]
        for outer in records[num]:
            if _signed_area(outer) > 0.0:
                continue
            lon = np.degrees(np.unwrap(np.radians(outer[:, 0])))   # a ring across the antimeridian keeps its real width
            lat = outer[:, 1]
            if lon.max() - lon.min() > PORT_ISLAND_MAX_DEG or lat.max() - lat.min() > PORT_ISLAND_MAX_DEG:
                continue
            for pid, plat, plon in ports:
                # equirectangular distance is enough at a few tens of km; the shortest way round in longitude
                dlon = (lon - plon + 180.0) % 360.0 - 180.0
                dx = dlon * math.cos(math.radians(plat))
                km = float(np.sqrt(dx * dx + (lat - plat) ** 2).min()) * 111.2
                if km <= PORT_ISLAND_KM:
                    lo0, lo1 = outer[:, 0].min(), outer[:, 0].max()
                    inner = [hr for hr in holes if hr[:, 0].min() >= lo0 and hr[:, 0].max() <= lo1
                             and hr[:, 1].min() >= lat.min() and hr[:, 1].max() <= lat.max()]
                    out.append(([outer] + inner, "port island  %-12s lon %8.3f  lat %7.3f  %d pts  %d holes  %.1f km"
                                % (pid, ((lon.mean() + 180.0) % 360.0) - 180.0, lat.mean(), len(outer), len(inner), km)))
                    break
    return out


def _prepare_ring(ring):
    """Longitudes unwrapped so a ring that crosses the antimeridian (179 -> -179) stays one short shape instead of
    a band across the whole map. A ring that goes all the way around a pole is closed along that pole."""
    lon = np.degrees(np.unwrap(np.radians(ring[:, 0])))
    lat = ring[:, 1]
    if abs(lon[-1] - lon[0]) > 180.0:   # encircles a pole: close it along the pole on its side
        pole = 90.0 if lat.mean() > 0 else -90.0
        lon = np.concatenate([lon, [lon[-1], lon[0]]])
        lat = np.concatenate([lat, [pole, pole]])
    return lon, lat


def rasterize(rings, w, h):
    """Even-odd fill of all rings (outer rings and holes alike) into a w x h bool mask."""
    mask = np.zeros((h, w), dtype=bool)
    for ring in rings:
        lon, lat = _prepare_ring(ring)
        xs = (lon + 180.0) / 360.0 * w
        y = (90.0 - lat) / 180.0 * h
        y0, y1 = int(max(0, np.floor(y.min()) - 1)), int(min(h, np.ceil(y.max()) + 2))
        if y1 <= y0:
            continue
        ring_mask = None   # the ring's wrapped copies are OR-ed (a pole ring's copies meet), then XOR-ed in (holes)
        for shift in (-w, 0, w):   # an unwrapped ring can reach past either edge: draw its wrapped copies too
            x = xs + shift
            x0, x1 = int(max(0, np.floor(x.min()) - 1)), int(min(w, np.ceil(x.max()) + 2))
            if x1 <= x0:
                continue
            img = Image.new("1", (x1 - x0, y1 - y0), 0)
            ImageDraw.Draw(img).polygon(list(zip(x - x0, y - y0)), fill=1, outline=1)
            if ring_mask is None:
                ring_mask = np.zeros((y1 - y0, w), dtype=bool)
            ring_mask[:, x0:x1] |= np.asarray(img, dtype=bool)
        if ring_mask is not None:
            mask[y0:y1] ^= ring_mask
    return mask


def signed_distance(mask, pad):
    """Signed distance in mask pixels (> 0 inside land), wrapping across the antimeridian."""
    wrapped = np.concatenate([mask[:, -pad:], mask, mask[:, :pad]], axis=1)
    inside = ndimage.distance_transform_edt(wrapped).astype(np.float32)
    outside = ndimage.distance_transform_edt(~wrapped).astype(np.float32)
    sdf = np.where(wrapped, inside - 0.5, -(outside - 0.5))
    return sdf[:, pad:-pad]


def label_wrapped(mask):
    """Connected land components with the left and right edges joined (an island cut by the antimeridian is one)."""
    labels, n = ndimage.label(mask)
    if n == 0:
        return labels, n
    parent = np.arange(n + 1)

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    for a, b in zip(labels[:, 0], labels[:, -1]):
        if a and b:
            ra, rb = find(a), find(b)
            if ra != rb:
                parent[max(ra, rb)] = min(ra, rb)
    roots = np.array([find(i) for i in range(n + 1)])
    uniq, remap = np.unique(roots, return_inverse=True)   # root 0 (sea) stays 0
    return remap[labels], len(uniq) - 1


def grow_small_islands(mask, sdf, scale, report, pad):
    """Display correction: tiny land components get a minimum radius (in output px of the largest size)."""
    labels, n = label_wrapped(mask)
    if n == 0:
        return sdf, np.zeros_like(mask)
    areas = ndimage.sum(np.ones_like(mask, dtype=np.float32), labels, index=np.arange(1, n + 1))
    min_area = MIN_ISLAND_PX * scale * scale
    small_ids = np.nonzero(areas < min_area)[0] + 1
    small = np.isin(labels, small_ids)
    if not small.any():
        return sdf, np.zeros_like(mask)
    wrapped = np.concatenate([small[:, -pad:], small, small[:, :pad]], axis=1)
    d_small = ndimage.distance_transform_edt(~wrapped).astype(np.float32)[:, pad:-pad]
    grown = (MIN_ISLAND_RADIUS * scale) - d_small
    out = np.maximum(sdf, grown)
    flag = (grown > sdf) & (grown > 0)
    h, w = mask.shape
    # Mean position on the circle, so an island cut by the antimeridian is not reported at lon 0.
    ang = np.broadcast_to(np.arange(w) / w * 2.0 * np.pi, mask.shape)
    sins = ndimage.mean(np.sin(ang), labels, small_ids)
    coss = ndimage.mean(np.cos(ang), labels, small_ids)
    rows = ndimage.mean(np.broadcast_to(np.arange(h)[:, None], mask.shape).astype(np.float64), labels, small_ids)
    for s_, c_, cy in zip(sins, coss, rows):
        cx = (np.arctan2(s_, c_) % (2.0 * np.pi)) / (2.0 * np.pi) * w
        report.append("grown island  lon %8.3f  lat %7.3f" % (cx / w * 360.0 - 180.0, 90.0 - cy / h * 180.0))
    return out, flag


def encode(sdf_px, coarse_px, flag):
    r = np.clip(0.5 + sdf_px / (2.0 * FINE_RANGE), 0.0, 1.0)
    g = np.clip(0.5 + coarse_px / (2.0 * COARSE_RANGE), 0.0, 1.0)
    b = flag.astype(np.float32)
    rgb = np.stack([r, g, b], axis=-1)
    return Image.fromarray((rgb * 255.0 + 0.5).astype(np.uint8), "RGB")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("src_dir")
    ap.add_argument("out_dir")
    ap.add_argument("--sizes", default="4096,2048")
    ap.add_argument("--ports", default=os.path.join(ROOT, "data", "ports.json"))
    ap.add_argument("--port-islands", default=os.path.join(ROOT, "tools", "data_src", "ne10m_land", "ne_10m_land.shp"))
    args = ap.parse_args()
    try:
        sizes = sorted({int(s) for s in args.sizes.split(",")}, reverse=True)
    except ValueError:
        sys.exit("--sizes: comma-separated integers, e.g. 4096,2048")
    w = sizes[0] * SUPERSAMPLE
    bad = [s for s in sizes if s < 2 or s % 2 or w % s]
    if bad:   # every size must be a whole downsample of the raster (the largest size x SUPERSAMPLE)
        sys.exit("--sizes: %s do not divide %d evenly; use the largest size divided by powers of two" % (bad, w))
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
    if not os.path.exists(args.port_islands):
        sys.exit("missing --port-islands: " + args.port_islands)
    near = port_island_rings(args.port_islands, args.ports)
    # a polygon "touches" the display land when its fill, grown by one raster pixel (~2.4 km), meets it; the columns
    # wrap at lon +-180 so land on the far edge counts
    touch = ndimage.binary_dilation(np.concatenate([mask[:, -1:], mask, mask[:, :1]], axis=1), iterations=1)[:, 1:-1]
    keep = [i for i, (rings, _) in enumerate(near) if (lambda m: m.any() and not (m & touch).any())(rasterize(rings, w, h))]
    # each kept polygon even-odd (its holes stay water), OR between polygons
    added = np.zeros_like(mask)
    for i in keep:
        added |= rasterize(near[i][0], w, h)
    mask |= added
    island_report = [line + ("  ADDED" if i in keep else "") for i, (_, line) in enumerate(near)]
    print("%-28s %6d islands near ports, %d added (not in the display layers)" % (os.path.basename(args.port_islands), len(near), len(keep)))
    print("land pixels: %.2f%%" % (100.0 * mask.mean()))
    pad = int(COARSE_RANGE * SUPERSAMPLE) + 4
    sdf = signed_distance(mask, pad)
    sdf = ndimage.gaussian_filter(sdf, SMOOTH_SIGMA * SUPERSAMPLE, mode=("nearest", "wrap"))   # x wraps at lon +-180
    report = []
    sdf, flag = grow_small_islands(mask, sdf, SUPERSAMPLE, report, pad)
    coarse = ndimage.gaussian_filter(sdf, COARSE_SMOOTH_SIGMA * SUPERSAMPLE, mode=("nearest", "wrap"))
    os.makedirs(args.out_dir, exist_ok=True)
    for size in sizes:
        k = w // size
        sdf_px = sdf.reshape(size // 2, k, size, k).mean(axis=(1, 3)) / k
        coarse_px = coarse.reshape(size // 2, k, size, k).mean(axis=(1, 3)) / k
        fl = flag.reshape(size // 2, k, size, k).max(axis=(1, 3))
        out = os.path.join(args.out_dir, "land_sdf_%dk.png" % (size // 1024))
        img = encode(sdf_px, coarse_px, fl)
        img.save(out, optimize=True)
        print("wrote", out, "%d bytes" % os.path.getsize(out))
        # Same data under a second name, imported as VRAM-compressed (ETC2 on Android) for the M1 device comparison.
        out_etc2 = out.replace(".png", "_etc2.png")
        img.save(out_etc2, optimize=True)
        print("wrote", out_etc2)
    rep = os.path.join(args.src_dir, "..", "bake_report.txt")
    with open(rep, "w", encoding="utf-8") as f:
        f.write("port islands (1:10m, <= %.0f km of a port, <= %.1f deg): %d near, %d added\n"
                % (PORT_ISLAND_KM, PORT_ISLAND_MAX_DEG, len(island_report), len(keep)))
        f.write("".join(r + "\n" for r in island_report))
        f.write("grown islands: %d\n" % len(report))
        f.write("\n".join(report) + "\n")
    print("grown islands:", len(report), "->", os.path.normpath(rep))


if __name__ == "__main__":
    main()
