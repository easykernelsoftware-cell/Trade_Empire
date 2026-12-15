class_name RouteDb
extends RefCounted
## Baked sea routes (data/baked/routes.json, tools/bake_routes.py). Lookup only at runtime (design.md §3.1, §12.4):
## which ports a fleet may actually enter is decided elsewhere (AccessRules), never baked in here.

const PATH := "res://data/baked/routes.json"
const VERSION := 1

var routes: Dictionary = {}   # "from>to" -> {"nm": float, "points": [[lat, lon], ...], "reviewed": [segment index]}
var ok := false
var error := ""
var meta: Dictionary = {}   # everything in the file but the routes (mask hash, resolution, bake date)


## Loads and validates the whole file; nothing is published unless every record is well formed. Returns false (and
## leaves the database empty) on any problem; `error` says what.
func load_file(path: String = PATH) -> bool:
	routes = {}
	ok = false
	error = ""
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path)) != OK or typeof(parser.data) != TYPE_DICTIONARY:
		error = "cannot read %s" % path
		return false
	var d: Dictionary = parser.data
	if not _is_num(d.get("version")) or int(d["version"]) != VERSION or typeof(d.get("routes")) != TYPE_DICTIONARY:
		error = "%s: version %s, expected %d" % [path, d.get("version"), VERSION]
		return false
	var out := {}
	for k in d["routes"]:
		var why := _bad_record(k, d["routes"][k])
		if why != "":
			error = "%s: route %s %s" % [path, k, why]
			return false
		var r: Dictionary = d["routes"][k]
		var rev: Array = []
		for i in r["reviewed"]:
			rev.append(int(i))
		out[k] = {"nm": float(r["nm"]), "points": r["points"], "reviewed": rev}
	routes = out
	meta = d.duplicate()
	meta.erase("routes")
	ok = true
	return true


func _bad_record(k: Variant, r: Variant) -> String:
	if typeof(k) != TYPE_STRING or k.split(">").size() != 2 or k.split(">")[0] == "" or k.split(">")[1] == "":
		return "key is not from>to"
	if typeof(r) != TYPE_DICTIONARY or not _is_num(r.get("nm")) or float(r["nm"]) <= 0.0:
		return "has no positive nm"
	var pts: Variant = r.get("points")
	if typeof(pts) != TYPE_ARRAY or pts.size() < 2:
		return "needs 2+ points"
	for q in pts:
		if typeof(q) != TYPE_ARRAY or q.size() != 2 or not _is_num(q[0]) or not _is_num(q[1]) \
				or absf(float(q[0])) > 90.0 or absf(float(q[1])) > 180.0:
			return "has a bad point"
	var rev: Variant = r.get("reviewed")
	if typeof(rev) != TYPE_ARRAY:
		return "has no reviewed list"
	var seen := {}
	for i in rev:
		if not _is_num(i) or float(i) != floorf(float(i)) or int(i) < 0 or int(i) >= pts.size() - 1 or seen.has(int(i)):
			return "has a bad reviewed index"
		seen[int(i)] = true
	return ""


static func _is_num(v: Variant) -> bool:
	return (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) and is_finite(float(v))


static func key(from_id: String, to_id: String) -> String:
	return "%s>%s" % [from_id, to_id]


func has_route(from_id: String, to_id: String) -> bool:
	return routes.has(key(from_id, to_id))


## Length in nautical miles, or -1 when there is no route.
func distance_nm(from_id: String, to_id: String) -> float:
	var r: Dictionary = routes.get(key(from_id, to_id), {})
	return float(r["nm"]) if not r.is_empty() else -1.0


## Way points as [lat, lon] (first = from anchorage, last = to anchorage); empty when there is no route.
func points(from_id: String, to_id: String) -> Array:
	var r: Dictionary = routes.get(key(from_id, to_id), {})
	return r.get("points", [])
