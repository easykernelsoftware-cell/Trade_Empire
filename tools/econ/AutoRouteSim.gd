class_name AutoRouteSim
extends RefCounted
## Drives the same AutoRoutes.visit used by GameState. The comparison resets stocks
## at the route's ports before each visit while preserving all other game rules.

const LAP_COUNT := 7
const STEP := 0.25
const TIME_LIMIT := 1800.0


static func examples() -> Array:
	return [
		{"stops": [
			{"port": "nagasaki", "buys": [order("silver"), order("lacquerware")], "sells": [order("raw_silk")]},
			{"port": "hirado", "buys": [order("raw_silk")], "sells": [order("silver"), order("lacquerware")]},
		], "margin": AutoRoutes.DEFAULT_MARGIN, "reserve": 0, "policy": "fight"},
		{"stops": [
			{"port": "nagasaki", "buys": [order("silver"), order("lacquerware")], "sells": [order("raw_silk")]},
			{"port": "hirado", "buys": [order("raw_silk")], "sells": [order("lacquerware")]},
			{"port": "naha", "buys": [], "sells": [order("silver")]},
		], "margin": AutoRoutes.DEFAULT_MARGIN, "reserve": 0, "policy": "fight"},
	]


static func order(good: String, qty: int = 0, max_price: int = 0) -> Dictionary:
	return {"good": good, "qty": qty, "max_price": max_price}


static func measure(spec: Dictionary, reset_stocks: bool = false) -> Dictionary:
	var w := World.new()
	w.start(spec["stops"][0]["port"], ["sloop"])
	w.pirates = false
	var f := w.fleet(1)
	f["auto_route"] = {"spec": spec.duplicate(true), "run": AutoRoutes.new_run()}
	var run: Dictionary = f["auto_route"]["run"]
	var gold := 500000
	var markets := Market.new()
	markets.reset()
	var laps := []
	while laps.size() < LAP_COUNT and w.game_seconds < TIME_LIMIT:
		if not AutoRoutes.ready_fleets(w).is_empty():
			if reset_stocks:
				for stop in spec["stops"]:
					var port: String = stop["port"]
					w.market.stocks[port] = markets.stocks[port].duplicate()
			gold = AutoRoutes.visit(w, 1, "japan", gold)
			if int(run["laps"]) > laps.size():
				laps.append(run["last"].duplicate())
		w.inbox.clear()
		w.advance(STEP, "japan")
	var stocks := {}
	for stop in spec["stops"]:
		var port: String = stop["port"]
		stocks[port] = w.market.stocks[port].duplicate()
	return {"laps": laps, "stocks": stocks, "remaining_gold": gold, "last_reason": run["reason"]}


static func average(laps: Array) -> Dictionary:
	var profit := 0
	var seconds := 0.0
	var wait := 0.0
	for lap in laps:
		profit += int(lap["profit"])
		seconds += float(lap["seconds"])
		wait += float(lap["wait"])
	var count := maxi(1, laps.size())
	return {"profit": float(profit) / count / 100.0, "pm": 60.0 * profit / 100.0 / maxf(0.001, seconds),
		"seconds": seconds / count, "wait": wait / count}
