extends RefCounted
## B-5: forecast, normal main-scene controls, voyage transactions and save recovery.

const SPEC := {"a": "nagasaki", "b": "hirado", "outbound": "silver", "inbound": "raw_silk"}
const PATHS := ["user://_check_trade_loop.json", "user://_check_trade_loop.json.tmp", "user://_check_trade_loop.json.bak"]


func run(t: Node) -> void:
	_check_panel(t)
	_check_laps(t)
	_check_finish_and_restore(t)
	_check_wait_and_empty_return(t)
	_check_retained_cargo(t)
	_check_existing_cargo_profit(t)
	SaveData.apply_dict({})


func _fresh() -> void:
	SaveData.apply_dict({})
	SaveData.start_faction("japan", "nagasaki")


func _check_panel(t: Node) -> void:
	_fresh()
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	t.add_child(main)
	main.hud.menu_buttons["trade"].pressed.emit()
	var p: TradePanel = main.trade_panel
	t.check(p != null and p._action.disabled, "left Trade button opens an incomplete draft")
	_add_port(p, "nagasaki")
	_add_port(p, "hirado")
	p._set_stop(0, "buy", "silver")
	p._set_stop(1, "sell", ["silver"])
	p._set_stop(1, "buy", "raw_silk")
	p._set_stop(0, "sell", ["raw_silk"])
	var spec: Dictionary = TradeLoop.normalize(SPEC)
	t.check(p._spec == spec and not p._action.disabled and p._profit.text.length() > 0,
		"adding ports and choosing goods enables the forecast and start")
	p._move(0, 1)
	t.check(TradeLoop.ports(p._spec) == ["hirado", "nagasaki"], "▲▼ reorders the visiting order")
	p._move(1, -1)
	t.check(TradeLoop.ports(p._spec) == ["nagasaki", "hirado"], "moving back restores the order")
	main.hud.menu_buttons["trade"].pressed.emit()
	main.hud.menu_buttons["trade"].pressed.emit()
	p = main.trade_panel
	t.check(p._spec == spec, "reopening the panel recalls the saved draft")
	p._set_stop(0, "sell", ["raw_silk", "silver"])
	t.check(p._spec == spec, "a port cannot sell the good it buys")
	p._set_stop(1, "sell", [])
	t.check(p._action.disabled and p._status.text.length() > 0, "a bought good with no selling port cannot start")
	p._set_stop(1, "sell", ["silver"])
	p._action.pressed.emit()
	t.check(TradeLoop.running(GameState.main_fleet()) and p._action.text.ends_with(p.tr("Stop trade")),
		"panel starts trading and offers stop")
	main.open_port("hirado")
	t.check(main.port_panel != null, "ordinary port viewing still works with the trade panel open")
	main.free()


func _add_port(p: TradePanel, port: String) -> void:
	var popup := p._add.get_popup()
	for i in popup.item_count:
		if popup.get_item_metadata(i) == port:
			popup.id_pressed.emit(popup.get_item_id(i))
			return


func _check_laps(t: Node) -> void:
	for origin in ["nagasaki", "hirado"]:
		_fresh()
		var f := GameState.main_fleet()
		f["port"] = origin
		var gold := SaveData.gold
		var plan := TradeLoop.forecast(f, SPEC, gold)
		t.check(GameState.start_trade(SPEC)["ok"] and plan["start"] == origin, "route starts at %s when already there" % origin)
		for leg in 2:
			_arrive()
		f = GameState.main_fleet()
		var run := TradeLoop.run_state(f)
		var cargo_cost := 0
		for lot in f["cargo"]:
			cargo_cost += int(lot["cost"])
		t.check(run["laps"] == 1 and run["profit"] == plan["profit"] and SaveData.gold + cargo_cost == gold + int(plan["profit"]),
			"first round trip from %s exactly matches the preview and the gold/cargo ledger" % origin)
		for leg in 4:
			_arrive()
		t.check(TradeLoop.run_state(GameState.main_fleet())["laps"] == 3 and SaveData.world.inbox.is_empty(),
			"automatic legs continue for three full laps without ordinary arrival popups")


func _check_finish_and_restore(t: Node) -> void:
	_fresh()
	GameState.start_trade(SPEC)
	var f := GameState.main_fleet()
	t.check(GameState.buy("silver", 1)["reason"] == "trade_running" and GameState.sell("silver", 1)["reason"] == "trade_running"
		and GameState.depart("hirado")["reason"] == "trade_running", "manual control cannot interrupt an automatic voyage")
	GameState.set_trade_finishing(true)
	GameState.set_trade_finishing(false)
	t.check(not TradeLoop.run_state(f)["finishing"], "Continue cancels finishing before arrival")
	GameState.set_trade_finishing(true)
	var old_gold := SaveData.gold
	var sale := Trade.held(f, "silver") * Market.fixed_price("hirado", "silver")
	var saved_voyage: Dictionary = f["voyage"].duplicate()
	var reopened := _disk_reload(t)
	if not reopened:
		return
	f = GameState.main_fleet()
	t.check(TradeLoop.run_state(f)["finishing"] and f["voyage"]["eta"] == saved_voyage["eta"],
		"disk reload restores the finishing flag and same voyage ETA")
	SaveData.world.game_seconds = float(f["voyage"]["eta"]) - 0.1
	SaveData.fail_next_saves = 1
	GameState._foreground_epoch = SaveData.foreground_epoch
	GameState._process(0.2)
	t.check(TradeLoop.running(GameState.main_fleet()) and SaveData.gold == old_gold and SaveData.world.inbox.is_empty(),
		"an interrupted arrival rolls back the sale, departure and summary together")
	GameState._process(0.2)
	f = GameState.main_fleet()
	t.check(not TradeLoop.running(f) and f["port"] == "hirado" and f["cargo"].is_empty() and SaveData.gold == old_gold + sale,
		"finishing sells the full cargo at destination and makes no return purchase")
	t.check(SaveData.world.inbox.size() == 1 and SaveData.world.inbox[0]["kind"] == "trade_finished",
		"finishing emits one dedicated summary")
	if _disk_reload(t):
		GameState.ack_inbox(1)
		GameState._process(1.0)
		t.check(SaveData.world.inbox.is_empty() and SaveData.gold == old_gold + sale, "summary acknowledgement and sale do not repeat")


func _check_wait_and_empty_return(t: Node) -> void:
	_fresh()
	var spec := SPEC.duplicate()
	spec["inbound"] = ""
	SaveData.gold = 0
	GameState.start_trade(spec)
	var f := GameState.main_fleet()
	t.check(f["state"] == "docked" and TradeLoop.run_state(f)["waiting_gold"], "an unaffordable purchase waits at port")
	GameState.set_trade_finishing(true)
	t.check(not TradeLoop.running(f) and SaveData.world.inbox.size() == 1, "stopping an empty docked ship completes immediately")
	GameState.ack_inbox(1)
	GameState.start_trade(spec)
	SaveData.gold = 100000
	GameState._foreground_epoch = SaveData.foreground_epoch
	GameState._process(0.1)
	t.check(GameState.main_fleet()["state"] == "sailing", "raising gold resumes a waiting route")
	_arrive()
	f = GameState.main_fleet()
	t.check(f["state"] == "sailing" and f["voyage"]["to"] == "nagasaki" and f["cargo"].is_empty(),
		"an omitted incoming good produces an empty return")
	GameState.set_trade_finishing(true)
	_arrive()
	t.check(not TradeLoop.running(f) and f["port"] == "nagasaki" and SaveData.world.inbox[0]["laps"] == 1,
		"stopping an empty return completes at the existing destination and counts the lap")


func _check_retained_cargo(t: Node) -> void:
	_fresh()
	GameState.unlock_port("busan")
	SaveData.world.unlocked_ports.append("kagoshima")
	var spec := {"a": "nagasaki", "b": "busan", "outbound": "silver", "inbound": ""}
	var f := GameState.main_fleet()
	f["port"] = "kagoshima"  # The baked route reaches Nagasaki before the copper market in Busan.
	f["cargo"] = [_lot("copper", 4, 1200), _lot("tea", 3, 3000)]
	var plan := TradeLoop.forecast(f, spec, SaveData.gold)
	SaveData.fail_next_saves = 1
	var failed := GameState.start_trade(spec)
	f = GameState.main_fleet()
	t.check(failed["reason"] == "save_failed" and f["state"] == "docked" and Trade.held(f, "tea") == 3,
		"an unsuccessful start does not discard the manual cargo")
	t.check(plan["discarded"] == 3 and GameState.start_trade(spec)["ok"] and f["voyage"]["to"] == plan["start"],
		"starting elsewhere repositions to the nearer route port and forecasts discarded goods")
	t.check(Trade.held(f, "copper") == 4 and Trade.held(f, "tea") == 0,
		"sellable manual cargo is retained and only unsellable cargo is discarded")
	GameState.set_trade_finishing(true)
	_arrive()
	t.check(TradeLoop.running(f) and f["voyage"]["to"] == "busan" and Trade.held(f, "copper") == 4,
		"finishing repositions unsold existing cargo to its selling port without buying more")
	_arrive()
	t.check(not TradeLoop.running(f) and f["cargo"].is_empty() and f["port"] == "busan",
		"retained manual cargo is sold at its matching route port before stopping")


func _check_existing_cargo_profit(t: Node) -> void:
	_fresh()
	GameState.unlock_port("busan")
	var spec := {"a": "nagasaki", "b": "busan", "outbound": "silver", "inbound": ""}
	var f := GameState.main_fleet()
	f["cargo"] = [_lot("copper", 4, 12000), _lot("tea", 3, 3000)]
	var plan := TradeLoop.forecast(f, spec, SaveData.gold)
	GameState.start_trade(spec)
	_arrive()
	_arrive()
	var run := TradeLoop.run_state(GameState.main_fleet())
	t.check(run["laps"] == 1 and run["profit"] == plan["profit"]
		and plan["cargo_profit"] == 4 * Market.fixed_price("busan", "copper") - 12000,
		"first-lap forecast includes retained cargo sale at its original cost and omits discarded cargo")


func _lot(good: String, quantity: int, cost: int) -> Dictionary:
	return {"good": good, "qty": quantity, "cost": cost, "port": "sakai", "day": 0, "sea_days": 0.0}


func _arrive() -> void:
	var f := GameState.main_fleet()
	if f["state"] != "sailing":
		return
	SaveData.world.game_seconds = float(f["voyage"]["eta"]) - 0.1
	GameState._foreground_epoch = SaveData.foreground_epoch
	GameState._process(0.2)


func _disk_reload(t: Node) -> bool:
	for path in PATHS:
		DirAccess.remove_absolute(path)
	var saved := SaveData._save_to(PATHS)
	var value: Variant = SaveData._read_save([PATHS[0]])
	for path in PATHS:
		DirAccess.remove_absolute(path)
	t.check(saved and value is Dictionary, "trade profile persists through actual save and load")
	if saved and value is Dictionary:
		SaveData.apply_dict(value)
		GameState.restore_world()
		return true
	return false
