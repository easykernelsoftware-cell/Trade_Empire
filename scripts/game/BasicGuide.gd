class_name BasicGuide
extends RefCounted
## Save only the highest observed milestone and the most recent profitable manual leg.

enum { OPEN, BUY, SAIL, SELL, UNLOCK, AUTO, DONE }


static func fresh() -> Dictionary:
	return {"step": OPEN, "tip_seen": false, "last_leg": {}}


static func valid(data: Variant) -> bool:
	if not data is Dictionary:
		return false
	if data.is_empty():
		return true
	if not AutoRoutes._integer(data.get("step"), OPEN, DONE) or not data.get("tip_seen") is bool:
		return false
	var leg: Variant = data.get("last_leg")
	if not leg is Dictionary:
		return false
	# A leg that no longer pays (v0.19 port split) is only a stale hint: prefill() skips it, the save stays valid.
	return leg.is_empty() or (leg.get("a") is String and leg.get("b") is String
		and leg.get("outbound") is String and leg.get("inbound") == "")


static func step() -> int:
	return int(SaveData.basic_guide.get("step", DONE))


static func reach(next: int) -> void:
	if step() < next:
		SaveData.basic_guide["step"] = next


static func partner() -> String:
	for id in Tutorial.route(SaveData.faction):
		if id != SaveData.start_port:
			return id
	return ""


static func best_good(from: String, to: String) -> String:
	var best := ""
	var margin := 0
	for good in GameData.port(from).get("trades", []):
		if TradeLoop.good_error(from, to, good) != "":
			continue
		var diff := Market.fixed_price(to, good) - Market.fixed_price(from, good)
		if diff > margin:
			best = good
			margin = diff
	return best


static func record_sale(port: String, good: String, sale: Dictionary) -> void:
	if step() == DONE:
		return
	var cross_port := false
	for key in sale["by_route"]:
		var origin := str(key).get_slice(">", 0)
		if origin == port:
			continue
		cross_port = true
		if int(sale["by_route"][key]) > 0 and TradeLoop.good_error(origin, port, good) == "":
			SaveData.basic_guide["last_leg"] = {"a": origin, "b": port, "outbound": good, "inbound": ""}
	if cross_port:
		reach(UNLOCK)


static func prefill() -> Dictionary:
	var last: Dictionary = SaveData.basic_guide.get("last_leg", {})
	if not last.is_empty() and TradeLoop.good_error(last["a"], last["b"], last["outbound"]) == "" \
			and TradeLoop.draft_valid(TradeLoop.normalize(last), GameState.world().unlocked_ports):
		return last.duplicate()
	var home := SaveData.start_port
	var away := partner()
	var out := best_good(home, away)
	if out == "":
		out = best_good(away, home)
		return {"a": away, "b": home, "outbound": out, "inbound": ""}
	return {"a": home, "b": away, "outbound": out, "inbound": ""}


static func cheapest_locked() -> String:
	var best := ""
	var lowest := 1 << 32
	for port in GameData.ports:
		var id: String = port["port_id"]
		var cost := World.port_unlock_cost(id)
		if cost > 0 and cost < lowest and not GameState.world().port_unlocked(id):
			best = id
			lowest = cost
	return best


static func target_port() -> String:
	match step():
		OPEN, BUY: return SaveData.start_port
		SAIL: return partner()
		SELL: return str(GameState.main_fleet().get("voyage", {}).get("to", partner()))
		UNLOCK: return cheapest_locked()
	return ""


static func target_good(port: String) -> String:
	if step() == BUY and port == SaveData.start_port:
		return best_good(port, partner())
	if step() == SELL and port == target_port():
		for lot in GameState.main_fleet().get("cargo", []):
			var id: String = lot["good"]
			if GameData.port_buys(port, id) and int(lot["qty"]) * Market.fixed_price(port, id) > int(lot["cost"]):
				return id
	return ""
