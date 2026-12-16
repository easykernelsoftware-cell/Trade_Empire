"""Raw Natural Earth 1:10m coastline vectors for exact segment tests (design.md §3.1).

The bake's land mask (bake_routes.py, 1/30 deg pixels) closes straits narrower than a few km, so such passages are
registered as reviewed edges in data/waypoints.json. This module checks those edges against the source polygons
themselves: a reviewed sea edge must not cross the coastline; only an edge marked "river" (ne_10m_land does not
carve rivers) may run over land.

Segments are tested along the great-circle arc the game sails (GlobeMath), cut into <= 1 km straight lon/lat pieces.
Used by bake_routes.py (verify) and channel_path.py (finding a strait's fairway). Needs numpy.
"""
import importlib.util
import math
import os

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SOURCES = [("ne10m_land", "ne_10m_land.shp"), ("natural_earth", "ne_10m_minor_islands.shp")]


def _sdf_module():
    spec = importlib.util.spec_from_file_location("bake_land_sdf", os.path.join(HERE, "bake_land_sdf.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class Coast:
    """Coastline edges whose latitude range meets [lat0, lat1] and that lie east of lon0 (rays for the point test
    run east to lon 180, so every edge they can meet is kept). Box must not cross the antimeridian."""

    def __init__(self, src, lat0, lat1, lon0):
        sdf = _sdf_module()
        parts, src_ix = [], []
        for si, (folder, name) in enumerate(SOURCES):
            path = os.path.join(src, folder, name)
            if not os.path.exists(path):
                raise SystemExit("missing land source: " + path)
            for ring in sdf.read_polygons(path):
                a, b = ring[:-1], ring[1:]
                keep = ~((np.maximum(a[:, 1], b[:, 1]) < lat0) | (np.minimum(a[:, 1], b[:, 1]) > lat1)
                         | (np.maximum(a[:, 0], b[:, 0]) < lon0))
                if keep.any():
                    parts.append(np.hstack([a[keep], b[keep]]))
                    src_ix.append(np.full(int(keep.sum()), si))
        self.e = np.vstack(parts) if parts else np.zeros((0, 4))   # rows: lon1 lat1 lon2 lat2
        self.src = np.concatenate(src_ix) if src_ix else np.zeros(0, dtype=int)   # the sources overlap (an island can be in both), so parity is per source
        self.lat0, self.lat1, self.lon0 = lat0, lat1, lon0

    def _covers(self, p):
        if not (self.lat0 <= p[0] <= self.lat1 and p[1] >= self.lon0):
            raise ValueError("point %s outside the loaded coast box" % (p,))

    def _seg_hits(self, p, q, e):
        """Fractions t (0..1) along the straight lon/lat segment p -> q where it meets a coastline edge, including
        edges lying on the segment (collinear overlap: both ends of the shared part)."""
        x1, y1, x2, y2 = p[1], p[0], q[1], q[0]
        if e.shape[0] == 0:
            return []
        ax, ay, bx, by = e[:, 0], e[:, 1], e[:, 2], e[:, 3]
        dx, dy = x2 - x1, y2 - y1
        d = dx * (by - ay) - dy * (bx - ax)
        with np.errstate(divide="ignore", invalid="ignore"):
            t = ((ax - x1) * (by - ay) - (ay - y1) * (bx - ax)) / d
            u = ((ax - x1) * dy - (ay - y1) * dx) / d
        m = (d != 0) & (t >= 0) & (t <= 1) & (u >= 0) & (u <= 1)
        hits = t[m].tolist()
        par = d == 0
        if par.any():
            ll = dx * dx + dy * dy
            col = par & (np.abs(dx * (ay - y1) - dy * (ax - x1)) <= 1e-12 * max(ll, 1e-30) ** 0.5)
            if col.any() and ll > 0:
                ta = ((ax[col] - x1) * dx + (ay[col] - y1) * dy) / ll
                tb = ((bx[col] - x1) * dx + (by[col] - y1) * dy) / ll
                lo, hi = np.minimum(ta, tb), np.maximum(ta, tb)
                ov = (hi >= 0) & (lo <= 1)
                hits += np.clip(lo[ov], 0, 1).tolist() + np.clip(hi[ov], 0, 1).tolist()
        return hits

    def crossings(self, p, q):
        """Fractions t (0..1) along the great-circle arc p -> q ([lat, lon]) where it meets a coastline edge. The arc
        (what the game draws and sails, GlobeMath) is cut into straight lon/lat pieces of at most ARC_STEP_KM."""
        self._covers(p)
        self._covers(q)
        pts = arc(p, q)
        n = len(pts) - 1
        la = [v[0] for v in pts]
        lo = [v[1] for v in pts]
        e = self.e
        near = ~((np.maximum(e[:, 1], e[:, 3]) < min(la)) | (np.minimum(e[:, 1], e[:, 3]) > max(la))
                 | (np.maximum(e[:, 0], e[:, 2]) < min(lo)) | (np.minimum(e[:, 0], e[:, 2]) > max(lo)))
        e = e[near]
        out = []
        for i in range(n):
            out += [(i + t) / n for t in self._seg_hits(pts[i], pts[i + 1], e)]
        return sorted(out)

    def inside(self, p):
        """True when [lat, lon] is on land: inside by the even-odd rule in any one source (the union of the sources)."""
        self._covers(p)
        if self.e.shape[0] == 0:
            return False
        x, y = p[1], p[0]
        ax, ay, bx, by = self.e[:, 0], self.e[:, 1], self.e[:, 2], self.e[:, 3]
        with np.errstate(divide="ignore", invalid="ignore"):
            c = ((ay > y) != (by > y)) & (x < (bx - ax) * (y - ay) / (by - ay) + ax)
        return any(int(c[self.src == si].sum()) % 2 == 1 for si in range(len(SOURCES)))

    def clear(self, p, q):
        return not self.inside(p) and not self.inside(q) and not self.crossings(p, q)

    def land_spans(self, p, q):
        """[(t0, t1), ...] parts of the arc p -> q on land (the union of the sources), judged at the midpoint of every
        stretch between coastline hits."""
        pts = arc(p, q)
        n = len(pts) - 1
        cuts = sorted(set([0.0, 1.0] + self.crossings(p, q)))
        spans = []
        for a, b in zip(cuts[:-1], cuts[1:]):
            if b - a <= 1e-12:
                continue
            m = (a + b) / 2.0 * n
            i = min(int(m), n - 1)
            f = m - i
            mid = [pts[i][0] + (pts[i + 1][0] - pts[i][0]) * f, pts[i][1] + (pts[i + 1][1] - pts[i][1]) * f]
            if self.inside(mid):
                if spans and abs(spans[-1][1] - a) <= 1e-12:
                    spans[-1] = (spans[-1][0], b)
                else:
                    spans.append((a, b))
        return spans

    def land_km(self, p, q):
        """Length of the arc p -> q that lies on land, km."""
        return sum(b - a for a, b in self.land_spans(p, q)) * gc_km(p, q)

    def leaves_once(self, p, q):
        """True when the arc p -> q (a port's anchorage -> approach) is on land at most in one stretch from p: once it
        reaches the sea it stays at sea, and q is at sea."""
        spans = self.land_spans(p, q)
        return not self.inside(q) and (not spans or (len(spans) == 1 and spans[0][0] <= 1e-9 and spans[0][1] < 1.0))


ARC_STEP_KM = 1.0
EARTH_KM = 6371.0


def _vec(p):
    la, lo = math.radians(p[0]), math.radians(p[1])
    return np.array([math.cos(la) * math.sin(lo), math.sin(la), math.cos(la) * math.cos(lo)])


def gc_km(p, q):
    u, v = _vec(p), _vec(q)
    return EARTH_KM * math.atan2(np.linalg.norm(np.cross(u, v)), float(np.dot(u, v)))


def arc(p, q):
    """Points along the great-circle arc p -> q, at most ARC_STEP_KM apart, ends exactly p and q."""
    n = max(1, int(math.ceil(gc_km(p, q) / ARC_STEP_KM)))
    u, v = _vec(p), _vec(q)
    ang = math.atan2(np.linalg.norm(np.cross(u, v)), float(np.dot(u, v)))
    out = [list(p)]
    for i in range(1, n):
        f = i / n
        if ang < 1e-12:
            w = u
        else:
            w = (math.sin((1 - f) * ang) * u + math.sin(f * ang) * v) / math.sin(ang)
        out.append([math.degrees(math.asin(max(-1.0, min(1.0, w[1])))), math.degrees(math.atan2(w[0], w[2]))])
    out.append(list(q))
    return out


def km(p, q):
    la = math.radians((p[0] + q[0]) / 2.0)
    return math.hypot((q[0] - p[0]) * 111.2, (q[1] - p[1]) * 111.2 * math.cos(la))
