class_name World
extends RefCounted
## The whole simulated game world that is saved: game clock, markets, fleets, voyages, port closures and the
## settlement ledger. Plain data + rules, no nodes: the game (GameState), the checks and tools/econ_sim.gd all run
## the same code. Gold lives in SaveData; operations here take the gold available and return what they cost.
##
## Time (design.md §4.2-4.4): game_seconds advances only by foreground frame time in the game.
## One game day = daySeconds; day n = floor(game_seconds / daySeconds).
##
## Settlement (design.md §4.3-4.4): every arrival has a settlement id ("arr:<voyage id>"). It is applied only when the
## id is not in `ledger`, and the id goes into the ledger in the same change, so a world restored from any saved
## snapshot settles each voyage of that snapshot's timeline exactly once. Events inside one advance() run in game-time
## order; at the same time a closure ending comes before an arrival, and fleets go by id.

const LEDGER_MAX := 512   # ids are monotonic and settled voyages are marked, so old ids can drop out
const STATES := ["docked", "sailing", "waiting", "engaged"]
## Loading limits (design.md §9.3 final game: 5 fleets of 5 ships). Fixed, not the settings: a save stays loadable
## when a release stage allows fewer (Shipyard enforces fleet.maxFleets / maxShipsPerFleet when buying).
const MAX_FLEETS := 5
const MAX_SHIPS_PER_FLEET := 5

var game_seconds: float = 0.0
var first_round_trip := false
var first_trip_port := ""
var _legacy_clock_unix := 0   # carried through v3 saves for cloud comparisons
var market := Market.new()
var fleets: Array = []   # {"id", "ships": [ship id], "port", "state": docked|sailing|waiting, "cargo": [lot], "voyage": {}|record}
var closures: Array = []   # {"port", "start", "end"} in game seconds (M5 events; M2: tests only)
var ledger: Array = []   # processed settlement ids, oldest first
var inbox: Array = []   # settled events the player has not seen yet (game notifications, §4.3)
var next_id: int = 1
var next_fleet_id: int = 2
var contracts: Array = []   # transport contracts, open offers and accepted ones (Contracts.gd)
var prizes: Array = []   # captured ships awaiting registration or sale
var progression := Experience.initial()
var cartaz_expires := 0.0
var pirates := true   # not saved: tools/econ (EconSim) measures the trade economy without encounters
var gold_due: int = 0   # cents won at arrivals (pirate bounties, M3) not yet moved to SaveData.gold: take_gold_due()
                        # in the same save as the settlement


func _init() -> void:
	market.reset()


static func day_seconds() -> float:
	return Settings.f("clock", "daySeconds")


func day() -> int:
	return int(floor(game_seconds / day_seconds()))


## A new game: one fleet of `ships` at `port_id`, markets at target, at game time zero.
func start(port_id: String, ships: Array) -> void:
	from_dict({})
	fleets = [{"id": 1, "ships": ships.duplicate(), "port": port_id, "state": "docked", "cargo": [], "voyage": {}}]
	next_id = 2
	progression["visited"][port_id] = true


## A new fleet of `ships` docked at `port_id` (a ship bought in port, design.md §9.3). Returns its id (ids never reused
## while the world holds them: one more than the largest).
func add_fleet(port_id: String, ships: Array) -> int:
	var id := next_fleet_id
	for f in fleets:
		id = maxi(id, int(f["id"]) + 1)
	next_fleet_id = id + 1
	fleets.append({"id": id, "ships": ships.duplicate(), "port": port_id, "state": "docked", "cargo": [], "voyage": {}})
	return id


## Gold won at arrivals since the last call; the caller adds it to the gold in the same save.
func take_gold_due() -> int:
	var g := gold_due
	gold_due = 0
	return g


func fleet(id: int) -> Dictionary:
	for f in fleets:
		if int(f["id"]) == id:
			return f
	return {}


func is_closed(port_id: String, at: float) -> bool:
	for c in closures:
		if str(c["port"]) == port_id and float(c["start"]) <= at and at < float(c["end"]):
			return true
	return false


func cargo_units(f: Dictionary) -> int:
	var n := 0
	for lot in f["cargo"]:
		n += int(lot["qty"])
	return n


# ---- time ----

## Advances game time, settling events in order and recovering stock for each day boundary passed.
func advance(seconds: float, faction_id: String = "") -> int:
	if not (seconds > 0.0) or not is_finite(seconds):
		return 0
	var before := day()
	var t_end := game_seconds + seconds
	for ev in _events_until(t_end):
		_process_event(ev, faction_id)
	game_seconds = t_end
	var n := day() - before
	StockRecovery.apply(market, n)
	return n


## Events up to t_end, sorted: (time, closure end before arrival, fleet id).
func _events_until(t_end: float) -> Array:
	var evs: Array = []
	for c in closures:
		if float(c["end"]) > game_seconds and float(c["end"]) <= t_end:
			evs.append({"t": float(c["end"]), "kind": 0, "id": 0, "port": str(c["port"])})
	for f in fleets:
		var v: Dictionary = f["voyage"]
		if f["state"] != "sailing" or v.is_empty():
			continue
		if float(v.get("battle_at", INF)) <= t_end:
			evs.append({"t": float(v["battle_at"]), "kind": 1, "id": int(f["id"])})
		elif float(v["eta"]) <= t_end:
			evs.append({"t": float(v["eta"]), "kind": 2, "id": int(f["id"])})
	evs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["t"] != b["t"]:
			return a["t"] < b["t"]
		if a["kind"] != b["kind"]:
			return a["kind"] < b["kind"]
		return a["id"] < b["id"])
	return evs


func _process_event(ev: Dictionary, faction_id: String) -> void:
	if int(ev["kind"]) == 0:
		var ordered := fleets.duplicate()
		ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
		for f in ordered:
			if str(f["state"]) == "waiting" and str(f["port"]) == str(ev["port"]) and not is_closed(str(ev["port"]), float(ev["t"])):
				if AccessRules.entry_block(faction_id, str(f["port"]), f["ships"]) != "":   # e.g. its sea closed meanwhile
					f["port"] = _enterable_or_stay(str(f["port"]), faction_id, f["ships"])
					if is_closed(str(f["port"]), float(ev["t"])) or AccessRules.entry_block(faction_id, str(f["port"]), f["ships"]) != "":
						continue   # still outside: no docking, no delivery
				f["state"] = "docked"
				Experience.visit(self, f["port"])
				_record_first_trip(f, faction_id)
				var paid := _deliver(f)
				inbox.append({"kind": "docked", "fleet": int(f["id"]), "port": str(f["port"]), "t": float(ev["t"]),
					"contract_paid": paid})
				Contracts.refresh(self, faction_id)
	elif int(ev["kind"]) == 1:
		var f := fleet(int(ev["id"]))
		f["state"] = "engaged"
		f["voyage"]["battle"] = NavalBattle.start(f, f["voyage"])
	else:
		_settle_arrival(fleet(int(ev["id"])), float(ev["t"]), faction_id)


## §4.3 per fleet: 1. encounter result fixed at departure, 2. actual destination (lost -> nearest enterable port),
## 3. entry check at that time, 4. docked, or waiting at sea while the port is closed.
func _settle_arrival(f: Dictionary, at: float, faction_id: String) -> void:
	var v: Dictionary = f["voyage"]
	var sid := "arr:%d" % int(v["id"])
	if sid in ledger:
		f["state"] = "docked" if not is_closed(str(f["port"]), at) else "waiting"   # already settled in this timeline
		v["state"] = "settled"
		return
	var dest := str(v["to"])
	var enc: Dictionary = v.get("encounter", {})
	var lost := bool(enc.get("lost", false))
	var taken := _take_cargo(f, int(enc.get("cargo_bp", 0)))
	Contracts.drop_empty(self, f)   # a contract whose cargo the pirates took ends now (docked or not)
	gold_due += int(enc.get("bounty", 0))
	if enc.get("result") == "won":
		progression["due"] += Experience.WIN_XP
	var prize: String = v.get("prize", "")
	if prize != "":
		prizes.append({"id": int(v["id"]), "ship": prize})
	if lost or AccessRules.entry_block(faction_id, dest, f["ships"]) != "":
		dest = _enterable_or_stay(dest, faction_id, f["ships"])
	for lot in f["cargo"]:
		lot["sea_days"] = float(lot.get("sea_days", 0.0)) + float(v["days"])
	if v.has("battle_delay") and enc.get("result") == "won":
		_add_battle_loot(f, dest)
	f["port"] = dest
	# no enterable port at all (cannot happen with shipped data): wait outside, never dock or deliver where refused
	var refused := AccessRules.entry_block(faction_id, dest, f["ships"]) != ""
	f["state"] = "waiting" if refused or is_closed(dest, at) else "docked"
	if f["state"] == "docked":
		Experience.visit(self, f["port"])
		_record_first_trip(f, faction_id)
	v["state"] = "settled"
	v["arrived_port"] = dest
	v["settle_id"] = sid
	var paid := _deliver(f) if f["state"] == "docked" else 0   # a fleet waiting outside a closed port delivers on docking
	ledger.append(sid)
	while ledger.size() > LEDGER_MAX:
		ledger.pop_front()
	inbox.append({"kind": "arrival", "fleet": int(f["id"]), "voyage": int(v["id"]), "port": dest, "to": str(v["to"]),
		"t": at, "lost": lost, "waiting": f["state"] == "waiting", "combat": str(enc.get("result", "none")),
		"bounty": int(enc.get("bounty", 0)), "taken": taken, "contract_paid": paid,
		"auto_route": bool(v.get("auto_route", false)), "prize": prize, "opponent": v.get("opponent", "pirate")})
	Contracts.refresh(self, faction_id)


func _record_first_trip(f: Dictionary, faction_id: String) -> void:
	if first_round_trip or int(f["id"]) != 1 or f["voyage"].is_empty():
		return
	var home := str(GameData.faction(faction_id).get("start_port", ""))
	var voyage: Dictionary = f["voyage"]
	if home == "" or f["port"] != voyage["to"]:
		return
	if voyage["from"] == home and f["port"] != home:
		first_trip_port = f["port"]
	elif f["port"] == home and first_trip_port == voyage["from"]:
		first_round_trip = true


func _add_battle_loot(f: Dictionary, port: String) -> void:
	var goods: Array = GameData.port(port).get("trades", [])
	var room := Voyage.capacity(f["ships"], f.get("upgrades", [])) - cargo_units(f)
	if not goods.is_empty() and room > 0:
		f["cargo"].append({"good": goods[0], "port": port, "day": day(), "qty": mini(3, room), "cost": 0, "sea_days": 0.0})


## Contracts delivered by a fleet that just docked: cents added to gold_due.
func _deliver(f: Dictionary) -> int:
	var paid := 0
	for d in Contracts.settle(self, f, str(f["port"])):
		paid += int(d["paid"])
		if int(d["delivered"]) == int(d["qty"]):
			progression["due"] += Experience.CONTRACT_XP
	return paid


## Pirates take `bp` basis points of every lot (floored per lot, the lot's cost shrinks with it). Returns units taken.
func _take_cargo(f: Dictionary, bp: int) -> int:
	if bp <= 0:
		return 0
	var taken := 0
	var keep: Array = []
	for lot in f["cargo"]:
		var q := int(lot["qty"])
		var n := q * bp / 10000
		if n > 0:
			var c := int(lot["cost"])
			lot["cost"] = c - ((c / q) * n + ((c % q) * n) / q)   # cost * n / q without overflowing 64 bits
			lot["qty"] = q - n
			taken += n
		if int(lot["qty"]) > 0:
			keep.append(lot)
	f["cargo"] = keep
	return taken


## Where a fleet refused at `port_id` goes: the nearest enterable port, else the faction's start port when it may
## enter that, else `port_id` itself (the caller then keeps it waiting outside).
func _enterable_or_stay(port_id: String, faction_id: String, ships: Array) -> String:
	var to := _nearest_enterable(port_id, faction_id, ships)
	if to != port_id:
		return to
	var home := str(GameData.faction(faction_id).get("start_port", ""))
	return home if home != "" and AccessRules.entry_block(faction_id, home, ships) == "" else port_id


## Nearest port (by baked route from `from_id`) the fleet may enter; a closed port still counts (the fleet waits).
func _nearest_enterable(from_id: String, faction_id: String, ships: Array) -> String:
	var best := from_id
	var best_nm := INF
	for p in GameData.ports:
		var pid := str(p["port_id"])
		if pid == from_id or AccessRules.entry_block(faction_id, pid, ships) != "":
			continue
		var nm := GameData.routes.distance_nm(from_id, pid)
		if nm > 0.0 and nm < best_nm:
			best_nm = nm
			best = pid
	return best


# ---- departure ----

## What a departure would cost and take, without changing anything: {"ok", "reason", "nm", "speed", "seconds",
## "days", "cost"}. Reasons: not_docked, no_route, same_port, the AccessRules reasons, no_gold.
## (A closed destination is not refused: the fleet waits at sea until it reopens, §3.2.)
func plan_departure(fleet_id: int, to_id: String, faction_id: String, gold: int) -> Dictionary:
	var out := {"ok": false, "reason": "", "nm": 0.0, "speed": 0.0, "seconds": 0.0, "days": 0.0, "cost": 0}
	var f := fleet(fleet_id)
	if f.is_empty() or str(f["state"]) != "docked":
		out["reason"] = "not_docked"
		return out
	var from_id := str(f["port"])
	if from_id == to_id:
		out["reason"] = "same_port"
		return out
	var nm := GameData.routes.distance_nm(from_id, to_id)
	if nm <= 0.0:
		out["reason"] = "no_route"
		return out
	var block := AccessRules.entry_block(faction_id, to_id, f["ships"])
	if block != "":
		out["reason"] = block
		return out
	var speed := Voyage.fleet_speed(f["ships"], cargo_units(f), faction_id, from_id, to_id, f.get("upgrades", []))
	var sec := Voyage.sail_seconds(nm, speed)
	var days := sec / day_seconds()
	out.merge({"nm": nm, "speed": speed, "seconds": sec, "days": days, "cost": Voyage.route_cost(f["ships"], days, faction_id, from_id, to_id),
		"patrol": Cartaz.risk(self, faction_id, from_id, to_id)}, true)
	if Contracts.paid_voyage(self, f, to_id):
		out["cost"] = 0   # the client pays this voyage (design.md §8.3)
	if cargo_units(f) > Voyage.capacity(f["ships"], f.get("upgrades", [])):
		out["reason"] = "overloaded"   # an old or edited save may hold more than the hold: sell first (loading still works)
		return out
	if gold < int(out["cost"]):
		out["reason"] = "no_gold"
		return out
	out["ok"] = true
	return out


## Departs: the voyage record fixes distance, speed, ETA, cost and seed (design.md §4.1, §4.4). Returns the plan
## dictionary; on "ok" the caller takes "cost" from the gold in the same save.
func depart(fleet_id: int, to_id: String, faction_id: String, gold: int, policy: String = "fight", realtime: bool = false) -> Dictionary:
	var plan := plan_departure(fleet_id, to_id, faction_id, gold)
	if not plan["ok"]:
		return plan
	var f := fleet(fleet_id)
	Experience.close_visit(self, f)
	var id := next_id
	next_id += 1
	var seed := PriceCalc.fnv1a32("voyage|%d|%s" % [id, to_id])
	if not policy in Combat.POLICIES:
		policy = "fight"
	f["voyage"] = {"id": id, "from": str(f["port"]), "to": to_id, "depart": game_seconds,
		"eta": game_seconds + float(plan["seconds"]), "seconds": plan["seconds"], "days": plan["days"], "nm": plan["nm"],
		"speed": plan["speed"], "cost": plan["cost"], "seed": seed, "state": "sailing", "settle_id": "",
		"encounter": Combat.resolve(seed, f, float(plan["days"]), float(plan["speed"]), policy,
			float(plan["patrol"])) if pirates and not realtime else {}}
	if realtime and pirates and Combat.roll(seed, "meet") < Combat.chance(float(plan["days"]), float(plan["patrol"])):
		f["voyage"]["battle_at"] = game_seconds + float(plan["seconds"]) * 0.5
	var encounter_roll := Combat.roll(seed, "meet")
	if pirates and float(plan["patrol"]) > 0.0 and encounter_roll >= Combat.chance(float(plan["days"])) \
			and encounter_roll < Combat.chance(float(plan["days"]), float(plan["patrol"])):
		f["voyage"]["opponent"] = "patrol"
	f["state"] = "sailing"
	plan["voyage"] = id
	return plan


func engaged_fleet() -> Dictionary:
	var chosen := {}
	for f in fleets:
		if f["state"] == "engaged" and (chosen.is_empty() or int(f["id"]) < int(chosen["id"])):
			chosen = f
	return chosen


func finish_battle(id: int, result: String, faction_id: String) -> void:
	var f := fleet(id)
	var v: Dictionary = f["voyage"]
	var b: Dictionary = v["battle"]
	v["encounter"] = NavalBattle.encounter(v, result)
	if result == "lost" and float(b["hp"]) <= 0.0:
		_lose_ship(f, faction_id)
		if f["ships"].is_empty():
			return
	if result == "lost":
		f["hull_bp"] = maxi(5000, int(f.get("hull_bp", 10000)) - 2000)
	if result == "captured":
		v["prize"] = NavalBattle.captured_ship(int(v["seed"]))
	var delay := maxf(0.0, game_seconds - float(v["battle_at"]))
	v["battle_delay"] = delay
	v["eta"] = float(v["eta"]) + delay
	v.erase("battle_at")
	v.erase("battle")
	f["state"] = "sailing"
	if result == "lost":
		_settle_arrival(f, game_seconds, faction_id)


func _lose_ship(f: Dictionary, faction_id: String) -> void:
	f["ships"].pop_back()
	if not f.get("upgrades", []).is_empty():
		f["upgrades"].pop_back()
	if not f["ships"].is_empty():
		_jettison_overflow(f)
		return
	f["cargo"].clear()
	Contracts.drop_empty(self, f)
	var id := int(f["id"])
	var port := str(f["port"])
	fleets.erase(f)
	inbox.append({"kind": "fleet_lost", "fleet": id, "port": port, "t": game_seconds})
	if fleets.is_empty():
		var home := str(GameData.faction(faction_id)["start_port"])
		add_fleet(home, ["sloop"])
	Contracts.refresh(self, faction_id)


func _jettison_overflow(f: Dictionary) -> void:
	var overflow := cargo_units(f) - Voyage.capacity(f["ships"], f.get("upgrades", []))
	var cargo: Array = f["cargo"]
	while overflow > 0 and not cargo.is_empty():
		var lot: Dictionary = cargo.back()
		var quantity := int(lot["qty"])
		var lost := mini(quantity, overflow)
		overflow -= lost
		if lost == quantity:
			cargo.pop_back()
		else:
			var cost := int(lot["cost"])
			lot["qty"] = quantity - lost
			lot["cost"] = cost - ((cost / quantity) * lost + ((cost % quantity) * lost) / quantity)


# ---- save ----

func to_dict() -> Dictionary:
	# Keep the v3 file shape and round-trip the retired timestamp.
	return {"game_seconds": game_seconds, "clock_unix": _legacy_clock_unix, "market": market.to_dict(), "fleets": fleets.duplicate(true),
		"closures": closures.duplicate(true), "ledger": ledger.duplicate(), "inbox": inbox.duplicate(true), "next_id": next_id,
		"gold_due": gold_due, "contracts": contracts.duplicate(true), "first_round_trip": first_round_trip,
		"first_trip_port": first_trip_port, "prizes": prizes.duplicate(true), "next_fleet_id": next_fleet_id,
		"progression": progression.duplicate(true), "cartaz_expires": cartaz_expires}


static func _num(v: Variant, default: float) -> float:
	return float(v) if (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) and is_finite(float(v)) else default


## Restores a world; call only with data that passed validate() (SaveData does). Missing parts fall back to a new world.
func from_dict(d: Variant) -> void:
	var dd: Dictionary = d if typeof(d) == TYPE_DICTIONARY else {}
	game_seconds = maxf(0.0, _num(dd.get("game_seconds"), 0.0))
	first_round_trip = bool(dd.get("first_round_trip", false))
	first_trip_port = str(dd.get("first_trip_port", ""))
	_legacy_clock_unix = maxi(0, int(_num(dd.get("clock_unix"), 0.0)))
	market.from_dict(dd.get("market"))
	fleets = _arr(dd.get("fleets")).duplicate(true)
	closures = _arr(dd.get("closures")).duplicate(true)
	ledger = _arr(dd.get("ledger")).duplicate()
	inbox = _arr(dd.get("inbox")).duplicate(true)
	next_id = maxi(1, int(_num(dd.get("next_id"), 1.0)))
	next_fleet_id = maxi(2, int(_num(dd.get("next_fleet_id"), 2.0)))
	gold_due = maxi(0, int(_num(dd.get("gold_due"), 0.0)))
	contracts = _arr(dd.get("contracts")).duplicate(true)
	prizes = _arr(dd.get("prizes")).duplicate(true)
	progression = dd.get("progression", Experience.initial()).duplicate(true)
	cartaz_expires = _num(dd.get("cartaz_expires"), 0.0)
	for c in contracts:
		for k in ["id", "qty", "fee", "fleet"]:
			c[k] = int(c[k])
	for f in fleets:   # JSON brings ids back as floats
		f["id"] = int(f["id"])
		var v: Dictionary = f["voyage"]
		if not v.is_empty():
			v["id"] = int(v["id"])
			v["cost"] = int(v["cost"])
			var enc: Dictionary = v.get("encounter", {})
			for k in ["cargo_bp", "bounty"]:
				if enc.has(k):
					enc[k] = int(enc[k])
		for u in f.get("upgrades", []):
			for k in u:
				u[k] = int(u[k])
		for lot in f["cargo"]:
			if lot.has("contract"):
				lot["contract"] = int(lot["contract"])
			lot["qty"] = int(lot["qty"])
			lot["cost"] = int(lot["cost"])
			lot["day"] = int(lot["day"])


static func _arr(v: Variant) -> Array:
	return v if typeof(v) == TYPE_ARRAY else []


## "" when `d` is a world this build can load, else what is wrong. Disk and cloud saves both go through this.
static func validate(d: Variant) -> String:
	if typeof(d) != TYPE_DICTIONARY:
		return "world is not a dictionary"
	for k in ["game_seconds", "clock_unix", "next_id"]:
		if not (typeof(d.get(k)) == TYPE_INT or typeof(d.get(k)) == TYPE_FLOAT) or not is_finite(float(d[k])) or float(d[k]) < 0.0:
			return "bad " + k
	if float(d["next_id"]) != floorf(float(d["next_id"])) or float(d["next_id"]) < 1.0 or float(d["next_id"]) > 1e12:
		return "bad next_id"   # a fraction would be cut on load and hand out an id already used
	if not AutoRoutes._integer(d.get("next_fleet_id", 2), 2, 1000000000000):
		return "bad next fleet id"
	if not Experience.valid(d.get("progression", Experience.initial())):
		return "bad progression"
	if not _is_num(d.get("cartaz_expires", 0.0)) or float(d.get("cartaz_expires", 0.0)) < 0.0:
		return "bad cartaz"
	if typeof(d.get("market")) != TYPE_DICTIONARY:
		return "bad market"
	if not d.get("first_round_trip", false) is bool or not d.get("first_trip_port", "") is String:
		return "bad first trip"
	if d.get("first_trip_port", "") != "" and GameData.port(d["first_trip_port"]).is_empty():
		return "bad first trip port"
	for k in ["fleets", "closures", "ledger", "inbox"]:
		if typeof(d.get(k)) != TYPE_ARRAY:
			return "bad " + k
	for s in d["ledger"]:
		if typeof(s) != TYPE_STRING:
			return "bad ledger id"
	if d.has("gold_due") and (not _is_num(d["gold_due"]) or float(d["gold_due"]) < 0.0 or float(d["gold_due"]) > 1e12):
		return "bad gold_due"
	if d["fleets"].size() > MAX_FLEETS:
		return "too many fleets"
	var ids := {}
	var voyages := {}
	for f in d["fleets"]:
		var why := _bad_fleet(f, float(d["next_id"]))
		if why != "":
			return why
		if ids.has(int(f["id"])):
			return "duplicate fleet id"
		ids[int(f["id"])] = true
		if not f["voyage"].is_empty():
			if voyages.has(int(f["voyage"]["id"])):
				return "two fleets share a voyage id"
			voyages[int(f["voyage"]["id"])] = true
	var cb := Contracts.bad(d)
	if cb != "":
		return cb
	var saved_prizes: Variant = d.get("prizes", [])
	if not saved_prizes is Array:
		return "bad prizes"
	var prize_ids := {}
	for prize in saved_prizes:
		if not prize is Dictionary or not AutoRoutes._integer(prize.get("id"), 1, int(d["next_id"]) - 1) \
				or not prize.get("ship") is String or GameData.ship(prize["ship"]).is_empty():
			return "bad prize"
		if prize_ids.has(int(prize["id"])):
			return "duplicate prize"
		prize_ids[int(prize["id"])] = true
	for c in d.get("contracts", []):
		if voyages.has(int(c["id"])):
			return "a contract and a voyage share an id"
	for c in d["closures"]:
		if typeof(c) != TYPE_DICTIONARY or GameData.port(str(c.get("port", ""))).is_empty() or not _is_num(c.get("start")) \
				or not _is_num(c.get("end")) or float(c["start"]) < 0.0 or float(c["start"]) >= float(c["end"]):
			return "bad closure"
	for e in d["inbox"]:
		if typeof(e) != TYPE_DICTIONARY or typeof(e.get("kind")) != TYPE_STRING or not _is_num(e.get("t")):
			return "bad inbox entry"
		if (e.has("combat") and not str(e["combat"]) in Combat.RESULTS) or (e.has("combat") and typeof(e["combat"]) != TYPE_STRING) \
				or (e.has("bounty") and not (_is_num(e["bounty"]) and float(e["bounty"]) >= 0.0)) \
				or (e.has("taken") and not (_is_num(e["taken"]) and float(e["taken"]) >= 0.0)) \
				or (e.has("contract_paid") and not (_is_num(e["contract_paid"]) and float(e["contract_paid"]) >= 0.0)):
			return "bad inbox entry"
	return ""


static func _is_num(v: Variant) -> bool:
	return (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) and is_finite(float(v))


static func _bad_fleet(f: Variant, next_id_: float) -> String:
	if typeof(f) != TYPE_DICTIONARY or not _is_num(f.get("id")) or typeof(f.get("ships")) != TYPE_ARRAY or f["ships"].is_empty():
		return "bad fleet"
	if f["ships"].size() > MAX_SHIPS_PER_FLEET:
		return "too many ships in a fleet"
	for s in f["ships"]:
		if GameData.ship(str(s)).is_empty():
			return "unknown ship type"
	var ub := Upgrades.bad(f)
	if ub != "":
		return ub
	if not AutoRoutes._integer(f.get("hull_bp", 10000), 5000, 10000):
		return "bad hull condition"
	if not Experience.valid_pending(f.get("trade_xp", {})):
		return "bad port trade experience"
	if f.has("auto_route") and AutoRoutes.invalid_assignment(f["auto_route"]):
		return "bad automatic route"
	if GameData.port(str(f.get("port", ""))).is_empty() or not str(f.get("state", "")) in STATES:
		return "fleet port or state invalid"
	if typeof(f.get("cargo")) != TYPE_ARRAY or typeof(f.get("voyage")) != TYPE_DICTIONARY:
		return "fleet cargo or voyage invalid"
	for lot in f["cargo"]:
		if typeof(lot) != TYPE_DICTIONARY or GameData.good(str(lot.get("good", ""))).is_empty() \
				or not _is_num(lot.get("qty")) or int(lot["qty"]) <= 0 or int(lot["qty"]) > Market.MAX_ORDER \
				or not _is_num(lot.get("cost")) or int(lot["cost"]) < 0 or float(lot["cost"]) > 1e15 \
				or not _is_num(lot.get("day")) or not _is_num(lot.get("sea_days")) or GameData.port(str(lot.get("port", ""))).is_empty():
			return "bad cargo lot"
	var v: Dictionary = f["voyage"]
	if f["state"] in ["sailing", "engaged"] and v.is_empty():
		return "sailing fleet without a voyage"
	if not v.is_empty():
		for k in ["id", "depart", "eta", "days", "cost", "nm", "seconds"]:
			if not _is_num(v.get(k)):
				return "voyage field " + k
		if GameData.port(str(v.get("from", ""))).is_empty() or GameData.port(str(v.get("to", ""))).is_empty():
			return "voyage port unknown"
		if float(v["id"]) < 1.0 or float(v["id"]) != floorf(float(v["id"])) or float(v["id"]) >= next_id_ \
				or float(v["eta"]) < float(v["depart"]) or float(v["seconds"]) < 0.0 or float(v["days"]) < 0.0 \
				or float(v["cost"]) < 0.0 or typeof(v.get("encounter", {})) != TYPE_DICTIONARY:
			return "voyage inconsistent"
		var eb := Combat.bad(v.get("encounter", {}))
		if eb != "":
			return eb
		if str(f["state"]) == "sailing" and str(v.get("state", "")) != "sailing":
			return "voyage state does not match the fleet"
		if f["state"] == "engaged" and (not NavalBattle.valid(v.get("battle")) or not v.has("battle_at")):
			return "bad battle"
		if v.has("battle_at") and (not _is_num(v["battle_at"]) or not _is_num(v.get("seed"))
				or float(v["battle_at"]) < float(v["depart"]) or float(v["battle_at"]) >= float(v["eta"])):
			return "bad encounter time"
		if v.has("battle_delay") and (not _is_num(v["battle_delay"]) or float(v["battle_delay"]) < 0.0):
			return "bad battle delay"
		if v.has("prize") and (not v["prize"] is String or GameData.ship(v["prize"]).is_empty()):
			return "bad voyage prize"
	return ""
