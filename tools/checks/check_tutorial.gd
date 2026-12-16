extends RefCounted
## M3-6: first-session guide (design.md §8.1) and the §7.2 first-route verification for the slice factions (M3 pass
## criterion): a new game plays the guide from LOOK to GOAL through GameState for Ming, Joseon and Japan, and each
## first route is checked: both ports enterable by the start sloop, goods handled both ways, stock for the tutorial,
## one way 10-20 s, purchases + voyages within the start money, first round trip 25-40 % of it.

var t: Node


func run(tester: Node) -> void:
	t = tester
	_check_save()
	for fid in ["ming", "joseon", "japan"]:
		_check_route(fid)
		_play(fid)
	_check_odd_play()
	await _check_bar()
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})


func _start(fid: String) -> void:
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})
	SaveData.start_faction(fid, str(GameData.faction(fid)["start_port"]))
	SaveData.world.pirates = false


func _check_save() -> void:
	_start("ming")
	t.check(SaveData.tutorial == Tutorial.LOOK, "a new game starts the guide")
	var d: Dictionary = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	d.erase("tutorial")
	SaveData.apply_dict(d)
	t.check(SaveData.tutorial == Tutorial.DONE and SaveData.is_valid_save(d), "a save from before M3-6: no guide")
	var bad := 0
	for v in [8, -2, 1.5, "1"]:
		d["tutorial"] = v
		if SaveData.is_valid_save(d):
			bad += 1
	var empty := {"version": SaveData.SAVE_VERSION, "faction": "", "start_port": "", "tutorial": 99}
	t.check(bad == 0 and not SaveData.is_valid_save(empty), "a damaged guide step is refused (also before a faction is chosen)")
	_start("ming")
	SaveData.fail_next_saves = 1
	GameState.tutorial_set(Tutorial.OPEN_HOME)
	t.check(SaveData.tutorial == Tutorial.LOOK, "a failed save keeps the step")
	GameState.tutorial_set(Tutorial.DONE)
	t.check(SaveData.tutorial == Tutorial.DONE, "Skip ends the guide (saved)")


## §7.2 table, one faction.
func _check_route(fid: String) -> void:
	var fr: Array = GameData.faction(fid)["first_route"]
	var a := str(fr[0])
	var b := str(fr[1])
	var why: Array = []
	for pid in fr:
		if AccessRules.entry_block(fid, str(pid), ["sloop"]) != "":
			why.append("%s entry %s" % [pid, AccessRules.entry_block(fid, str(pid), ["sloop"])])
		if str(GameData.port(str(pid)).get("type", "")) != "market":
			why.append("%s not an active market" % pid)
	var w := World.new()
	w.start(a, ["sloop"], 1)
	if Tutorial.by_contract(fid):
		Contracts.refresh(w, fid)
		if Contracts.open_at(w, a).is_empty() or str(Contracts.open_at(w, a)[0]["to"]) != b:
			why.append("no contract %s > %s" % [a, b])
	else:
		for leg in [["out", a, b], ["back", b, a]]:
			for g in Tutorial.cargo(fid, leg[0]):
				for pid in [leg[1], leg[2]]:
					if not w.market.trades(str(pid), str(g)):
						why.append("%s not traded at %s" % [g, pid])
				if w.market.stock(str(leg[1]), str(g)) < float(Tutorial.cargo(fid, leg[0])[g]):
					why.append("%s stock at %s" % [g, leg[1]])
	var region := str(GameData.port(a).get("region", ""))
	if region == "" or str(GameData.port(b).get("region", "")) != region:
		why.append("not in one start sea (%s / %s)" % [region, GameData.port(b).get("region", "")])
	var secs: Array = []
	for leg in [[a, b], [b, a]]:
		var ww := World.new()
		ww.start(str(leg[0]), ["sloop"], 1)
		var p := ww.plan_departure(1, str(leg[1]), fid, 999999)
		secs.append(float(p["seconds"]))
		if float(p["seconds"]) < 10.0 or float(p["seconds"]) > 20.0:
			why.append("%s > %s %.1f s" % [leg[0], leg[1], p["seconds"]])
	t.check(why.is_empty(), "§7.2 %s %s <> %s: ports, goods both ways, stock, one way %.1f / %.1f s %s" % [fid, a, b, secs[0], secs[1], why])


## The guide from a new game to its goal, by the player's actions (GameState), with the money checks of §7.2.
func _play(fid: String) -> void:
	_start(fid)
	var fr: Array = GameData.faction(fid)["first_route"]
	var home := str(fr[0])
	var away := str(fr[1])
	var g0 := SaveData.gold
	var spent := 0
	GameState.tutorial_set(Tutorial.OPEN_HOME)
	GameState.tutorial_check(home)
	var steps: Array = [SaveData.tutorial]
	for leg in [["out", away], ["back", home]]:
		if Tutorial.by_contract(fid):
			GameState.accept_contract(int(Contracts.open_at(SaveData.world, str(GameState.main_fleet()["port"]))[0]["id"]))
		else:
			for g in Tutorial.cargo(fid, leg[0]):
				var before := SaveData.gold
				GameState.buy(str(g), int(Tutorial.cargo(fid, leg[0])[g]))
				spent += before - SaveData.gold
		GameState.tutorial_check()
		steps.append(SaveData.tutorial)
		var before_sail := SaveData.gold
		GameState.depart(str(leg[1]))
		spent += before_sail - SaveData.gold
		GameState.tutorial_check()
		steps.append(SaveData.tutorial)
		GameState.main_fleet()["voyage"]["eta"] = SaveData.world.game_seconds + 0.5
		GameState._process(1.0)
		GameState.inbox_ready.emit()
		SaveData.world.inbox.clear()
		var f := GameState.main_fleet()
		for g in Tutorial.cargo(fid, leg[0]):
			if Trade.held(f, str(g)) > 0:
				GameState.sell(str(g), Trade.held(f, str(g)))
		GameState.tutorial_check()
		steps.append(SaveData.tutorial)
	var pct := 100.0 * float(SaveData.gold - g0) / float(g0)
	t.check(SaveData.tutorial == Tutorial.GOAL, "%s: the guide reaches its goal (steps %s)" % [fid, steps])
	t.check(pct >= 25.0 and pct <= 40.0 and spent <= g0, "%s: guided first round trip +%.1f %% (25-40 %%), purchases + voyages %s <= %s"
		% [fid, pct, PortPanel.gold_text_exact(spent), PortPanel.gold_text_exact(g0)])
	t.check(Tutorial.text(Tutorial.GOAL, fid) != "" and Tutorial.target_port(Tutorial.SAIL_OUT, fid) == away, "%s: texts and target ports" % fid)


## Off the straight path: a second fleet selected, more cargo than recommended, a fleet driven off course.
func _check_odd_play() -> void:
	_start("japan")
	SaveData.gold = 900000
	GameState.buy_ship("caravel", "nagasaki")   # fleet 2 lies at home, empty
	GameState.select_fleet(1)
	GameState.tutorial_set(Tutorial.OPEN_HOME)
	GameState.tutorial_check("nagasaki")
	GameState.buy("silver", 10)   # more than the 4 recommended
	GameState.buy("lacquerware", 2)
	GameState.tutorial_check()
	t.check(SaveData.tutorial == Tutorial.SAIL_OUT, "more than recommended counts as loaded")
	GameState.depart("hirado")
	GameState.main_fleet()["voyage"]["eta"] = SaveData.world.game_seconds + 0.5
	GameState._process(1.0)
	GameState.tutorial_check()
	t.check(SaveData.tutorial == Tutorial.SELL_OUT, "arrived: sell")
	GameState.sell("silver", 7)
	GameState.sell("lacquerware", 2)
	GameState.tutorial_check()
	t.check(SaveData.tutorial == Tutorial.LOAD_BACK, "selling down to less than recommended (3 silver kept) moves on")
	GameState.select_fleet(2)   # the empty fleet at home
	GameState.tutorial_check()
	t.check(SaveData.tutorial == Tutorial.LOAD_BACK, "selecting the other fleet (at home, empty) does not finish the guide")
	GameState.select_fleet(1)
	_start("japan")
	SaveData.tutorial = Tutorial.SELL_OUT
	var f := SaveData.world.fleet(1)
	f["port"] = "sakai"   # as if driven off course
	GameState.tutorial_check()
	t.check(SaveData.tutorial == Tutorial.SAIL_OUT and Tutorial.target_port(SaveData.tutorial, "japan") == "hirado",
		"driven to another port: back to setting sail for Hirado")
	_start("japan")
	SaveData.tutorial = Tutorial.OPEN_HOME
	SaveData.fail_next_saves = 1
	GameState.tutorial_check("nagasaki")
	t.check(SaveData.tutorial == Tutorial.OPEN_HOME, "failed save: the step stays")
	GameState.tutorial_check()
	t.check(SaveData.tutorial == Tutorial.LOAD_OUT, "the opened port is remembered and the next check moves on")


func _check_bar() -> void:
	_start("japan")
	var bar := TutorialBar.new()
	t.add_child(bar)
	var shown := []
	bar.step_shown.connect(func(p: String) -> void: shown.append(p))
	bar.refresh()
	t.check(bar.visible and bar._label.text == Tutorial.text(Tutorial.LOOK, "japan") and bar._next.visible, "guide bar: the first step with Next")
	bar._next.pressed.emit()
	t.check(SaveData.tutorial == Tutorial.OPEN_HOME and bar._label.text.contains(GameData.port_name("nagasaki")) and "nagasaki" in shown,
		"Next: tap the home port (its marker highlighted)")
	GameState.buy("silver", 4)
	t.check(SaveData.tutorial == Tutorial.OPEN_HOME, "steps move only in order (no port opened yet)")
	GameState.tutorial_check("nagasaki")
	t.check(SaveData.tutorial == Tutorial.LOAD_OUT, "opening the home port moves on")
	bar._skip.pressed.emit()
	t.check(SaveData.tutorial == Tutorial.DONE and not bar.visible, "Skip hides the guide")
	bar.free()
