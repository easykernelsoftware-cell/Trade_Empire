class_name Voyage
extends RefCounted
## Sailing time and voyage cost (design.md §4.1, §9.3). Everything is computed once at departure and stored in the
## voyage record, so online and offline arrivals are identical.
##
## time (s)  = max(minVoyageSec, portFixedSec + 0.55 * nm^0.75 / effective speed)
## effective speed = fleet speed * wind/current correction (M2: 1.0 on every segment)
## fleet speed = slowest ship of ship speed * its region bonus * faction region bonus * (1 - loadSlowdown * load)
##   region bonuses apply when both ports lie in that region; bonuses multiply. Load = fleet cargo / fleet capacity
##   (cargo is shared by the fleet's ships in proportion to their holds).
## Upgrades (M3-2): `ups` is the fleet's "upgrades" (Upgrades.gd); hold levels raise each ship's hold, sail levels its speed.
## cost (cents) = ceil((crew * crewWagePerDay + ships * suppliesPerDay) * sea days * 100), sea days = time / daySeconds


static func capacity(ship_ids: Array, ups: Array = []) -> int:
	var c := 0
	var f := {"upgrades": ups}
	for i in ship_ids.size():
		c += Upgrades.ship_cargo(str(ship_ids[i]), Upgrades.level(f, i, "hold"))
	return c


static func route_region(from_id: String, to_id: String) -> String:
	var a := str(GameData.port(from_id).get("region", ""))
	return a if a != "" and a == str(GameData.port(to_id).get("region", "")) else ""


static func fleet_speed(ship_ids: Array, cargo_units: int, faction_id: String, from_id: String, to_id: String,
		ups: Array = []) -> float:
	var region := route_region(from_id, to_id)
	var cap := capacity(ship_ids, ups)
	var load := clampf(float(cargo_units) / float(cap), 0.0, 1.0) if cap > 0 else 0.0
	var fx: Dictionary = GameData.faction(faction_id).get("effects", {}).get("speed", {})
	var fmult := float(fx.get("mult", 1.0)) if region != "" and str(fx.get("region", "")) == region else 1.0
	var best := INF
	var f := {"upgrades": ups}
	for i in ship_ids.size():
		var sh := GameData.ship(str(ship_ids[i]))
		var v := float(sh.get("speed", 0.0)) * Upgrades.mult("sail", Upgrades.level(f, i, "sail")) \
			* float(sh.get("region_speed", {}).get(region, 1.0)) * fmult
		best = minf(best, v * (1.0 - Settings.f("economy", "loadSlowdown") * load))
	return best if best < INF else 0.0


static func sail_seconds(nm: float, speed: float) -> float:
	return maxf(Settings.f("economy", "minVoyageSec"), Settings.f("economy", "portFixedSec") + 0.55 * pow(nm, 0.75) / speed)


static func cost_cents(ship_ids: Array, sea_days: float) -> int:
	var crew := 0
	for s in ship_ids:
		crew += int(GameData.ship(str(s)).get("crew", 0))
	var per_day := float(crew) * Settings.f("economy", "crewWagePerDay") + float(ship_ids.size()) * Settings.f("economy", "suppliesPerDay")
	return int(ceil(snappedf(per_day * sea_days * 100.0, 0.000001)))


static func route_cost(ship_ids: Array, days: float, faction: String, origin: String, destination: String) -> int:
	var cost := cost_cents(ship_ids, days)
	if route_region(origin, destination) == "indian_ocean" and faction == "portugal":
		return (cost * 85 + 99) / 100
	return cost
