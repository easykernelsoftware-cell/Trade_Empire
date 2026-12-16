"""Find a strait's fairway on the raw 1:10m coastline (design.md §3.1): proposes way points for waypoints.json.

The bake mask closes narrow straits (Kanmon, Akashi, the Inland Sea islands), so those passages are reviewed edges.
This tool rasterizes the source polygons finely inside a box, finds the shortest sea path that keeps off the coast
(cost grows near land), and cuts it to the fewest points whose straight segments cross no coastline vector.
The result is a proposal: positions are checked against Natural Earth only, not a nautical chart.

Run:  python -I tools/channel_path.py --box LAT0 LAT1 LON0 LON1 --from LAT,LON --to LAT,LON [--ppd 400]
Needs numpy, scipy, Pillow.
"""
import argparse
import math
import importlib.util
import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import dijkstra

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)


def _mod(name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + ".py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def raster(src, box, ppd):
    """Land mask of the box at ppd pixels per degree (even-odd fill of the 10m land + minor islands rings)."""
    lat0, lat1, lon0, lon1 = box
    w, h = int(math.ceil((lon1 - lon0) * ppd - 1e-9)), int(math.ceil((lat1 - lat0) * ppd - 1e-9))
    sdf = _mod("bake_land_sdf")
    cv = _mod("coast_vectors")
    acc = np.zeros((h, w), dtype=bool)
    for folder, name in cv.SOURCES:
        part = np.zeros((h, w), dtype=bool)   # even-odd within one source; the sources overlap, so they are OR'ed
        for ring in sdf.read_polygons(os.path.join(src, folder, name)):
            if ring[:, 1].max() < lat0 or ring[:, 1].min() > lat1 or ring[:, 0].max() < lon0 or ring[:, 0].min() > lon1:
                continue
            img = Image.new("1", (w, h), 0)
            xy = [((x - lon0) * ppd, (lat1 - y) * ppd) for x, y in ring]
            ImageDraw.Draw(img).polygon(xy, fill=1, outline=1)
            part ^= np.asarray(img, dtype=bool)
        acc |= part
    return acc


def find(src, box, ppd, a, b, snap_from=False):
    """Fairway a -> b inside box. snap_from: a may lie on land (a port's anchorage); the path then starts at the
    nearest sea pixel and the anchorage is left out of the result (it is the port entry, checked on its own)."""
    lat0, lat1, lon0, lon1 = box
    a = [round(float(a[0]), 4), round(float(a[1]), 4)]   # the output precision, before the search
    b = [round(float(b[0]), 4), round(float(b[1]), 4)]
    for p in (a, b):
        if not (lat0 <= p[0] < lat1 and lon0 <= p[1] < lon1):
            raise SystemExit("point %s is outside the box %s" % (p, box))
    land = raster(src, box, ppd)

    def sea_at(p):
        r, c = int(math.floor((lat1 - p[0]) * ppd)), int(math.floor((p[1] - lon0) * ppd))
        return 0 <= r < h and 0 <= c < w and not land[r, c]
    h, w = land.shape
    sea = ~ndimage.binary_dilation(land)   # one pixel of buffer: no path through a sub-pixel islet's edge
    dist_px = ndimage.distance_transform_edt(sea)
    cell_cost = 1.0 + 6.0 / (1.0 + dist_px)          # prefer mid-channel
    idx = np.arange(h * w).reshape(h, w)
    rows, cols, data = [], [], []
    for dr, dc in ((0, 1), (1, 0), (1, 1), (1, -1)):
        r0 = slice(0, h - dr)
        r1 = slice(dr, h)
        c0 = slice(max(0, -dc), w - max(0, dc))
        c1 = slice(max(0, dc), w - max(0, -dc))
        ok = sea[r0, c0] & sea[r1, c1]
        step = np.hypot(dr, dc)
        cost = step * 0.5 * (cell_cost[r0, c0] + cell_cost[r1, c1])
        rows.append(idx[r0, c0][ok])
        cols.append(idx[r1, c1][ok])
        data.append(cost[ok])
    g = coo_matrix((np.concatenate(data), (np.concatenate(rows), np.concatenate(cols))), shape=(h * w, h * w)).tocsr()

    def cell(p, snap=False):
        r, c = int(math.floor((lat1 - p[0]) * ppd)), int(math.floor((p[1] - lon0) * ppd))
        if not (0 <= r < h and 0 <= c < w):
            raise SystemExit("point %s is outside the box raster" % (p,))
        if sea[r, c]:
            return idx[r, c]
        if not snap:
            raise SystemExit("point %s is not at sea in the box raster" % (p,))
        rr, cc = np.nonzero(sea)
        k = int(np.argmin((rr - r) ** 2 + (cc - c) ** 2))
        return idx[rr[k], cc[k]]

    s, t = cell(a, snap_from), cell(b)
    d, pred = dijkstra(g, directed=False, indices=s, return_predecessors=True)
    if not np.isfinite(d[t]):
        raise SystemExit("no sea path inside the box")
    path = [t]
    while path[-1] != s:
        path.append(int(pred[path[-1]]))
    path.reverse()
    def centre(i):
        return [round(lat1 - (i // w + 0.5) / ppd, 4), round(lon0 + (i % w + 0.5) / ppd, 4)]
    pts = ([centre(path[0])] if snap_from and not sea_at(a) else [list(a)]) + [centre(i) for i in path[1:-1]] + [list(b)]
    cv = _mod("coast_vectors")
    coast = cv.Coast(src, lat0 - 1.0, lat1 + 1.0, lon0 - 1.0)

    def in_box(p, q):   # a shortcut's great-circle arc stays inside the searched box
        return all(lat0 <= v[0] <= lat1 and lon0 <= v[1] <= lon1 for v in cv.arc(p, q))
    out = [pts[0]]
    i = 0
    while i < len(pts) - 1:
        j = len(pts) - 1
        while j > i + 1 and not (coast.clear(pts[i], pts[j]) and in_box(pts[i], pts[j])):
            j -= 1
        out.append(pts[j])
        i = j
    out = [[round(p[0], 4), round(p[1], 4)] for p in out]
    for p, q in zip(out[:-1], out[1:]):
        if not coast.clear(p, q):
            raise SystemExit("segment %s -> %s still crosses the coast after rounding: raise --ppd" % (p, q))
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--src", default=os.path.join(ROOT, "tools", "data_src"))
    ap.add_argument("--box", nargs=4, type=float, required=True, metavar=("LAT0", "LAT1", "LON0", "LON1"))
    ap.add_argument("--from", dest="a", required=True)
    ap.add_argument("--to", dest="b", required=True)
    ap.add_argument("--ppd", type=int, default=400)
    ap.add_argument("--snap-from", action="store_true", help="--from may be on land (an anchorage): start at the nearest sea pixel")
    args = ap.parse_args()
    a = [float(v) for v in args.a.split(",")]
    b = [float(v) for v in args.b.split(",")]
    pts = find(args.src, args.box, args.ppd, a, b, args.snap_from)
    print(json.dumps(pts))


if __name__ == "__main__":
    sys.exit(main())
