extends RefCounted
## B-6: follows the saved milestones through the real scene and game actions.

func run(t: Node) -> void:
	SaveData.apply_dict({})
	var m: Node = load("res://scenes/Main.tscn").instantiate()
	t.add_child(m)
	m.choose_faction("japan")
	t.check(BasicGuide.step() == BasicGuide.OPEN and m.markers.guide_id == "nagasaki", "new player is guided to the starting port")
	await t.get_tree().process_frame
	t.check(SaveData.basic_guide["tip_seen"] and not GameState.guide_show_tip(), "goods-bar tip is marked seen and shown once")
	await _manual_leg(t, m)
	var id := BasicGuide.cheapest_locked()
	t.check(not id.is_empty() and m.markers.guide_id == id, "profitable sale points to a cheapest locked port")
	GameState.unlock_port(id)
	t.check(BasicGuide.step() == BasicGuide.AUTO and m.hud.guide_trade, "unlock highlights the trade menu")
	m.hud.menu_buttons["trade"].pressed.emit()
	var draft: Dictionary = GameState.main_fleet().get("trade_loop", {}).get("spec", {})
	t.check(BasicGuide.step() == BasicGuide.DONE and m.trade_panel != null and not m.basic_guide_bar.visible
		and draft == {"a": "nagasaki", "b": "hirado", "outbound": "silver", "inbound": ""},
		"opening trade completes the guide and prefills the last profitable manual leg")
	m.free()
	_check_resume_and_skip(t)


func _manual_leg(t: Node, m: Node) -> void:
	m.open_port("nagasaki")
	var p: BasicPortPanel = m.port_panel
	t.check(BasicGuide.step() == BasicGuide.BUY and p._cards[BasicGuide.target_good("nagasaki")]["highlighted"],
		"opening the home market highlights a profitable outbound good")
	SaveData.fail_next_saves = 1
	GameState.buy("silver", 1)
	t.check(BasicGuide.step() == BasicGuide.BUY, "failed trade does not move onboarding")
	GameState.buy("silver", 3)
	t.check(BasicGuide.step() == BasicGuide.SAIL and m.markers.guide_id == "hirado", "a purchase points to the first-route partner")
	m.hud.menu_buttons["cargo"].pressed.emit()
	var info: FleetInfoPanel = m.fleet_info
	t.check(info.cargo_mode and info._heading.text == info.tr("Hold %d / %d") % [3, 40] and info._body.get_child_count() == 1,
		"cargo panel shows the hold usage and aggregates items")
	var row: Button = info._body.get_child(0)
	row.pressed.emit()
	t.check(m.price_bubbles.selected_good == "silver", "cargo item press opens the shared price overlay")
	m.hud.menu_buttons["fleet"].pressed.emit()
	info = m.fleet_info
	t.check(not info.cargo_mode and info._status.text.contains(GameData.port_name("nagasaki")), "fleet panel shows the docked port")
	GameState.depart("hirado")
	t.check(BasicGuide.step() == BasicGuide.SELL and info._status.text.contains(GameData.port_name("hirado")),
		"departure updates the fleet destination and guide milestone")
	var first := info._status.text
	SaveData.world.game_seconds += 1.0
	info._process(0.0)
	t.check(info._status.text != first, "fleet panel updates remaining seconds during sailing")
	var eta := float(GameState.main_fleet()["voyage"]["eta"])
	SaveData.world.game_seconds = eta - 0.1
	GameState._foreground_epoch = SaveData.foreground_epoch
	GameState._process(0.2)
	m.open_port("hirado")
	t.check(m.port_panel._cards["silver"]["highlighted"], "arrival highlights the profitable sale")
	var sold := GameState.sell("silver", 3)
	t.check(sold["profit"] > 0 and BasicGuide.step() == BasicGuide.UNLOCK, "sale with profit advances to the unlock hint")
	await t.get_tree().process_frame


func _check_resume_and_skip(t: Node) -> void:
	SaveData.apply_dict({})
	SaveData.start_faction("joseon", "busan")
	GameState.depart("izuhara")
	var data: Dictionary = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	t.check(SaveData.is_valid_save(data), "guide state round-trips through the current save")
	SaveData.apply_dict(data)
	t.check(BasicGuide.step() == BasicGuide.SELL, "sailing early bypasses missed steps and restores progress")
	GameState.guide_skip()
	t.check(BasicGuide.step() == BasicGuide.DONE and not GameState.guide_show_tip(), "skip persists and suppresses the one-time tip")
	var old := SaveData.to_dict()
	old.erase("basic_guide")
	SaveData.apply_dict(old)
	t.check(BasicGuide.step() == BasicGuide.DONE, "older profiles continue without new-player onboarding")
	SaveData.apply_dict({})
