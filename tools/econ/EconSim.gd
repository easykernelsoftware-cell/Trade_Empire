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
##   port's stock now, the arrival day's daily variation, freshness after the voyage), while the margin is at least
##   MIN_MARGIN_BP of the unit's cost, the hold has room and gold covers it plus the return voyage cost. The minimum
##   margin (like the automatic route's, design.md §9.3) keeps a big hold from draining both markets for nothing on
##   every trip. It is greedy, not optimal.
## - Two fleets (M3, design.md §11.1 slice): both sail in the same world on one purse, events in game-time order.
## - No AI traders yet (M5): stock shocks are injected by `shock` (fraction of target removed / added at every port).

const TAP_SEC := 8.0
const CENT := 100

var faction := ""
var ships: Array = ["sloop"]
var shock := 0.0   # 0.3: producers start 30 % over target, other markets 30 % under (cheap to buy, dear to sell); -0.3 the reverse

var w: World
var gold := 0   # cents
var planned := {}   # good_id -> units the planner bought (for the "never worth buying" list)
var pirates := false   # M3-4: pirates off by default (trade economy alone); on, voyages meet them (fight policy)
var hold_back := 0   # cents the planner leaves untouched (two fleets: the other fleet's voyage costs)


const REPEATS := 6   # repeat round trips per route, the same in the report and in BuildCheck

const MIN_MARGIN_BP := 1500   # planner: skip a unit whose expected margin is below 15 % of its cost
static var min_margin_bp := MIN_MARGIN_BP   # tuning runs may change it; the report and BuildCheck use the constant


func _init(faction_id: String, ship_ids: Array = ["sloop"], shock_frac: float = 0.0) -> void:
	faction = faction_id
	ships = ship_ids
	shock = shock_frac


## A fresh world with the fleet docked at `port_id` and the start money.
func reset(port_id: String, start_gold_cents: int = -1) -> void:
	w = World.new()
	w.pirates = pirates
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


func fleet(id: int = 1) -> Dictionary:
	return w.fleet(id)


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
	_advance(TAP_SEC)
	var out := _buy_and_depart(1, dest)
	if not out["ok"]:
		return out
	_advance(float(fleet()["voyage"]["eta"]) - w.game_seconds + 0.001)
	if str(fleet()["state"]) != "docked" or str(fleet()["port"]) != dest:
		return {"ok": false, "reason": "arrival", "low": out["low"]}
	w.inbox.clear()
	_sell_all(1)
	return out


## Buys the planned cargo for `dest` at the fleet's port and departs. {"ok", "reason", "low" (gold after paying)}.
func _buy_and_depart(fid: int, dest: String) -> Dictionary:
	var here := str(fleet(fid)["port"])
	var check := w.plan_departure(fid, dest, faction, gold)
	if not check["ok"]:
		return {"ok": false, "reason": "depart:" + str(check["reason"]), "low": gold}
	_buy_plan(fid, here, dest)
	var plan := w.depart(fid, dest, faction, gold)
	if not plan["ok"]:
		return {"ok": false, "reason": "depart:" + str(plan["reason"]), "low": gold}
	gold -= int(plan["cost"])
	return {"ok": true, "reason": "", "low": gold}


func _advance(sec: float) -> void:
	w.advance(sec, false, faction)
	gold += w.take_gold_due()


func _sell_all(fid: int) -> void:
	var goods := {}
	for lot in fleet(fid)["cargo"]:
		goods[str(lot["good"])] = true
	for gid in goods:
		var n := Trade.held(fleet(fid), gid)
		if n <= 0 or not w.market.trades(str(fleet(fid)["port"]), gid):
			continue
		var r := Trade.sell(w, fid, gid, n, faction)
		if r["ok"]:
			gold += int(r["total"])


## Greedy unit-by-unit plan (see the header), then the real purchases through Trade.buy (one order per good).
## The sale is estimated for the arrival with a full hold (slowest case): the arrival day's variation, the destination
## stock after the recovery of the days crossed, freshness after that voyage.
func _buy_plan(fid: int, here: String, dest: String) -> void:
	var units := {}   # good -> planned qty
	var hulls: Array = fleet(fid)["ships"]
	var ups: Array = fleet(fid).get("upgrades", [])
	var room := Voyage.capacity(hulls, ups) - w.cargo_units(fleet(fid))
	var budget := gold - _return_cost_reserve(hulls, here, dest, ups) - hold_back
	var sec := Voyage.sail_seconds(GameData.routes.distance_nm(here, dest),
		Voyage.fleet_speed(hulls, Voyage.capacity(hulls, ups), faction, here, dest, ups))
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
			if value - cost > best_margin and cost <= budget and (value - cost) * 10000 >= cost * min_margin_bp:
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
		var r := Trade.buy(w, fid, gid, int(units[gid]), faction, gold)
		if r["ok"]:
			gold -= int(r["total"])
			planned[gid] = int(planned.get(gid, 0)) + int(units[gid])


## Gold kept back so the fleet can always sail home: this leg's cost (full hold, slowest case) plus the way back.
func _return_cost_reserve(hulls: Array, here: String, dest: String, ups: Array = []) -> int:
	var nm := GameData.routes.distance_nm(here, dest)
	var slow := Voyage.fleet_speed(hulls, Voyage.capacity(hulls, ups), faction, here, dest, ups)
	var days := Voyage.sail_seconds(nm, slow) / World.day_seconds()
	return 2 * Voyage.cost_cents(hulls, days)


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
		return {"trips": 0, "seconds": 0.0, "reason": ""}
	for i in limit:
		var r := round_trip(b)
		if not r["ok"]:
			return {"trips": -1, "seconds": w.game_seconds - t0, "reason": str(r["reason"])}
		if gold >= price_g * CENT:
			return {"trips": i + 1, "seconds": w.game_seconds - t0, "reason": ""}
	return {"trips": -1, "seconds": w.game_seconds - t0, "reason": "limit"}


## The tutorial's first round trip (design.md §7.2, §8.1): from a fresh start at `a`, buy exactly `out_cargo`
## ({good: qty}), sail to `b`, sell it all, buy `back_cargo`, sail home, sell it all. {"ok", "profit", "outlay", "reason"}
## (cents; outlay = both purchases plus both voyage costs, which §7.2 caps at the start money).
func guided_round_trip(a: String, b: String, out_cargo: Dictionary, back_cargo: Dictionary) -> Dictionary:
	reset(a)
	var g0 := gold
	var outlay := 0
	for step in [[b, out_cargo], [a, back_cargo]]:
		_advance(TAP_SEC)
		for gid in step[1]:
			var r := Trade.buy(w, 1, str(gid), int(step[1][gid]), faction, gold)
			if not r["ok"]:
				return {"ok": false, "profit": 0, "outlay": 0, "reason": "buy %s: %s" % [gid, r.get("reason", "")]}
			gold -= int(r["total"])
			outlay += int(r["total"])
		var plan := w.depart(1, str(step[0]), faction, gold)
		if not plan["ok"]:
			return {"ok": false, "profit": 0, "outlay": 0, "reason": "depart:" + str(plan["reason"])}
		gold -= int(plan["cost"])
		outlay += int(plan["cost"])
		_advance(float(fleet()["voyage"]["eta"]) - w.game_seconds + 0.001)
		if str(fleet()["port"]) != str(step[0]) or str(fleet()["state"]) != "docked":
			return {"ok": false, "profit": 0, "outlay": 0, "reason": "arrival"}
		w.inbox.clear()
		_sell_all(1)
	return {"ok": true, "profit": gold - g0, "outlay": outlay, "reason": ""}


## Next ship after the first (design.md §11.1 slice: up to two fleets). Call on a world where fleet 1 lies at
## route1[0] with the gold that just reached the first ship's price. Fleet 1 keeps looping route1; as soon as fleet 1
## is home with `price_paid_g` plus the start money (working capital for both fleets) the purse buys `ship2`, which
## becomes fleet 2 at that port, sails to route2[0] and loops route2. Both fleets share the purse and events run in
## game-time order with the same timing as round_trip(): a fleet sells everything when it docks, then trades TAP_SEC,
## buys for the next leg and departs; while buying it leaves the other fleet's next two legs of voyage cost untouched.
## Counts fleet 1's round trips from the call until the gold (after the second ship) reaches `price_g`, a trip under
## way counted as one (as trips_until counts the trip whose sale reached the price).
## {"trips" (-1 if not within `limit`), "seconds", "bought_after" (fleet 1 trips before buying), "reason"}.
func trips_until_two_fleets(route1: Array, ship2: Array, route2: Array, price_paid_g: int, price_g: int, limit: int) -> Dictionary:
	var t0 := w.game_seconds
	var next := {1: route1[1], 2: ""}
	var routes := {1: route1, 2: route2}
	var act := {1: w.game_seconds + TAP_SEC, 2: INF}   # next buy-and-depart time
	var sell := {1: INF, 2: INF}   # next arrival (sale) time
	var done := 0
	var bought := -1
	var capital := (price_paid_g + Settings.i("economy", "startGold")) * CENT
	while done < limit:
		var fid := 1
		var t := INF
		var selling := false
		for k in [1, 2]:   # earliest event; at the same time a sale before a departure, fleet 1 first
			if float(sell[k]) < t or (float(sell[k]) == t and not selling):
				t = float(sell[k])
				fid = k
				selling = true
			if float(act[k]) < t:
				t = float(act[k])
				fid = k
				selling = false
		if t > w.game_seconds:
			_advance(t - w.game_seconds)
		w.inbox.clear()
		var f := fleet(fid)
		if str(f["state"]) != "docked":
			return {"trips": -1, "seconds": w.game_seconds - t0, "bought_after": bought, "reason": "fleet %d not docked" % fid}
		if selling:
			_sell_all(fid)
			sell[fid] = INF
			act[fid] = w.game_seconds + TAP_SEC
			var home: bool = fid == 1 and str(f["port"]) == route1[0]
			if home:
				done += 1
			if bought >= 0 and gold >= price_g * CENT:
				return {"trips": done if home else done + 1, "seconds": w.game_seconds - t0, "bought_after": bought, "reason": ""}
			continue
		if fid == 1 and bought < 0 and str(f["port"]) == route1[0] and gold >= capital:
			gold -= price_paid_g * CENT
			w.fleets.append({"id": 2, "ships": ship2.duplicate(), "port": str(f["port"]), "state": "docked", "cargo": [], "voyage": {}})
			next[2] = route2[0] if str(f["port"]) != route2[0] else route2[1]
			act[2] = w.game_seconds + TAP_SEC
			bought = done
		var dest: String = next[fid]
		hold_back = _other_fleet_reserve(3 - fid, next)
		var r := _buy_and_depart(fid, dest)
		hold_back = 0
		if not r["ok"]:
			return {"trips": -1, "seconds": w.game_seconds - t0, "bought_after": bought, "reason": "fleet %d %s" % [fid, r["reason"]]}
		next[fid] = routes[fid][0] if dest == routes[fid][1] else routes[fid][1]
		act[fid] = INF
		sell[fid] = float(f["voyage"]["eta"]) + 0.001
	return {"trips": -1, "seconds": w.game_seconds - t0, "bought_after": bought, "reason": "limit"}


## Voyage cost the other fleet still needs: its next leg from where it is (or is sailing to) and the way back.
func _other_fleet_reserve(other: int, next: Dictionary) -> int:
	var f := fleet(other)
	if f.is_empty() or str(next[other]) == "":
		return 0
	var at := str(f["voyage"]["to"]) if str(f["state"]) == "sailing" else str(f["port"])
	return 0 if at == str(next[other]) else _return_cost_reserve(f["ships"], at, str(next[other]), f.get("upgrades", []))


## §5.4 "next ship" for a faction (M3): the start sloop loops its best route until the gold buys a caravel, then the
## caravel sails as the second fleet on `route2` until the gold buys a junk. `sloop_rows` / `caravel_rows` are
## route_table() results. {"route1", "route2", "caravel": trips_until(), "junk": trips_until_two_fleets(),
## "alone": trips_until() of the sloop alone to the same wealth, caravel + junk price (what buying is measured against)}.
static func next_ships(faction_id: String, sloop_rows: Array, caravel_rows: Array) -> Dictionary:
	var best: Dictionary = sloop_rows[0]
	var r1 := [str(best["a"]), str(best["b"])]
	var r2 := second_route(r1, caravel_rows)
	var cp := int(GameData.ship("caravel")["price"])
	var jp := int(GameData.ship("junk")["price"])
	var sim := EconSim.new(faction_id)
	var out := {"route1": r1, "route2": r2, "caravel": sim.trips_until(r1[0], r1[1], cp, 60)}
	out["junk"] = sim.trips_until_two_fleets(r1, ["caravel"], r2, cp, jp, 60) if int(out["caravel"]["trips"]) > 0 and not r2.is_empty() \
		else {"trips": -1, "seconds": 0.0, "bought_after": -1, "reason": "no caravel or no second route"}
	out["alone"] = EconSim.new(faction_id).trips_until(r1[0], r1[1], cp + jp, 120)
	return out


## A first route the faction may only serve with transport contracts (an end port's access is "contract", §7.3).
static func contract_route(faction_id: String, route: Array) -> bool:
	for pid in route:
		if str(GameData.port(str(pid)).get("access", {}).get(faction_id, "")) == "contract":
			return true
	return false


## The best route of `rows` that shares no port with `route1` (the second fleet's own market), or [].
static func second_route(route1: Array, rows: Array) -> Array:
	for r in rows:
		if not (r["a"] in route1 or r["b"] in route1):
			return [str(r["a"]), str(r["b"])]
	return []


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
## Row: measure_route() plus "a", "b", "region" ("" when the ports lie in different regions) and "first_ok" (the first
## round trip made a profit). Routes whose first trip loses are left out unless keep_first_loss (the §11.4 top-3 ranks
## repeat G/min only); first_profitable() filters such a table back.
static func route_table(faction_id: String, ship_ids: Array, repeats: int, start_gold_cents: int = -1, keep_first_loss: bool = false) -> Array:
	var rows := []
	for pair in route_pairs(faction_id):
		var sim := EconSim.new(faction_id, ship_ids)
		var r := sim.measure_route(pair[0], pair[1], repeats, start_gold_cents)
		if not r["ok"] or float(r["rep_pm"]) <= 0.0 or (int(r["first_profit"]) <= 0 and not keep_first_loss):
			continue
		r["first_ok"] = int(r["first_profit"]) > 0
		r["a"] = pair[0]
		r["b"] = pair[1]
		r["region"] = Voyage.route_region(pair[0], pair[1])
		rows.append(r)
	rows.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["rep_pm"]) > float(y["rep_pm"]))
	return rows


static func first_profitable(rows: Array) -> Array:
	return rows.filter(func(r: Dictionary) -> bool: return bool(r["first_ok"]))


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


## §5.4 / §11.4 M4 diversity: the top 3 distinct routes (a route and its reverse count once) inside `region` with a
## positive repeat G/min, from rows sorted best first. {"n": routes found (0..3), "spread": 1 - third / first (1.0
## when fewer than 3), "routes": [row, ...]}.
static func top3(rows: Array, region: String) -> Dictionary:
	var top := []
	for r in rows:
		if r["region"] != region or float(r["rep_pm"]) <= 0.0:
			continue
		var dup := false
		for x in top:
			dup = dup or _same_route(x, r)
		if not dup:
			top.append(r)
		if top.size() == 3:
			break
	var spread := 1.0 - float(top[2]["rep_pm"]) / float(top[0]["rep_pm"]) if top.size() == 3 else 1.0
	return {"n": top.size(), "spread": spread, "routes": top}


## Report line: every region's top-3 spread.
static func region_spread(rows: Array) -> String:
	var parts := []
	var regions := {}
	for r in rows:
		if r["region"] != "":
			regions[r["region"]] = true
	for reg in regions:
		var t3 := top3(rows, reg)
		var top: Array = t3["routes"]
		if top.size() < 3:
			parts.append("%s: only %d routes" % [reg, top.size()])
		else:
			parts.append("%s %.0f %% (%.1f / %.1f / %.1f)" % [reg, float(t3["spread"]) * 100.0,
				top[0]["rep_pm"], top[1]["rep_pm"], top[2]["rep_pm"]])
	return ", ".join(parts) if not parts.is_empty() else "no single-region routes"


# ---- M4 v1.0 scope (every sea open) ----

## §11.4 M4 "goods": per good the best one-unit margin (sell - buy) / buy over the free-trade market pairs of any start
## faction, with every sea open, target stocks, day 0 prices, the faction's premium (no post) and freshness after
## the start sloop's voyage carrying that one unit. A pair counts only when the unit and the one-way voyage cost fit
## the start money (economy.startGold). {gid: {"margin" (-1 when no pair), "faction", "a", "b"}}.
static func good_margins() -> Dictionary:
	var keep := AccessRules.all_seas_open
	AccessRules.all_seas_open = true
	var m := Market.new()
	m.reset()
	var start := Settings.i("economy", "startGold") * CENT
	var out := {}
	for g in GameData.goods:
		var gid := str(g["id"])
		var best := {"margin": -1.0, "faction": "", "a": "", "b": ""}
		for fd in GameData.factions:
			var fid := str(fd["id"])
			var prem := PriceCalc.premium_bp(fid, gid, false)
			var mk: Array = []
			for p in GameData.ports:
				var pid := str(p["port_id"])
				if m.trades(pid, gid) and AccessRules.can_trade(fid, pid) and AccessRules.entry_block(fid, pid, ["sloop"]) == "":
					mk.append(pid)
			for a in mk:
				var buy := m.quote(a, gid, 1, Market.BUY, 0, prem)
				if not buy["ok"] or int(buy["total"]) <= 0:
					continue
				for b in mk:
					if a == b or not GameData.routes.has_route(a, b):
						continue
					var days := Voyage.sail_seconds(GameData.routes.distance_nm(a, b),
						Voyage.fleet_speed(["sloop"], 1, fid, a, b)) / World.day_seconds()
					if int(buy["total"]) + Voyage.cost_cents(["sloop"], days) > start:
						continue   # the start money cannot pay for the unit and the voyage
					var sell := m.quote(b, gid, 1, Market.SELL, 0, prem, PriceCalc.freshness(float(g.get("decay", 0.0)), days))
					var mg := float(int(sell["total"]) - int(buy["total"])) / float(buy["total"])
					if sell["ok"] and mg > float(best["margin"]):
						best = {"margin": mg, "faction": fid, "a": a, "b": b}
		out[gid] = best
	AccessRules.all_seas_open = keep
	return out


## §11.4 M4 v1.0 balance: the faction's route table (start sloop) over the routes whose two ports lie in `region`,
## with every sea open. Same rows and ranking as route_table (first-trip losses kept).
static func region_table(faction_id: String, region: String, repeats: int) -> Array:
	var keep := AccessRules.all_seas_open
	AccessRules.all_seas_open = true
	var rows := []
	for pair in route_pairs(faction_id):
		if str(GameData.port(pair[0])["region"]) != region or str(GameData.port(pair[1])["region"]) != region:
			continue
		var sim := EconSim.new(faction_id, ["sloop"])
		var r := sim.measure_route(pair[0], pair[1], repeats)
		if not r["ok"] or float(r["rep_pm"]) <= 0.0:
			continue
		r["bought"] = sim.planned.duplicate()
		r["first_ok"] = int(r["first_profit"]) > 0
		r["a"] = pair[0]
		r["b"] = pair[1]
		r["region"] = region
		rows.append(r)
	AccessRules.all_seas_open = keep
	rows.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["rep_pm"]) > float(y["rep_pm"]))
	return rows
