class_name Forecast
extends RefCounted
## Departure screen numbers (design.md §8.2): what the hold would sell for at the destination, from today's market
## there, after the voyage's freshness loss, minus what the cargo cost and the voyage cost.
##
## For the first sale day (arrival, or the end of a known closure) and the two days after it, the whole hold is sold
## the way Trade.sell does it: lot by lot in hold order, each at its own freshness, on a copy of the destination
## market (stock rising unit by unit), as many units as the market can take. Each day's total is one sale of the whole
## hold; low / high = the worst / best of those days. Stock recovery on the way is not counted (today's stock).
## net = value - cargo cost - voyage cost. Units the destination does not buy, cannot trade freely, or has no room for
## count 0 and are listed in "unsold". Pirates are shown apart (Combat.risk): the range does not include them.

const DAYS := 3


static func estimate(w: World, f: Dictionary, dest: String, faction_id: String, plan: Dictionary) -> Dictionary:
	var out := {"value_lo": 0, "value_hi": 0, "cargo_cost": 0, "net_lo": 0, "net_hi": 0, "unsold": 0, "units": 0,
		"arrive_day": 0, "sell_day": 0, "closed_on_arrival": false, "free_trade": AccessRules.can_trade(faction_id, dest)}
	var days := float(plan.get("days", 0.0))
	var eta := w.game_seconds + float(plan.get("seconds", 0.0))
	out["arrive_day"] = int(floor(eta / World.day_seconds()))
	var sell_at := eta
	for c in w.closures:   # a known closure over the arrival: the fleet waits at sea, selling starts when it ends
		if str(c["port"]) == dest and float(c["start"]) <= sell_at and sell_at < float(c["end"]):
			sell_at = float(c["end"])
			out["closed_on_arrival"] = true
	out["sell_day"] = int(floor(sell_at / World.day_seconds()))
	for lot in f["cargo"]:
		out["cargo_cost"] += int(lot["cost"])
		out["units"] += int(lot["qty"])
	for c in Contracts.active_for(w, int(f["id"])):   # contract cargo for this port: its fee, not a sale
		if str(c["to"]) == dest:
			out["contract_fee"] = int(out.get("contract_fee", 0)) + int(c["fee"]) * Contracts._held(f, int(c["id"])) / int(c["qty"])
	var lo := -1
	var hi := 0
	var unsold_max := 0
	for d in DAYS:
		var r := _sell_day(w, f, dest, bool(out["free_trade"]), int(out["sell_day"]) + d, days)
		lo = int(r[0]) if lo < 0 else mini(lo, int(r[0]))
		hi = maxi(hi, int(r[0]))
		unsold_max = maxi(unsold_max, int(r[1]))
	out["value_lo"] = maxi(lo, 0) + int(out.get("contract_fee", 0))
	out["value_hi"] = hi + int(out.get("contract_fee", 0))
	out["unsold"] = unsold_max
	var cost := int(plan.get("cost", 0))
	out["net_lo"] = int(out["value_lo"]) - int(out["cargo_cost"]) - cost
	out["net_hi"] = int(out["value_hi"]) - int(out["cargo_cost"]) - cost
	return out


## [total cents, units not sold] for selling the whole hold at `dest` on `day`, as Trade.sell would.
static func _sell_day(w: World, f: Dictionary, dest: String, free_trade: bool, day: int, voyage_days: float) -> Array:
	var m := Market.new()
	m.stocks = {dest: w.market.stocks.get(dest, {}).duplicate()}
	var total := 0
	var unsold := 0
	for lot in f["cargo"]:
		var g := str(lot["good"])
		var q := int(lot["qty"])
		if lot.has("contract"):
			continue   # the client's goods: delivered for the fee (estimate), never sold
		if not free_trade or not w.market.trades(dest, g):
			unsold += q
			continue
		var room := int(floor(Market.MAX_STOCK - m.stock(dest, g)))
		var n := clampi(room, 0, q)
		unsold += q - n
		if n == 0:
			continue
		var fresh := PriceCalc.freshness(float(GameData.good(g).get("decay", 0.0)), float(lot.get("sea_days", 0.0)) + voyage_days)
		var r := m.trade(dest, g, n, Market.SELL, day, 0, fresh)
		if r["ok"]:
			total += int(r["total"])
		else:
			unsold += n
	return [total, unsold]
