"""Bake the sea routes between ports (design.md §3.1).

Input : Natural Earth 1:10m land + minor islands (WGS84 polygons), data/ports.json, data/waypoints.json.
Output: tools/data_src/land_mask_hi.png   route-check land mask, 1-bit, equirectangular (x = lon -180..180,
                                          y = lat 90..-90), MASK_PPD pixels per degree, 255 = land. NO display
                                          correction (unlike the display SDF). Bake / check input only, not shipped.
        data/baked/routes.json            every ordered port pair: way points [lat, lon] and length in nautical miles.

Rule  : a segment crosses land when its great-circle arc passes through any land pixel (corner contact may count).
        Exempt only: a registered reviewed edge, or a port's anchorage -> approach as the route's first / last segment.
Steps : 1. rasterize the land mask;
        2. sea grid of GRID_PPD cells per degree over the ports' bounding box (+ MARGIN_DEG); a cell is sea when every
           mask pixel in it is sea;
        3. each port leaves through its approach node (waypoints.json); manual nodes join the grid at the nearest sea
           cell they can see; reviewed edges (waypoints.json "edges") are added as they are and skip the land check;
        4. shortest path (Dijkstra, great-circle edge lengths) from every port, preferring water on the displayed map;
        5. string pulling: the path is cut down to the fewest points whose great-circle segments stay off land
           (every pixel the arc passes through), never shortcutting a reviewed edge.
        Every route is then re-checked segment by segment; any land crossing outside a reviewed edge stops the bake.
        6. reviewed edges against the raw 1:10m coastline vectors (coast_vectors.py): a sea edge must cross none; only
           an edge marked "river" may run over land. A river port's approach must reach a mask-sea node along
           reviewed edges. Both results are written to routes.json for BuildCheck.

Run:  python -I tools/bake_routes.py [--src tools/data_src] [--out data/baked]
Needs numpy, scipy, Pillow.
"""
import argparse
import datetime
import hashlib
import importlib.util
import json
import math
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import dijkstra

ROUTES_VERSION = 1
MASK_PPD = 30            # mask pixels per degree (1/30 deg ~ 3.7 km at the equator)
GRID_PPD = 15            # sea grid cells per degree (2 x 2 mask pixels per cell)
MARGIN_DEG = 8.0         # grid box around the ports
CLEAR_PX = 2             # route clearance: land (true mask + displayed globe coast) grown by this many mask pixels
NEAR_COAST_COST = 0.5     # extra path cost factor for steps through cells within CLEAR_PX of drawn land
DISPLAY_LAND_COST = 10.0  # extra cost per nm in a cell that intersects drawn land
DISPLAY_SDFS = ("land_sdf_4k.png", "land_sdf_2k.png")
EARTH_NM = 3440.065      # mean earth radius in nautical miles
LAND_SOURCES = [("ne10m_land", "ne_10m_land.shp"), ("natural_earth", "ne_10m_minor_islands.shp")]
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)


def _sdf_module():
    """The shapefile reader and rasterizer of bake_land_sdf.py (python -I does not put this folder on sys.path)."""
    spec = importlib.util.spec_from_file_location("bake_land_sdf", os.path.join(HERE, "bake_land_sdf.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def build_mask(src):
    sdf = _sdf_module()
    w, h = 360 * MASK_PPD, 180 * MASK_PPD
    mask = np.zeros((h, w), dtype=bool)
    for folder, name in LAND_SOURCES:
        path = os.path.join(src, folder, name)
        if not os.path.exists(path):
            sys.exit("missing land source: " + path)
        rings = list(sdf.read_polygons(path))
        print("%-28s %6d rings" % (name, len(rings)))
        mask |= sdf.rasterize(rings, w, h)
    return mask


def to_vec(lat, lon):
    la, lo = math.radians(lat), math.radians(lon)
    return np.array([math.cos(la) * math.sin(lo), math.sin(la), math.cos(la) * math.cos(lo)])


def to_latlon(v):
    v = v / np.linalg.norm(v, axis=-1, keepdims=True)
    return np.degrees(np.arcsin(np.clip(v[..., 1], -1, 1))), np.degrees(np.arctan2(v[..., 0], v[..., 2]))


def gc_nm(a, b):
    """Great-circle distance in nautical miles between two [lat, lon]."""
    va, vb = to_vec(*a), to_vec(*b)
    return EARTH_NM * math.atan2(np.linalg.norm(np.cross(va, vb)), float(np.dot(va, vb)))


def arc_points(a, b):
    """Mask-pixel coordinates (x, y) along the great circle a -> b (slerp, as the globe draws it), dense enough that
    consecutive points are at most 1 pixel apart in x and in y. Longitude is unwrapped (x may leave 0..w)."""
    va, vb = to_vec(*a), to_vec(*b)
    ang = math.atan2(np.linalg.norm(np.cross(va, vb)), float(np.dot(va, vb)))
    n = max(2, int(math.degrees(ang) * MASK_PPD) + 2)
    while True:
        t = np.linspace(0.0, 1.0, n)[:, None]
        if ang < 1e-12:
            v = np.repeat(va[None, :], n, axis=0)
        else:
            v = (np.sin((1 - t) * ang) * va + np.sin(t * ang) * vb) / math.sin(ang)
        lat, lon = to_latlon(v)
        lon = np.degrees(np.unwrap(np.radians(lon)))
        x = (lon + 180.0) * MASK_PPD
        y = (90.0 - lat) * MASK_PPD
        if n > 2 and max(np.abs(np.diff(x)).max(), np.abs(np.diff(y)).max()) > 1.0:
            n = n * 2
            continue
        if n == 2 and max(abs(x[1] - x[0]), abs(y[1] - y[0])) > 1.0:
            n = 4
            continue
        return x, y


def segment_cells(a, b):
    """Every mask pixel the arc a -> b passes through (rows, cols). Each piece of the densified arc is <= 1 px, so it
    crosses at most one column and one row boundary: the pixels are those at the midpoints between its start, its
    crossings and its end. A pixel touched only at a corner may be included (conservative)."""
    x, y = arc_points(a, b)
    x0, x1, y0, y1 = x[:-1], x[1:], y[:-1], y[1:]

    def cross(p0, p1):
        f0, f1 = np.floor(p0), np.floor(p1)
        bnd = np.maximum(f0, f1)
        with np.errstate(divide="ignore", invalid="ignore"):
            tc = np.where(f0 != f1, (bnd - p0) / (p1 - p0), 0.0)
        return np.clip(tc, 0.0, 1.0)

    ts = np.sort(np.stack([np.zeros_like(x0), cross(x0, x1), cross(y0, y1), np.ones_like(x0)], axis=1), axis=1)
    mids = (ts[:, :-1] + ts[:, 1:]) * 0.5
    px = x0[:, None] + (x1 - x0)[:, None] * mids
    py = y0[:, None] + (y1 - y0)[:, None] * mids
    return np.floor(py).astype(int).ravel(), np.floor(px).astype(int).ravel()


def land_at(mask, lat, lon):
    h, w = mask.shape
    x = np.floor((np.asarray(lon) + 180.0) * MASK_PPD).astype(int) % w
    y = np.clip(np.floor((90.0 - np.asarray(lat)) * MASK_PPD).astype(int), 0, h - 1)
    return mask[y, x]


def coast_info(mask, lat, lon, max_km=80.0):
    """design.md §6.2 coordinate check: is the anchorage on land in the mask, and how far (km) is the nearest pixel of
    the other kind (the coastline). max_km + 1 when none lies within max_km (a river port far from the sea)."""
    h, w = mask.shape
    on_land = bool(land_at(mask, lat, lon))
    r = int(max_km / 111.0 * MASK_PPD / max(0.2, math.cos(math.radians(lat)))) + 2
    y0 = int(np.floor((90.0 - lat) * MASK_PPD))
    x0 = int(np.floor((lon + 180.0) * MASK_PPD))
    ys = np.arange(max(0, y0 - r), min(h, y0 + r + 1))
    xs = np.arange(x0 - r, x0 + r + 1)
    win = mask[np.ix_(ys, xs % w)]
    yy, xx = np.nonzero(win != on_land)
    if len(yy) == 0:
        return {"on_land": on_land, "coast_km": round(max_km + 1.0, 1)}
    plat = 90.0 - (ys[yy] + 0.5) / MASK_PPD
    plon = (xs[xx] + 0.5) / MASK_PPD - 180.0
    dlat = np.radians(plat - lat)
    dlon = np.radians(plon - lon)
    a = np.sin(dlat / 2) ** 2 + math.cos(math.radians(lat)) * np.cos(np.radians(plat)) * np.sin(dlon / 2) ** 2
    km = 2 * 6371.0 * np.arcsin(np.sqrt(np.clip(a, 0, 1)))
    return {"on_land": on_land, "coast_km": round(float(min(km.min(), max_km + 1.0)), 3)}


def river_exit(mask, wp, start):
    """Nodes from start along reviewed edges up to the first node at sea in the mask ([] when none is reachable)."""
    nodes = wp["nodes"]
    adj = {}
    for e in wp["edges"]:
        adj.setdefault(e["a"], []).append(e["b"])
        adj.setdefault(e["b"], []).append(e["a"])
    prev = {start: None}
    queue = [start]
    while queue:
        n = queue.pop(0)
        if not land_at(mask, float(nodes[n][0]), float(nodes[n][1])):
            path = [n]
            while prev[path[-1]] is not None:
                path.append(prev[path[-1]])
            return path[::-1]
        for m in adj.get(n, []):
            if m not in prev:
                prev[m] = n
                queue.append(m)
    return []


def _coast(src, wp, ports):
    spec = importlib.util.spec_from_file_location("coast_vectors", os.path.join(HERE, "coast_vectors.py"))
    cv = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(cv)
    pts = [wp["nodes"][n] for e in wp["edges"] for n in (e["a"], e["b"])]
    pts += [[p["anchorage"]["lat"], p["anchorage"]["lon"]] for p in ports] + list(wp["nodes"].values())
    return cv.Coast(src, min(float(q[0]) for q in pts) - 1.0, max(float(q[0]) for q in pts) + 1.0, min(float(q[1]) for q in pts) - 1.0)


def port_checks(mask, ports, wp, coast):
    """Per port: the anchorage's coast_info, whether its approach node lies at sea, and the reviewed-edge path from
    the approach to the first mask-sea node (written to routes.json, read by BuildCheck check_routes.gd, so the game
    never loads the mask)."""
    out = {}
    for p in ports:
        lat, lon = round(float(p["anchorage"]["lat"]), 4), round(float(p["anchorage"]["lon"]), 4)   # as stored in routes.json
        start = wp["ports"][p["port_id"]]["approach"]
        ap_ = wp["nodes"][start]
        info = coast_info(mask, lat, lon)
        info["approach_sea"] = not bool(land_at(mask, float(ap_[0]), float(ap_[1])))
        info["exit_path"] = river_exit(mask, wp, start)
        apr = [round(float(ap_[0]), 4), round(float(ap_[1]), 4)]
        info["entry_leaves_once"] = coast.leaves_once([lat, lon], apr)
        info["anchorage"] = [lat, lon]          # the coordinates judged, so BuildCheck can see a stale result
        info["approach_pt"] = apr
        out[p["port_id"]] = info
    return out


def edge_checks(wp, coast):
    """Per reviewed edge "a>b": river flag, km over land on the raw 1:10m coastline vectors along the great-circle
    arc, vector_clear (no coastline crossing, neither end on land) and the end points judged."""
    nodes = wp["nodes"]
    out = {}
    for e in wp["edges"]:
        a = [round(float(v), 4) for v in nodes[e["a"]]]   # the coordinates routes.json stores
        b = [round(float(v), 4) for v in nodes[e["b"]]]
        out["%s>%s" % (e["a"], e["b"])] = {"river": bool(e.get("river", False)), "vector_clear": coast.clear(a, b),
                                           "land_km": round(coast.land_km(a, b), 2), "a_pt": a, "b_pt": b}
    return out


def display_mask(shape, baked_dir):
    """Land at either display resolution, sampled at the centres of the route mask pixels."""
    land = np.zeros(shape, dtype=bool)
    for filename in DISPLAY_SDFS:
        with Image.open(os.path.join(baked_dir, filename)) as image:
            sdf = np.asarray(image, dtype=np.float32)[:, :, 0]
        scale = (shape[0] / sdf.shape[0], shape[1] / sdf.shape[1])
        sampled = ndimage.zoom(sdf, scale, order=1, grid_mode=True, mode="grid-wrap")
        land |= sampled > 127.5
    return land


def segment_clear(mask, a, b):
    h, w = mask.shape
    r, c = segment_cells(a, b)
    return not mask[np.clip(r, 0, h - 1), c % w].any()


class Grid:
    """Sea cells of the box; node index = row * nx + col. Cell (r, c) centre: lat0 - (r + .5) / GRID_PPD, ..."""

    def __init__(self, mask, lat_max, lat_min, lon_min, lon_max, drawn_land, clearance):
        k = MASK_PPD // GRID_PPD
        self.lat0 = math.ceil(lat_max * GRID_PPD) / GRID_PPD
        self.lon0 = math.floor(lon_min * GRID_PPD) / GRID_PPD
        self.ny = int(round((self.lat0 - math.floor(lat_min * GRID_PPD) / GRID_PPD) * GRID_PPD))
        self.nx = int(round((math.ceil(lon_max * GRID_PPD) / GRID_PPD - self.lon0) * GRID_PPD))
        y0 = int(round((90.0 - self.lat0) * MASK_PPD))
        x0 = int(round((self.lon0 + 180.0) * MASK_PPD))
        area = np.s_[y0:y0 + self.ny * k, x0:x0 + self.nx * k]
        cells = (self.ny, k, self.nx, k)
        self.sea = ~mask[area].reshape(cells).any(axis=(1, 3))
        self.drawn_land = drawn_land[area].reshape(cells).any(axis=(1, 3))
        self.near = clearance[area].reshape(cells).any(axis=(1, 3))

    def center(self, r, c):
        return [self.lat0 - (r + 0.5) / GRID_PPD, self.lon0 + (c + 0.5) / GRID_PPD]

    def cell_of(self, lat, lon):
        return int((self.lat0 - lat) * GRID_PPD), int((lon - self.lon0) * GRID_PPD)

    def edges(self):
        """8-neighbour edges between sea cells, great-circle length in nm (both directions)."""
        rows, cols, data = [], [], []
        r, c = np.nonzero(self.sea)
        lat = self.lat0 - (r + 0.5) / GRID_PPD
        for dr, dc in [(0, 1), (1, 0), (1, 1), (1, -1)]:
            r2, c2 = r + dr, c + dc
            ok = (r2 < self.ny) & (c2 >= 0) & (c2 < self.nx)
            ok[ok] &= self.sea[r2[ok], c2[ok]]
            if dr and dc:   # no corner cutting: both side cells must be sea too
                ok[ok] &= self.sea[r[ok] + dr, c[ok]] & self.sea[r[ok], c[ok] + dc]
            lat_m = lat[ok] - dr / (2.0 * GRID_PPD)
            dy = dr / GRID_PPD
            dx = dc / GRID_PPD * np.cos(np.radians(lat_m))
            d = EARTH_NM * np.radians(np.hypot(dx, dy))
            crosses_drawn_land = self.drawn_land[r[ok], c[ok]] | self.drawn_land[r2[ok], c2[ok]]
            if dr and dc:
                crosses_drawn_land |= self.drawn_land[r[ok] + dr, c[ok]] | self.drawn_land[r[ok], c[ok] + dc]
            # Prefer open water while keeping brief passages through charted straits
            # where the display texture would otherwise force a long detour.
            d *= 1.0 + DISPLAY_LAND_COST * crosses_drawn_land
            d = d * (1.0 + NEAR_COAST_COST * (self.near[r[ok], c[ok]] | self.near[r2[ok], c2[ok]]))
            a = r[ok] * self.nx + c[ok]
            b = r2[ok] * self.nx + c2[ok]
            rows += [a, b]
            cols += [b, a]
            data += [d, d]
        return np.concatenate(rows), np.concatenate(cols), np.concatenate(data)

    def nearest_visible(self, mask, p, max_cells=40):
        """Nearest sea cell whose centre can be reached from p in a straight line, or None."""
        r0, c0 = self.cell_of(*p)
        best = None
        for rad in range(0, max_cells):
            for r in range(r0 - rad, r0 + rad + 1):
                for c in range(c0 - rad, c0 + rad + 1):
                    if max(abs(r - r0), abs(c - c0)) != rad or not (0 <= r < self.ny and 0 <= c < self.nx):
                        continue
                    if not self.sea[r, c]:
                        continue
                    q = self.center(r, c)
                    if segment_clear(mask, p, q):
                        d = gc_nm(p, q)
                        if best is None or d < best[0]:
                            best = (d, r * self.nx + c)
            if best is not None and rad >= 2:
                return best[1]
        return best[1] if best else None


def load_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def bake(mask, ports, wp, drawn_land):
    display_and_real_land = mask | drawn_land
    clearance = ndimage.binary_dilation(display_and_real_land, structure=np.ones((3, 3), bool), iterations=CLEAR_PX)
    nodes = {k: [float(v[0]), float(v[1])] for k, v in wp["nodes"].items()}
    reviewed = []
    for e in wp["edges"]:
        if e["a"] not in nodes or e["b"] not in nodes:
            sys.exit("waypoints.json: edge %s-%s names an unknown node" % (e["a"], e["b"]))
        if not e.get("reviewed_by") or not e.get("date"):
            sys.exit("waypoints.json: edge %s-%s has no reviewer / date" % (e["a"], e["b"]))
        reviewed.append((e["a"], e["b"]))
    for p in ports:
        pid = p["port_id"]
        entry = wp["ports"].get(pid)
        if not entry or entry.get("approach") not in nodes or not entry.get("reviewed_by") or not entry.get("date"):
            sys.exit("waypoints.json: port %s needs an approach node with reviewer / date" % pid)
        nodes["port:" + pid] = [float(p["anchorage"]["lat"]), float(p["anchorage"]["lon"])]
        reviewed.append(("port:" + pid, entry["approach"]))   # anchorage -> approach: reviewed (the anchorage is on land in the mask)
    lats = [v[0] for v in nodes.values()]
    lons = [v[1] for v in nodes.values()]
    if max(lats) + MARGIN_DEG > 85.0 or min(lats) - MARGIN_DEG < -85.0 or min(lons) - MARGIN_DEG <= -180.0 or max(lons) + MARGIN_DEG >= 180.0:
        sys.exit("grid box reaches a pole or the antimeridian: a wrapped grid is not implemented yet (needed before v1.x)")
    grid = Grid(mask, max(lats) + MARGIN_DEG, min(lats) - MARGIN_DEG, min(lons) - MARGIN_DEG, max(lons) + MARGIN_DEG,
                drawn_land, clearance)
    print("grid %d x %d cells, %d sea" % (grid.nx, grid.ny, int(grid.sea.sum())))
    rows, cols, data = grid.edges()
    n_grid = grid.nx * grid.ny
    names = list(nodes)
    idx = {k: n_grid + i for i, k in enumerate(names)}
    extra_r, extra_c, extra_d = [], [], []

    def link(a, b, d):
        extra_r.extend([a, b])
        extra_c.extend([b, a])
        extra_d.extend([d, d])

    on_edge = {n for e in reviewed for n in e}
    lost = []
    for k in names:
        if k.startswith("port:"):
            continue   # a port is reached only through its approach node
        if land_at(mask, nodes[k][0], nodes[k][1]):
            if k not in on_edge:
                lost.append("node %s is on land and on no reviewed edge" % k)
            continue   # river / harbour node: joined by its reviewed edges only
        cell = None
        if not land_at(drawn_land, *nodes[k]):
            cell = grid.nearest_visible(display_and_real_land, nodes[k])
        if cell is None:
            cell = grid.nearest_visible(mask, nodes[k])
        if cell is None:
            if k not in on_edge:
                lost.append("node %s sees no sea cell" % k)
            continue
        link(idx[k], cell, gc_nm(nodes[k], grid.center(cell // grid.nx, cell % grid.nx)))
    if lost:
        sys.exit("\n".join(lost))
    for a, b in reviewed:
        link(idx[a], idx[b], gc_nm(nodes[a], nodes[b]))
    total = n_grid + len(names)
    g = coo_matrix((np.concatenate([data, extra_d]), (np.concatenate([rows, extra_r]), np.concatenate([cols, extra_c]))),
                   shape=(total, total)).tocsr()
    reviewed_set = {frozenset(e) for e in reviewed}

    def point(i):   # rounded as written to routes.json, so the bake checks exactly the stored segments
        q = grid.center(i // grid.nx, i % grid.nx) if i < n_grid else nodes[names[i - n_grid]]
        return [round(q[0], 4), round(q[1], 4)]

    def name(i):
        return None if i < n_grid else names[i - n_grid]

    port_ids = [p["port_id"] for p in ports]
    src = [idx["port:" + pid] for pid in port_ids]
    dist, pred = dijkstra(g, directed=False, indices=src, return_predecessors=True)
    routes = {}
    for si, a in enumerate(port_ids):
        for b in port_ids[si + 1:]:   # one bake per unordered pair; the return route is the same points reversed
            t = idx["port:" + b]
            if not np.isfinite(dist[si, t]):
                sys.exit("no sea route %s -> %s" % (a, b))
            path = [t]
            while path[-1] != src[si]:
                path.append(int(pred[si, path[-1]]))
            path.reverse()
            pts = simplify(clearance, [point(i) for i in path], [name(i) for i in path], reviewed_set)
            nm = round(sum(gc_nm(pts[i][0], pts[i + 1][0]) for i in range(len(pts) - 1)), 1)
            fwd = [q[0] for q in pts]
            rev_ = [i for i in range(len(pts) - 1) if q_reviewed(pts, i, reviewed_set)]
            routes["%s>%s" % (a, b)] = {"nm": nm, "points": fwd, "reviewed": rev_}
            routes["%s>%s" % (b, a)] = {"nm": nm, "points": fwd[::-1], "reviewed": sorted(len(fwd) - 2 - i for i in rev_)}
    return routes


def q_reviewed(pts, i, reviewed_set):
    return pts[i][1] is not None and pts[i + 1][1] is not None and frozenset((pts[i][1], pts[i + 1][1])) in reviewed_set


def simplify(mask, pts, names, reviewed_set):
    """Greedy string pulling. Keeps (point, node name) pairs; a reviewed edge is kept as it is."""
    out = [(pts[0], names[0])]
    i = 0
    n = len(pts)
    while i < n - 1:
        if names[i] is not None and names[i + 1] is not None and frozenset((names[i], names[i + 1])) in reviewed_set:
            i += 1
            out.append((pts[i], names[i]))
            continue
        j = i + 1
        k = i + 2
        while k < n:
            # never jump over a node that starts a reviewed edge (it may be the only way through a strait)
            if any(names[m] is not None for m in range(i + 1, k)):
                break
            if not segment_clear(mask, pts[i], pts[k]):
                break
            j = k
            k += 1
        i = j
        out.append((pts[i], names[i]))
    return out


def allowed_exemptions(ports, wp):
    """Reviewed segments by coordinates, independent of the 'reviewed' indices in routes.json:
    {"edges": set of frozenset(point, point)}, {"entry": port_id -> frozenset(anchorage, approach)}."""
    def key(p):
        return (round(float(p[0]), 4), round(float(p[1]), 4))
    nodes = wp["nodes"]
    edges = {frozenset((key(nodes[e["a"]]), key(nodes[e["b"]]))) for e in wp["edges"]}
    entry = {}
    for p in ports:
        pid = p["port_id"]
        entry[pid] = frozenset((key([p["anchorage"]["lat"], p["anchorage"]["lon"]]), key(nodes[wp["ports"][pid]["approach"]])))
    return edges, entry, key


def verify(mask, routes, ports, wp):
    edges, entry, key = allowed_exemptions(ports, wp)
    bad = []
    for k, r in routes.items():
        a, b = k.split(">")
        p = r["points"]
        exempt = []
        for i in range(len(p) - 1):
            seg = frozenset((key(p[i]), key(p[i + 1])))
            if seg in edges or (i == 0 and seg == entry[a]) or (i == len(p) - 2 and seg == entry[b]):
                exempt.append(i)
            elif not segment_clear(mask, p[i], p[i + 1]):
                bad.append("%s segment %d %s -> %s" % (k, i, p[i], p[i + 1]))
        if exempt != r["reviewed"]:
            bad.append("%s reviewed indices %s do not match registered edges %s" % (k, r["reviewed"], exempt))
    return bad


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--src", default=os.path.join(ROOT, "tools", "data_src"))
    ap.add_argument("--out", default=os.path.join(ROOT, "data", "baked"))
    ap.add_argument("--reuse-mask", action="store_true", help="read land_mask_hi.png instead of rasterizing again")
    args = ap.parse_args()
    mask_path = os.path.join(args.src, "land_mask_hi.png")
    if args.reuse_mask and os.path.exists(mask_path):
        mask = np.asarray(Image.open(mask_path).convert("L")) > 127
    else:
        mask = build_mask(args.src)
        Image.fromarray(mask).save(mask_path, optimize=True)
        print("wrote", mask_path, "%d bytes" % os.path.getsize(mask_path))
    with open(mask_path, "rb") as f:
        mask_sha = hashlib.sha256(f.read()).hexdigest()[:16]
    ports = [p for p in load_json(os.path.join(ROOT, "data", "ports.json"))["ports"] if p.get("type") != "inactive"]
    wp = load_json(os.path.join(ROOT, "data", "waypoints.json"))
    routes = bake(mask, ports, wp, display_mask(mask.shape, os.path.join(ROOT, "data", "baked")))
    bad = verify(mask, routes, ports, wp)
    coast = _coast(args.src, wp, ports)
    edges = edge_checks(wp, coast)
    bad += ["reviewed sea edge %s crosses the 1:10m coastline (%.2f km over land): add fairway points (channel_path.py)"
            % (k, v["land_km"]) for k, v in sorted(edges.items()) if not v["river"] and not v["vector_clear"]]
    pchk = port_checks(mask, ports, wp, coast)
    for pid, info in sorted(pchk.items()):
        river = str(wp["ports"][pid].get("river", "")).strip() != ""
        if not river and not info["entry_leaves_once"]:
            bad.append("port %s: anchorage -> approach runs back over land (1:10m vectors): move the approach, add harbour edges" % pid)
        if not info["exit_path"]:
            bad.append("port %s: the approach reaches no mask-sea node along reviewed edges" % pid)
    if bad:
        print("\n".join("LAND " + b for b in bad))
        sys.exit("%d segments cross land: add waypoints / reviewed edges" % len(bad))
    out = {"version": ROUTES_VERSION, "mask": "land_mask_hi.png", "mask_sha256_16": mask_sha, "mask_ppd": MASK_PPD,
           "grid_ppd": GRID_PPD, "baked": datetime.date.today().isoformat(), "routes": routes,
           "ports": pchk, "edges": edges}
    os.makedirs(args.out, exist_ok=True)
    path = os.path.join(args.out, "routes.json")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(out, f, ensure_ascii=False, indent=1, sort_keys=True)
        f.write("\n")
    print("wrote %s: %d routes" % (path, len(routes)))
    for pid, info in sorted(out["ports"].items()):
        print("  port %-12s on_land=%-5s coast_km=%5.1f approach_sea=%-5s leaves_once=%-5s exit=%s" % (pid, info["on_land"], info["coast_km"],
              info["approach_sea"], info["entry_leaves_once"], "-".join(info["exit_path"])))
    for k, v in sorted(edges.items()):
        print("  edge %-34s river=%-5s vector_clear=%-5s land_km=%.2f" % (k, v["river"], v["vector_clear"], v["land_km"]))
    for key in sorted(routes):
        print("  %-22s %7.1f nm  %d pts" % (key, routes[key]["nm"], len(routes[key]["points"])))


if __name__ == "__main__":
    main()
