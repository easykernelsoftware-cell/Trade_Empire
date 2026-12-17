extends RefCounted
## B-7: price-based sale limits that refill with game time (design.md §0.1.7).

const PORT := "nagasaki"


func run(t: Node) -> void:
	_check_sizes(t)
	_check_sales(t)
	_check_save(t)
	_check_purchases(t)
	SaveData.apply_dict({})


func _fresh() -> void:
	SaveData.apply_dict({})
	SaveData.start_faction("japan", PORT)


func _check_sizes(t: Node) -> void:
	var bad := []
	for port in GameData.ports:
		var id := str(port["port_id"])
		for good in port["trades"]:
			var price := Market.fixed_price(id, good) / 100.0
			var factor: float = [0.8, 0.9, 1.0, 1.1, 1.2][int(port["size"]) - 1]
			if SellLimit.max_units(id, good) != maxi(5, roundi(600.0 / sqrt(price) * factor)):
				bad.append("%s/%s" % [id, good])
	t.check(bad.is_empty(), "every sale limit is 600 / sqrt(price) x port size factor %s" % [bad])
	var a := Market.fixed_price(PORT, "silver")
	var b := Market.fixed_price(PORT, "raw_silk")
	var cheap := "silver" if a < b else "raw_silk"
	var dear := "raw_silk" if a < b else "silver"
	t.check(SellLimit.max_units(PORT, cheap) > SellLimit.max_units(PORT, dear), "a dearer good has the smaller limit at one port")
	t.check(SellLimit.max_units(PORT, "missing") == 0, "an unlisted good has no limit room")


func _hold(good: String, qty: int) -> void:
	var f := GameState.main_fleet()
	f["cargo"] = [{"good": good, "port": "hirado", "day": 0, "qty": qty, "cost": 0, "sea_days": 0.0}]


func _check_sales(t: Node) -> void:
	_fresh()
	var w := GameState.world()
	var good := "raw_silk"   # Nagasaki buys raw silk
	var full := SellLimit.max_units(PORT, good)
	_hold(good, full + 10)
	var gold := SaveData.gold
	var over := GameState.sell(good, full + 1)
	t.check(not over["ok"] and over["reason"] == "sell_limit" and SaveData.gold == gold
		and Trade.held(GameState.main_fleet(), good) == full + 10, "a sale over the limit is refused and changes nothing")
	var first := GameState.sell(good, full - 4)
	t.check(first["ok"] and SellLimit.room(w, PORT, good) == 4, "a sale uses up its units of the limit")
	t.check(GameState.sell(good, 5)["reason"] == "sell_limit" and GameState.sell(good, 4)["ok"]
		and SellLimit.room(w, PORT, good) == 0, "the rest of the limit can still be sold, then none")
	t.check(SellLimit.room(w, "sakai", good) == SellLimit.max_units("sakai", good), "limits are kept per port")
	var refill := Settings.f("sellLimit", "refillSeconds")
	w.game_seconds += refill / 2.0
	var half := SellLimit.room(w, PORT, good)
	t.check(absi(half - full / 2) <= 1, "half the limit comes back in half the refill time (%d of %d)" % [half, full])
	w.game_seconds += refill
	t.check(SellLimit.room(w, PORT, good) == full, "the limit refills completely and no further")
	_hold("silk", 1)
	GameState.sell("silk", 1)
	t.check(not w.sell_used.has(SellLimit.key(PORT, good)) and w.sell_used.has(SellLimit.key(PORT, "silk")),
		"refilled entries are dropped from the save")


func _check_save(t: Node) -> void:
	_fresh()
	var good := "raw_silk"
	_hold(good, 20)
	GameState.sell(good, 20)
	var room := SellLimit.room(GameState.world(), PORT, good)
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	SaveData.apply_dict({})
	SaveData.apply_dict(snapshot)
	t.check(SellLimit.room(GameState.world(), PORT, good) == room and room == SellLimit.max_units(PORT, good) - 20,
		"the used limit survives a save and reload")
	var w := GameState.world()
	var k := SellLimit.key(PORT, good)
	w.sell_used[k] = [1000000.0, w.game_seconds + 10000.0]
	SaveData.apply_dict(JSON.parse_string(JSON.stringify(SaveData.to_dict())))
	w = GameState.world()
	w.game_seconds += Settings.f("sellLimit", "refillSeconds") / 2.0
	t.check(absi(SellLimit.room(w, PORT, good) - SellLimit.max_units(PORT, good) / 2) <= 1,
		"a saved time ahead of the clock or an oversized amount is capped on load and refills normally")
	w.game_seconds += Settings.f("sellLimit", "refillSeconds")
	t.check(not SaveData.to_dict()["world"]["sell_used"].has(k), "a refilled entry is not written to the save")
	var world: Dictionary = SaveData.to_dict()["world"]
	t.check(World.validate(world) == "", "a world with sale limits validates")
	for broken in [{"nagasaki|missing": [1, 0]}, {"nagasaki|silver": [-1, 0]}, {"nagasaki|silver": "x"}, [] ]:
		var copy := world.duplicate(true)
		copy["sell_used"] = broken
		t.check(World.validate(copy) != "", "a bad sale limit table is rejected %s" % [broken])


func _check_purchases(t: Node) -> void:
	_fresh()
	SaveData.gold = 100000000
	var w := GameState.world()
	var good := "silver"   # Nagasaki sells silver
	var full := SellLimit.max_units(PORT, good)
	var f := GameState.main_fleet()
	f["ships"] = ["sloop", "sloop", "sloop"]   # hold larger than the room
	var gold := SaveData.gold
	var over := GameState.buy(good, full + 1)
	t.check(not over["ok"] and over["reason"] == "buy_limit" and SaveData.gold == gold and f["cargo"].is_empty(),
		"a purchase over the port's room is refused and changes nothing")
	t.check(GameState.buy(good, full)["ok"] and SellLimit.room(w, PORT, good) == 0, "purchases use up the room")
	w.game_seconds += Settings.f("sellLimit", "refillSeconds")
	t.check(SellLimit.room(w, PORT, good) == full, "the purchase room refills with game time")
