class_name TradeLoop
extends RefCounted
## Basic-game automatic trade (design.md §0.1.6): a fleet visits 2-5 unlocked ports in the registered order, forever.
## At each port it first sells (within the sale limits, §0.1.7), then buys at most one good, then sails to the next.
##
## spec = {"stops": [{"port", "buy" ("" = none), "buy_qty" (0 = fill the hold), "sell": [good]}]}
## run  = {"home" (port the loop starts from), "from" (port the current leg left, "" otherwise), "finishing",
##         "waiting_gold", "profit" (cents), "laps"}; a lap is counted on arriving at home from another stop.
## The v0.17.1 two-port spec {a, b, outbound, inbound} and its run (with "leg_done") are read through normalize().

const MIN_STOPS := 2
const MAX_STOPS := 5
const MAX_TARGET := 10000
const SIM_STEPS := 64


static func draft() -> Dictionary:
	return {"stops": []}


static func make_stop(port: String, buy: String = "", buy_qty: int = 0, sell: Array = []) -> Dictionary:
	return {"port": port, "buy": buy, "buy_qty": buy_qty, "sell": sell.duplicate()}


static func running(fleet: Dictionary) -> bool:
	return not fleet.get("trade_loop", {}).get("run", {}).is_empty()


static func run_state(fleet: Dictionary) -> Dictionary:
	return fleet.get("trade_loop", {}).get("run", {})


# ---- spec format ----

## A deep copy in the current format. Legacy two-port specs become two stops; JSON floats become ints.
## Anything malformed comes back unchanged for draft_valid() to reject.
static func normalize(spec: Variant) -> Variant:
	if not spec is Dictionary:
		return spec
	if spec.has("stops"):
		var out: Dictionary = spec.duplicate(true)
		if out["stops"] is Array:
			for stop in out["stops"]:
				if stop is Dictionary and AutoRoutes._integer(stop.get("buy_qty"), 0, MAX_TARGET):
					stop["buy_qty"] = int(stop["buy_qty"])
				_fit_directions(stop)
		return out
	for key in ["a", "b", "outbound", "inbound"]:
		if not spec.get(key) is String:
			return spec.duplicate(true)
	var stops := []
	for side in [["a", "outbound", "inbound"], ["b", "inbound", "outbound"]]:
		var port: String = spec[side[0]]
		if port == "":
			continue
		var buy: String = spec[side[1]] if spec[side[1]] != "" and GameData.port_sells(port, spec[side[1]]) else ""
		var sell: Array = [spec[side[2]]] if spec[side[2]] != "" and GameData.port_buys(port, spec[side[2]]) else []
		stops.append(make_stop(port, buy, 0, sell))
	return {"stops": stops}


## v0.18 saves could buy and sell a good at any port that traded it (v0.19 splits them, §0.1.1): a buy the port
## no longer sells is cleared and a sale it no longer buys is dropped, so an old route never rejects the whole save.
static func _fit_directions(stop: Variant) -> void:
	if not stop is Dictionary or not stop.get("port") is String or not stop.get("buy") is String \
			or not stop.get("sell") is Array:
		return
	var port: String = stop["port"]
	if GameData.port(port).is_empty():
		return
	if stop["buy"] != "" and not GameData.port_sells(port, stop["buy"]):
		stop["buy"] = ""
	stop["sell"] = stop["sell"].filter(func(good: Variant) -> bool:
		return not good is String or GameData.port_buys(port, good))


## Errors a v0.18 route can pick up from _fit_directions; its run then winds down instead of being rejected.
const LEGACY_ERRORS := ["trade_pick_good", "trade_no_seller"]


static func normalize_record(record: Variant) -> Variant:
	if not record is Dictionary:
		return record
	var out: Dictionary = record.duplicate(true)
	out["spec"] = normalize(record.get("spec"))
	var run: Variant = out.get("run")
	if run is Dictionary:
		run.erase("leg_done")
		for key in ["profit", "laps"]:
			if AutoRoutes._integer(run.get(key), -(1 << 52), 1 << 52):
				run[key] = int(run[key])
		if not run.is_empty() and _shaped(out["spec"]) and spec_error(out["spec"]) in LEGACY_ERRORS:
			run["finishing"] = true
	return out


static func _shaped(spec: Variant) -> bool:
	if not spec is Dictionary or not spec.get("stops") is Array:
		return false
	for stop in spec["stops"]:
		if not stop is Dictionary or not stop.get("port") is String or not stop.get("buy") is String \
				or not stop.get("sell") is Array:
			return false
	return true


static func ports(spec: Dictionary) -> Array:
	return spec["stops"].map(func(stop: Dictionary) -> String: return stop["port"])


static func _index(spec: Dictionary, port: String) -> int:
	return ports(spec).find(port)


static func draft_valid(spec: Variant, unlocked: Array) -> bool:
	if not spec is Dictionary or spec.size() != 1 or not spec.get("stops") is Array or spec["stops"].size() > MAX_STOPS:
		return false
	var seen := {}
	for stop in spec["stops"]:
		if not stop is Dictionary or stop.size() != 4 or not stop.get("port") is String or not stop.get("buy") is String \
				or not AutoRoutes._integer(stop.get("buy_qty"), 0, MAX_TARGET) or not stop.get("sell") is Array:
			return false
		var port: String = stop["port"]
		if port not in unlocked or seen.has(port):
			return false
		seen[port] = true
		if stop["buy"] != "" and not GameData.port_sells(port, stop["buy"]):
			return false
		var sold := {}
		for good in stop["sell"]:
			if not good is String or good == stop["buy"] or sold.has(good) or not GameData.port_buys(port, good):
				return false
			sold[good] = true
	return true


static func invalid_assignment(record: Variant, unlocked: Array) -> bool:
	record = normalize_record(record)
	if not record is Dictionary or not draft_valid(record.get("spec"), unlocked) or not record.get("run") is Dictionary:
		return true
	var run: Dictionary = record["run"]
	if run.is_empty():
		return false
	var spec: Dictionary = record["spec"]
	var stops := ports(spec)
	var error := spec_error(spec)
	return (error != "" and not (error in LEGACY_ERRORS and run.get("finishing") == true)) or run.get("home") not in stops or run.get("from") not in [""] + stops \
		or not run.get("finishing") is bool or not run.get("waiting_gold") is bool \
		or not AutoRoutes._integer(run.get("profit"), -(1 << 52), 1 << 52) \
		or not AutoRoutes._integer(run.get("laps"), 0, 1 << 40)


## "" when a valid draft can start, else a reason key (TradePanel.reason_text).
static func spec_error(spec: Dictionary) -> String:
	var stops: Array = spec["stops"]
	if stops.size() < MIN_STOPS:
		return "trade_pick_ports"
	var buys := false
	for stop in stops:
		buys = buys or stop["buy"] != ""
	if not buys:
		return "trade_pick_good"
	if unsold_good(spec) != "":
		return "trade_no_seller"
	for i in stops.size():
		if GameData.routes.distance_nm(stops[i]["port"], stops[(i + 1) % stops.size()]["port"]) <= 0.0:
			return "no_route"
	return ""


## The first bought good that no other stop sells, or "".
static func unsold_good(spec: Dictionary) -> String:
	for stop in spec["stops"]:
		if stop["buy"] != "" and not _sold_anywhere(spec, stop["buy"]):
			return stop["buy"]
	return ""


static func _sold_anywhere(spec: Dictionary, good: String) -> bool:
	for stop in spec["stops"]:
		if good in stop["sell"]:
			return true
	return false


static func _bought_anywhere(spec: Dictionary, good: String) -> bool:
	for stop in spec["stops"]:
		if stop["buy"] == good:
			return true
	return false


## "" when `from_port` sells the good and `to_port` buys it dearer.
static func good_error(from_port: String, to_port: String, good: String) -> String:
	if not GameData.port_sells(from_port, good) or not GameData.port_buys(to_port, good):
		return "trade_no_market"
	if Market.fixed_price(to_port, good) <= Market.fixed_price(from_port, good):
		return "trade_no_profit"
	return ""


## Goods sold at stop `index`: its sell list, plus cargo the route never buys (kept from before) if traded there.
static func sale_goods(spec: Dictionary, index: int, cargo: Array) -> Array:
	var stop: Dictionary = spec["stops"][index]
	var goods: Array = stop["sell"].duplicate()
	for lot in cargo:
		var good: String = lot["good"]
		if good not in goods and not lot.has("contract") and not _bought_anywhere(spec, good) \
				and GameData.port_buys(stop["port"], good):
			goods.append(good)
	return goods


static func kept_cargo(fleet: Dictionary, spec: Dictionary) -> Array:
	spec = normalize(spec)
	return fleet["cargo"].filter(func(lot: Dictionary) -> bool:
		for i in spec["stops"].size():
			if lot["good"] in sale_goods(spec, i, [lot]):
				return true
		return false)


## The stop the run starts from: the fleet's port when it is a stop, else the stop nearest by sea.
static func start_port(from_port: String, spec: Dictionary) -> String:
	spec = normalize(spec)
	var stops := ports(spec)
	if from_port in stops:
		return from_port
	var best := ""
	var best_nm := INF
	for port in stops:
		var nm := GameData.routes.distance_nm(from_port, port)
		if nm > 0.0 and nm < best_nm:
			best = port
			best_nm = nm
	return best if best != "" else (stops[0] if not stops.is_empty() else "")


static func new_run(home: String) -> Dictionary:
	return {"home": home, "from": "", "finishing": false, "waiting_gold": false, "profit": 0, "laps": 0}


static func _capacity(fleet: Dictionary) -> int:
	return Voyage.capacity(fleet["ships"], fleet.get("upgrades", []))


static func _units(cargo: Array) -> int:
	var result := 0
	for lot in cargo:
		result += int(lot["qty"])
	return result


static func _cheapest_buy(spec: Dictionary) -> int:
	var lowest := 0
	for stop in spec["stops"]:
		if stop["buy"] != "":
			var price := Market.fixed_price(stop["port"], stop["buy"])
			lowest = price if lowest == 0 else mini(lowest, price)
	return lowest


## Units to buy at a stop on this visit: its target or the free hold, whichever is smaller, then what gold pays for.
static func _purchase(w: World, fleet: Dictionary, stop: Dictionary, gold: int) -> Dictionary:
	var good: String = stop["buy"]
	if good == "":
		return {"want": 0, "qty": 0}
	var free := maxi(0, _capacity(fleet) - w.cargo_units(fleet))
	var want := free if int(stop["buy_qty"]) == 0 else mini(int(stop["buy_qty"]), free)
	var price := Market.fixed_price(stop["port"], good)
	var qty := mini(mini(want, SellLimit.room(w, stop["port"], good)), gold / price) if price > 0 else 0
	return {"want": want, "qty": qty}


# ---- running ----

static func ready(fleet: Dictionary, gold: int) -> bool:
	if not running(fleet) or fleet["state"] != "docked":
		return false
	var run := run_state(fleet)
	if run["finishing"] or not run["waiting_gold"]:
		return true
	return gold >= _cheapest_buy(fleet["trade_loop"]["spec"])


## Runs only inside the same SaveData commit as departure/arrival. No external action can interleave
## with the sale and the next purchase.
static func step(w: World, fleet: Dictionary, faction: String, gold: int) -> int:
	var assignment: Dictionary = fleet["trade_loop"]
	var run: Dictionary = assignment["run"]
	var spec: Dictionary = assignment["spec"]
	var here: String = fleet["port"]
	var index := _index(spec, here)
	if index >= 0:
		fleet["cargo"] = kept_cargo(fleet, spec)   # cargo no stop can sell (e.g. from an old save) would block finishing
		if run["from"] != "":
			if here == run["home"]:
				run["laps"] = int(run["laps"]) + 1
			run["from"] = ""
		gold = _sell_at(w, fleet, faction, gold, spec, index)
	var next: String = run["home"] if index < 0 else spec["stops"][(index + 1) % spec["stops"].size()]["port"]
	if run["finishing"]:
		if fleet["cargo"].is_empty():
			w.inbox.append({"kind": "trade_finished", "t": w.game_seconds, "profit": run["profit"], "laps": run["laps"]})
			assignment["run"] = {}
			return gold
		return _depart(w, fleet, faction, gold, next, {}, here if index >= 0 else "")
	if index < 0:
		return _depart(w, fleet, faction, gold, next, {}, "")
	var stop: Dictionary = spec["stops"][index]
	var buy := _purchase(w, fleet, stop, gold)
	run["waiting_gold"] = int(buy["qty"]) == 0 and fleet["cargo"].is_empty() and gold < _cheapest_buy(spec)
	if run["waiting_gold"]:
		return gold
	var orders := {} if int(buy["qty"]) == 0 else {stop["buy"]: int(buy["qty"])}
	return _depart(w, fleet, faction, gold, next, orders, here)


static func _depart(w: World, fleet: Dictionary, faction: String, gold: int, to: String, orders: Dictionary, from: String) -> int:
	var sail := AutoRoutes.buy_and_depart(w, fleet, faction, gold, to, orders)
	if not sail["ok"]:
		return gold
	fleet["voyage"]["trade_loop"] = true
	run_state(fleet)["from"] = from
	return int(sail["gold"])


static func _sell_at(w: World, fleet: Dictionary, faction: String, gold: int, spec: Dictionary, index: int) -> int:
	var run := run_state(fleet)
	var port: String = fleet["port"]
	for good in sale_goods(spec, index, fleet["cargo"]):
		var quantity := mini(Trade.held(fleet, good), SellLimit.room(w, port, good))
		if quantity <= 0:
			continue
		var sale := Trade.sell(w, int(fleet["id"]), good, quantity, faction)
		if sale["ok"]:
			run["profit"] = int(run["profit"]) + int(sale["profit"])
			gold += int(sale["total"])
	return gold


# ---- forecast ----

## Runs the real loop rules on a copy of the world for one lap from the start stop: the same purchases, sale limits
## (refilling while sailing) and voyage times as the real run would have from now.
## {"start", "capacity", "profit", "seconds", "cargo_profit", "discarded", "complete", "blocked",
##  "stops": {port: {"bought": {good: units}, "sold": {good: units}}}, "limited": [{port, good, sold, held}]}
static func forecast(fleet: Dictionary, spec: Variant, gold: int, w: World = null) -> Dictionary:
	spec = normalize(spec)
	if fleet.is_empty() or not draft_valid(spec, GameState.world().unlocked_ports if w == null else w.unlocked_ports) \
			or spec_error(spec) != "":
		return {}
	var real := GameState.world() if w == null else w
	var sim := World.new()
	sim.from_dict(real.to_dict())
	sim.inbox.clear()
	var f := sim.fleet(int(fleet["id"]))
	if f.is_empty():
		return {}
	if f["state"] == "sailing":
		sim.advance(maxf(0.001, float(f["voyage"].get("eta", sim.game_seconds)) - sim.game_seconds + 0.001), SaveData.faction)
	if f["state"] != "docked":
		return {}
	var start := start_port(f["port"], spec)
	var kept := kept_cargo(f, spec)
	var plan := {"start": start, "capacity": _capacity(f), "profit": 0, "seconds": 0.0, "complete": false, "blocked": false,
		"cargo_profit": _kept_cargo_profit(spec, start, kept), "discarded": _units(f["cargo"]) - _units(kept),
		"stops": {}, "limited": []}
	for port in ports(spec):
		plan["stops"][port] = {"bought": {}, "sold": {}}
	f["cargo"] = kept
	f["trade_loop"] = {"spec": spec, "run": new_run(start)}
	var began := -1.0
	var id := int(f["id"])
	var done := false
	for i in SIM_STEPS * World.MAX_FLEETS:
		for g in sim.fleets:   # every fleet trades in array order, as GameState does, so shared sale limits match
			if g["state"] != "docked" or not running(g) or not ready(g, gold):
				continue
			if int(g["id"]) != id:
				gold = step(sim, g, SaveData.faction, gold)
				continue
			var here: String = f["port"]
			var index := _index(spec, here)
			if here == start and began < 0.0:
				began = sim.game_seconds
			var lap_end: bool = index >= 0 and here == start and run_state(f)["from"] != ""
			if index >= 0:
				_note_limits(sim, f, spec, index, plan["limited"])
			sim.cargo_events.clear()
			gold = step(sim, f, SaveData.faction, gold)
			if index >= 0:
				_note_trades(sim, here, plan["stops"][here], "sold" if lap_end else ("bought" if here == start else ""))
			if lap_end or not running(f):
				plan["profit"] = int(run_state(f).get("profit", 0)) if running(f) else 0
				plan["seconds"] = sim.game_seconds - began
				plan["complete"] = lap_end
				done = true
				break
		if done:
			break
		var next := INF
		for g in sim.fleets:
			if g["state"] == "sailing":
				next = minf(next, float(g["voyage"]["eta"]))
		if f["state"] != "sailing" or next == INF:
			plan["blocked"] = true
			break
		sim.advance(maxf(0.001, next - sim.game_seconds + 0.001), SaveData.faction)
	if not plan["complete"] and running(f):
		plan["profit"] = int(run_state(f)["profit"])
	return plan


static func _note_limits(w: World, fleet: Dictionary, spec: Dictionary, index: int, limited: Array) -> void:
	var port: String = fleet["port"]
	for good in sale_goods(spec, index, fleet["cargo"]):
		var held := Trade.held(fleet, good)
		var room := SellLimit.room(w, port, good)
		if held > room:
			limited.append({"port": port, "good": good, "sold": room, "held": held})


## `only` keeps one kind at the start stop, visited twice per lap: purchases when leaving, sales when coming home.
static func _note_trades(w: World, port: String, record: Dictionary, only: String) -> void:
	for event in w.cargo_events:
		var key := "bought" if int(event["qty"]) > 0 else "sold"
		if event["port"] == port and (only == "" or only == key):
			record[key][event["good"]] = int(record[key].get(event["good"], 0)) + absi(int(event["qty"]))


## Profit of the kept cargo at the first stop (in route order from `start`) that sells it, limits aside.
static func _kept_cargo_profit(spec: Dictionary, start: String, kept: Array) -> int:
	var count: int = spec["stops"].size()
	var first := maxi(0, _index(spec, start))
	var profit := 0
	for lot in kept:
		for i in count:
			var index := (first + i) % count
			if lot["good"] in sale_goods(spec, index, [lot]):
				profit += int(lot["qty"]) * Market.fixed_price(spec["stops"][index]["port"], lot["good"]) - int(lot["cost"])
				break
	return profit
