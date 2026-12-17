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

const PORT_UNLOCK_COSTS := [200, 400, 800, 1500, 2500]  # G, indexed by size minus one
const LEDGER_MAX := 512   # ids are monotonic and settled voyages are marked, so old ids can drop out
const STATES := ["docked", "sailing", "waiting"]
## Loading limits (design.md §9.3 final game: 5 fleets of 5 ships). Fixed, not the settings: a save stays loadable
## when a release stage allows fewer (Shipyard enforces fleet.maxFleets / maxShipsPerFleet when buying).
const MAX_FLEETS := 5
const MAX_SHIPS_PER_FLEET := 5

var game_seconds: float = 0.0
var first_round_trip := false
var first_trip_port := ""
var _legacy_clock_unix := 0   # carried through v3 saves for cloud comparisons
var market := Market.new(Release.BASIC_GAME)
var fleets: Array = []   # {"id", "ships": [ship id], "port", "state": docked|sailing|waiting, "cargo": [lot], "voyage": {}|record}
var closures: Array = []   # {"port", "start", "end"} in game seconds (M5 events; M2: tests only)
var ledger: Array = []   # processed settlement ids, oldest first
var inbox: Array = []   # settled events the player has not seen yet (game notifications, §4.3)
var next_id: int = 1
var next_fleet_id: int = 2
var contracts: Array = []   # transport contracts, open offers and accepted ones (Contracts.gd)
var progression := Experience.initial()
var unlocked_ports: Array = []
const CARGO_EVENTS_MAX := 32
var cargo_events: Array = []   # not saved: {fleet, port, good, qty (+ loaded / - unloaded)} for the ship popups (§0.1.8)
var sell_used: Dictionary = {}   # basic-game sale limits drained by sales (SellLimit.gd, §0.1.7)
var gold_due: int = 0   # cents earned at arrivals not yet moved to SaveData.gold: take_gold_due()
                        # in the same save as the settlement


func _init() -> void:
	market.reset()


static func day_seconds() -> float:
	return Settings.f("clock", "daySeconds")


static func port_unlock_cost(port_id: String) -> int:
	var size := int(GameData.port(port_id).get("size", 0))
	return PORT_UNLOCK_COSTS[size - 1] * 100 if size >= 1 and size <= PORT_UNLOCK_COSTS.size() else 0


func port_unlocked(port_id: String) -> bool:
	return port_id in unlocked_ports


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


## Gold earned at arrivals since the last call; the caller adds it to the gold in the same save.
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
	if Release.BASIC_GAME:
		return false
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
	if not market.fixed_prices:
		StockRecovery.apply(market, n)
	return n


## Events up to t_end, sorted: (time, closure end before arrival, fleet id).
func _events_until(t_end: float) -> Array:
	var evs: Array = []
	for c in closures:
		if not Release.BASIC_GAME and float(c["end"]) > game_seconds and float(c["end"]) <= t_end:
			evs.append({"t": float(c["end"]), "kind": 0, "id": 0, "port": str(c["port"])})
	for f in fleets:
		var v: Dictionary = f["voyage"]
		if f["state"] != "sailing" or v.is_empty():
			continue
		if float(v["eta"]) <= t_end:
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
	else:
		_settle_arrival(fleet(int(ev["id"])), float(ev["t"]), faction_id)


## Settle each voyage once at its saved destination.
func _settle_arrival(f: Dictionary, at: float, faction_id: String) -> void:
	var v: Dictionary = f["voyage"]
	var sid := "arr:%d" % int(v["id"])
	if sid in ledger:
		f["state"] = "docked" if not is_closed(str(f["port"]), at) else "waiting"   # already settled in this timeline
		v["state"] = "settled"
		return
	var dest := str(v["to"])
	for lot in f["cargo"]:
		lot["sea_days"] = float(lot.get("sea_days", 0.0)) + float(v["days"])
	f["port"] = dest
	# no enterable port at all (cannot happen with shipped data): wait outside, never dock or deliver where refused
	var refused := not Release.BASIC_GAME and AccessRules.entry_block(faction_id, dest, f["ships"]) != ""
	f["state"] = "waiting" if refused or is_closed(dest, at) else "docked"
	if not Release.BASIC_GAME and f["state"] == "docked":
		Experience.visit(self, f["port"])
		_record_first_trip(f, faction_id)
	v["state"] = "settled"
	v["arrived_port"] = dest
	v["settle_id"] = sid
	var paid := _deliver(f) if not Release.BASIC_GAME and f["state"] == "docked" else 0   # a fleet waiting outside a closed port delivers on docking
	ledger.append(sid)
	while ledger.size() > LEDGER_MAX:
		ledger.pop_front()
	if v.get("trade_loop", false) or (Release.BASIC_GAME and int(f["id"]) != int(fleets[0]["id"])):
		return
	inbox.append({"kind": "arrival", "fleet": int(f["id"]), "voyage": int(v["id"]), "port": dest, "to": str(v["to"]),
		"t": at, "waiting": f["state"] == "waiting", "contract_paid": paid})
	if not Release.BASIC_GAME:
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


## Contracts delivered by a fleet that just docked: cents added to gold_due.
func _deliver(f: Dictionary) -> int:
	var paid := 0
	for d in Contracts.settle(self, f, str(f["port"])):
		paid += int(d["paid"])
		if int(d["delivered"]) == int(d["qty"]):
			progression["due"] += Experience.CONTRACT_XP
	return paid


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
	if Release.BASIC_GAME and not port_unlocked(to_id):
		out["reason"] = "port_locked"
		return out
	var block := "" if Release.BASIC_GAME else AccessRules.entry_block(faction_id, to_id, f["ships"])
	if block != "":
		out["reason"] = block
		return out
	var speed := Voyage.fleet_speed(f["ships"], cargo_units(f), "" if Release.BASIC_GAME else faction_id, from_id, to_id, f.get("upgrades", []))
	var sec := Voyage.sail_seconds(nm, speed)
	var days := sec / day_seconds()
	out.merge({"nm": nm, "speed": speed, "seconds": sec, "days": days, "cost": 0 if Release.BASIC_GAME else Voyage.route_cost(f["ships"], days, faction_id, from_id, to_id)}, true)
	if not Release.BASIC_GAME and Contracts.paid_voyage(self, f, to_id):
		out["cost"] = 0   # the client pays this voyage (design.md §8.3)
	if cargo_units(f) > Voyage.capacity(f["ships"], f.get("upgrades", [])):
		out["reason"] = "overloaded"   # an old or edited save may hold more than the hold: sell first (loading still works)
		return out
	if gold < int(out["cost"]):
		out["reason"] = "no_gold"
		return out
	out["ok"] = true
	return out


## Departs: the voyage record fixes distance, speed, ETA and cost (design.md §4.1, §4.4). Returns the plan
## dictionary; on "ok" the caller takes "cost" from the gold in the same save.
func depart(fleet_id: int, to_id: String, faction_id: String, gold: int) -> Dictionary:
	var plan := plan_departure(fleet_id, to_id, faction_id, gold)
	if not plan["ok"]:
		return plan
	var f := fleet(fleet_id)
	if not Release.BASIC_GAME:
		Experience.close_visit(self, f)
	var id := next_id
	next_id += 1
	f["voyage"] = {"id": id, "from": str(f["port"]), "to": to_id, "depart": game_seconds,
		"eta": game_seconds + float(plan["seconds"]), "seconds": plan["seconds"], "days": plan["days"], "nm": plan["nm"],
		"speed": plan["speed"], "cost": plan["cost"], "state": "sailing", "settle_id": ""}
	f["state"] = "sailing"
	plan["voyage"] = id
	return plan


# ---- save ----

func to_dict() -> Dictionary:
	# Keep the retired timestamp for older cloud saves.
	return {"game_seconds": game_seconds, "clock_unix": _legacy_clock_unix, "market": market.to_dict(), "fleets": fleets.duplicate(true),
		"closures": closures.duplicate(true), "ledger": ledger.duplicate(), "inbox": inbox.duplicate(true), "next_id": next_id,
		"gold_due": gold_due, "contracts": contracts.duplicate(true), "first_round_trip": first_round_trip,
		"first_trip_port": first_trip_port, "next_fleet_id": next_fleet_id,
		"progression": progression.duplicate(true), "unlocked_ports": unlocked_ports.duplicate(),
		"sell_used": SellLimit.current(sell_used, game_seconds)}


static func _num(v: Variant, default: float) -> float:
	return float(v) if (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) and is_finite(float(v)) else default


## Restores a world; call only with data that passed validate() (SaveData does). Missing parts fall back to a new world.
func from_dict(d: Variant) -> void:
	var dd: Dictionary = d if typeof(d) == TYPE_DICTIONARY else {}
	game_seconds = maxf(0.0, _num(dd.get("game_seconds"), 0.0))
	first_round_trip = bool(dd.get("first_round_trip", false))
	first_trip_port = str(dd.get("first_trip_port", ""))
	_legacy_clock_unix = maxi(0, int(_num(dd.get("clock_unix"), 0.0)))
	unlocked_ports = _arr(dd.get("unlocked_ports")).duplicate()
	var limits: Variant = dd.get("sell_used", {})
	sell_used = SellLimit.current(limits, game_seconds) if limits is Dictionary else {}
	market.from_dict(dd.get("market"))
	fleets = _arr(dd.get("fleets")).duplicate(true)
	closures = _arr(dd.get("closures")).duplicate(true)
	ledger = _arr(dd.get("ledger")).duplicate()
	inbox = _arr(dd.get("inbox")).duplicate(true)
	next_id = maxi(1, int(_num(dd.get("next_id"), 1.0)))
	next_fleet_id = maxi(2, int(_num(dd.get("next_fleet_id"), 2.0)))
	gold_due = maxi(0, int(_num(dd.get("gold_due"), 0.0)))
	contracts = _arr(dd.get("contracts")).duplicate(true)
	progression = dd.get("progression", Experience.initial()).duplicate(true)
	for c in contracts:
		for k in ["id", "qty", "fee", "fleet"]:
			c[k] = int(c[k])
	for f in fleets:   # JSON brings ids back as floats
		f["id"] = int(f["id"])
		if f.has("trade_loop"):
			f["trade_loop"] = TradeLoop.normalize_record(f["trade_loop"])
		var v: Dictionary = f["voyage"]
		if not v.is_empty():
			v["id"] = int(v["id"])
			v["cost"] = int(v["cost"])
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
	var ports: Variant = d.get("unlocked_ports", [])
	if not ports is Array:
		return "bad unlocked ports"
	var seen := {}
	for port in ports:
		if not port is String or GameData.port(port).is_empty() or seen.has(port):
			return "bad unlocked port"
		seen[port] = true
	var limits := SellLimit.bad(d.get("sell_used", {}))
	if limits != "":
		return limits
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
		if f.has("trade_loop") and TradeLoop.invalid_assignment(f["trade_loop"], ports):
			return "bad two-port trade"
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
		if e["kind"] == "trade_finished" and (not _is_num(e.get("profit")) or not _is_num(e.get("laps"))):
			return "bad trade summary"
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
	if f["state"] == "sailing" and v.is_empty():
		return "sailing fleet without a voyage"
	if not v.is_empty():
		for k in ["id", "depart", "eta", "days", "cost", "nm", "seconds"]:
			if not _is_num(v.get(k)):
				return "voyage field " + k
		if GameData.port(str(v.get("from", ""))).is_empty() or GameData.port(str(v.get("to", ""))).is_empty():
			return "voyage port unknown"
		if float(v["id"]) < 1.0 or float(v["id"]) != floorf(float(v["id"])) or float(v["id"]) >= next_id_ \
				or float(v["eta"]) < float(v["depart"]) or float(v["seconds"]) < 0.0 or float(v["days"]) < 0.0 \
				or float(v["cost"]) < 0.0:
			return "voyage inconsistent"
		if str(f["state"]) == "sailing" and str(v.get("state", "")) != "sailing":
			return "voyage state does not match the fleet"
	return ""
