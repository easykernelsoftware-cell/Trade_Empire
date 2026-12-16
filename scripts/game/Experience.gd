class_name Experience
extends RefCounted
## A fleet settles the preceding port visit when it leaves. Splitting the sale does not multiply XP.

const HISTORY := 8
const FIRST_PORT_XP := 15.0
const WIN_XP := 30.0
const CONTRACT_XP := 20.0


static func initial() -> Dictionary:
	return {"due": 0.0, "visited": {}, "history": []}


static func needed(level: int) -> float:
	return 100.0 + (level - 1) * 25.0


static func visit(w: World, port: String) -> void:
	if not w.progression["visited"].has(port):
		w.progression["visited"][port] = true
		w.progression["due"] += FIRST_PORT_XP


static func sold(fleet: Dictionary, sale: Dictionary) -> void:
	var pending: Dictionary = fleet.get("trade_xp", {})
	for key in sale.get("by_route", {}):
		var ports: PackedStringArray = key.split(">")
		if ports.size() != 2:
			continue
		ports.sort()
		var route := ">".join(ports)
		pending[route] = int(pending.get(route, 0)) + int(sale["by_route"][key])
	fleet["trade_xp"] = pending


static func close_visit(w: World, fleet: Dictionary) -> void:
	var pending: Dictionary = fleet.get("trade_xp", {})
	if pending.is_empty():
		return
	var history: Array = w.progression["history"]
	var earned := 0.0
	for key in pending:
		var profit := int(pending[key])
		if profit <= 0:
			continue
		var seen := 0
		for visit_routes in history:
			seen += int(key in visit_routes)
		var multiplier := maxf(0.2, 1.0 - 0.2 * seen)
		earned += sqrt(float(profit) / 100.0) * multiplier
	history.append(pending.keys())
	if history.size() > HISTORY:
		history.pop_front()
	w.progression["due"] += earned
	fleet.erase("trade_xp")


static func valid(data: Variant) -> bool:
	if not data is Dictionary or not World._is_num(data.get("due")) or float(data["due"]) < 0.0:
		return false
	if not data.get("visited") is Dictionary or not data.get("history") is Array or data["history"].size() > HISTORY:
		return false
	for port in data["visited"]:
		if not port is String or GameData.port(port).is_empty() or data["visited"][port] != true:
			return false
	for keys in data["history"]:
		if not keys is Array:
			return false
		for key in keys:
			if not _route(key):
				return false
	return true


static func valid_pending(pending: Variant) -> bool:
	if not pending is Dictionary:
		return false
	for key in pending:
		if not _route(key) or not AutoRoutes._integer(pending[key], -(1 << 60), 1 << 60):
			return false
	return true


static func _route(s: Variant) -> bool:
	if not s is String:
		return false
	var ports: PackedStringArray = s.split(">")
	return ports.size() == 2 and not GameData.port(ports[0]).is_empty() and not GameData.port(ports[1]).is_empty()
