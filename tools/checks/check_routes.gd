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
	_check_nagasaki_routes(t, db)
	_check_segments(t, db)


func _check_nagasaki_routes(t: Node, db: RouteDb) -> void:
	var crossings: Array[String] = []
	for size in ["4k", "2k"]:
		var path := "res://data/baked/land_sdf_%s.png" % size
		var coast := Image.load_from_file(ProjectSettings.globalize_path(path))
		if coast == null or coast.is_empty():
			crossings.append(path)
			continue
		for origin in ["busan", "izuhara"]:
			var route: Dictionary = db.routes.get(RouteDb.key(origin, "nagasaki"), {})
			if route.is_empty() or _crosses_drawn_land(route, coast):
				crossings.append("%s via %s" % [origin, size])
	t.check(crossings.is_empty(), "Busan and Izuhara routes to Nagasaki clear the drawn islands %s" % [crossings])


func _crosses_drawn_land(route: Dictionary, coast: Image) -> bool:
	var points: Array = route["points"]
	var scale := Vector2(coast.get_width() / (360.0 * ppd), coast.get_height() / (180.0 * ppd))
	for i in points.size() - 1:
		if i in route["reviewed"]:
			continue
		var arc := _arc_px(points[i], points[i + 1])
		for j in range(0, arc.size() - 2, 2):
			var a := Vector2(arc[j], arc[j + 1]) * scale - Vector2(0.5, 0.5)
			var b := Vector2(arc[j + 2], arc[j + 3]) * scale - Vector2(0.5, 0.5)
			for sample in 5:
				if _sample_coast(coast, a.lerp(b, sample / 4.0)) > 0.5:
					return true
	return false


func _sample_coast(coast: Image, p: Vector2) -> float:
	var cell := Vector2i(p.floor())
	var f := p - Vector2(cell)
	var top := lerpf(coast.get_pixel(cell.x, cell.y).r, coast.get_pixel(cell.x + 1, cell.y).r, f.x)
	var bottom := lerpf(coast.get_pixel(cell.x, cell.y + 1).r, coast.get_pixel(cell.x + 1, cell.y + 1).r, f.x)
	return lerpf(top, bottom, f.y)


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
	_check_ports(t, db, wp)


## design.md §6.2 / §11.4 M4: every active port has the bake's coast check (anchorage within COAST_KM of the coastline
## and approach node at sea; a river port says why it lies inland and its approach reaches a sea node along reviewed
## edges), a sourced 1602 record, and M4 review records on its approach node and on every reviewed edge (the M2 draft
## reviewer is gone). Reviewed sea edges cross no raw 1:10m coastline vector (the bake's edge_checks); only an edge
## marked river may run over land.
const COAST_KM := 12.0
const M2_DRAFT := "Claude (M2 draft)"


func _check_ports(t: Node, db: RouteDb, wp: Dictionary) -> void:
	var info: Dictionary = db.meta.get("ports", {})
	var edge_set := {}
	for e in wp["edges"]:
		edge_set["%s>%s" % [e["a"], e["b"]]] = true
		edge_set["%s>%s" % [e["b"], e["a"]]] = true
	var bad: Array = []
	var rec: Array = []
	for p in GameData.ports:
		if str(p.get("type")) == "inactive":
			continue
		var pid := str(p["port_id"])
		var e: Dictionary = wp["ports"].get(pid, {})
		var river := str(e.get("river", "")).strip_edges() != ""
		var c: Dictionary = info.get(pid, {})
		var approach := str(e.get("approach", ""))
		var near := float(c.get("coast_km", 999.0)) <= COAST_KM
		# the approach reaches a mask-sea node along registered reviewed edges (a path of one node: the approach is at sea)
		var path: Array = c.get("exit_path", [])
		var exit_ok := path.size() >= 1 and str(path[0]) == approach and _node_sea(wp, str(path[-1]))
		for i in range(path.size() - 1):
			exit_ok = exit_ok and edge_set.has("%s>%s" % [path[i], path[i + 1]])
		exit_ok = exit_ok and (path.size() > 1 or (_node_sea(wp, approach) and bool(c.get("approach_sea", false))))
		# the bake judged these exact coordinates (a stale routes.json after moving a pin or node fails here)
		var a: Dictionary = p["anchorage"]
		var fresh := _same_pt(c.get("anchorage", []), [a["lat"], a["lon"]]) and _same_pt(c.get("approach_pt", []), wp["nodes"].get(approach, []))
		# entry: off the land once and at sea after that, or a river port's entry along its uncarved river
		var entry_ok := river or bool(c.get("entry_leaves_once", false))
		if c.is_empty() or not (river or near) or not exit_ok or not fresh or not entry_ok:
			bad.append("%s %s" % [pid, c])
		if not _record_ok(p, e):
			rec.append(pid)
	t.check(bad.is_empty(), "every port passes the coast check on its current coordinates: anchorage within %d km of the coast and an entry that leaves land once (or a river port with its reason), approach reaching the sea along reviewed edges %s" % [int(COAST_KM), bad])
	t.check(rec.is_empty(), "every port has 1602 names (en, ko), ruler, a source naming the coordinate and 1602 documents and the 1602-12-31 basis, and a dated M4 review record (no M2 draft) %s" % [rec])
	var bad_edge: Array = []
	var not_clear: Array = []
	var ec: Dictionary = db.meta.get("edges", {})
	for e in wp["edges"]:
		var k := "%s>%s" % [e["a"], e["b"]]
		if str(e.get("reviewed_by", "")).strip_edges() in ["", M2_DRAFT] or not _is_date(str(e.get("date", ""))) or str(e.get("note", "")).strip_edges() == "":
			bad_edge.append(k)
		var r: Dictionary = ec.get(k, {})
		var fresh := _same_pt(r.get("a_pt", []), wp["nodes"].get(str(e["a"]), [])) and _same_pt(r.get("b_pt", []), wp["nodes"].get(str(e["b"]), []))
		if r.is_empty() or not fresh or bool(r.get("river", false)) != bool(e.get("river", false)) or not (bool(r.get("river", false)) or bool(r.get("vector_clear", false))):
			not_clear.append("%s %s" % [k, r])
	t.check(bad_edge.is_empty(), "every reviewed edge has a dated M4 review record and its reason %s" % [bad_edge])
	t.check(not_clear.is_empty() and ec.size() == wp["edges"].size(),
		"every reviewed sea edge crosses no 1:10m coastline vector, only river edges run over land (%d edges) %s" % [ec.size(), not_clear])
	var good: Dictionary = GameData.port("busan").duplicate(true)
	var ge: Dictionary = wp["ports"]["busan"]
	var bad_cases := []
	for k in ["empty_names", "bad_date", "bare_source", "no_basis", "impossible_date", "blank_reviewer", "blank_note", "word_sources", "blank_name"]:
		var q := good.duplicate(true)
		var qe := ge.duplicate(true)
		match k:
			"empty_names": q["name_1602"] = {}
			"bad_date": qe["date"] = "16 Dec"
			"bare_source": q["source"] = "1602"
			"no_basis": q["source"] = "좌표: Busan / 1602 상태: 일반 지식"
			"impossible_date": qe["date"] = "2026-99-99"
			"blank_reviewer": qe["reviewed_by"] = "   "
			"blank_note": qe["note"] = " "
			"word_sources": q["source"] = "좌표: abc / 1602 상태: abc / 기준 1602-12-31"
			"blank_name": q["name_1602"] = {"en": " ", "ko": "부산포"}
		if _record_ok(q, qe):
			bad_cases.append(k)
	t.check(_record_ok(good, ge) and bad_cases.is_empty(), "the 1602 record check rejects empty or blank names, impossible or free-form dates, a blank reviewer or note, a bare, word-only or document-less source %s" % [bad_cases])


func _node_sea(wp: Dictionary, node: String) -> bool:
	var ap: Variant = wp["nodes"].get(node)
	if typeof(ap) != TYPE_ARRAY:
		return false
	return not _land_px((float(ap[1]) + 180.0) * ppd, (90.0 - float(ap[0])) * ppd)


func _is_date(s: String) -> bool:
	var re := RegEx.create_from_string("^(\\d{4})-(\\d{2})-(\\d{2})$")
	var m := re.search(s)
	if m == null:
		return false
	var y := int(m.get_string(1))
	var mo := int(m.get_string(2))
	var d := int(m.get_string(3))
	var days := [31, 29 if (y % 4 == 0 and (y % 100 != 0 or y % 400 == 0)) else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	return mo >= 1 and mo <= 12 and d >= 1 and d <= days[mo - 1]


func _same_pt(a: Variant, b: Variant) -> bool:
	return typeof(a) == TYPE_ARRAY and typeof(b) == TYPE_ARRAY and a.size() == 2 and b.size() == 2 \
		and absf(float(a[0]) - float(b[0])) < 1e-6 and absf(float(a[1]) - float(b[1])) < 1e-6


## Source parts: "좌표: <document>", "1602 상태: <document with a Latin title>", and the 1602-12-31 basis.
func _record_ok(p: Dictionary, e: Dictionary) -> bool:
	var n: Variant = p.get("name_1602")
	if typeof(n) != TYPE_DICTIONARY or str(n.get("en", "")).strip_edges() == "" or str(n.get("ko", "")).strip_edges() == "":
		return false
	if str(e.get("reviewed_by", "")).strip_edges() in ["", M2_DRAFT] or not _is_date(str(e.get("date", ""))) or str(e.get("note", "")).strip_edges() == "":
		return false
	if str(p.get("ruler", "")).strip_edges() == "" or not p.has("controller"):
		return false
	var coord := ""
	var state := ""
	var src := str(p.get("source", ""))
	for part in src.split(" / "):
		if part.begins_with("좌표: "):
			coord = part.substr(4).strip_edges()
		elif part.begins_with("1602 상태: "):
			state = part.substr(9).strip_edges()
	# a document title: a Latin article name or a title in 「」 (Japanese / Chinese / Korean sources). Whether the
	# document really supports the entry is the human review of §11.4, not this check.
	var doc := RegEx.create_from_string("[A-Z][A-Za-z]{2,}|「[^」]{2,}」")
	return doc.search(coord) != null and doc.search(state) != null and src.contains("기준 1602-12-31")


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
