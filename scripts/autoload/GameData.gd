extends Node
## Static game data (data/*.json), loaded once. Saves, routes and contracts refer to ports by port_id only.
## Display names come from the data ("name": {"en", "ko"}); the Korean ones are registered with Loc under port.<id>.

const PORTS_PATH := "res://data/ports.json"
const FACTIONS_PATH := "res://data/factions.json"
const GOODS_PATH := "res://data/goods.json"
const SHIPS_PATH := "res://data/ships.json"
const ACCESS_VALUES := ["allow", "deny", "permit", "contract"]   # design.md §7.3 (contract = transport contracts only)

var ports: Array = []   # dictionaries as in ports.json
var factions: Array = []
var goods: Array = []
var ships: Array = []
var routes := RouteDb.new()
var errors: Array = []   # data problems found at load (BuildCheck fails on any)
var _port_by_id: Dictionary = {}
var _faction_by_id: Dictionary = {}
var _good_by_id: Dictionary = {}
var _ship_by_id: Dictionary = {}


## Row shapes checked before anything is indexed: key -> "s" string, "n" finite number, "i" whole number, "d" dict,
## "a" array, "name" {"en": s, "ko": s}.
const SCHEMA := {
	"ports": {"port_id": "s", "region": "s", "name": "name", "anchorage": "d", "type": "s", "access": "d", "depth": "s",
		"trades": "a", "produces": "a", "demands": "a"},
	"factions": {"id": "s", "name": "name", "start_port": "s", "effects": "d"},
	"goods": {"id": "s", "name": "name", "base": "n", "decay": "n"},
	"ships": {"id": "s", "name": "name", "cargo": "i", "speed": "n", "hull": "i", "cannons": "i", "crew": "i", "draft": "s",
		"price": "i", "region_speed": "d"},
}
const DRAFTS := ["shallow", "medium", "deep"]


func _ready() -> void:
	var lists := {"ports": _load_list(PORTS_PATH, "ports"), "factions": _load_list(FACTIONS_PATH, "factions"),
		"goods": _load_list(GOODS_PATH, "goods"), "ships": _load_list(SHIPS_PATH, "ships")}
	var shaped := true
	for k in lists:
		for row in lists[k]:
			var why := _shape_error(row, SCHEMA[k])
			if why != "":
				errors.append("%s: %s" % [k, why])
				shaped = false
	if not shaped:   # nothing is published from data that does not even have the right shape
		_report()
		return
	ports = lists["ports"]
	factions = lists["factions"]
	goods = lists["goods"]
	ships = lists["ships"]
	for p in ports:
		_port_by_id[p["port_id"]] = p
	for f in factions:
		_faction_by_id[f["id"]] = f
	for g in goods:
		_good_by_id[g["id"]] = g
	for sh in ships:
		_ship_by_id[sh["id"]] = sh
	if not routes.load_file():
		errors.append("routes.json: " + routes.error)
	_validate()
	for p in ports:
		Loc.add_ko("port." + str(p["port_id"]), str(p["name"]["ko"]))
	for list in [ports, factions, goods, ships]:
		for row in list:
			Loc.add_ko(str(row["name"]["en"]), str(row["name"]["ko"]))
	_report()


func _report() -> void:
	for e in errors:
		push_error("GameData: " + str(e))


static func _is_num(v: Variant) -> bool:
	return (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) and is_finite(float(v))


func _shape_error(row: Variant, spec: Dictionary) -> String:
	if typeof(row) != TYPE_DICTIONARY:
		return "row is not an object"
	for k in spec:
		var v: Variant = row.get(k)
		var ok := false
		match spec[k]:
			"s": ok = typeof(v) == TYPE_STRING and v != ""
			"n": ok = _is_num(v)
			"i": ok = _is_num(v) and float(v) == floorf(float(v))
			"d": ok = typeof(v) == TYPE_DICTIONARY
			"a": ok = typeof(v) == TYPE_ARRAY
			"name": ok = typeof(v) == TYPE_DICTIONARY and typeof(v.get("en")) == TYPE_STRING and typeof(v.get("ko")) == TYPE_STRING
		if not ok:
			return "%s: field %s missing or not %s" % [row.get("id", row.get("port_id", "?")), k, spec[k]]
	return ""


## Cross-reference and range checks (Codex M2 reviews): bad data is reported at load, not mid-trade.
func _validate() -> void:
	for pair in [[ports, "port_id", "port"], [factions, "id", "faction"], [goods, "id", "good"], [ships, "id", "ship"]]:
		var seen := {}
		for item in pair[0]:
			if seen.has(item[pair[1]]):
				errors.append("%s id '%s' duplicated" % [pair[2], item[pair[1]]])
			seen[item[pair[1]]] = true
	for p in ports:
		_validate_port(p)
	for f in factions:
		_validate_faction(f)
	for g in goods:
		if float(g["base"]) < 10.0 or float(g["base"]) > 400.0 or float(g["decay"]) < 0.0 or float(g["decay"]) > 0.05:
			errors.append("good %s: base must be 10..400 G, decay 0..0.05 per day" % g["id"])
	for sh in ships:
		var bad: bool = int(sh["cargo"]) <= 0 or float(sh["speed"]) <= 0.0 or int(sh["crew"]) <= 0 or int(sh["price"]) < 0 \
			or not sh["draft"] in DRAFTS
		for r in sh["region_speed"]:
			bad = bad or not _is_num(sh["region_speed"][r]) or float(sh["region_speed"][r]) < 0.5 or float(sh["region_speed"][r]) > 2.0
		if bad:
			errors.append("ship %s: cargo, speed, crew > 0, price >= 0, known draft, region speed 0.5..2" % sh["id"])
	var s: Dictionary = Settings.data["economy"]
	for k in ["premiumBp", "premiumMinBp", "postCutBp"]:
		if not _is_num(s.get(k)) or float(s[k]) != floorf(float(s[k])) or int(s[k]) < 0 or int(s[k]) > PriceCalc.MAX_PREMIUM_BP:
			errors.append("settings economy.%s must be a whole number of basis points 0..%d" % [k, PriceCalc.MAX_PREMIUM_BP])


func _validate_faction(f: Dictionary) -> void:
	if port(str(f["start_port"])).is_empty():
		errors.append("faction %s: unknown start port" % f["id"])
	var cut: Variant = f["effects"].get("premium_cut", {})
	if typeof(cut) != TYPE_DICTIONARY or typeof(cut.get("goods", [])) != TYPE_ARRAY or not _is_num(cut.get("bp", 0)) \
			or int(cut.get("bp", 0)) < 0 or int(cut.get("bp", 0)) > 1000:
		errors.append("faction %s: premium_cut needs goods [] and bp 0..1000" % f["id"])
	else:
		for g in cut.get("goods", []):
			if good(str(g)).is_empty():
				errors.append("faction %s: unknown good %s" % [f["id"], g])
	var sp: Variant = f["effects"].get("speed", {})
	if typeof(sp) != TYPE_DICTIONARY or (not sp.is_empty() and (typeof(sp.get("region")) != TYPE_STRING
			or not _is_num(sp.get("mult")) or float(sp["mult"]) < 0.5 or float(sp["mult"]) > 2.0)):
		errors.append("faction %s: speed effect needs region and mult 0.5..2" % f["id"])
	for p in ports:
		if not p["access"].has(f["id"]):
			errors.append("port %s: no access rule for faction %s" % [p["port_id"], f["id"]])
	_validate_tutorial_cargo(f)


## Optional tutorial cargo of the first round trip (design.md §7.2, §8.1): {"out": {good: qty}, "back": {good: qty}};
## "out" is bought at first_route[0] and sold at first_route[1], "back" the other way.
func _validate_tutorial_cargo(f: Dictionary) -> void:
	if not f.has("tutorial_cargo"):
		return
	var tc: Variant = f["tutorial_cargo"]
	var fr: Variant = f.get("first_route", [])
	if typeof(tc) != TYPE_DICTIONARY or typeof(fr) != TYPE_ARRAY or fr.size() != 2:
		errors.append("faction %s: tutorial_cargo needs a dictionary and a two-port first_route" % f["id"])
		return
	for k in tc:
		if not k in ["out", "back"]:
			errors.append("faction %s: tutorial_cargo has an unknown key '%s' (out, back)" % [f["id"], k])
	var hold := int(ship("sloop").get("cargo", 0))   # the start ship carries the tutorial cargo
	for leg in [["out", 0, 1], ["back", 1, 0]]:
		var cargo: Variant = tc.get(leg[0], {})
		if typeof(cargo) != TYPE_DICTIONARY:
			errors.append("faction %s: tutorial_cargo.%s must be {good: qty}" % [f["id"], leg[0]])
			continue
		for g in cargo:
			var q: Variant = cargo[g]
			if not _is_num(q) or float(q) != floorf(float(q)) or int(q) <= 0 \
					or market(str(fr[leg[1]]), str(g)).is_empty() or market(str(fr[leg[2]]), str(g)).is_empty():
				errors.append("faction %s: tutorial_cargo.%s %s must be a whole qty > 0 of a good both ports trade" % [f["id"], leg[0], g])
				continue
			if int(q) > int(market(str(fr[leg[1]]), str(g))["target"]):
				errors.append("faction %s: tutorial_cargo.%s %s exceeds the target stock at %s" % [f["id"], leg[0], g, fr[leg[1]]])
		var units := 0
		for g in cargo:
			units += int(cargo[g]) if _is_num(cargo[g]) else 0
		if units > hold:
			errors.append("faction %s: tutorial_cargo.%s is %d units, more than the sloop's %d" % [f["id"], leg[0], units, hold])


## Port factor roles (design.md §5.1): producer 0.60-0.70, ordinary or re-export 1.00, demand 1.20-1.58.
func _validate_port(p: Dictionary) -> void:
	var id := str(p["port_id"])
	var a: Dictionary = p["anchorage"]
	if not _is_num(a.get("lat")) or not _is_num(a.get("lon")) or absf(float(a["lat"])) > 90.0 or absf(float(a["lon"])) > 180.0:
		errors.append("port %s: bad anchorage" % id)
	if not p["depth"] in DRAFTS or not str(p["type"]) in ["market", "supply", "inactive"]:
		errors.append("port %s: bad depth or type" % id)
	for f in p["access"]:
		if faction(str(f)).is_empty() or not p["access"][f] in ACCESS_VALUES:
			errors.append("port %s: bad access %s=%s" % [id, f, p["access"][f]])
	var m: Variant = p.get("market", {})
	var trades: Array = p["trades"]
	var uniq := {}
	for g in trades:
		uniq[g] = true
	if typeof(m) != TYPE_DICTIONARY or uniq.size() != trades.size() or m.size() != trades.size():
		errors.append("port %s: trades must be unique and match the market keys exactly" % id)
		return
	for g in trades:
		if good(str(g)).is_empty() or not m.has(g):
			errors.append("port %s: traded good %s has no good data or market entry" % [id, g])
	var reexport: Array = p.get("reexport", [])
	for g in m:
		var e: Variant = m[g]
		if typeof(e) != TYPE_DICTIONARY or not _is_num(e.get("factor")) or not _is_num(e.get("target")):
			errors.append("port %s %s: market entry needs factor and target" % [id, g])
			continue
		var f := float(e["factor"])
		var role_ok := (f >= 0.60 and f <= 0.70) or is_equal_approx(f, 1.0) or (f >= 1.20 and f <= 1.58)
		if not role_ok or float(e["target"]) < 20.0 or float(e["target"]) > 10000.0:
			errors.append("port %s %s: factor must be 0.60-0.70, 1.00 or 1.20-1.58, target 20..10000" % [id, g])
		if (g in p["produces"]) != (f <= 0.70) or (g in p["demands"]) != (f >= 1.20):
			errors.append("port %s %s: produces / demands lists disagree with the factor" % [id, g])
		if g in reexport and not is_equal_approx(f, 1.0):
			errors.append("port %s: re-export %s must have factor 1.00" % [id, g])
	for g in p["produces"] + p["demands"] + reexport:
		if not g in trades:
			errors.append("port %s: %s listed but not traded" % [id, g])
	if not m.is_empty() and not (_is_num(p.get("half_life_days")) and float(p["half_life_days"]) > 0.0
			and _is_num(p.get("daily_var")) and float(p["daily_var"]) >= 0.05 and float(p["daily_var"]) <= 0.08):
		errors.append("port %s: half_life_days > 0 and daily_var 0.05..0.08 needed" % id)


func _load_list(path: String, key: String) -> Array:
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path)) != OK or typeof(parser.data) != TYPE_DICTIONARY \
			or typeof(parser.data.get(key)) != TYPE_ARRAY or parser.data[key].is_empty():
		errors.append("cannot read %s (needs a non-empty \"%s\" list)" % [path, key])
		return []
	return parser.data[key]


func port(id: String) -> Dictionary:
	return _port_by_id.get(id, {})


func playable_factions(stage_name: String = Release.STAGE) -> Array:
	if stage_name == "slice":
		return factions.filter(func(row: Dictionary) -> bool: return row["id"] in ["ming", "joseon", "japan"])
	return factions


func faction(id: String) -> Dictionary:
	return _faction_by_id.get(id, {})


func good(id: String) -> Dictionary:
	return _good_by_id.get(id, {})


func ship(id: String) -> Dictionary:
	return _ship_by_id.get(id, {})


## {"factor", "target"} of a good at a port, or {} when the port does not trade it.
func market(port_id: String, good_id: String) -> Dictionary:
	return port(port_id).get("market", {}).get(good_id, {})


## Basic game (design.md v0.19 §0.1.1): a port sells what it produces or re-exports...
func port_sells(port_id: String, good_id: String) -> bool:
	var p := port(port_id)
	return not market(port_id, good_id).is_empty() and (good_id in p.get("produces", []) or good_id in p.get("reexport", []))


## ...and buys every other good it trades (its demands and neutral re-export goods at factor 1.0).
func port_buys(port_id: String, good_id: String) -> bool:
	return not market(port_id, good_id).is_empty() and not port_sells(port_id, good_id)


## Goods of `port_id` in its listed order: what it sells (`sells` true) or what it buys.
func port_goods(port_id: String, sells: bool) -> Array:
	return port(port_id).get("trades", []).filter(func(g: String) -> bool: return port_sells(port_id, g) == sells)


func ship_name(id: String) -> String:
	var sh := ship(id)
	return tr(str(sh["name"]["en"])) if not sh.is_empty() else id


func good_name(id: String) -> String:
	var g := good(id)
	return tr(str(g["name"]["en"])) if not g.is_empty() else id


## Display name in the current language.
func port_name(id: String) -> String:
	var p := port(id)
	return tr(str(p["name"]["en"])) if not p.is_empty() else id


## Name with the 1602 port of call where that differs from the modern city (design.md §6.2): "Kolkata (Hugli)".
func port_label(id: String) -> String:
	var p := port(id)
	if p.is_empty() or nearby_city(id) == "":
		return port_name(id)
	var lang := "ko" if TranslationServer.get_locale().begins_with("ko") else "en"
	return "%s (%s)" % [port_name(id), str(p["name_1602"][lang])]


## The modern place of the 1602 port of call when it differs from the city (design.md §6.2), in the UI language;
## "" when it does not. ports.json: {"en", "ko"} (or a plain string, read for both languages).
func nearby_city(id: String) -> String:
	var v: Variant = port(id).get("nearby_city")
	if typeof(v) == TYPE_STRING:
		return str(v)
	if typeof(v) == TYPE_DICTIONARY:
		return str(v.get("ko" if TranslationServer.get_locale().begins_with("ko") else "en", v.get("en", "")))
	return ""


func faction_name(id: String) -> String:
	var f := faction(id)
	return tr(str(f["name"]["en"])) if not f.is_empty() else id


func port_vec(id: String) -> Vector3:
	var a: Dictionary = port(id).get("anchorage", {"lat": 0.0, "lon": 0.0})
	return GlobeMath.to_vec(float(a["lat"]), float(a["lon"]))
