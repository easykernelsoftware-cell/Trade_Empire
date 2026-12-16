class_name Market
extends RefCounted
## Stocks of every market and unit-by-unit trading (design.md §5.2). The player, AI traders, auto routes and the
## economy simulator all trade through quote() / trade(), which share one pricing loop (_run).
##
## Buy at stock x: unit price p(x - 0.5) * (1 + premium), stock x -> x - 1 (needs x >= 1).
## Sell at stock x: unit price p(x + 0.5) (* freshness), stock x -> x + 1.
## So a unit bought and sold straight back crosses the same stock band and loses the premium (at least 2 %).

const BUY := 1
const SELL := -1
const MAX_ORDER := 10000   # units per call: far above any hold, keeps quotes cheap and totals far inside int64
const MAX_STOCK := 100000.0   # stock is capped here, so x +- 1 is always exact

var fixed_prices: bool
var stocks: Dictionary = {}   # port_id -> {good_id -> float stock}


func _init(use_fixed_prices: bool = false) -> void:
	fixed_prices = use_fixed_prices


## Fixed price in cents, rounded to whole G before conversion.
static func fixed_price(port_id: String, good_id: String) -> int:
	var entry := GameData.market(port_id, good_id)
	if entry.is_empty():
		return 0
	return roundi(float(GameData.good(good_id)["base"]) * float(entry["factor"])) * 100


## Every traded good at its target stock (a new game).
func reset() -> void:
	stocks = {}
	if fixed_prices:
		return
	for p in GameData.ports:
		var m: Dictionary = p.get("market", {})
		if m.is_empty():
			continue
		var s := {}
		for g in m:
			s[g] = float(m[g]["target"])
		stocks[str(p["port_id"])] = s


func trades(port_id: String, good_id: String) -> bool:
	if fixed_prices:
		return not GameData.market(port_id, good_id).is_empty()
	return stocks.has(port_id) and stocks[port_id].has(good_id)


func stock(port_id: String, good_id: String) -> float:
	return float(stocks.get(port_id, {}).get(good_id, 0.0))


## Reference price p(x) in G at stock x on game day `day`.
func ref_price(port_id: String, good_id: String, x: float, day: int) -> float:
	var m: Dictionary = GameData.market(port_id, good_id)
	var amp := float(GameData.port(port_id).get("daily_var", 0.0))
	return PriceCalc.ref_price(float(GameData.good(good_id)["base"]), float(m["factor"]), x, float(m["target"]),
		PriceCalc.daily_factor(port_id, good_id, day, amp))


## Largest quantity the market itself allows (buy: whole units in stock; sell: any).
func max_qty(port_id: String, good_id: String, side: int) -> int:
	if not trades(port_id, good_id):
		return 0
	if fixed_prices:
		return MAX_ORDER
	return mini(MAX_ORDER, int(floor(stock(port_id, good_id)))) if side == BUY \
		else mini(MAX_ORDER, int(MAX_STOCK - ceil(stock(port_id, good_id))))


## Preview of a trade without changing anything: {"ok", "reason", "total" (cents), "avg" (cents per unit, float),
## "next_buy", "next_sell" (unit cents after the trade)}. `fresh` scales sale value (decay).
func quote(port_id: String, good_id: String, qty: int, side: int, day: int, premium: int, fresh: float = 1.0) -> Dictionary:
	return _run(port_id, good_id, qty, side, day, premium, fresh, false)


## Executes a trade: same numbers as quote() for the same arguments. Returns the quote dictionary; stock changes only
## when "ok" is true. The caller checks and moves gold / cargo (Trade), then saves.
func trade(port_id: String, good_id: String, qty: int, side: int, day: int, premium: int, fresh: float = 1.0) -> Dictionary:
	return _run(port_id, good_id, qty, side, day, premium, fresh, true)


func _run(port_id: String, good_id: String, qty: int, side: int, day: int, premium: int, fresh: float, apply: bool) -> Dictionary:
	var out := {"ok": false, "reason": "", "total": 0, "avg": 0.0, "next_buy": 0, "next_sell": 0}
	if not trades(port_id, good_id):
		out["reason"] = "not_traded"
		return out
	if qty <= 0 or qty > MAX_ORDER or (side != BUY and side != SELL):
		out["reason"] = "bad_qty"
		return out
	if fixed_prices:
		var price := fixed_price(port_id, good_id)
		return {"ok": true, "reason": "", "total": qty * price, "avg": float(price),
			"next_buy": price, "next_sell": price}
	if (side == BUY and (premium < PriceCalc.MIN_PREMIUM_BP or premium > PriceCalc.MAX_PREMIUM_BP)) or not (fresh >= 0.0 and fresh <= 1.0):
		out["reason"] = "bad_terms"   # a caller bug must never price below the 2 % floor or above full value
		return out
	var x := stock(port_id, good_id)
	if side == BUY and qty > int(floor(x)):
		out["reason"] = "no_stock"
		return out
	if side == SELL and x + float(qty) > MAX_STOCK:
		out["reason"] = "market_full"
		return out
	var entry := GameData.market(port_id, good_id)
	var base := float(GameData.good(good_id)["base"])
	var port_factor := float(entry["factor"])
	var target := float(entry["target"])
	var daily := PriceCalc.daily_factor(port_id, good_id, day, float(GameData.port(port_id).get("daily_var", 0.0)))
	var total := 0
	for i in qty:
		if side == BUY:
			total += PriceCalc.buy_unit_cents(PriceCalc.ref_price(base, port_factor, x - 0.5, target, daily), premium)
			x -= 1.0
		else:
			total += PriceCalc.sell_unit_cents(PriceCalc.ref_price(base, port_factor, x + 0.5, target, daily), fresh)
			x += 1.0
	out["ok"] = true
	out["total"] = total
	out["avg"] = float(total) / float(qty)
	out["next_buy"] = PriceCalc.buy_unit_cents(ref_price(port_id, good_id, x - 0.5, day), premium) if x >= 1.0 else 0
	out["next_sell"] = PriceCalc.sell_unit_cents(ref_price(port_id, good_id, x + 0.5, day), fresh)
	if apply:
		stocks[port_id][good_id] = x
	return out


func to_dict() -> Dictionary:
	return stocks.duplicate(true)


## Restores saved stocks; unknown ports / goods are dropped, missing ones start at target, bad values fall back.
func from_dict(d: Variant) -> void:
	reset()
	if typeof(d) != TYPE_DICTIONARY:
		return
	for p in stocks:
		var sp: Variant = d.get(p)
		if typeof(sp) != TYPE_DICTIONARY:
			continue
		for g in stocks[p]:
			var v: Variant = sp.get(g)
			if (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v)) and float(v) >= 0.0:
				stocks[p][g] = minf(float(v), MAX_STOCK)
