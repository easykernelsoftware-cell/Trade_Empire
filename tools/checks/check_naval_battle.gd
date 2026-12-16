extends RefCounted


func run(t: Node) -> void:
	_check_battle(t)
	_check_toll_and_repair(t)
	_check_prizes(t)
	_check_loss(t)
	_check_capture_economy(t)
	SaveData.apply_dict({})


func _start_encounter() -> Dictionary:
	SaveData.start_faction("japan", "nagasaki")
	var w := SaveData.world
	w.pirates = false
	w.depart(1, "hirado", "japan", SaveData.gold, "fight", true)
	var f := w.fleet(1)
	f["voyage"]["battle_at"] = 5.0
	w.advance(4.5, "japan")
	GameState._process(0.5)
	return SaveData.world.fleet(1)


func _check_battle(t: Node) -> void:
	t.check(not Release.unlocked("realtime_combat", 10) and Release.unlocked("realtime_combat", 1, "v1"),
		"manual real-time combat is restricted to v1.0")
	var f := _start_encounter()
	t.check(f["state"] == "engaged" and f["voyage"]["battle"]["phase"] == "offer", "manual encounter opens the saved choice at sea")
	var eta := float(f["voyage"]["eta"])
	t.check(GameState.battle_action("fight")["ok"] and f["voyage"]["battle"]["phase"] == "fight", "the fight choice enters the real-time duel")
	var b: Dictionary = f["voyage"]["battle"]
	b["x"] = 360.0
	b["y"] = 240.0
	b["angle"] = 0.0
	b["enemy_x"] = 360.0
	b["enemy_y"] = 470.0
	var enemy_hp := float(b["enemy_hp"])
	GameState.battle_action("volley")
	GameState.steer_battle(0.0)
	GameState._process(0.05)
	b = f["voyage"]["battle"]
	t.check(float(b["enemy_hp"]) < enemy_hp and float(b["x"]) > 360.0 and not b["volley"],
		"steering moves the ship and the broadside triggers the focused salvo")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	t.check(SaveData.is_valid_save(saved), "in-progress battle is saveable")
	SaveData.apply_dict(saved)
	f = SaveData.world.fleet(1)
	b = f["voyage"]["battle"]
	t.check(b["phase"] == "fight" and float(b["enemy_hp"]) < enemy_hp, "reloading preserves battle phase and damage")
	t.check(not GameState.battle_action("board")["ok"], "boarding fails outside contact range")
	b["enemy_x"] = b["x"]
	b["enemy_y"] = float(b["y"]) + 80.0
	b["enemy_hp"] = 1.0
	SaveData.fail_next_saves = 1
	t.check(not GameState.battle_action("board")["ok"] and SaveData.world.fleet(1)["state"] == "engaged",
		"failed capture save leaves the pre-capture battle")
	t.check(GameState.battle_action("board")["ok"] and SaveData.world.fleet(1)["state"] == "sailing", "boarding captures a weakened ship")
	var w := SaveData.world
	var v: Dictionary = w.fleet(1)["voyage"]
	t.check(float(v["eta"]) > eta and w.prizes.is_empty(), "battle pauses the voyage and the prize settles on arrival")
	var gold := SaveData.gold
	w.game_seconds = float(v["eta"]) - 0.25
	GameState._process(0.5)
	GameState._process(1.0)
	t.check(w.prizes.size() == 1 and w.ledger.size() == 1 and SaveData.gold > gold,
		"the arrival credits one prize and one bounty")


func _check_prizes(t: Node) -> void:
	SaveData.start_faction("japan", "nagasaki")
	SaveData.gold = 1000000
	var w := SaveData.world
	w.prizes = [{"id": w.next_id - 1, "ship": "junk"}]
	var id := int(w.prizes[0]["id"])
	t.check(Shipyard.plan(w, "japan", SaveData.gold, "nagasaki", "junk", 1, "v1")["reason"] == "locked_ship",
		"the v1.0 shipyard and prize registration use the same level gate")
	t.check(not GameState.resolve_prize(id, true, "nagasaki", "v1")["ok"], "locked hull cannot be registered")
	var gold := SaveData.gold
	t.check(GameState.resolve_prize(id, false, "nagasaki", "v1")["ok"] and SaveData.gold == gold + Shipyard.price_cents("junk") / 5,
		"a locked prize can be sold for 20 percent")
	t.check(not GameState.resolve_prize(id, false, "nagasaki", "v1")["ok"], "the sold prize cannot be paid twice")
	w.prizes = [{"id": id, "ship": "sloop"}]
	gold = SaveData.gold
	t.check(GameState.resolve_prize(id, true, "nagasaki", "v1")["ok"] and SaveData.gold == gold - Shipyard.price_cents("sloop") * 3 / 5
		and w.fleets.size() == 2, "eligible prize registers to an owned fleet at 60 percent")


func _check_toll_and_repair(t: Node) -> void:
	var f := _start_encounter()
	f["cargo"] = [{"good": "silver", "port": "nagasaki", "day": 0, "qty": 20, "cost": 40000, "sea_days": 0.0}]
	t.check(GameState.battle_action("toll")["ok"] and f["state"] == "sailing", "paying the toll resumes the voyage")
	var w := SaveData.world
	w.game_seconds = float(f["voyage"]["eta"]) - 0.25
	GameState._process(0.5)
	t.check(Trade.held(f, "silver") == 17 and w.ledger.size() == 1, "the toll takes the existing 15 percent once on arrival")
	f["hull_bp"] = 8000
	var gold := SaveData.gold
	t.check(GameState.repair_fleet("hirado")["ok"] and not f.has("hull_bp")
		and SaveData.gold == gold - Shipyard.price_cents("sloop") / 20, "repair restores a 20-percent loss for 5 percent of the ship value")


func _check_loss(t: Node) -> void:
	var f := _start_encounter()
	GameState.battle_action("fight")
	f["voyage"]["battle"]["hp"] = 0.0
	GameState._process(0.1)
	var w := SaveData.world
	t.check(w.fleets.size() == 1 and w.fleet(1).is_empty() and w.fleets[0]["ships"] == ["sloop"]
		and w.fleets[0]["port"] == "nagasaki", "loss of the last ship grants a free sloop at home")


func _check_capture_economy(t: Node) -> void:
	var trade := AutoRouteSim.average(AutoRouteSim.measure(AutoRouteSim.examples()[0])["laps"].slice(1))
	for level in [1, 3, 5]:
		var ceiling := NavalBattle.capture_ceiling_pm(level)
		t.check(ceiling < float(trade["pm"]), "level %d capture ceiling %.2f below trade %.2f G/min" % [level, ceiling, trade["pm"]])
