extends RefCounted
## M2-2: game data, price formula, unit trading and rounding (design.md §5.1-5.2, §11.4 "same-port round trip loses").

var t: Node


func run(tester: Node) -> void:
	t = tester
	t.check(GameData.errors.is_empty(), "game data validates %s" % ("" if GameData.errors.is_empty() else str(GameData.errors)))
	t.check(GameData.goods.size() >= 10 and GameData.goods.size() <= 12, "slice has 10-12 goods (%d)" % GameData.goods.size())
	_check_hash()
	_check_rounding()
	_check_premiums()
	var m := Market.new()
	m.reset()
	_check_round_trip_loss(m)
	_check_split_equals_bulk(m)
	_check_limits(m)
	_check_gap()


func _check_hash() -> void:
	# FNV-1a 32 golden vectors (public test values): the daily variation must never change silently.
	t.check(PriceCalc.fnv1a32("") == 0x811c9dc5 and PriceCalc.fnv1a32("a") == 0xe40c292c
		and PriceCalc.fnv1a32("foobar") == 0xbf9cf968, "FNV-1a 32 golden vectors")
	t.check(PriceCalc.fnv1a32("busan|ginseng|12") == 0x1fcc8d2e and PriceCalc.fnv1a32("부산|인삼|12") == 0x44931096,
		"daily seed: fixed ASCII and UTF-8 vectors")
	t.check(absf(PriceCalc.daily_factor("busan", "ginseng", 12, 0.05) - 0.9624214957962793) < 1e-12, "daily factor golden value")
	var lo := 9.0
	var hi := 0.0
	for day in 400:
		var f := PriceCalc.daily_factor("naha", "silk", day, 0.08)
		lo = minf(lo, f)
		hi = maxf(hi, f)
	t.check(lo >= 0.92 and hi <= 1.08 and hi - lo > 0.12, "daily factor stays within +-amp and uses the range (%.3f..%.3f)" % [lo, hi])


func _check_rounding() -> void:
	t.check(PriceCalc.buy_unit_cents(12.34, 0) == 1234 and PriceCalc.sell_unit_cents(12.34) == 1234, "exact 0.01 G price is not moved by rounding")
	t.check(PriceCalc.buy_unit_cents(12.340001, 0) == 1235 and PriceCalc.sell_unit_cents(12.349999) == 1234, "buy rounds up, sell rounds down")
	t.check(PriceCalc.buy_unit_cents(12.3400000004, 0) == 1234, "price quantized to 1e-6 G before rounding to cents")
	t.check(PriceCalc.buy_unit_cents(100.0, 1000) == 11000 and PriceCalc.buy_unit_cents(100.0, 200) == 10200, "premium in basis points")
	t.check(PriceCalc.sell_unit_cents(100.0, PriceCalc.freshness(0.005, 2.0)) == 9900, "decay scales sale value (0.5 %/day, 2 days)")
	t.check(PriceCalc.buy_unit_cents(3.0098039215686274, 200) == 308, "reference price quantized to micro-G before the premium")
	t.check(PriceCalc.to_micro(1.0000005) == 1000001 and PriceCalc.to_micro(-1.0000005) == -1000001, "half a micro-G rounds away from zero")
	t.check(PriceCalc.freshness(1.0, 0.0) == 1.0 and PriceCalc.freshness(1.0, 0.5) == 0.0 and PriceCalc.freshness(0.0, 9.0) == 1.0,
		"freshness: no days = full value, decay 1 = worthless at sea")


func _check_premiums() -> void:
	t.check(PriceCalc.premium_bp("japan", "silver", false) == 500 and PriceCalc.premium_bp("japan", "silver", true) == 200,
		"faction cut -5 %p, with trading post floored at 2 %")
	t.check(PriceCalc.premium_bp("ming", "rice", false) == 1000 and PriceCalc.premium_bp("ming", "rice", true) == 700, "no cut = 10 %, post only = 7 %")


## §11.4: buying and selling straight back at the same port loses money for every discount combination, at any stock.
func _check_round_trip_loss(m: Market) -> void:
	var worst: int = -(1 << 40)
	var cases := 0
	for p in GameData.ports:
		var pid := str(p["port_id"])
		for g in p.get("market", {}):
			var T := float(p["market"][g]["target"])
			for x in [T, T * 0.3 + 0.37, T * 1.7 + 0.5, 1.2, T * 0.5 - 0.01]:
				for premium in [1000, 700, 500, 200]:
					for day in [0, 17]:
						var n := int(floor(x))
						for qty in [1, mini(5, n), n]:
							if qty < 1:
								continue
							m.stocks[pid][g] = x
							var b := m.trade(pid, g, qty, Market.BUY, day, premium)
							var s := m.trade(pid, g, qty, Market.SELL, day, premium)
							cases += 1
							worst = maxi(worst, int(s["total"]) - int(b["total"]))
							if not is_equal_approx(m.stock(pid, g), x):
								worst = 1 << 40
			m.stocks[pid][g] = T
	t.check(cases > 1000 and worst < 0, "same-port instant round trip always loses (%d cases, best result %d cents)" % [cases, worst])


func _check_split_equals_bulk(m: Market) -> void:
	m.reset()
	var a := m.trade("guangzhou", "porcelain", 30, Market.BUY, 3, 1000)
	var stock_a := m.stock("guangzhou", "porcelain")
	m.reset()
	var b1 := m.trade("guangzhou", "porcelain", 7, Market.BUY, 3, 1000)
	var b2 := m.trade("guangzhou", "porcelain", 23, Market.BUY, 3, 1000)
	t.check(int(a["total"]) == int(b1["total"]) + int(b2["total"]) and is_equal_approx(stock_a, m.stock("guangzhou", "porcelain")),
		"buying 30 at once = 7 + 23 (same total and stock)")
	m.reset()
	var s := m.trade("nagasaki", "silk", 25, Market.SELL, 9, 1000)
	m.reset()
	var s1 := m.trade("nagasaki", "silk", 12, Market.SELL, 9, 1000)
	var s2 := m.trade("nagasaki", "silk", 13, Market.SELL, 9, 1000)
	t.check(int(s["total"]) == int(s1["total"]) + int(s2["total"]), "selling 25 at once = 12 + 13")
	m.reset()
	var before := m.stock("macau", "silk")
	var q := m.quote("macau", "silk", 10, Market.BUY, 5, 500)
	t.check(before == m.stock("macau", "silk"), "quote leaves the stock unchanged")
	var r := m.trade("macau", "silk", 10, Market.BUY, 5, 500)
	t.check(q["total"] == r["total"] and q["next_buy"] == r["next_buy"], "quote = executed trade")
	var q2 := m.quote("macau", "silk", 1, Market.BUY, 6, 500)
	var q1 := m.quote("macau", "silk", 1, Market.BUY, 5, 500)
	t.check(q1["total"] != q2["total"], "a new game day re-prices the quote (re-quote before confirming)")
	m.reset()


func _check_limits(m: Market) -> void:
	m.stocks["busan"]["rice"] = 2.7
	t.check(m.max_qty("busan", "rice", Market.BUY) == 2 and not m.trade("busan", "rice", 3, Market.BUY, 0, 1000)["ok"], "buy limit = floor(stock)")
	m.stocks["busan"]["rice"] = 0.9
	t.check(not m.trade("busan", "rice", 1, Market.BUY, 0, 1000)["ok"], "stock below 1: nothing to buy")
	t.check(m.trade("busan", "tea", 1, Market.SELL, 0, 1000)["reason"] == "not_traded", "goods off the trade list cannot be traded")
	m.reset()
	var x0 := m.stock("busan", "rice")
	var bad := [m.trade("busan", "rice", 1, Market.BUY, 0, 0), m.trade("busan", "rice", 1, Market.BUY, 0, -10000),
		m.trade("busan", "rice", 1, Market.SELL, 0, 1000, 2.0), m.trade("busan", "rice", 1, Market.SELL, 0, 1000, NAN),
		m.trade("busan", "rice", Market.MAX_ORDER + 1, Market.SELL, 0, 1000), m.trade("busan", "rice", 0, Market.SELL, 0, 1000)]
	var all_refused := true
	for r in bad:
		all_refused = all_refused and not r["ok"]
	t.check(all_refused and m.stock("busan", "rice") == x0, "premium below 2 %, freshness outside 0..1, bad quantities: refused, stock unchanged")
	m.stocks["busan"]["rice"] = Market.MAX_STOCK - 0.5
	t.check(not m.trade("busan", "rice", 1, Market.SELL, 0, 1000)["ok"], "a full market refuses more")
	var big := Market.new()
	big.from_dict({"busan": {"rice": 9007199254740992.0}})
	t.check(big.stock("busan", "rice") < Market.MAX_STOCK, "restored stock is capped")
	m.reset()
	var restored := Market.new()
	restored.from_dict({"busan": {"rice": 12.5, "bogus": 3}, "atlantis": {}, "naha": {"silk": "x"}})
	t.check(is_equal_approx(restored.stock("busan", "rice"), 12.5) and not restored.trades("atlantis", "silk")
		and is_equal_approx(restored.stock("naha", "silk"), float(GameData.market("naha", "silk")["target"])), "saved stocks restore, bad values fall back")


## §5.1: normal-stock price gap between any two ports of a good, no daily variation.
func _check_gap() -> void:
	var worst := 0.0
	for g in GameData.goods:
		var lo := 9.0
		var hi := 0.0
		for p in GameData.ports:
			var mk := GameData.market(str(p["port_id"]), str(g["id"]))
			if not mk.is_empty():
				lo = minf(lo, float(mk["factor"]))
				hi = maxf(hi, float(mk["factor"]))
		if hi > 0.0:
			worst = maxf(worst, hi / (lo * 1.10))
	t.check(worst <= 2.4, "normal-stock price gap <= 2.4x without discounts (%.3f)" % worst)
	# the same with the real pricing (unit rounding, half-unit offset at target stock, no daily variation)
	var real := 0.0
	var real_min := 0.0
	for g in GameData.goods:
		var lo_buy := 1 << 40
		var lo_buy_min := 1 << 40
		var hi_sell := 0
		for p in GameData.ports:
			var mk := GameData.market(str(p["port_id"]), str(g["id"]))
			if mk.is_empty():
				continue
			var T := float(mk["target"])
			var base := float(g["base"]) * float(mk["factor"])
			lo_buy = mini(lo_buy, PriceCalc.buy_unit_cents(PriceCalc.ref_price(base, 1.0, T - 0.5, T, 1.0), 1000))
			lo_buy_min = mini(lo_buy_min, PriceCalc.buy_unit_cents(PriceCalc.ref_price(base, 1.0, T - 0.5, T, 1.0), 200))
			hi_sell = maxi(hi_sell, PriceCalc.sell_unit_cents(PriceCalc.ref_price(base, 1.0, T + 0.5, T, 1.0)))
		if hi_sell > 0:
			real = maxf(real, float(hi_sell) / lo_buy)
			real_min = maxf(real_min, float(hi_sell) / lo_buy_min)
	t.check(real <= 2.4 and real_min <= 2.6, "priced gap: <= 2.4x at 10 %%, <= 2.6x at 2 %% (%.3f / %.3f)" % [real, real_min])
