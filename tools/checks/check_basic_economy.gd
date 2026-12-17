extends RefCounted
## B-2: fixed prices, unbounded markets and atomic, persistent port unlocks.

const PATHS := ["user://_check_basic_economy.json", "user://_check_basic_economy.json.tmp", "user://_check_basic_economy.json.bak"]


func run(t: Node) -> void:
	SaveData.start_faction("japan", "nagasaki")
	_check_prices(t)
	_check_trade_limits(t)
	_check_unlock(t)
	SaveData.apply_dict({})


func _check_prices(t: Node) -> void:
	var market := SaveData.world.market
	var bad := []
	for port in GameData.ports:
		var id := str(port["port_id"])
		for good in port["trades"]:
			var expected := roundi(float(GameData.good(good)["base"]) * float(GameData.market(id, good)["factor"])) * 100
			var purchase := market.trade(id, good, Market.MAX_ORDER, Market.BUY, 0, 1500)
			var sale := market.trade(id, good, Market.MAX_ORDER, Market.SELL, 400, 0, 0.1)
			if not (purchase["ok"] and sale["ok"] and purchase["total"] == expected * Market.MAX_ORDER
					and sale["total"] == purchase["total"]):
				bad.append("%s/%s" % [id, good])
	t.check(bad.is_empty() and market.stocks.is_empty(), "all listed prices are fixed, symmetric, whole G and stock independent %s" % [bad])
	t.check(not market.quote("nagasaki", "missing", 1, Market.BUY, 0, 0)["ok"], "unlisted goods cannot be traded")


func _check_trade_limits(t: Node) -> void:
	var price := Market.fixed_price("nagasaki", "silver")
	SaveData.gold = price - 1
	t.check(GameState.buy("silver", 1)["reason"] == "no_gold", "purchase needs enough gold")
	SaveData.gold = price * 41
	t.check(GameState.buy("silver", 41)["reason"] == "no_space", "purchase needs hold space")
	var gold := SaveData.gold
	var bought := GameState.buy("silver", 40)
	var sold := GameState.sell("silver", 40)
	t.check(bought["ok"] and not sold["ok"] and sold["reason"] == "not_bought" and SaveData.gold == gold - 40 * price,
		"a port does not buy back the goods it sells (v0.19)")
	t.check(GameState.buy("raw_silk", 1)["reason"] == "not_for_sale", "a port does not sell the goods it buys")
	GameState.main_fleet()["cargo"] = []


func _check_unlock(t: Node) -> void:
	var prices := [200, 400, 800, 1500, 2500]
	var correct := World.port_unlock_cost("missing") == 0
	for port in GameData.ports:
		correct = correct and World.port_unlock_cost(port["port_id"]) == prices[int(port["size"]) - 1] * 100
	t.check(correct, "every port has the specified size-based unlock cost")
	var id := "sakai"
	var cost := World.port_unlock_cost(id)
	var f := GameState.main_fleet()
	f["port"] = id
	var refused := GameState.buy("silver", 1)
	var refused_sale := GameState.sell("silver", 1)
	f["port"] = "nagasaki"
	t.check(refused["reason"] == "port_locked" and refused_sale["reason"] == "port_locked"
		and GameState.depart(id)["reason"] == "port_locked", "locked ports reject trade and departures to them")
	SaveData.gold = cost - 1
	t.check(GameState.unlock_port(id)["reason"] == "no_gold" and SaveData.gold == cost - 1
		and not SaveData.world.port_unlocked(id), "unaffordable unlock leaves gold and unlocks unchanged")
	SaveData.gold = cost
	SaveData.fail_next_saves = 1
	t.check(GameState.unlock_port(id)["reason"] == "save_failed" and SaveData.gold == cost
		and not SaveData.world.port_unlocked(id), "a failed save rolls back the unlock and its cost")
	t.check(GameState.unlock_port(id)["ok"] and SaveData.gold == 0 and SaveData.world.port_unlocked(id),
		"unlock spends exactly the quoted price")
	t.check(GameState.unlock_port(id)["reason"] == "already_unlocked" and SaveData.gold == 0,
		"repeated unlock does not charge again")
	for path in PATHS:
		DirAccess.remove_absolute(path)
	var written := SaveData._save_to(PATHS)
	var saved: Variant = SaveData._read_save([PATHS[0]])
	for path in PATHS:
		DirAccess.remove_absolute(path)
	t.check(written and saved is Dictionary, "unlocked profile writes to disk and loads")
	if not saved is Dictionary:
		return
	SaveData.apply_dict(saved)
	t.check(SaveData.world.port_unlocked(id) and SaveData.gold == 0 and GameState.depart(id)["ok"],
		"unlock and zero balance survive reload and allow departure")
