class_name AutoRoutes
extends RefCounted
## One saved route and independent run state per owned fleet (design.md §9.3).
## A visit sells once. Buying and its departure are committed together by GameState.

const ALL := 0
const MAX_STOPS := 5
const MAX_BUYS := 3
const DEFAULT_MARGIN := 1500
const MAX_MONEY := 1000000000000


static func spec_error(spec: Variant) -> String:
	if not spec is Dictionary:
		return "bad_route"
	var stops: Variant = spec.get("stops")
	if not stops is Array or stops.size() < 2 or stops.size() > MAX_STOPS:
		return "stop_count"
	if not _integer(spec.get("margin"), 0, 10000) or not _integer(spec.get("reserve"), 0, MAX_MONEY):
		return "bad_terms"
	if not spec.get("policy") in Combat.POLICIES:
		return "bad_terms"
	var ports := {}
	var buys := {}
	var sells := {}
	for stop in stops:
		if not stop is Dictionary or not stop.get("port") is String:
			return "bad_stop"
		var port: String = stop["port"]
		if ports.has(port) or GameData.port(port).get("type") != "market":
			return "bad_stop"
		ports[port] = true
		if not _collect_orders(stop.get("buys"), port, buys, MAX_BUYS, true) \
				or not _collect_orders(stop.get("sells"), port, sells, GameData.port(port)["trades"].size(), false):
			return "bad_order"
	if buys.is_empty():
		return "no_goods"
	for good in buys:
		if not sells.has(good) or (sells[good].size() == 1 and buys[good].has(sells[good][0])):
			return "no_sale_stop"
	for good in sells:
		if not buys.has(good):
			return "no_buy_stop"
	return ""


static func _collect_orders(orders: Variant, port: String, locations: Dictionary, limit: int, buying: bool) -> bool:
	if not orders is Array or orders.size() > limit:
		return false
	var goods := {}
	for order in orders:
		if not order is Dictionary or not order.get("good") is String or not _integer(order.get("qty"), ALL, Market.MAX_ORDER):
			return false
		var good: String = order["good"]
		if goods.has(good) or GameData.market(port, good).is_empty():
			return false
		if buying and not _integer(order.get("max_price", 0), 0, MAX_MONEY):
			return false
		goods[good] = true
		var list: Array = locations.get(good, [])
		list.append(port)
		locations[good] = list
	return true


static func _integer(value: Variant, minimum: int, maximum: int) -> bool:
	return World._is_num(value) and float(value) == floorf(float(value)) and value >= minimum and value <= maximum


static func access_error(fleet: Dictionary, spec: Dictionary, faction: String) -> String:
	if fleet.is_empty():
		return "missing_fleet"
	for stop in spec["stops"]:
		var port: String = stop["port"]
		var block := AccessRules.entry_block(faction, port, fleet["ships"])
		if block != "":
			return block
		if not AccessRules.can_trade(faction, port):
			return "no_free_trade"
	return ""


static func new_run() -> Dictionary:
	return {"stop": 0, "retry_day": 0, "reason": "", "sold": false, "started": false,
		"profit": 0, "start_t": 0.0, "wait": 0.0, "wait_since": -1.0, "laps": 0, "last": {}}


static func invalid_assignment(value: Variant) -> bool:
	if not value is Dictionary or spec_error(value.get("spec")) != "" or not value.get("run") is Dictionary:
		return true
	var run: Dictionary = value["run"]
	if run.is_empty():
		return false
	if not _integer(run.get("stop"), 0, value["spec"]["stops"].size() - 1) \
			or not _integer(run.get("retry_day"), 0, MAX_MONEY) or not _integer(run.get("laps"), 0, MAX_MONEY):
		return true
	if not run.get("reason") is String or not run.get("sold") is bool or not run.get("started") is bool:
		return true
	if not _integer(run.get("profit"), -MAX_MONEY, MAX_MONEY):
		return true
	for key in ["start_t", "wait", "wait_since"]:
		if not World._is_num(run.get(key)) or float(run[key]) < (-1.0 if key == "wait_since" else 0.0):
			return true
	return not _valid_last(run.get("last"))


static func _valid_last(last: Variant) -> bool:
	return last is Dictionary and (last.is_empty() or (_integer(last.get("profit"), -MAX_MONEY, MAX_MONEY)
		and World._is_num(last.get("seconds")) and float(last["seconds"]) > 0.0
		and World._is_num(last.get("wait")) and float(last["wait"]) >= 0.0))


static func running(fleet: Dictionary) -> bool:
	return not fleet.get("auto_route", {}).get("run", {}).is_empty()


static func ready_fleets(w: World) -> Array[int]:
	var ids: Array[int] = []
	for fleet in w.fleets:
		if fleet["state"] == "docked" and running(fleet) and w.day() >= int(fleet["auto_route"]["run"]["retry_day"]):
			ids.append(int(fleet["id"]))
	ids.sort()
	return ids


## Returns the shared gold after one visit. The caller saves the world and gold together.
static func visit(w: World, id: int, faction: String, gold: int) -> int:
	var fleet := w.fleet(id)
	var assignment: Dictionary = fleet["auto_route"]
	var spec: Dictionary = assignment["spec"]
	var run: Dictionary = assignment["run"]
	var stops: Array = spec["stops"]
	var at := int(run["stop"])
	var stop: Dictionary = stops[at]
	if fleet["port"] != stop["port"]:
		run["reason"] = "off_course"
		run["retry_day"] = 1 << 39   # arriving at an alternate port requires player intervention
		return gold
	if not AccessRules.can_trade(faction, stop["port"]):
		_wait(w, run, "no_free_trade")
		return gold
	_end_wait(w, run)
	if not run["sold"]:
		var sale := _sell(w, fleet, faction, stop)
		if sale["reason"] != "":
			_wait(w, run, sale["reason"])
			return gold
		gold += int(sale["total"])
		run["profit"] = int(run["profit"]) + int(sale["profit"])
		run["sold"] = true
		if at == 0:
			_wrap(w, run)
	var next := (at + 1) % stops.size()
	var dest: String = stops[next]["port"]
	if w.is_closed(dest, w.game_seconds):
		_wait(w, run, "port_closed")
		return gold
	var departure := w.plan_departure(id, dest, faction, gold)
	if not departure["ok"]:
		_wait(w, run, departure["reason"])
		return gold
	var purchase := _plan_purchases(w, fleet, faction, gold, spec, at, departure)
	if purchase["reason"] != "":
		_wait(w, run, purchase["reason"])
		return gold
	var sailed := _buy_and_depart(w, fleet, faction, gold, dest, spec["policy"], purchase["orders"])
	if not sailed["ok"]:
		_wait(w, run, sailed["reason"])
		return gold
	fleet["voyage"]["auto_route"] = true
	run["reason"] = ""
	run["stop"] = next
	run["sold"] = false
	run["retry_day"] = 0
	run["profit"] = int(run["profit"]) - int(sailed["cost"])
	return int(sailed["gold"])


static func _buy_and_depart(w: World, fleet: Dictionary, faction: String, gold: int, dest: String, policy: String, orders: Dictionary) -> Dictionary:
	var port: String = fleet["port"]
	var id := int(fleet["id"])
	var stocks: Dictionary = w.market.stocks[port].duplicate()
	var cargo: Array = fleet["cargo"].duplicate(true)
	for good in orders:
		var trade := Trade.buy(w, id, good, int(orders[good]), faction, gold)
		if not trade["ok"]:
			w.market.stocks[port] = stocks
			fleet["cargo"] = cargo
			return trade
		gold -= int(trade["total"])
	var departure := w.depart(id, dest, faction, gold, policy)
	if not departure["ok"]:
		w.market.stocks[port] = stocks
		fleet["cargo"] = cargo
		return departure
	departure["gold"] = gold - int(departure["cost"])
	return departure


static func _sell(w: World, fleet: Dictionary, faction: String, stop: Dictionary) -> Dictionary:
	var orders := {}
	var port: String = stop["port"]
	for order in stop["sells"]:
		var good: String = order["good"]
		var units := Trade.held(fleet, good)
		if int(order["qty"]) != ALL:
			units = mini(units, int(order["qty"]))
		if units > w.market.max_qty(port, good, Market.SELL):
			return {"reason": "market_full"}
		if units > 0:
			orders[good] = units
	var result := {"reason": "", "total": 0, "profit": 0}
	for good in orders:
		var sale := Trade.sell(w, int(fleet["id"]), good, orders[good], faction)
		Experience.sold(fleet, sale)
		result["total"] += int(sale["total"])
		result["profit"] += int(sale["profit"])
	return result


static func _wrap(w: World, run: Dictionary) -> void:
	if run["started"]:
		run["laps"] = int(run["laps"]) + 1
		run["last"] = {"profit": run["profit"], "seconds": w.game_seconds - float(run["start_t"]), "wait": run["wait"]}
	run["started"] = true
	run["start_t"] = w.game_seconds
	run["profit"] = 0
	run["wait"] = 0.0


static func _wait(w: World, run: Dictionary, reason: String) -> void:
	run["reason"] = reason
	run["retry_day"] = w.day() + 1
	if float(run["wait_since"]) < 0.0:
		run["wait_since"] = w.game_seconds


static func _end_wait(w: World, run: Dictionary) -> void:
	if float(run["wait_since"]) >= 0.0:
		run["wait"] = float(run["wait"]) + w.game_seconds - float(run["wait_since"])
		run["wait_since"] = -1.0


static func _plan_purchases(w: World, fleet: Dictionary, faction: String, gold: int, spec: Dictionary, at: int, departure: Dictionary) -> Dictionary:
	var stops: Array = spec["stops"]
	var stop: Dictionary = stops[at]
	var orders: Array = stop["buys"]
	if orders.is_empty():
		return {"reason": "", "orders": {}}
	if gold < int(spec["reserve"]):
		return {"reason": "route_reserve"}
	var capacity := Voyage.capacity(fleet["ships"], fleet.get("upgrades", []))
	var room := capacity - w.cargo_units(fleet)
	if room == 0:
		for order in orders:
			if Trade.held(fleet, order["good"]) > 0:
				return {"reason": "", "orders": {}}
		return {"reason": "no_space"}
	var dest: String = stops[(at + 1) % stops.size()]["port"]
	var reserve := _leg(fleet, faction, str(stop["port"]), dest, capacity)
	var cost := maxi(int(departure["cost"]), int(reserve["cost"])) if int(departure["cost"]) > 0 else 0
	var pocket := {"budget": gold - int(spec["reserve"]) - cost, "room": room, "orders": {}, "reason": "no_stock"}
	var all: Array = []
	for order in orders:
		if int(order["qty"]) == ALL:
			all.append(order)
		else:
			_plan_order(w, fleet, faction, spec, at, order, mini(int(order["qty"]), int(pocket["room"])), pocket)
	var shared := int(pocket["room"])
	for i in all.size():
		var share: int = shared / all.size() + int(i < shared % all.size())
		_plan_order(w, fleet, faction, spec, at, all[i], share, pocket)
	return {"reason": pocket["reason"] if pocket["orders"].is_empty() else "", "orders": pocket["orders"]}


static func _plan_order(w: World, fleet: Dictionary, faction: String, spec: Dictionary, at: int, order: Dictionary, limit: int, pocket: Dictionary) -> void:
	if limit <= 0:
		return
	var good: String = order["good"]
	var origin: String = spec["stops"][at]["port"]
	var sale := _sale_estimate(w, fleet, faction, spec["stops"], at, good)
	var buy_x := w.market.stock(origin, good)
	var premium := PriceCalc.premium_bp(faction, good, false)
	var max_price := int(order.get("max_price", 0))
	var buy_count := 0
	for i in mini(limit, int(floor(buy_x))):
		var cost := PriceCalc.buy_unit_cents(w.market.ref_price(origin, good, buy_x - float(i) - 0.5, w.day()), premium)
		if int(pocket["budget"]) < cost:
			pocket["reason"] = "no_gold"
			break
		if max_price > 0 and cost > max_price:
			pocket["reason"] = "route_price"
			break
		var expected := PriceCalc.sell_unit_cents(
			w.market.ref_price(sale["port"], good, float(sale["stock"]) + float(i) + 0.5, int(sale["day"])), float(sale["fresh"]))
		if (expected - cost) * 10000 < cost * int(spec["margin"]):
			pocket["reason"] = "route_margin"
			break
		buy_count += 1
		pocket["budget"] = int(pocket["budget"]) - cost
	if buy_count > 0:
		pocket["room"] = int(pocket["room"]) - buy_count
		pocket["orders"][good] = buy_count


static func _sale_estimate(w: World, fleet: Dictionary, faction: String, stops: Array, at: int, good: String) -> Dictionary:
	var capacity := Voyage.capacity(fleet["ships"], fleet.get("upgrades", []))
	var seconds := 0.0
	var previous: String = stops[at]["port"]
	for offset in range(1, stops.size()):
		var stop: Dictionary = stops[(at + offset) % stops.size()]
		var port: String = stop["port"]
		seconds += float(_leg(fleet, faction, previous, port, capacity)["seconds"])
		for order in stop["sells"]:
			if order["good"] == good:
				var day := int(floor((w.game_seconds + seconds) / World.day_seconds()))
				var target := float(GameData.market(port, good)["target"])
				var half_life := float(GameData.port(port)["half_life_days"])
				var stock := StockRecovery.recovered(w.market.stock(port, good), target, day - w.day(), half_life)
				var fresh := PriceCalc.freshness(float(GameData.good(good).get("decay", 0.0)), seconds / World.day_seconds())
				return {"port": port, "day": day, "stock": stock + Trade.held(fleet, good), "fresh": fresh}
		previous = port
	return {}


static func _leg(fleet: Dictionary, faction: String, origin: String, dest: String, cargo: int) -> Dictionary:
	var nm := GameData.routes.distance_nm(origin, dest)
	var speed := Voyage.fleet_speed(fleet["ships"], cargo, faction, origin, dest, fleet.get("upgrades", []))
	var seconds := Voyage.sail_seconds(nm, speed)
	return {"seconds": seconds, "cost": Voyage.route_cost(fleet["ships"], seconds / World.day_seconds(), faction, origin, dest)}
