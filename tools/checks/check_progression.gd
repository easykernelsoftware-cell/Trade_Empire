extends RefCounted


func run(t: Node) -> void:
	_experience(t)
	_factions(t)
	_cartaz(t)
	SaveData.apply_dict({})


func _experience(t: Node) -> void:
	SaveData.apply_dict({})
	SaveData.start_faction("joseon", "busan")
	var w := SaveData.world
	var f := w.fleet(1)
	Experience.sold(f, {"by_route": {"busan>ningbo": 5000}})
	Experience.sold(f, {"by_route": {"ningbo>busan": 5000}})
	Experience.close_visit(w, f)
	t.check(is_equal_approx(float(w.progression["due"]), 10.0), "split sales settle one square root for the directionless route")
	Experience.sold(f, {"by_route": {"ningbo>busan": 10000}})
	Experience.close_visit(w, f)
	t.check(is_equal_approx(float(w.progression["due"]), 18.0), "repeat in the recent eight visits receives a 0.8 multiplier")
	Experience.close_visit(w, f)
	t.check(w.progression["history"].size() == 2, "an empty visit does not enter the fatigue history")
	SaveData.level = 4
	SaveData.xp = Experience.needed(4) - 1.0
	t.check(AccessRules.entry_block("joseon", "hirado", ["sloop"]) == "permit_needed", "Joseon's Hirado permit is locked at level four")
	SaveData.fail_next_saves = 1
	t.check(not SaveData.commit(GameState._apply_world_income) and SaveData.level == 4
		and float(SaveData.world.progression["due"]) == 18.0, "failed level-up save restores pending XP and access")
	SaveData.commit(GameState._apply_world_income)
	t.check(SaveData.level == 5 and is_equal_approx(SaveData.xp, 17.0) and AccessRules.entry_block("joseon", "hirado", ["sloop"]) == ""
		and AccessRules.can_trade("joseon", "nagasaki") and not AccessRules.can_trade("joseon", "izuhara"),
		"one level-up persists its XP remainder and unlocks only the designated free-trade permits")
	var after: Dictionary = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	SaveData.apply_dict(after)
	t.check(SaveData.is_valid_save(after) and SaveData.level == 5 and SaveData.xp == 17.0, "XP and permit round-trip together")
	SaveData.apply_dict({})


func _factions(t: Node) -> void:
	t.check(GameData.playable_factions("slice").size() == 3 and GameData.playable_factions("v1").size() == 5,
		"v1 adds two playable factions; slice keeps its original three")
	var missing := []
	for p in GameData.ports:
		if not p["access"].has("portugal") or not p["access"].has("mughal"):
			missing.append(p["port_id"])
	t.check(missing.is_empty(), "every shipped port has both new access entries")
	for faction in ["portugal", "mughal"]:
		t.check(GameData.port("guangzhou")["access"].get(faction) == "deny"
			and GameData.port("macau")["access"].get(faction) == "allow"
			and GameData.port("nagasaki")["access"].get(faction) == "allow"
			and GameData.routes.distance_nm("macau", "nagasaki") > 0.0,
			"%s cannot enter Guangzhou directly and retains the Macau–Nagasaki route" % faction)
	for faction in ["portugal", "mughal"]:
		var route := Tutorial.route(faction)
		var result := EconSim.new(faction).guided_round_trip(route[0], route[1], Tutorial.cargo(faction, "out"), Tutorial.cargo(faction, "back"))
		var profit := 100.0 * float(result.get("profit", 0)) / 100000.0
		var legs := []
		for i in 2:
			var w := World.new()
			w.start(route[i], ["sloop"])
			var plan := w.plan_departure(1, route[1 - i], faction, 100000)
			legs.append(float(plan["seconds"]))
		t.check(result["ok"] and int(result.get("spent", 0)) <= 100000 and profit >= 25.0 and profit <= 40.0
			and legs[0] >= 10.0 and legs[0] <= 20.0 and legs[1] >= 10.0 and legs[1] <= 20.0,
			"%s first route, %.2f %% profit, %.2f / %.2f s" % [faction, profit, legs[0], legs[1]])
	var full := Voyage.cost_cents(["sloop"], 2.5)
	t.check(Voyage.route_cost(["sloop"], 2.5, "portugal", "goa", "kochi") == ceili(full * 0.85),
		"Portugal pays 15 percent less on Indian Ocean voyages")


func _cartaz(t: Node) -> void:
	SaveData.start_faction("mughal", "surat")
	var w := SaveData.world
	t.check(Cartaz.cross("surat", "goa") and Cartaz.active(w) and Cartaz.risk(w, "mughal", "surat", "goa") == 0.0,
		"Mughal starts with a functioning west-coast pass")
	w.game_seconds = Cartaz.DAYS * World.day_seconds()
	t.check(not Cartaz.active(w) and Cartaz.risk(w, "mughal", "surat", "goa") == Cartaz.PATROL_BONUS,
		"expiration raises patrol risk exactly at the saved game-time boundary")
	var plan := w.plan_departure(1, "goa", "mughal", SaveData.gold)
	t.check(plan["ok"] and is_equal_approx(float(plan["patrol"]), Cartaz.PATROL_BONUS)
		and Combat.chance(float(plan["days"]), float(plan["patrol"])) > Combat.chance(float(plan["days"])),
		"an expired pass changes the encounter chance of an actual west-coast departure")
	t.check(Cartaz.risk(w, "portugal", "surat", "goa") == 0.0 and not Cartaz.cross("nagasaki", "hirado"),
		"Portuguese ships and voyages outside the patrol zone are exempt")
	var before := SaveData.gold
	SaveData.fail_next_saves = 1
	t.check(not GameState.buy_cartaz("v1")["ok"] and SaveData.gold == before and not Cartaz.active(SaveData.world),
		"an interrupted pass purchase rolls back the price and expiry")
	t.check(GameState.buy_cartaz("v1")["ok"] and SaveData.gold == before - Cartaz.PRICE
		and Cartaz.active(SaveData.world), "300G renews the pass for a 360-day game year")
