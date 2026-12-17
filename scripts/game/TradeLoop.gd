class_name TradeLoop
extends RefCounted
## Two-port counterpart to AutoRoutes: one purchase, one departure and one sale per leg.

const SPEC_KEYS := ["a", "b", "outbound", "inbound"]


static func draft() -> Dictionary:
	return {"a": "", "b": "", "outbound": "", "inbound": ""}


static func running(fleet: Dictionary) -> bool:
	return not fleet.get("trade_loop", {}).get("run", {}).is_empty()


static func run_state(fleet: Dictionary) -> Dictionary:
	return fleet.get("trade_loop", {}).get("run", {})


static func draft_valid(spec: Variant, unlocked: Array) -> bool:
	if not spec is Dictionary:
		return false
	for key in SPEC_KEYS:
		if not spec.get(key) is String:
			return false
	for key in ["a", "b"]:
		if spec[key] != "" and spec[key] not in unlocked:
			return false
	return (spec["a"] == "" or spec["a"] != spec["b"]) \
		and (spec["outbound"] == "" or not GameData.market(spec["a"], spec["outbound"]).is_empty()) \
		and (spec["inbound"] == "" or not GameData.market(spec["b"], spec["inbound"]).is_empty())


static func invalid_assignment(record: Variant, unlocked: Array) -> bool:
	if not record is Dictionary or not draft_valid(record.get("spec"), unlocked) or not record.get("run") is Dictionary:
		return true
	var run: Dictionary = record["run"]
	if run.is_empty():
		return false
	var spec: Dictionary = record["spec"]
	var ports := [spec["a"], spec["b"]]
	return spec_error(spec) != "" or run.get("home") not in ports or run.get("from") not in ["", spec["a"], spec["b"]] \
		or not run.get("finishing") is bool or not run.get("waiting_gold") is bool \
		or not run.get("leg_done") is bool or not AutoRoutes._integer(run.get("profit"), -(1 << 52), 1 << 52) \
		or not AutoRoutes._integer(run.get("laps"), 0, 1 << 40)


static func spec_error(spec: Dictionary) -> String:
	if spec["a"] == "" or spec["b"] == "":
		return "trade_pick_ports"
	if spec["outbound"] == "":
		return "trade_pick_good"
	if good_error(spec["a"], spec["b"], spec["outbound"]) != "" \
			or (spec["inbound"] != "" and good_error(spec["b"], spec["a"], spec["inbound"]) != ""):
		return "trade_no_profit"
	if GameData.routes.distance_nm(spec["a"], spec["b"]) <= 0.0 \
			or GameData.routes.distance_nm(spec["b"], spec["a"]) <= 0.0:
		return "no_route"
	return ""


static func good_error(from_port: String, to_port: String, good: String) -> String:
	if GameData.market(to_port, good).is_empty():
		return "trade_no_market"
	if Market.fixed_price(to_port, good) <= Market.fixed_price(from_port, good):
		return "trade_no_profit"
	return ""


static func start_port(from_port: String, spec: Dictionary) -> String:
	if from_port == spec["a"] or from_port == spec["b"]:
		return from_port
	var a := GameData.routes.distance_nm(from_port, spec["a"])
	var b := GameData.routes.distance_nm(from_port, spec["b"])
	return spec["a"] if a > 0.0 and (b <= 0.0 or a <= b) else spec["b"]


static func new_run(home: String) -> Dictionary:
	return {"home": home, "from": "", "finishing": false, "waiting_gold": false, "leg_done": false,
		"profit": 0, "laps": 0}


static func _opposite(spec: Dictionary, port: String) -> String:
	return spec["b"] if port == spec["a"] else spec["a"]


static func _good(spec: Dictionary, port: String) -> String:
	return spec["outbound"] if port == spec["a"] else spec["inbound"]


static func _quantity(capacity: int, gold: int, price: int) -> int:
	return mini(capacity, gold / price) if price > 0 else capacity


static func _capacity(fleet: Dictionary) -> int:
	return Voyage.capacity(fleet["ships"], fleet.get("upgrades", []))


static func kept_cargo(fleet: Dictionary, spec: Dictionary) -> Array:
	return fleet["cargo"].filter(func(lot: Dictionary) -> bool:
		return _traded_at(spec["a"], lot["good"]) or _traded_at(spec["b"], lot["good"]))


static func _traded_at(port: String, good: String) -> bool:
	return not GameData.market(port, good).is_empty()


static func _units(cargo: Array) -> int:
	var result := 0
	for lot in cargo:
		result += int(lot["qty"])
	return result


static func _forecast_sale(cargo: Array, port: String) -> Dictionary:
	var total := 0
	var profit := 0
	var remaining: Array = []
	for lot in cargo:
		if _traded_at(port, lot["good"]):
			var proceeds := int(lot["qty"]) * Market.fixed_price(port, lot["good"])
			total += proceeds
			profit += proceeds - int(lot["cost"])
		else:
			remaining.append(lot)
	return {"total": total, "profit": profit, "remaining": remaining}


static func _forecast_leg(fleet: Dictionary, spec: Dictionary, start: String, gold: int, existing: int) -> Dictionary:
	var to := _opposite(spec, start)
	var good := _good(spec, start)
	var buy := Market.fixed_price(start, good)
	var sell := Market.fixed_price(to, good)
	var quantity := 0 if good == "" else _quantity(maxi(0, _capacity(fleet) - existing), gold, buy)
	var speed := Voyage.fleet_speed(fleet["ships"], quantity + existing, "", start, to, fleet.get("upgrades", []))
	return {"from": start, "good": good, "quantity": quantity, "profit": quantity * (sell - buy),
		"limited_gold": buy > 0 and gold / buy < _capacity(fleet) - existing,
		"seconds": Voyage.sail_seconds(GameData.routes.distance_nm(start, to), speed)}


## The second purchase can spend the proceeds of the first sale. If the first leg cannot buy one unit,
## the route waits there and has no projected earnings until it can leave.
static func forecast(fleet: Dictionary, spec: Dictionary, gold: int) -> Dictionary:
	if fleet.is_empty() or spec_error(spec) != "":
		return {}
	var start := start_port(fleet["port"], spec)
	var other := _opposite(spec, start)
	var kept := kept_cargo(fleet, spec)
	var discarded := _units(fleet["cargo"]) - _units(kept)
	var initial_sale := _forecast_sale(kept, start)
	var existing := _units(initial_sale["remaining"])
	var first := _forecast_leg(fleet, spec, start, gold + int(initial_sale["total"]), existing)
	var blocked: bool = first["good"] != "" and first["quantity"] == 0 and existing == 0
	var next_sale := _forecast_sale(initial_sale["remaining"], other)
	var next_gold := 0 if blocked else gold + int(initial_sale["total"]) + int(first["profit"]) + int(next_sale["total"])
	var second := _forecast_leg(fleet, spec, other, next_gold, 0)
	var cargo_profit := int(initial_sale["profit"]) + int(next_sale["profit"])
	return {"a": first if start == spec["a"] else second, "b": first if start == spec["b"] else second,
		"start": start, "capacity": _capacity(fleet), "profit": int(first["profit"]) + int(second["profit"]) + cargo_profit,
		"seconds": float(first["seconds"]) + float(second["seconds"]), "cargo_profit": cargo_profit, "discarded": discarded}


static func ready(fleet: Dictionary, gold: int) -> bool:
	if not running(fleet) or fleet["state"] != "docked":
		return false
	var run := run_state(fleet)
	if run["finishing"] or not run["waiting_gold"]:
		return true
	var good := _good(fleet["trade_loop"]["spec"], fleet["port"])
	return gold >= Market.fixed_price(fleet["port"], good)


## Runs only inside the same SaveData commit as departure/arrival. No external action can interleave
## with the sale and the next purchase.
static func step(w: World, fleet: Dictionary, faction: String, gold: int) -> int:
	var assignment: Dictionary = fleet["trade_loop"]
	var run: Dictionary = assignment["run"]
	var spec: Dictionary = assignment["spec"]
	var from: String = fleet["port"]
	var id := int(fleet["id"])
	if from in [spec["a"], spec["b"]]:
		gold = _sell_cargo(w, fleet, faction, gold)
		if run["from"] != "":
			if run["leg_done"] and from == run["home"]:
				run["laps"] = int(run["laps"]) + 1
			run["leg_done"] = true
			run["from"] = ""
	if run["finishing"]:
		if fleet["cargo"].is_empty():
			w.inbox.append({"kind": "trade_finished", "t": w.game_seconds, "profit": run["profit"], "laps": run["laps"]})
			assignment["run"] = {}
		elif from in [spec["a"], spec["b"]]:
			_depart(w, fleet, faction, gold, _opposite(spec, from), {})
		return gold
	if from not in [spec["a"], spec["b"]]:
		return _depart(w, fleet, faction, gold, run["home"], {})
	var good := _good(spec, from)
	var existing := w.cargo_units(fleet)
	var quantity := _quantity(maxi(0, _capacity(fleet) - existing), gold, Market.fixed_price(from, good))
	run["waiting_gold"] = good != "" and quantity == 0 and existing == 0
	if run["waiting_gold"]:
		return gold
	var orders := {} if good == "" or quantity == 0 else {good: quantity}
	var result := _depart(w, fleet, faction, gold, _opposite(spec, from), orders)
	if fleet["state"] == "sailing":
		run["from"] = from
	return result


static func _depart(w: World, fleet: Dictionary, faction: String, gold: int, to: String, orders: Dictionary) -> int:
	var sail := AutoRoutes.buy_and_depart(w, fleet, faction, gold, to, orders)
	if sail["ok"]:
		fleet["voyage"]["trade_loop"] = true
		return int(sail["gold"])
	return gold


static func _sell_cargo(w: World, fleet: Dictionary, faction: String, gold: int) -> int:
	var run := run_state(fleet)
	var goods := {}
	for lot in fleet["cargo"]:
		var good: String = lot["good"]
		if _traded_at(fleet["port"], good):
			goods[good] = true
	for good in goods:
		var quantity := mini(Trade.held(fleet, good), SellLimit.room(w, fleet["port"], good))
		if quantity <= 0:
			continue
		var sale := Trade.sell(w, int(fleet["id"]), good, quantity, faction)
		if sale["ok"]:
			run["profit"] = int(run["profit"]) + int(sale["profit"])
			gold += int(sale["total"])
	return gold
