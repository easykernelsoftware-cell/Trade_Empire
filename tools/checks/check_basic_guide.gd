extends RefCounted
## B-6: follows the saved milestones through the real scene and game actions.

func run(t: Node) -> void:
	for faction in GameData.factions:
		var home: String = faction.get("start_port", "")
		var route: Array = faction.get("first_route", [])
		if home != "" and route.size() == 2:
			var away: String = route[1] if route[0] == home else route[0]
			t.check(BasicGuide.best_good(home, away) != "",
				"%s: the first leg from the start port has a profitable good to buy" % faction["id"])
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
		and draft == TradeLoop.normalize({"a": "nagasaki", "b": "hirado", "outbound": "silver", "inbound": ""}),
		"opening trade completes the guide and prefills the last profitable manual leg")
	m.free()
	_check_resume_and_skip(t)
	await _check_fleet_purchase(t)
	await _check_buy_while_sailing(t)


## Buying works from any selection: the new ship appears docked at the home port, wherever the selected ship is.
func _check_buy_while_sailing(t: Node) -> void:
	SaveData.apply_dict({})
	var m: Node = load("res://scenes/Main.tscn").instantiate()
	t.add_child(m)
	m.choose_faction("japan")
	GameState.guide_skip()
	GameState.unlock_port("hirado")
	SaveData.gold = 10000000
	GameState.start_trade({"a": "nagasaki", "b": "hirado", "outbound": "silver", "inbound": ""})
	t.check(GameState.main_fleet().get("state") != "docked", "the selected ship is away from port")
	var res := GameState.buy_ship("sloop", "hirado")
	var bought := GameState.world().fleet(int(res.get("fleet", 0)))
	t.check(res.get("ok", false) and bought.get("state") == "docked" and bought.get("port") == SaveData.start_port,
		"a ship bought while the selected ship sails appears docked at the home port")
	await t.get_tree().process_frame
	m.free()
	SaveData.apply_dict({})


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
	t.check(not info.cargo_mode and _fleet_status(info, 0) == info.tr("Docked"), "fleet panel shows the docked ship")
	GameState.depart("hirado")
	t.check(BasicGuide.step() == BasicGuide.SELL and _fleet_status(info, 0) == info.tr("Sailing"),
		"departure updates the fleet row and guide milestone")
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


func _fleet_status(info: FleetInfoPanel, row: int) -> String:
	return info._body.get_child(row).get_child(0).get_child(1).text


func _check_fleet_purchase(t: Node) -> void:
	var m: Node = load("res://scenes/Main.tscn").instantiate()
	t.add_child(m)
	m.choose_faction("japan")
	GameState.guide_skip()
	m.hud.menu_buttons["fleet"].pressed.emit()
	var info: FleetInfoPanel = m.fleet_info
	var price := Shipyard.price_cents("sloop")
	var gold := SaveData.gold
	info._buy_button.pressed.emit()
	var catalog := Shipyard.catalog()
	for i in catalog.size():
		var ship: String = catalog[i]
		var card: Button = info._body.get_child(i + 2)
		var stats := info.tr("Cargo %d · Base speed %.1f kn") % [
			Voyage.capacity([ship]), float(GameData.ship(ship)["speed"])]
		t.check(card.icon != null and card.icon.resource_path == "res://assets/art/ships/%s.png" % ship
			and card.text.ends_with("\n" + stats), "shipyard shows the image, capacity and base speed for " + ship)
	var offer: Button = info._body.get_child(2)
	offer.pressed.emit()
	t.check(SaveData.gold == gold - price and GameState.main_fleet().get("id") == 2
		and info._body.get_child_count() == 2, "buying a sloop from the fleet panel creates and selects a second ship")
	var spec := {"a": "nagasaki", "b": "hirado", "outbound": "silver", "inbound": ""}
	GameState.start_trade(spec)
	var locate: Button = info._body.get_child(0).get_child(1)
	locate.pressed.emit()
	var second := GameState.world().fleet(2)
	t.check(GameState.main_fleet().get("id") == 1 and _fleet_status(info, 1) == info.tr("Trading"),
		"locating the first ship leaves the second ship trading")
	var eta := float(second["voyage"]["eta"])
	GameState.world().game_seconds = eta - 0.1
	GameState._foreground_epoch = SaveData.foreground_epoch
	GameState._process(0.2)
	second = GameState.world().fleet(2)
	t.check(second.get("port") == "hirado" and second.get("state") == "sailing"
		and second["voyage"]["to"] == "nagasaki", "unselected ship sells and starts its return leg")
	_check_parallel_routes(t, info)
	await t.get_tree().process_frame
	m.free()
	SaveData.apply_dict({})


func _check_parallel_routes(t: Node, info: FleetInfoPanel) -> void:
	SaveData.gold = 10000000
	var routes := {1: "busan", 2: "hirado", 3: "sakai", 4: "busan", 5: "kagoshima"}   # ports that buy the cargo (v0.19)
	var cargo := {1: "silver", 3: "copper", 4: "copper", 5: "silver"}
	for id in [1, 3, 5]:
		GameState.unlock_port(routes[id])
	for expected in range(3, World.MAX_FLEETS + 1):
		var purchase := GameState.buy_ship("sloop", "nagasaki")
		t.check(purchase.get("fleet") == expected, "ship %d is purchased as its own fleet" % expected)
	t.check(info._body.get_child_count() == World.MAX_FLEETS
		and GameState.buy_ship("sloop", "nagasaki").get("reason") == "ship_limit",
		"the fleet panel lists every ship and the shipyard enforces the save limit")
	for id in [1, 3, 4, 5]:
		GameState.select_fleet(id)
		var spec := {"a": "nagasaki", "b": routes[id], "outbound": cargo[id], "inbound": ""}
		t.check(GameState.start_trade(spec)["ok"], "ship %d starts its own trade route" % id)
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	var valid := SaveData.is_valid_save(snapshot)
	t.check(valid, "five ships and their route assignments survive save validation")
	if not valid:
		return
	SaveData.apply_dict(snapshot)
	GameState.select_fleet(World.MAX_FLEETS)
	var steps := 0
	for id in routes:
		var fleet := GameState.world().fleet(id)
		var assignment: Dictionary = fleet.get("trade_loop", {})
		t.check(fleet["state"] == "sailing" and TradeLoop.ports(assignment.get("spec", {"stops": []}))[1] == routes[id],
			"ship %d resumes sailing its own route after reload" % id)
		var eta := float(fleet["voyage"].get("eta", GameState.world().game_seconds))
		steps = maxi(steps, ceili(eta - GameState.world().game_seconds) + 1)
	for tick in steps:
		GameState._process(1.0)
	for id in routes:
		var fleet := GameState.world().fleet(id)
		t.check(TradeLoop.running(fleet) and int(TradeLoop.run_state(fleet)["profit"]) > 0
			and fleet["state"] == "sailing", "ship %d earns profit while running its assigned route" % id)
