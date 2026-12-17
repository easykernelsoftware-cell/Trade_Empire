class_name Shipyard
extends RefCounted
## Buying ships (design.md §9.1, §9.3; slice §11.1). A ship is bought at a port where one of the player's fleets is
## docked. In the basic game every purchase creates an independent fleet up to World.MAX_FLEETS.
## In other modes, below fleet.maxFleets it becomes a new fleet in that port (it sails its own
## route: on one route the markets cannot fill a second hold, design.md §5.4 M3); with every fleet taken it joins the
## fleet docked there (`prefer` first), up to fleet.maxShipsPerFleet ships. Plain rules on a World, like Trade: the
## caller pays the gold in the same save.

## Ship ids the shipyards sell (settings fleet.shipyard, only ships that exist).
static func catalog() -> Array:
	var out := []
	for s in Settings.data.get("fleet", {}).get("shipyard", []):
		if not GameData.ship(str(s)).is_empty():
			out.append(str(s))
	return out


static func price_cents(ship_id: String) -> int:
	return int(GameData.ship(ship_id).get("price", 0)) * 100


## What buying `ship_id` at `port_id` would do, without changing anything: {"ok", "reason", "price" (cents), "fleet"
## (the fleet it joins, 0 = a new fleet)}. Reasons: not_for_sale, no_fleet_here, the AccessRules entry reasons (a port
## the new ship may not enter), fleet_full, no_gold.
static func plan(w: World, faction_id: String, gold: int, port_id: String, ship_id: String, prefer: int = 0,
		stage_name: String = Release.STAGE) -> Dictionary:
	var out := {"ok": false, "reason": "", "price": price_cents(ship_id), "fleet": 0}
	if not ship_id in catalog():
		out["reason"] = "not_for_sale"
		return out
	if stage_name != "slice" and SaveData.level < int({"sloop": 1, "caravel": 3, "junk": 5}.get(ship_id, 99)):
		out["reason"] = "locked_ship"
		return out
	var here := docked_fleets(w, port_id)
	if here.is_empty() and not Release.BASIC_GAME:   # the basic game sells anywhere; the ship appears at the home port
		out["reason"] = "no_fleet_here"
		return out
	var block := "" if Release.BASIC_GAME else AccessRules.entry_block(faction_id, port_id, [ship_id])
	if block != "":
		out["reason"] = block
		return out
	if Release.BASIC_GAME and w.fleets.size() >= World.MAX_FLEETS:
		out["reason"] = "ship_limit"
		return out
	if not Release.BASIC_GAME and w.fleets.size() >= Settings.i("fleet", "maxFleets"):
		if prefer in here:
			here.erase(prefer)
			here.push_front(prefer)
		var join := 0
		for id in here:
			if w.fleet(id)["ships"].size() < Settings.i("fleet", "maxShipsPerFleet"):
				join = id
				break
		if join == 0:
			out["reason"] = "fleet_full"
			return out
		out["fleet"] = join
	if gold < int(out["price"]):
		out["reason"] = "no_gold"
		return out
	out["ok"] = true
	return out


## Buys it: plan() and, when ok, the new fleet or the joined fleet. Returns the plan with "fleet" = the fleet that now
## has the ship; the caller takes "price" from the gold in the same save.
static func buy(w: World, faction_id: String, gold: int, port_id: String, ship_id: String, prefer: int = 0) -> Dictionary:
	var p := plan(w, faction_id, gold, port_id, ship_id, prefer)
	if not p["ok"]:
		return p
	if int(p["fleet"]) == 0:
		p["fleet"] = w.add_fleet(port_id, [ship_id])
	else:
		w.fleet(int(p["fleet"]))["ships"].append(ship_id)
	return p


## Ids of the player's fleets docked at `port_id`, lowest first.
static func docked_fleets(w: World, port_id: String) -> Array:
	var out := []
	for f in w.fleets:
		if str(f["state"]) == "docked" and str(f["port"]) == port_id:
			out.append(int(f["id"]))
	out.sort()
	return out
