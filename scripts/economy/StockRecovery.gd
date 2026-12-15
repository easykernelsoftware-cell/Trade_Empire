class_name StockRecovery
extends RefCounted
## Stock recovery (design.md §5.3): the gap to the target stock halves every H days, x <- T + (x - T) * 0.5^(n / H).
## n = number of day boundaries that actually passed. Online: applied at each boundary (n = 1). Offline return: all
## boundaries at once, capped at H per port (gap closes by at most 50 %, design.md §4.3-4.4).


static func recovered(x: float, target: float, days: float, half_life: float) -> float:
	if days <= 0.0 or half_life <= 0.0:
		return x
	return target + (x - target) * pow(0.5, days / half_life)


## Applies `days` boundaries to every market. `offline` caps the days at each port's half-life.
static func apply(market: Market, days: int, offline: bool) -> void:
	if days <= 0:
		return
	for pid in market.stocks:
		var h := float(GameData.port(pid).get("half_life_days", 0.0))
		var n := minf(float(days), h) if offline else float(days)
		var s: Dictionary = market.stocks[pid]
		for g in s:
			s[g] = recovered(float(s[g]), float(GameData.market(pid, g)["target"]), n, h)
