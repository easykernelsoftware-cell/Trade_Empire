class_name PriceCalc
extends RefCounted
## Price formula and unit pricing (design.md §5.1-5.2). Pure functions: Market, the trade screen previews, AI traders
## and tools/econ_sim.gd all price through here, so a preview and the real trade can never differ.
##
## Precision: a reference price is computed in float64 G, then quantized ONCE to an integer number of micro-G
## (1e-6 G, round half away from zero). From there everything is integer: a buy unit price is
## ceil(micro * (10000 + premium bp) / (10000 * 10000)) cents, a sell unit price floor(micro * freshness / 10000)
## cents. Totals are sums of unit prices, never re-rounded.

const MICRO_PER_CENT := 10000   # 1 cent (0.01 G) = 10,000 micro-G
const BP_ONE := 10000   # basis points in 1.0
const MIN_PREMIUM_BP := 200   # design.md §5.1: never below 2 %, whatever the settings say
const MAX_PREMIUM_BP := 5000


static func stock_factor(x: float, target: float) -> float:
	return clampf(1.0 + 0.5 * (target - x) / target, 0.5, 1.5)


## FNV-1a, 32 bit, over the UTF-8 bytes of `s`. Fixed here (not String.hash()) so the daily variation never changes
## with the engine version. Golden values are in tools/checks/check_market.gd.
static func fnv1a32(s: String) -> int:
	var h := 2166136261
	for b in s.to_utf8_buffer():
		h = ((h ^ b) * 16777619) & 0xFFFFFFFF
	return h


## Daily variation of one market (design.md §5.3): 1 + amp * u, u in [-1, 1] from "port|good|day" (day = integer
## game day, decimal). The same day always gives the same value, online or offline.
static func daily_factor(port_id: String, good_id: String, day: int, amp: float) -> float:
	var u := float(fnv1a32("%s|%s|%d" % [port_id, good_id, day])) / 4294967295.0 * 2.0 - 1.0
	return 1.0 + amp * u


## Reference price p(x) in G (float): base * port factor * stock factor(x) * daily factor.
static func ref_price(base: float, port_factor: float, x: float, target: float, daily: float) -> float:
	return base * port_factor * stock_factor(x, target) * daily


static func to_micro(g: float) -> int:
	return int(roundf(g * 1000000.0)) if g >= 0.0 else -int(roundf(-g * 1000000.0))


## One bought unit at reference price `p` (G) with a premium of `premium_bp`: cents, rounded up.
## (Market only passes premiums in MIN..MAX_PREMIUM_BP; the raw function is also used by tests with 0.)
static func buy_unit_cents(p: float, premium_bp: int) -> int:
	var num := maxi(0, to_micro(p)) * (BP_ONE + premium_bp)
	var den := BP_ONE * MICRO_PER_CENT
	return (num + den - 1) / den


## One sold unit at reference price `p` (G), its value scaled by `fresh` (decay, 0..1, 1.0 = none): cents, rounded down.
static func sell_unit_cents(p: float, fresh: float = 1.0) -> int:
	var micro := maxi(0, to_micro(p))
	if fresh < 1.0:
		micro = int(floor(float(micro) * maxf(0.0, fresh)))
	return micro / MICRO_PER_CENT


## Premium after discounts (design.md §5.1): base, minus faction cut for its goods, minus trading post, floored.
static func premium_bp(faction_id: String, good_id: String, has_post: bool) -> int:
	var bp := Settings.i("economy", "premiumBp")
	var cut: Dictionary = GameData.faction(faction_id).get("effects", {}).get("premium_cut", {})
	if good_id in cut.get("goods", []):
		bp -= int(cut.get("bp", 0))
	if has_post:
		bp -= Settings.i("economy", "postCutBp")
	return clampi(bp, maxi(MIN_PREMIUM_BP, Settings.i("economy", "premiumMinBp")), MAX_PREMIUM_BP)


## Value left after `days` at sea with a daily decay rate (design.md §6.1), compounded.
static func freshness(decay: float, days: float) -> float:
	if not (days > 0.0) or not (decay > 0.0):
		return 1.0
	return clampf(pow(1.0 - minf(decay, 1.0), days), 0.0, 1.0)
