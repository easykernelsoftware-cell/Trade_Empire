extends RefCounted


func run(t: Node) -> void:
	_check_validation(t)
	_check_flow(t)
	_check_wait(t)
	_check_orders(t)
	_check_save(t)
	_check_panel(t)
	_check_simulator(t)
	SaveData.apply_dict({})


func _start() -> void:
	SaveData.apply_dict({})
	SaveData.start_faction("japan", "nagasaki")
	SaveData.world.pirates = false
	SaveData.gold = 500000


func _check_validation(t: Node) -> void:
	_start()
	var sample: Dictionary = AutoRouteSim.examples()[0]
	t.check(GameState.configure_auto_route(1, sample, true)["reason"] == "locked_route", "automatic routes are locked before the first return")
	GameState.depart("hirado")
	_arrive()
	GameState.depart("nagasaki")
	_arrive()
	t.check(GameState.auto_routes_open(), "return to the first port unlocks automatic routes")
	var bad := sample.duplicate(true)
	bad["stops"][1]["sells"].pop_front()
	t.check(AutoRoutes.spec_error(bad) == "no_sale_stop", "a good with no selling port cannot be saved")
	bad = sample.duplicate(true)
	bad["stops"][1]["port"] = "nagasaki"
	t.check(AutoRoutes.spec_error(bad) == "bad_stop", "a route cannot repeat a port in its stop list")
	bad = sample.duplicate(true)
	bad["stops"][0]["buys"][0]["qty"] = 1.5
	t.check(AutoRoutes.spec_error(bad) == "bad_order", "a fractional order is refused")


func _check_flow(t: Node) -> void:
	_start()
	SaveData.world.first_round_trip = true
	var sample: Dictionary = AutoRouteSim.examples()[1]
	sample["margin"] = 0
	sample["stops"][0]["buys"][0]["qty"] = 2
	sample["stops"][0]["buys"][1]["qty"] = 3
	t.check(GameState.configure_auto_route(1, sample, true)["ok"], "a three-port automatic route starts at its first port")
	GameState._tick_auto_routes()
	var f := SaveData.world.fleet(1)
	t.check(f["state"] == "sailing" and f["voyage"]["to"] == "hirado" and Trade.held(f, "silver") == 2
		and Trade.held(f, "lacquerware") == 3, "fixed purchase quantities are loaded before sailing")
	_arrive()
	t.check(f["voyage"]["to"] == "naha" and Trade.held(f, "silver") == 2 and Trade.held(f, "lacquerware") == 0
		and Trade.held(f, "raw_silk") > 0, "a stop can sell one good, buy another and retain a later sale")
	_arrive()
	t.check(f["voyage"]["to"] == "nagasaki" and Trade.held(f, "silver") == 0 and Trade.held(f, "raw_silk") > 0,
		"third stop sells only the goods selected for it")
	_arrive()
	t.check(f["auto_route"]["run"]["laps"] == 1 and f["voyage"]["to"] == "hirado", "third port leads to the first and the next lap starts")
	t.check(GameState.stop_auto_route(1)["ok"] and f["state"] == "sailing", "stop leaves the current voyage intact")
	_arrive()
	t.check(f["state"] == "docked" and not AutoRoutes.running(f) and SaveData.world.inbox[-1]["auto_route"],
		"stopped fleet docks manually and its automatic voyage remains identified")


func _check_wait(t: Node) -> void:
	_start()
	var w := SaveData.world
	w.first_round_trip = true
	var sample: Dictionary = AutoRouteSim.examples()[0]
	sample["stops"][0]["buys"][0]["max_price"] = 1
	sample["stops"][0]["buys"][1]["max_price"] = 1
	GameState.configure_auto_route(1, sample, true)
	GameState._tick_auto_routes()
	var f := w.fleet(1)
	t.check(f["state"] == "docked" and f["auto_route"]["run"]["reason"] == "route_price", "price limit leaves the fleet docked")
	var before := JSON.stringify(SaveData.to_dict())
	GameState._tick_auto_routes()
	t.check(before == JSON.stringify(SaveData.to_dict()), "a blocked visit waits for the next game day")
	for order in f["auto_route"]["spec"]["stops"][0]["buys"]:
		order["max_price"] = 0
	w.advance(World.day_seconds(), "japan")
	GameState._tick_auto_routes()
	t.check(f["state"] == "sailing", "automatic trade retries and sails when conditions recover")


func _check_save(t: Node) -> void:
	_start()
	var w := SaveData.world
	w.first_round_trip = true
	var sample: Dictionary = AutoRouteSim.examples()[0]
	sample["margin"] = 0
	var other := w.add_fleet("nagasaki", ["sloop"])
	GameState.configure_auto_route(1, sample, true)
	GameState.configure_auto_route(other, sample, true)
	var before := JSON.stringify(SaveData.to_dict())
	SaveData.fail_next_saves = 1
	GameState._tick_auto_routes()
	t.check(before == JSON.stringify(SaveData.to_dict()), "failed shared-fleet save restores gold, markets, cargo, and both route cursors")
	SaveData.world.pirates = false
	GameState._tick_auto_routes()
	var a := SaveData.world.fleet(1)
	t.check(a["state"] == "sailing" and SaveData.world.fleet(other)["state"] == "sailing",
		"both owned fleets independently sail their shared route configuration")
	var paid := SaveData.gold
	var saved: Dictionary = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	t.check(saved["version"] == 4 and SaveData.is_valid_save(saved), "v4 saves preserve valid in-flight route assignments")
	SaveData.apply_dict(saved)
	GameState._tick_auto_routes()
	t.check(SaveData.gold == paid and SaveData.world.fleet(1)["auto_route"]["run"]["stop"] == 1,
		"loading an automatic voyage does not buy or pay again")
	var old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/checks/fixtures/save_v3_m4.json"))
	SaveData.apply_dict(old)
	t.check(SaveData.is_valid_save(old) and SaveData.world.fleet(1)["state"] == "sailing"
		and not SaveData.world.fleet(1).has("auto_route"), "v3 voyages continue without inheriting automatic routes")


func _check_orders(t: Node) -> void:
	_start()
	var w := SaveData.world
	w.first_round_trip = true
	var sample: Dictionary = AutoRouteSim.examples()[0]
	sample["margin"] = 0
	w.market.stocks["nagasaki"]["silver"] = 120.0
	w.market.stocks["nagasaki"]["lacquerware"] = 90.0
	w.market.stocks["hirado"]["silver"] = 1.0
	w.market.stocks["hirado"]["lacquerware"] = 1.0
	w.fleet(1)["cargo"] = [{"good": "raw_silk", "port": "hirado", "day": 0, "qty": 1, "cost": 11000, "sea_days": 0.0}]
	sample["stops"][0]["sells"] = []
	sample["stops"][1]["buys"] = []
	GameState.configure_auto_route(1, sample, true)
	GameState._tick_auto_routes()
	var f := w.fleet(1)
	t.check(Trade.held(f, "silver") == 20 and Trade.held(f, "lacquerware") == 19,
		"automatic purchase splits 39 remaining slots 20/19 in configured order")

	_start()
	w = SaveData.world
	w.first_round_trip = true
	GameState.buy("raw_silk", 3)
	sample = AutoRouteSim.examples()[0]
	sample["stops"][0]["sells"][0]["qty"] = 2
	for order in sample["stops"][0]["buys"]:
		order["max_price"] = 1
	var before := SaveData.gold
	var preview := Trade.sell(w, 1, "raw_silk", 2, "japan", false)
	GameState.configure_auto_route(1, sample, true)
	GameState._tick_auto_routes()
	t.check(preview["profit"] < 0 and SaveData.gold > before and Trade.held(w.fleet(1), "raw_silk") == 1,
		"a fixed sale executes at a loss before the fleet waits for a price limit")
	w.advance(World.day_seconds(), "japan")
	GameState._tick_auto_routes()
	t.check(Trade.held(w.fleet(1), "raw_silk") == 1, "the same fixed sale is not repeated on a later retry")


func _check_panel(t: Node) -> void:
	_start()
	SaveData.world.first_round_trip = true
	var panel := AutoRoutePanel.new()
	t.add_child(panel)
	var start := _button_named(panel, panel.tr("Start route"))
	t.check(start != null, "automatic route editor has a start control")
	if start != null:
		start.pressed.emit()
		t.check(AutoRoutes.running(GameState.world().fleet(1)), "the editor starts the selected fleet with its draft")
	panel.free()


func _button_named(node: Node, caption: String) -> Button:
	if node is Button and node.text == caption:
		return node
	for child in node.get_children():
		var button := _button_named(child, caption)
		if button != null:
			return button
	return null


func _check_simulator(t: Node) -> void:
	for spec in AutoRouteSim.examples():
		var result := AutoRouteSim.measure(spec)
		var fresh := AutoRouteSim.measure(spec, true)
		var laps: Array = result["laps"]
		var first := AutoRouteSim.average(laps.slice(0, 1))
		var repeat := AutoRouteSim.average(laps.slice(1))
		var reset := AutoRouteSim.average(fresh["laps"].slice(1))
		t.check(laps.size() == AutoRouteSim.LAP_COUNT and fresh["laps"].size() == AutoRouteSim.LAP_COUNT
			and repeat["pm"] < first["pm"] and repeat["pm"] < reset["pm"],
			"%d-stop route laps %d/%d, first %.2f, repeat %.2f, reset %.2f G/min"
			% [spec["stops"].size(), laps.size(), fresh["laps"].size(), first["pm"], repeat["pm"], reset["pm"]])


func _arrive() -> void:
	var w := SaveData.world
	w.game_seconds = float(w.fleet(1)["voyage"]["eta"]) - 0.25
	GameState._process(0.5)
