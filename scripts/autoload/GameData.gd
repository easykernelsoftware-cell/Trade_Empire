extends Node
## Static game data (data/*.json), loaded once. Saves, routes and contracts refer to ports by port_id only.
## Display names come from the data ("name": {"en", "ko"}); the Korean ones are registered with Loc under port.<id>.

const PORTS_PATH := "res://data/ports.json"
const FACTIONS_PATH := "res://data/factions.json"

var ports: Array = []   # dictionaries as in ports.json
var factions: Array = []
var _port_by_id: Dictionary = {}
var _faction_by_id: Dictionary = {}


func _ready() -> void:
	ports = _load_list(PORTS_PATH, "ports")
	factions = _load_list(FACTIONS_PATH, "factions")
	for p in ports:
		_port_by_id[str(p["port_id"])] = p
		Loc.add_ko("port." + str(p["port_id"]), str(p["name"]["ko"]))
		Loc.add_ko(str(p["name"]["en"]), str(p["name"]["ko"]))
	for f in factions:
		_faction_by_id[str(f["id"])] = f
		Loc.add_ko(str(f["name"]["en"]), str(f["name"]["ko"]))


func _load_list(path: String, key: String) -> Array:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY or typeof(parsed.get(key)) != TYPE_ARRAY:
		push_error("GameData: cannot read %s" % path)
		return []
	return parsed[key]


func port(id: String) -> Dictionary:
	return _port_by_id.get(id, {})


func faction(id: String) -> Dictionary:
	return _faction_by_id.get(id, {})


## Display name in the current language.
func port_name(id: String) -> String:
	var p := port(id)
	return tr(str(p["name"]["en"])) if not p.is_empty() else id


func faction_name(id: String) -> String:
	var f := faction(id)
	return tr(str(f["name"]["en"])) if not f.is_empty() else id


func port_vec(id: String) -> Vector3:
	var a: Dictionary = port(id).get("anchorage", {"lat": 0.0, "lon": 0.0})
	return GlobeMath.to_vec(float(a["lat"]), float(a["lon"]))
