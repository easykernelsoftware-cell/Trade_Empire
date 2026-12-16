"""Propose a port's approach node (design.md §3.1, §6.2, M4): the nearest point to the anchorage that

  - lies at sea in the bake mask with every neighbouring mask pixel at sea (the bake joins it to its grid), and
  - is reached from the anchorage along a great-circle arc that leaves land once and stays at sea on the raw
    1:10m coastline vectors (coast_vectors.leaves_once).

Writes nothing; prints the proposal per port. A port whose anchorage lies far up an uncarved river finds none:
it needs reviewed river edges by hand.

Run:  python -I tools/approach_point.py PORT_ID [PORT_ID ...] [--max-km 40]
Needs numpy, Pillow (reads tools/data_src/land_mask_hi.png written by bake_routes.py).
"""
import argparse
import importlib.util
import json
import math
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)


def _mod(name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + ".py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("ports", nargs="+")
    ap.add_argument("--max-km", type=float, default=40.0)
    args = ap.parse_args()
    br = _mod("bake_routes")
    cv = _mod("coast_vectors")
    mask = np.asarray(Image.open(os.path.join(ROOT, "tools", "data_src", "land_mask_hi.png")).convert("L")) > 127
    ppd = br.MASK_PPD
    ports = {p["port_id"]: p for p in json.load(open(os.path.join(ROOT, "data", "ports.json"), encoding="utf-8"))["ports"]}
    for pid in args.ports:
        a = [float(ports[pid]["anchorage"]["lat"]), float(ports[pid]["anchorage"]["lon"])]
        r_deg = args.max_km / 111.2
        box = r_deg / max(0.05, math.cos(math.radians(abs(a[0]) + r_deg))) + 0.5   # every candidate and its arc
        if abs(a[0]) + box > 85.0 or abs(a[1]) + box > 179.5:
            sys.exit("%s: the search box reaches a pole or the antimeridian: not supported" % pid)
        coast = cv.Coast(os.path.join(ROOT, "tools", "data_src"), a[0] - box, a[0] + box, a[1] - box)
        best = None
        g = br.GRID_PPD   # candidates on a 1/GRID_PPD degree lattice around the anchorage
        lat_cells = np.arange(math.floor((a[0] - r_deg) * g), math.ceil((a[0] + r_deg) * g) + 1)
        lon_cells = np.arange(math.floor((a[1] - r_deg / math.cos(math.radians(a[0]))) * g),
                              math.ceil((a[1] + r_deg / math.cos(math.radians(a[0]))) * g) + 1)
        cands = []
        for li in lat_cells:
            for lo in lon_cells:
                c = [round((li + 0.5) / g, 4), round((lo + 0.5) / g, 4)]
                d = cv.gc_km(a, c)
                if d <= args.max_km:
                    cands.append((d, c, li, lo))
        for d, c, li, lo in sorted(cands):
            r0 = int((90.0 - c[0]) * ppd)   # mask rows from lat 90 down, cols from lon -180
            c0 = int((c[1] + 180.0) * ppd)
            if r0 < 1 or r0 + 2 > mask.shape[0] or c0 < 1 or c0 + 2 > mask.shape[1]:
                continue   # the 3 x 3 test would be cut at the mask edge (poles, antimeridian): not supported
            if mask[r0 - 1:r0 + 2, c0 - 1:c0 + 2].any():
                continue
            if coast.leaves_once(a, c):
                best = (d, c)
                break
        if best is None:
            print("%-12s no approach within %.0f km (river port: add reviewed edges by hand)" % (pid, args.max_km))
        else:
            print("%-12s approach %s  %.1f km from the anchorage" % (pid, best[1], best[0]))


if __name__ == "__main__":
    main()
