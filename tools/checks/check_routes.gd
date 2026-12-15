extends RefCounted
## M2-1: baked sea routes (design.md §3.1). Re-checks routes.json against the route land mask and data/waypoints.json,
## independent of the bake: a segment may skip the land check only when its end points ARE a registered reviewed edge
## (or the port's anchorage -> approach as the first / last segment); the "reviewed" indices in the file must agree.
## Same crossing rule as tools/bake_routes.py: every pixel the great-circle arc passes through, scalar float64 maths.

const MASK := "res://tools/data_src/land_mask_hi.png"
const WAYPOINTS := "res://data/waypoints.json"
const EARTH_NM := 3440.065

var ppd := 30.0
var img: Image


func run(t: Node) -> void:
	var db := RouteDb.new()
	var loaded := db.load_file()
	t.check(loaded, "routes.json loads and validates (version %d) %s" % [RouteDb.VERSION, db.error])
	if not loaded:
		return
	t.check("data/baked/routes.json".matchn("data/*.json"), "export include_filter data/*.json covers data/baked/routes.json")
	var bad_db := RouteDb.new()
	var tmp := "user://_check_routes.json"
	for broken in ['{"version": 1, "routes": {"a>b": {"nm": 5, "points": [], "reviewed": []}}}',
			'{"version": 1, "routes": {"a>b": {"nm": 5, "points": [[1, 2], [3, 4]], "reviewed": [7]}}}', '{"version": 2, "routes": {}}']:
		var f := FileAccess.open(tmp, FileAccess.WRITE)
		f.store_string(broken)
		f.close()
		t.check(not bad_db.load_file(tmp) and bad_db.routes.is_empty() and not bad_db.ok, "RouteDb rejects a malformed file (%s)" % bad_db.error)
	DirAccess.remove_absolute(tmp)
	var ids: Array = []
	for p in GameData.ports:
		if str(p.get("type")) != "inactive":
			ids.append(str(p["port_id"]))
	var missing := 0
	var asym := 0
	for a in ids:
		for b in ids:
			if a == b:
				continue
			if not db.has_route(a, b):
				missing += 1
			elif not db.has_route(b, a) or db.points(a, b) != _reversed(db.points(b, a)) or db.distance_nm(a, b) != db.distance_nm(b, a):
				asym += 1
	t.check(missing == 0 and db.routes.size() == ids.size() * (ids.size() - 1), "every ordered port pair has a route (%d, missing %d)" % [db.routes.size(), missing])
	t.check(asym == 0, "return route = same points reversed, same length")
	ppd = float(db.meta.get("mask_ppd", 30))
	var sha := FileAccess.get_sha256(MASK).substr(0, 16)
	t.check(sha == str(db.meta.get("mask_sha256_16")), "route mask matches the hash recorded by the bake")
	img = Image.load_from_file(ProjectSettings.globalize_path(MASK))
	t.check(img != null and img.get_width() == int(360 * ppd) and img.get_height() == int(180 * ppd), "route land mask loads (%d px/deg)" % int(ppd))
	if img == null:
		return
	var probe := _crosses([34.0, 128.0], [34.0, 140.0]) and not _crosses([30.0, 140.0], [31.0, 141.0])
	t.check(probe, "crossing test: Korea Strait to Pacific crosses Kyushu, open Pacific does not")
	_check_segments(t, db)


func _check_segments(t: Node, db: RouteDb) -> void:
	var wp: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(WAYPOINTS))
	var edges := {}
	for e in wp["edges"]:
		edges[_seg_key(wp["nodes"][e["a"]], wp["nodes"][e["b"]])] = true
	var bad_end := 0
	var bad_len := 0
	var land := 0
	var bad_rev := 0
	for k in db.routes:
		var parts: PackedStringArray = k.split(">")
		var r: Dictionary = db.routes[k]
		var pts: Array = r["points"]
		var a: Dictionary = GameData.port(parts[0]).get("anchorage", {})
		var b: Dictionary = GameData.port(parts[1]).get("anchorage", {})
		if a.is_empty() or b.is_empty() or not _same(pts[0], a) or not _same(pts[-1], b):
			bad_end += 1
			continue
		var entry_a := _seg_key([a["lat"], a["lon"]], wp["nodes"][wp["ports"][parts[0]]["approach"]])
		var entry_b := _seg_key([b["lat"], b["lon"]], wp["nodes"][wp["ports"][parts[1]]["approach"]])
		var sum := 0.0
		var exempt: Array = []
		for i in pts.size() - 1:
			sum += _gc(pts[i], pts[i + 1])
			var sk := _seg_key(pts[i], pts[i + 1])
			if edges.has(sk) or (i == 0 and sk == entry_a) or (i == pts.size() - 2 and sk == entry_b):
				exempt.append(i)
			elif _crosses(pts[i], pts[i + 1]):
				land += 1
				printerr("    land crossing %s segment %d" % [k, i])
		if exempt != r["reviewed"]:
			bad_rev += 1
		if absf(sum - float(r["nm"])) > 0.1 or sum + 0.01 < _gc(pts[0], pts[-1]):
			bad_len += 1
	t.check(bad_end == 0, "routes start and end at the port anchorages")
	t.check(bad_len == 0, "route lengths = sum of segments, never shorter than the great circle")
	t.check(bad_rev == 0, "reviewed segments are exactly the registered edges / port entries")
	t.check(land == 0, "no route segment crosses land outside reviewed edges")


func _reversed(a: Array) -> Array:
	var r := a.duplicate()
	r.reverse()
	return r


func _seg_key(p: Array, q: Array) -> String:
	var s1 := "%.4f,%.4f" % [float(p[0]), float(p[1])]
	var s2 := "%.4f,%.4f" % [float(q[0]), float(q[1])]
	return s1 + "|" + s2 if s1 < s2 else s2 + "|" + s1


func _same(p: Array, a: Dictionary) -> bool:
	return absf(float(p[0]) - float(a["lat"])) < 1e-3 and absf(float(p[1]) - float(a["lon"])) < 1e-3


## Unit vector as three float64 scalars (Vector3 is single precision).
func _vec(p: Array) -> Array:
	var la := deg_to_rad(float(p[0]))
	var lo := deg_to_rad(float(p[1]))
	return [cos(la) * sin(lo), sin(la), cos(la) * cos(lo)]


func _angle(u: Array, v: Array) -> float:
	var cx: float = u[1] * v[2] - u[2] * v[1]
	var cy: float = u[2] * v[0] - u[0] * v[2]
	var cz: float = u[0] * v[1] - u[1] * v[0]
	return atan2(sqrt(cx * cx + cy * cy + cz * cz), u[0] * v[0] + u[1] * v[1] + u[2] * v[2])


func _gc(p: Array, q: Array) -> float:
	return EARTH_NM * _angle(_vec(p), _vec(q))


## Mask-pixel coordinates along the arc, consecutive points <= 1 px apart in x and y (lon unwrapped).
func _arc_px(p: Array, q: Array) -> PackedFloat64Array:
	var u := _vec(p)
	var v := _vec(q)
	var ang := _angle(u, v)
	var n := maxi(2, int(rad_to_deg(ang) * ppd) + 2)
	while true:
		var out := PackedFloat64Array()
		var prev_lon := 0.0
		var ok := true
		for i in n:
			var t := float(i) / float(n - 1)
			var w := []
			if ang < 1e-12:
				w = u
			else:
				var s0 := sin((1.0 - t) * ang) / sin(ang)
				var s1 := sin(t * ang) / sin(ang)
				w = [s0 * u[0] + s1 * v[0], s0 * u[1] + s1 * v[1], s0 * u[2] + s1 * v[2]]
			var nn: float = sqrt(w[0] * w[0] + w[1] * w[1] + w[2] * w[2])
			var lat := rad_to_deg(asin(clampf(w[1] / nn, -1.0, 1.0)))
			var lon := rad_to_deg(atan2(w[0], w[2]))
			if i > 0:
				lon = prev_lon + fposmod(lon - prev_lon + 180.0, 360.0) - 180.0
			var x := (lon + 180.0) * ppd
			var y := (90.0 - lat) * ppd
			if i > 0 and (absf(x - out[out.size() - 2]) > 1.0 or absf(y - out[out.size() - 1]) > 1.0):
				ok = false
				break
			prev_lon = lon
			out.append(x)
			out.append(y)
		if ok:
			return out
		n *= 2
	return PackedFloat64Array()


func _crosses(p: Array, q: Array) -> bool:
	var a := _arc_px(p, q)
	for i in range(0, a.size() - 2, 2):
		var x0 := a[i]
		var y0 := a[i + 1]
		var x1 := a[i + 2]
		var y1 := a[i + 3]
		var ts := [0.0, _cross_t(x0, x1), _cross_t(y0, y1), 1.0]
		ts.sort()
		for j in 3:
			var m: float = (ts[j] + ts[j + 1]) * 0.5
			if _land_px(x0 + (x1 - x0) * m, y0 + (y1 - y0) * m):
				return true
	return false


func _cross_t(p0: float, p1: float) -> float:
	var f0 := floorf(p0)
	var f1 := floorf(p1)
	if f0 == f1:
		return 0.0
	return clampf((maxf(f0, f1) - p0) / (p1 - p0), 0.0, 1.0)


func _land_px(x: float, y: float) -> bool:
	var xi := posmod(int(floorf(x)), img.get_width())
	var yi := clampi(int(floorf(y)), 0, img.get_height() - 1)
	return img.get_pixel(xi, yi).r > 0.5
