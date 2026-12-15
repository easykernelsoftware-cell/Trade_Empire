class_name Upgrades
extends RefCounted
## Ship upgrades (design.md §9.2, slice §11.1): every ship has hull / sail / hold / cannon levels 0..maxLevel, bought
## with gold in a port where its fleet is docked. Stored per fleet as "upgrades": one {kind: level} per ship, in the
## order of "ships"; missing entries and kinds are level 0 (saves from before M3-2 have none). Crew quarters and the
## captain's cabin wait for boarding and events (M5).
##
## effect: hull, sail (speed), hold (cargo, floored per ship) and cannon (firepower) each x (1 + effect * level)
## price (cents) of the next level = ship price * costPctPerLevel % * next level


const KINDS := ["hull", "sail", "hold", "cannon"]
const LOAD_MAX_LEVEL := 5   # loading limit (design.md §9.2: five levels), fixed so a save never depends on the settings


static func level(f: Dictionary, ship_index: int, kind: String) -> int:
	var ups: Array = f.get("upgrades", [])
	if ship_index < 0 or ship_index >= ups.size() or typeof(ups[ship_index]) != TYPE_DICTIONARY:
		return 0
	return int(ups[ship_index].get(kind, 0))


## Highest level that can be bought: the setting, never above what a save may hold (LOAD_MAX_LEVEL).
static func max_level() -> int:
	return clampi(Settings.i("upgrade", "maxLevel"), 0, LOAD_MAX_LEVEL)


static func mult(kind: String, lv: int) -> float:
	return 1.0 + float(Settings.data["upgrade"]["effect"][kind]) * float(lv)


## Hull (durability) and firepower of one ship of fleet `f` with its levels; automatic combat (M3-4) reads these.
static func ship_hull(f: Dictionary, ship_index: int) -> float:
	return float(GameData.ship(str(f["ships"][ship_index])).get("hull", 0)) * mult("hull", level(f, ship_index, "hull"))


static func ship_firepower(f: Dictionary, ship_index: int) -> float:
	return float(GameData.ship(str(f["ships"][ship_index])).get("cannons", 0)) * mult("cannon", level(f, ship_index, "cannon"))


## Hold of one ship with its hold level (whole units).
static func ship_cargo(ship_id: String, hold_level: int) -> int:
	return int(floor(float(GameData.ship(ship_id).get("cargo", 0)) * mult("hold", hold_level) + 0.000001))


static func price(ship_id: String, next_level: int) -> int:
	return int(GameData.ship(ship_id).get("price", 0)) * Settings.i("upgrade", "costPctPerLevel") * next_level


## What upgrading `kind` of ship `ship_index` in fleet `fleet_id` would do: {"ok", "reason", "price", "level"} where
## "level" is the level after it. Reasons: no_fleet_here (not docked), bad_ship, bad_kind, max_level, no_gold.
static func plan(w: World, gold: int, fleet_id: int, ship_index: int, kind: String) -> Dictionary:
	var out := {"ok": false, "reason": "", "price": 0, "level": 0}
	var f := w.fleet(fleet_id)
	if f.is_empty() or str(f["state"]) != "docked":
		out["reason"] = "no_fleet_here"
		return out
	if ship_index < 0 or ship_index >= f["ships"].size():
		out["reason"] = "bad_ship"
		return out
	if not kind in KINDS:
		out["reason"] = "bad_kind"
		return out
	var lv := level(f, ship_index, kind)
	if lv >= max_level():
		out.merge({"reason": "max_level", "level": lv}, true)
		return out
	out["level"] = lv + 1
	out["price"] = price(str(f["ships"][ship_index]), lv + 1)
	out["reason"] = "" if gold >= int(out["price"]) else "no_gold"
	out["ok"] = out["reason"] == ""
	return out


## plan() and, when ok, the new level; the caller takes "price" from the gold in the same save.
static func apply(w: World, gold: int, fleet_id: int, ship_index: int, kind: String) -> Dictionary:
	var p := plan(w, gold, fleet_id, ship_index, kind)
	if not p["ok"]:
		return p
	var f := w.fleet(fleet_id)
	if typeof(f.get("upgrades")) != TYPE_ARRAY:
		f["upgrades"] = []
	var ups: Array = f["upgrades"]
	while ups.size() <= ship_index:
		ups.append({})
	ups[ship_index][kind] = int(p["level"])
	return p


## "" when a saved "upgrades" value (absent = none) fits its fleet's ships.
static func bad(f: Dictionary) -> String:
	if not f.has("upgrades"):
		return ""
	var ups: Variant = f["upgrades"]
	if typeof(ups) != TYPE_ARRAY or ups.size() > f["ships"].size():
		return "bad upgrades"
	for u in ups:
		if typeof(u) != TYPE_DICTIONARY:
			return "bad upgrades"
		for k in u:
			var v: Variant = u[k]
			if typeof(k) != TYPE_STRING or not str(k) in KINDS or not (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) or float(v) != floorf(float(v)) \
					or float(v) < 0.0 or float(v) > float(LOAD_MAX_LEVEL):
				return "bad upgrade level"
	return ""
