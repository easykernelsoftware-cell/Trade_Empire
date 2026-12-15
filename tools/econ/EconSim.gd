class_name EconSim
extends RefCounted
## Economy simulator (design.md §5.4). Runs the real game rules (World, Trade, Market, Voyage) without nodes or saves:
## a fleet sails round trips A -> B -> A, buying at each end the cargo the greedy planner below picks, and every trade
## and arrival goes through the same code as the game. tools/econ_sim.gd prints the full report; the BuildCheck
## check (tools/checks/check_econ.gd) runs the pass criteria of §11.4 on a smaller budget.
##
## Assumptions (written into the report):
## - The player spends TAP_SEC seconds in each port trading (game time passes, stocks recover meanwhile).
## - Planner: one unit at a time, the unit with the highest expected margin at the other end (sell estimate = that
##   port's stock now, the arrival day's daily variation, freshness after the voyage), while the margin is > 0, the hold
##   has room and gold covers it plus the return voyage cost. It is greedy, not optimal: a lower bound for a player.
## - No AI traders yet (M5): stock shocks are injected by `shock` (fraction of target removed / added at every port).

const TAP_SEC := 8.0
const CENT := 100

var faction := ""
var ships: Array = ["sloop"]
var shock := 0.0   # 0.3: producers start 30 % over target, other markets 30 % under (cheap to buy, dear to sell); -0.3 the reverse

var w: World
var gold := 0   # cents
var planned := {}   # good_id -> units the planner bought (for the "never worth buying" list)


const REPEATS := 6   # repeat round trips per route, the same in the report and in BuildCheck


func _init(faction_id: String, ship_ids: Array = ["sloop"], shock_frac: float = 0.0) -> void:
	faction = faction_id
	ships = ship_ids
	shock = shock_frac


## A fresh world with the fleet docked at `port_id` and the start money.
func reset(port_id: String, start_gold_cents: int = -1) -> void:
	w = World.new()
	w.start(port_id, ships, 1)
	gold = Settings.i("economy", "startGold") * CENT if start_gold_cents < 0 else start_gold_cents
	if shock != 0.0:
		_apply_shock()


func _apply_shock() -> void:
	for pid in w.market.stocks:
		for gid in w.market.stocks[pid]:
			var t := float(GameData.market(pid, gid)["target"])
			var produced: bool = gid in GameData.port(pid).get("produces", []) or gid in GameData.port(pid).get("reexport", [])
			w.market.stocks[pid][gid] = maxf(1.0, t * (1.0 + shock if produced else 1.0 - shock))   # shock > 0 favours the player


func fleet() -> Dictionary:
	return w.fleets[0]


## Every port pair (A != B) this faction may sail and trade at both ends.
static func route_pairs(faction_id: String) -> Array:
	var out := []
	for a in GameData.ports:
		for b in GameData.ports:
			var ai := str(a["port_id"])
			var bi := str(b["port_id"])
			if ai == bi or not GameData.routes.has_route(ai, bi):
				continue
			if not (AccessRules.can_trade(faction_id, ai) and AccessRules.can_trade(faction_id, bi)):
				continue
			if AccessRules.entry_block(faction_id, ai, ["sloop"]) != "" or AccessRules.entry_block(faction_id, bi, ["sloop"]) != "":
				continue
			out.append([ai, bi])
	return out


## One round trip from the current port to `to_id` and back. Returns {"ok", "profit", "seconds", "spent", "reason"}:
## profit = gold after - gold before (cents), seconds = sailing + trading time, spent = the largest drop of gold below
## the starting balance during the trip (the working capital the trip really needs).
func round_trip(to_id: String) -> Dictionary:
	var home := str(fleet()["port"])
	var g0 := gold
	var low := gold
	var t0 := w.game_seconds
	var out := {"ok": false, "profit": 0, "seconds": 0.0, "spent": 0, "reason": ""}
	for dest in [to_id, home]:
		var leg := _leg(dest)
		low = mini(low, int(leg["low"]))
		if not leg["ok"]:
			out["reason"] = leg["reason"]
			return out
	out["spent"] = g0 - low
	out["ok"] = true
	out["profit"] = gold - g0
	out["seconds"] = w.game_seconds - t0
	return out


## Trade at the current port, sail to `dest`, arrive and sell everything sellable there. "low" = lowest gold on the way
## (after buying and paying the voyage, before selling).
func _leg(dest: String) -> Dictionary:
	var here := str(fleet()["port"])
	_advance(TAP_SEC)
	if not w.plan_departure(1, dest, faction, gold)["ok"]:
		return {"ok": false, "reason": "depart:" + str(w.plan_departure(1, dest, faction, gold)["reason"]), "low": gold}
	_buy_plan(here, dest)
	var plan := w.depart(1, dest, faction, gold)
	if not plan["ok"]:
		return {"ok": false, "reason": "depart:" + str(plan["reason"]), "low": gold}
	gold -= int(plan["cost"])
	var low := gold
	_advance(float(fleet()["voyage"]["eta"]) - w.game_seconds + 0.001)
	if str(fleet()["state"]) != "docked" or str(fleet()["port"]) != dest:
		return {"ok": false, "reason": "arrival", "low": low}
	w.inbox.clear()
	_sell_all()
	return {"ok": true, "reason": "", "low": low}


func _advance(sec: float) -> void:
	w.advance(sec, false, faction)


func _sell_all() -> void:
	var goods := {}
	for lot in fleet()["cargo"]:
		goods[str(lot["good"])] = true
	for gid in goods:
		var n := Trade.held(fleet(), gid)
		if n <= 0 or not w.market.trades(str(fleet()["port"]), gid):
			continue
		var r := Trade.sell(w, 1, gid, n, faction)
		if r["ok"]:
			gold += int(r["total"])


## Greedy unit-by-unit plan (see the header), then the real purchases through Trade.buy (one order per good).
## The sale is estimated for the arrival with a full hold (slowest case): the arrival day's variation, the destination
## stock after the recovery of the days crossed, freshness after that voyage.
func _buy_plan(here: String, dest: String) -> void:
	var units := {}   # good -> planned qty
	var room := Voyage.capacity(ships) - w.cargo_units(fleet())
	var budget := gold - _return_cost_reserve(here, dest)
	var sec := Voyage.sail_seconds(GameData.routes.distance_nm(here, dest),
		Voyage.fleet_speed(ships, Voyage.capacity(ships), faction, here, dest))
	var days := sec / World.day_seconds()
	var day_arr := int(floor((w.game_seconds + sec) / World.day_seconds()))
	var buy_x := {}
	var sell_x := {}
	for gid in GameData.port(here).get("trades", []):
		if w.market.trades(dest, gid):
			buy_x[gid] = w.market.stock(here, gid)
			var m := GameData.market(dest, gid)
			sell_x[gid] = StockRecovery.recovered(w.market.stock(dest, gid), float(m["target"]), float(day_arr - w.day()),
				float(GameData.port(dest)["half_life_days"]))
	while room > 0:
		var best := ""
		var best_margin := 0
		var best_cost := 0
		for gid in buy_x:
			if buy_x[gid] < 1.0:
				continue
			var cost := PriceCalc.buy_unit_cents(w.market.ref_price(here, gid, buy_x[gid] - 0.5, w.day()),
				PriceCalc.premium_bp(faction, gid, false))   # the premium Trade.buy charges (no trading posts before M5)
			var fresh := PriceCalc.freshness(float(GameData.good(gid).get("decay", 0.0)), days)
			var value := PriceCalc.sell_unit_cents(w.market.ref_price(dest, gid, sell_x[gid] + 0.5, day_arr), fresh)
			if value - cost > best_margin and cost <= budget:
				best = gid
				best_margin = value - cost
				best_cost = cost
		if best == "":
			break
		units[best] = int(units.get(best, 0)) + 1
		buy_x[best] -= 1.0
		sell_x[best] += 1.0
		budget -= best_cost
		room -= 1
	for gid in units:
		var r := Trade.buy(w, 1, gid, int(units[gid]), faction, gold)
		if r["ok"]:
			gold -= int(r["total"])
			planned[gid] = int(planned.get(gid, 0)) + int(units[gid])


## Gold kept back so the fleet can always sail home: this leg's cost (full hold, slowest case) plus the way back.
func _return_cost_reserve(here: String, dest: String) -> int:
	var nm := GameData.routes.distance_nm(here, dest)
	var slow := Voyage.fleet_speed(ships, Voyage.capacity(ships), faction, here, dest)
	var days := Voyage.sail_seconds(nm, slow) / World.day_seconds()
	return 2 * Voyage.cost_cents(ships, days)


# ---- measurements ----

## First round trip from a fresh start and the average of `repeats` more on the same world.
## {"ok", "first_profit", "first_sec", "first_per_1000", "rep_profit", "rep_sec", "rep_per_1000", "first_pm", "rep_pm"}
## (pm = G per minute; per_1000 = profit per 1000G of working capital the trip needed)
func measure_route(a: String, b: String, repeats: int, start_gold_cents: int = -1) -> Dictionary:
	reset(a, start_gold_cents)
	var first := round_trip(b)
	if not first["ok"]:
		return {"ok": false, "reason": first["reason"]}
	var out := {"ok": true, "first_profit": int(first["profit"]), "first_sec": float(first["seconds"]),
		"first_per_1000": float(first["profit"]) / maxf(1.0, float(first["spent"])) * 1000.0}
	var p := 0
	var s := 0.0
	var n := 0
	var spent := 0
	for i in repeats:
		var r := round_trip(b)
		if not r["ok"]:
			break
		p += int(r["profit"])
		s += float(r["seconds"])
		spent += int(r["spent"])
		n += 1
	out["rep_profit"] = p / maxi(1, n)
	out["rep_per_1000"] = float(p) / maxf(1.0, float(spent)) * 1000.0
	out["rep_sec"] = s / maxf(1.0, float(n))
	out["first_pm"] = float(out["first_profit"]) / CENT / (float(out["first_sec"]) / 60.0)
	out["rep_pm"] = float(p) / CENT / (s / 60.0) if n > 0 and s > 0.0 else 0.0
	return out


## Round trips (profit reinvested: more gold buys more cargo) until the gold reaches `price_g` (the ship can be bought).
## {"trips" (-1 if not within `limit`), "seconds" (game time that really passed)}.
func trips_until(a: String, b: String, price_g: int, limit: int) -> Dictionary:
	reset(a)
	var t0 := w.game_seconds
	if gold >= price_g * CENT:
		return {"trips": 0, "seconds": 0.0}
	for i in limit:
		if not round_trip(b)["ok"]:
			break
		if gold >= price_g * CENT:
			return {"trips": i + 1, "seconds": w.game_seconds - t0}
	return {"trips": -1, "seconds": w.game_seconds - t0}


## Same port, buy then sell straight back through Market.trade (the real stock changes), restoring the stock after
## each case: worst (largest) net over every premium combination, good, day, stock level and quantity. Stock levels:
## the target (quantities in `qtys`, "all" = every whole unit) and fractional / low / high levels (1 unit and the
## whole stock at once, "max").
## Every value must be < 0. Returns {"worst", "where", "cases"}.
static func same_port_worst(days: int, qtys: Array) -> Dictionary:
	var premiums := _premium_combos()
	var worst := -2147483647
	var where := ""
	var cases := 0
	var m := Market.new()
	m.reset()
	for pid in m.stocks:
		for gid in m.stocks[pid]:
			var t := float(GameData.market(pid, gid)["target"])
			var levels := [[t, qtys], [t - 0.37, [1, "max"]], [1.25, [1]], [2.5, [1, 2]], [t * 1.6 + 0.37, [1, "max"]]]
			for d in days:
				for prem in premiums:
					for lv in levels:
						m.stocks[pid][gid] = float(lv[0])
						var r := _same_port_case(m, pid, gid, d, prem, lv[1])
						cases += int(r["cases"])
						if int(r["worst"]) > worst:
							worst = int(r["worst"])
							where = "%s/%s day %d premium %d bp stock %.2f qty %d" % [pid, gid, d, prem, float(lv[0]), int(r["qty"])]
			m.stocks[pid][gid] = t
	return {"worst": worst, "where": where, "cases": cases}


static func _same_port_case(m: Market, pid: String, gid: String, d: int, prem: int, qtys: Array) -> Dictionary:
	var out := {"worst": -2147483647, "qty": 0, "cases": 0}
	var x0 := m.stock(pid, gid)
	var stock := int(floor(x0))
	var list: Array = []
	for q in qtys:
		if str(q) == "all":
			for i in stock:
				list.append(i + 1)
		elif str(q) == "max":
			list.append(stock)
		else:
			list.append(mini(int(q), stock))
	for q in list:
		if q <= 0:
			continue
		var b := m.trade(pid, gid, q, Market.BUY, d, prem)
		if not b["ok"]:
			continue
		var s := m.trade(pid, gid, q, Market.SELL, d, prem)
		m.stocks[pid][gid] = x0
		if not s["ok"]:
			continue
		var net := int(s["total"]) - int(b["total"])
		out["cases"] = int(out["cases"]) + 1
		if net > int(out["worst"]):
			out["worst"] = net
			out["qty"] = q
	return out


## Every premium the rules can produce: base, faction cut, trading post cut, both, and the 2 % floor.
static func _premium_combos() -> Array:
	var base := Settings.i("economy", "premiumBp")
	var cut := 0
	for f in GameData.factions:
		cut = maxi(cut, int(f.get("effects", {}).get("premium_cut", {}).get("bp", 0)))
	var post := Settings.i("economy", "postCutBp")
	var out := []
	for p in [base, base - cut, base - post, base - cut - post, PriceCalc.MIN_PREMIUM_BP]:
		var c := clampi(p, PriceCalc.MIN_PREMIUM_BP, PriceCalc.MAX_PREMIUM_BP)
		if not c in out:
			out.append(c)
	return out


## Normal-stock price gap per good: highest sale price (stock at target, no daily variation) over the lowest buy price
## with `premium_bp`. §5.4 target: <= 2.4 with no discount, <= 2.6 with the largest discount.
static func price_gaps(premium_bp: int) -> Dictionary:
	var out := {}
	for g in GameData.goods:
		var gid := str(g["id"])
		var hi := 0.0
		var lo := INF
		for p in GameData.ports:
			var m := GameData.market(str(p["port_id"]), gid)
			if m.is_empty():
				continue
			var v := float(g["base"]) * float(m["factor"])
			hi = maxf(hi, v)
			lo = minf(lo, v * (1.0 + premium_bp / 10000.0))
		if lo < INF:
			out[gid] = hi / lo
	return out


# ---- route tables and verdicts ----

## Every route of the faction with the given ships, profitable on repeat, sorted by repeat G/min (best first).
## Row: measure_route() plus "a", "b", "region" ("" when the ports lie in different regions).
static func route_table(faction_id: String, ship_ids: Array, repeats: int, start_gold_cents: int = -1) -> Array:
	var rows := []
	for pair in route_pairs(faction_id):
		var sim := EconSim.new(faction_id, ship_ids)
		var r := sim.measure_route(pair[0], pair[1], repeats, start_gold_cents)
		if not r["ok"] or int(r["first_profit"]) <= 0 or float(r["rep_pm"]) <= 0.0:
			continue
		r["a"] = pair[0]
		r["b"] = pair[1]
		r["region"] = Voyage.route_region(pair[0], pair[1])
		rows.append(r)
	rows.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["rep_pm"]) > float(y["rep_pm"]))
	return rows


static func _same_route(x: Dictionary, y: Dictionary) -> bool:
	return (x["a"] == y["a"] and x["b"] == y["b"]) or (x["a"] == y["b"] and x["b"] == y["a"])


## §11.4 "two different routes each with a reason to choose it" (M2 plan, assumption I), on the start sloop with
## REPEATS repeat trips: route 1 = best repeat G/min; route 2 = a different route (not route 1 reversed) within 20 %
## of route 1's repeat G/min that beats route 1 on another measure: first-trip profit per 1000G of working capital, or
## repeat profit per round trip. (Ship types are compared in the report, not in this verdict.)
static func two_routes(rows: Array) -> Dictionary:
	if rows.size() < 2:
		return {"ok": false, "why": "fewer than two profitable sloop routes"}
	var r1: Dictionary = rows[0]
	for r2 in rows.slice(1):
		if _same_route(r1, r2):
			continue
		var gap := 1.0 - float(r2["rep_pm"]) / float(r1["rep_pm"])
		if gap > 0.2:
			break   # rows are sorted: every later route is further behind
		var reason := _better_at(r1, r2)
		if reason != "":
			return {"ok": true, "why": "%s > %s is the best repeat route (%.1f G/min); %s > %s is %.0f %% behind (%.1f G/min) but has %s."
				% [r1["a"], r1["b"], r1["rep_pm"], r2["a"], r2["b"], gap * 100.0, r2["rep_pm"], reason]}
	return {"ok": false, "why": "no route within 20 %% of %s > %s (%.1f G/min) beats it on any other measure"
		% [r1["a"], r1["b"], r1["rep_pm"]]}


## What r2 does better than r1, or "".
static func _better_at(r1: Dictionary, r2: Dictionary) -> String:
	if float(r2["first_per_1000"]) > float(r1["first_per_1000"]):
		return "more first-trip profit per 1000G (%.0f vs %.0f)" % [r2["first_per_1000"], r1["first_per_1000"]]
	if int(r2["rep_profit"]) > int(r1["rep_profit"]):
		return "more profit per round trip (%.0fG vs %.0fG: fewer port visits, more per voyage left running while away)" \
			% [r2["rep_profit"] / 100.0, r1["rep_profit"] / 100.0]
	return ""


## §5.4 diversity: per region, the spread of the top 3 distinct routes' repeat G/min (1 - third / first).
static func region_spread(rows: Array) -> String:
	var parts := []
	var regions := {}
	for r in rows:
		if r["region"] != "":
			regions[r["region"]] = true
	for reg in regions:
		var top := []
		for r in rows:
			if r["region"] != reg:
				continue
			var dup := false
			for x in top:
				dup = dup or _same_route(x, r)
			if not dup:
				top.append(r)
			if top.size() == 3:
				break
		if top.size() < 3:
			parts.append("%s: only %d routes" % [reg, top.size()])
		else:
			parts.append("%s %.0f %% (%.1f / %.1f / %.1f)" % [reg, (1.0 - top[2]["rep_pm"] / top[0]["rep_pm"]) * 100.0,
				top[0]["rep_pm"], top[1]["rep_pm"], top[2]["rep_pm"]])
	return ", ".join(parts) if not parts.is_empty() else "no single-region routes"
