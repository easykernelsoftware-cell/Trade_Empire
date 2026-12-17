class_name SellLimit
extends RefCounted
## Basic-game trade limits (design.md §0.1.7). A port sells at most max_units() of a good it sells and takes at most
## max_units() of a good it buys (a good is one or the other at a port, so both share one entry). Every trade uses up
## room that refills at a constant rate in game seconds (so only while the app runs, §4.3).
##
## World.sell_used keeps only drained entries: {"port|good": [units used, game seconds when written]}.
## The used amount at time t is max(0, used - rate * (t - written)); a refilled entry is dropped on the next write.

const EPS := 0.000001
const MAX_USED := 1000000.0


static func key(port_id: String, good_id: String) -> String:
	return "%s|%s" % [port_id, good_id]


## Full room of a good at a port: fewer units for dearer goods, more at bigger ports. 0 when not traded there.
static func max_units(port_id: String, good_id: String) -> int:
	var cents := Market.fixed_price(port_id, good_id)
	if cents <= 0:
		return 0
	var factors: Array = Settings.data["sellLimit"]["sizeFactors"]
	var size := clampi(int(GameData.port(port_id).get("size", 3)), 1, factors.size())
	var units := roundi(Settings.f("sellLimit", "k") / sqrt(cents / 100.0) * float(factors[size - 1]))
	return maxi(Settings.i("sellLimit", "minUnits"), units)


## Units per game second that come back.
static func refill_rate(port_id: String, good_id: String) -> float:
	return float(max_units(port_id, good_id)) / maxf(1.0, Settings.f("sellLimit", "refillSeconds"))


static func used(table: Dictionary, port_id: String, good_id: String, at: float) -> float:
	var entry: Variant = table.get(key(port_id, good_id))
	if not entry is Array:
		return 0.0
	var elapsed := maxf(0.0, at - float(entry[1]))
	return maxf(0.0, float(entry[0]) - refill_rate(port_id, good_id) * elapsed)


## Whole units the port still takes now. Unlimited outside the fixed-price basic game.
static func room(w: World, port_id: String, good_id: String) -> int:
	if not w.market.fixed_prices:
		return Market.MAX_ORDER
	var full := max_units(port_id, good_id)
	return clampi(int(floor(float(full) - used(w.sell_used, port_id, good_id, w.game_seconds) + EPS)), 0, full)


## Records `qty` units sold now. The caller has checked qty <= room().
static func take(w: World, port_id: String, good_id: String, qty: int) -> void:
	if not w.market.fixed_prices or qty <= 0:
		return
	var now := w.game_seconds
	w.sell_used[key(port_id, good_id)] = [used(w.sell_used, port_id, good_id, now) + float(qty), now]
	w.sell_used = current(w.sell_used, now)


## The table as it stands at `at`: refilled entries dropped, the rest rewritten at `at`, each used amount capped at
## the full room. Loading uses it too, so a saved time ahead of the clock or an oversized amount cannot block sales.
static func current(table: Dictionary, at: float) -> Dictionary:
	var out := {}
	for k in table:
		var parts: PackedStringArray = str(k).split("|")
		var entry: Array = table[k]
		var elapsed := maxf(0.0, at - minf(float(entry[1]), at))
		var left := minf(float(entry[0]), float(max_units(parts[0], parts[1]))) - refill_rate(parts[0], parts[1]) * elapsed
		if left > EPS:
			out[k] = [left, at]
	return out


## "" when `d` is a valid saved table.
static func bad(d: Variant) -> String:
	if not d is Dictionary:
		return "bad sell limits"
	for k in d:
		var parts: PackedStringArray = str(k).split("|") if k is String else PackedStringArray()
		if parts.size() != 2 or GameData.market(parts[0], parts[1]).is_empty():
			return "bad sell limit key"
		var v: Variant = d[k]
		if not v is Array or v.size() != 2 or not World._is_num(v[0]) or not World._is_num(v[1]) \
				or float(v[0]) < 0.0 or float(v[0]) > MAX_USED or float(v[1]) < 0.0:
			return "bad sell limit"
	return ""
