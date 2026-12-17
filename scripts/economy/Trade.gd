class_name Trade
extends RefCounted
## A fleet buying and selling at the port it is docked in (design.md §5.2, §5.5). Checks everything the market does
## not know (docked, free trade allowed, hold space, gold, cargo held), prices through Market, and keeps cargo lots:
## goods bought at one port on one game day form one lot {good, port, day, qty, cost (cents), sea_days}.
## Selling takes lots oldest first; each lot is priced with its own freshness (decay over its days at sea), and its
## cost is split by units: a partial sale takes floor(cost * sold / qty), the lot keeps the rest (no cent is lost).
##
## Both functions return {"ok", "reason", "total" (cents), ...}. With apply = false they are previews with exactly the
## same numbers. The caller (GameState) moves the gold and saves the result in one commit.


static func _docked_market(w: World, fleet_id: int, faction_id: String, good_id: String) -> Dictionary:
	var f := w.fleet(fleet_id)
	if f.is_empty() or str(f["state"]) != "docked":
		return {"reason": "not_docked"}
	if Release.BASIC_GAME and not w.port_unlocked(str(f["port"])):
		return {"reason": "port_locked"}
	if not Release.BASIC_GAME and not AccessRules.can_trade(faction_id, str(f["port"])):
		return {"reason": "no_free_trade"}
	if not w.market.trades(str(f["port"]), good_id):
		return {"reason": "not_traded"}
	return {"reason": "", "fleet": f, "port": str(f["port"])}


static func buy(w: World, fleet_id: int, good_id: String, qty: int, faction_id: String, gold: int, apply: bool = true) -> Dictionary:
	var ctx := _docked_market(w, fleet_id, faction_id, good_id)
	if ctx["reason"] != "":
		return {"ok": false, "reason": ctx["reason"], "total": 0}
	var f: Dictionary = ctx["fleet"]
	if w.market.fixed_prices and not GameData.port_sells(ctx["port"], good_id):
		return {"ok": false, "reason": "not_for_sale", "total": 0}
	if qty > Voyage.capacity(f["ships"], f.get("upgrades", [])) - w.cargo_units(f):
		return {"ok": false, "reason": "no_space", "total": 0}
	var room := SellLimit.room(w, ctx["port"], good_id)
	if qty > room:
		return {"ok": false, "reason": "buy_limit", "total": 0, "room": room}
	var premium := 0 if w.market.fixed_prices else PriceCalc.premium_bp(faction_id, good_id, false)
	var q := w.market.quote(ctx["port"], good_id, qty, Market.BUY, w.day(), premium)
	if not q["ok"]:
		return q
	if int(q["total"]) > gold:
		q["ok"] = false
		q["reason"] = "no_gold"
		return q
	if apply:
		w.market.trade(ctx["port"], good_id, qty, Market.BUY, w.day(), premium)
		_add_lot(f, good_id, ctx["port"], w.day(), qty, int(q["total"]))
		SellLimit.take(w, ctx["port"], good_id, qty)
		note(w, f, ctx["port"], good_id, qty)
	return q


static func _add_lot(f: Dictionary, good_id: String, port_id: String, day: int, qty: int, cost: int) -> void:
	for lot in f["cargo"]:
		if lot["good"] == good_id and lot["port"] == port_id and int(lot["day"]) == day and float(lot["sea_days"]) == 0.0 \
				and not lot.has("contract"):
			lot["qty"] = int(lot["qty"]) + qty
			lot["cost"] = int(lot["cost"]) + cost
			return
	f["cargo"].append({"good": good_id, "port": port_id, "day": day, "qty": qty, "cost": cost, "sea_days": 0.0})


## Queues a load (+) or unload (-) for the ship popups (World.cargo_events, design.md §0.1.8).
static func note(w: World, f: Dictionary, port_id: String, good_id: String, qty: int) -> void:
	w.cargo_events.append({"fleet": int(f["id"]), "port": port_id, "good": good_id, "qty": qty})
	while w.cargo_events.size() > World.CARGO_EVENTS_MAX:
		w.cargo_events.pop_front()


## Units of a good the fleet owns (contract cargo is the client's: never sold, never counted here).
static func held(f: Dictionary, good_id: String) -> int:
	var n := 0
	for lot in f["cargo"]:
		if lot["good"] == good_id and not lot.has("contract"):
			n += int(lot["qty"])
	return n


## Sells `qty` units, oldest lots first. Extra result fields: "cost" (cents of lot cost sold), "profit" (total - cost),
## "by_route": {"buy_port>sell_port": profit cents} for the trade XP of later milestones.
static func sell(w: World, fleet_id: int, good_id: String, qty: int, faction_id: String, apply: bool = true) -> Dictionary:
	var ctx := _docked_market(w, fleet_id, faction_id, good_id)
	if ctx["reason"] != "":
		return {"ok": false, "reason": ctx["reason"], "total": 0}
	var f: Dictionary = ctx["fleet"]
	if qty <= 0 or qty > held(f, good_id):
		return {"ok": false, "reason": "not_held" if qty > 0 else "bad_qty", "total": 0}
	var port_id: String = ctx["port"]
	if w.market.fixed_prices and not GameData.port_buys(port_id, good_id):
		return {"ok": false, "reason": "not_bought", "total": 0}
	var room := SellLimit.room(w, port_id, good_id)
	if qty > room:
		return {"ok": false, "reason": "sell_limit", "total": 0, "room": room}
	var decay := 0.0 if w.market.fixed_prices else float(GameData.good(good_id).get("decay", 0.0))
	var stock_before := w.market.stock(port_id, good_id)
	var cargo_before: Array = f["cargo"].duplicate(true)
	var out := {"ok": true, "reason": "", "total": 0, "cost": 0, "profit": 0, "by_route": {}, "next_sell": 0}
	var left := qty
	for lot in f["cargo"]:
		if left == 0:
			break
		if lot["good"] != good_id or lot.has("contract"):
			continue
		var n := mini(left, int(lot["qty"]))
		var r := w.market.trade(port_id, good_id, n, Market.SELL, w.day(), 0, PriceCalc.freshness(decay, float(lot["sea_days"])))
		if not r["ok"]:   # e.g. the market fills up part-way: undo every lot already sold, report why
			if not w.market.fixed_prices:
				w.market.stocks[port_id][good_id] = stock_before
			f["cargo"] = cargo_before
			return {"ok": false, "reason": r["reason"], "total": 0}
		var lot_cost := int(lot["cost"])
		var lot_qty := int(lot["qty"])
		var cost_part := (lot_cost / lot_qty) * n + ((lot_cost % lot_qty) * n) / lot_qty
		lot["qty"] = int(lot["qty"]) - n
		lot["cost"] = int(lot["cost"]) - cost_part
		out["total"] += int(r["total"])
		out["cost"] += cost_part
		out["next_sell"] = r["next_sell"]
		var rk := "%s>%s" % [lot["port"], port_id]
		out["by_route"][rk] = int(out["by_route"].get(rk, 0)) + int(r["total"]) - cost_part
		left -= n
	out["profit"] = int(out["total"]) - int(out["cost"])
	out["avg"] = float(out["total"]) / float(qty)
	if apply:
		f["cargo"] = f["cargo"].filter(func(l: Dictionary) -> bool: return int(l["qty"]) > 0)
		SellLimit.take(w, port_id, good_id, qty)
		note(w, f, port_id, good_id, -qty)
	else:
		if not w.market.fixed_prices:
			w.market.stocks[port_id][good_id] = stock_before
		f["cargo"] = cargo_before
	return out
