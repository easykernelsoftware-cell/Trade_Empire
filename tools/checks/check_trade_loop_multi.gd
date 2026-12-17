extends RefCounted
## B-8: 2-5 port loops in registered order, sale limits inside the loop, purchase targets and v0.17.1 save upgrade.

const LOOP := {"stops": [
	{"port": "nagasaki", "buy": "silver", "buy_qty": 0, "sell": []},
	{"port": "hirado", "buy": "raw_silk", "buy_qty": 0, "sell": ["silver"]},
	{"port": "sakai", "buy": "", "buy_qty": 0, "sell": ["raw_silk"]},
]}


func run(t: Node) -> void:
	_check_rules(t)
	_check_three_ports(t)
	_check_partial_sale(t)
	_check_target(t)
	_check_legacy(t)
	_check_v018_directions(t)
	_check_review_fixes(t)
	SaveData.apply_dict({})


func _fresh() -> void:
	SaveData.apply_dict({})
	SaveData.start_faction("japan", "nagasaki")
	for port in ["sakai", "kagoshima", "busan"]:
		SaveData.world.unlocked_ports.append(port)
	SaveData.gold = 100000000   # enough for full holds: the sale limit, not gold, must bind


func _arrive() -> void:
	var f := GameState.main_fleet()
	if f["state"] != "sailing":
		return
	SaveData.world.game_seconds = float(f["voyage"]["eta"]) - 0.1
	GameState._foreground_epoch = SaveData.foreground_epoch
	GameState._process(0.2)


func _check_rules(t: Node) -> void:
	_fresh()
	var unlocked := GameState.world().unlocked_ports
	t.check(TradeLoop.draft_valid(LOOP, unlocked) and TradeLoop.spec_error(LOOP) == "", "a three-port loop is a valid route")
	var same: Dictionary = LOOP.duplicate(true)
	same["stops"][0]["sell"] = ["silver"]
	t.check(not TradeLoop.draft_valid(same, unlocked), "one port cannot both buy and sell the same good")
	var twice: Dictionary = LOOP.duplicate(true)
	twice["stops"][2]["port"] = "nagasaki"
	t.check(not TradeLoop.draft_valid(twice, unlocked), "a port is registered only once")
	var many := {"stops": []}
	for port in ["nagasaki", "hirado", "sakai", "kagoshima", "busan", "izuhara"]:
		many["stops"].append(TradeLoop.make_stop(port))
	t.check(not TradeLoop.draft_valid(many, unlocked + ["izuhara"]), "at most five ports")
	var unsold: Dictionary = LOOP.duplicate(true)
	unsold["stops"][2]["sell"] = []
	t.check(TradeLoop.spec_error(unsold) == "trade_no_seller" and TradeLoop.unsold_good(unsold) == "raw_silk",
		"a bought good that no port sells cannot start")
	t.check(TradeLoop.spec_error({"stops": [LOOP["stops"][0]]}) == "trade_pick_ports", "a loop needs two ports")


func _check_three_ports(t: Node) -> void:
	_fresh()
	var f := GameState.main_fleet()
	var gold := SaveData.gold
	var plan := TradeLoop.forecast(f, LOOP, gold)
	t.check(GameState.start_trade(LOOP)["ok"] and plan["complete"] and plan["start"] == "nagasaki",
		"a three-port loop starts where the ship lies")
	var visits := []
	for leg in 3:
		visits.append(GameState.main_fleet()["voyage"]["to"])
		_arrive()
	f = GameState.main_fleet()
	var run := TradeLoop.run_state(f)
	var cargo_cost := 0
	for lot in f["cargo"]:
		cargo_cost += int(lot["cost"])
	t.check(visits == ["hirado", "sakai", "nagasaki"], "ports are visited in registered order and wrap around %s" % [visits])
	t.check(run["laps"] == 1 and run["profit"] == plan["profit"] and SaveData.gold + cargo_cost == gold + int(plan["profit"]),
		"the first lap exactly matches the preview and the gold/cargo ledger")
	t.check(plan["stops"]["hirado"]["sold"].get("silver", 0) == 40 and plan["stops"]["sakai"]["sold"].get("raw_silk", 0) > 0,
		"the preview lists what each port sells")
	for leg in 3:
		_arrive()
	t.check(TradeLoop.run_state(GameState.main_fleet())["laps"] == 2, "the loop keeps going lap after lap")


func _check_partial_sale(t: Node) -> void:
	_fresh()
	var w := GameState.world()
	SellLimit.take(w, "hirado", "silver", SellLimit.max_units("hirado", "silver"))
	var plan := TradeLoop.forecast(GameState.main_fleet(), LOOP, SaveData.gold)
	t.check(not plan["limited"].is_empty() and plan["limited"][0]["port"] == "hirado", "the preview warns about a sale limit")
	GameState.start_trade(LOOP)
	_arrive()
	var f := GameState.main_fleet()
	t.check(Trade.held(f, "silver") > 0 and Trade.held(f, "silver") < 40 and SellLimit.room(w, "hirado", "silver") == 0,
		"a limited port takes what it can and the rest stays aboard (%d left)" % Trade.held(f, "silver"))
	var silk := Trade.held(f, "raw_silk")
	t.check(silk == 40 - Trade.held(f, "silver"), "the purchase fills only the free hold")


func _check_target(t: Node) -> void:
	_fresh()
	var spec: Dictionary = LOOP.duplicate(true)
	spec["stops"][0]["buy_qty"] = 10
	GameState.start_trade(spec)
	t.check(Trade.held(GameState.main_fleet(), "silver") == 10, "a target quantity buys only that many")


func _check_legacy(t: Node) -> void:
	_fresh()
	var legacy := {"a": "nagasaki", "b": "hirado", "outbound": "silver", "inbound": "raw_silk"}
	GameState.start_trade(legacy)
	var f := GameState.main_fleet()
	f["trade_loop"] = {"spec": legacy.duplicate(), "run": {"home": "nagasaki", "from": "nagasaki", "finishing": false,
		"waiting_gold": false, "leg_done": false, "profit": 0, "laps": 2}}
	var data: Dictionary = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	t.check(SaveData.is_valid_save(data), "a v0.17.1 two-port trade save is still valid")
	SaveData.apply_dict(data)
	f = GameState.main_fleet()
	var spec: Dictionary = f["trade_loop"]["spec"]
	t.check(TradeLoop.ports(spec) == ["nagasaki", "hirado"] and spec["stops"][0]["buy"] == "silver"
		and spec["stops"][1]["sell"] == ["silver"] and spec["stops"][0]["sell"] == ["raw_silk"]
		and not f["trade_loop"]["run"].has("leg_done"), "the two-port setup is read as a two-stop loop")
	_arrive()
	_arrive()
	t.check(TradeLoop.run_state(GameState.main_fleet())["laps"] == 3, "the upgraded run keeps counting laps")


## v0.18 let any trading port buy and sell a good; v0.19 splits them. An old route is trimmed, never a rejected save.
func _check_v018_directions(t: Node) -> void:
	_fresh()
	# Hirado sells raw silk (kept); it now buys silver only, so a silver buy there is cleared and its raw-silk sale dropped.
	var old := {"stops": [
		{"port": "nagasaki", "buy": "", "buy_qty": 0, "sell": ["raw_silk"]},
		{"port": "hirado", "buy": "silver", "buy_qty": 0, "sell": ["raw_silk"]},
	]}
	t.check(not GameData.port_sells("hirado", "silver") and not GameData.port_buys("hirado", "raw_silk"),
		"fixture: hirado buys silver and sells raw silk")
	var f := GameState.main_fleet()
	f["trade_loop"] = {"spec": old.duplicate(true), "run": TradeLoop.new_run("nagasaki")}
	var data: Dictionary = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	t.check(SaveData.is_valid_save(data), "a running v0.18 loop with a now one-way good still loads")
	SaveData.apply_dict(data)
	var record: Dictionary = GameState.main_fleet()["trade_loop"]
	t.check(record["spec"]["stops"][1]["buy"] == "" and record["spec"]["stops"][1]["sell"].is_empty()
		and record["run"]["finishing"], "its invalid trades are dropped and the run winds down")
	f = GameState.main_fleet()
	f["trade_loop"] = {"spec": old.duplicate(true), "run": {}}
	data = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	t.check(SaveData.is_valid_save(data), "a saved v0.18 draft with a now one-way good still loads")
	SaveData.basic_guide = {"step": BasicGuide.AUTO, "tip_seen": true,
		"last_leg": {"a": "hirado", "b": "nagasaki", "outbound": "silver", "inbound": ""}}
	data = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	t.check(SaveData.is_valid_save(data), "a stale guide leg does not reject the save")
	SaveData.apply_dict(data)
	t.check(BasicGuide.prefill().get("outbound") != "silver" or BasicGuide.prefill().get("a") != "hirado",
		"a stale guide leg is not prefilled")


func _check_review_fixes(t: Node) -> void:
	_fresh()
	var draft := {"a": "nagasaki", "b": "hirado", "outbound": "copper", "inbound": ""}
	var f := GameState.main_fleet()
	f["trade_loop"] = {"spec": draft, "run": {}}
	var data: Dictionary = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	t.check(SaveData.is_valid_save(data), "an old draft whose good the other port does not trade keeps the save valid")
	SaveData.apply_dict(data)
	t.check(GameState.main_fleet()["trade_loop"]["spec"]["stops"][1]["sell"] == [], "the untradeable sale is dropped")
	_fresh()
	var spec: Dictionary = LOOP.duplicate(true)
	spec["stops"][0]["buy_qty"] = 10
	f = GameState.main_fleet()
	f["cargo"] = [{"good": "silver", "port": "hirado", "day": 0, "qty": 6, "cost": 0, "sea_days": 0.0}]
	GameState.start_trade(spec)
	t.check(Trade.held(GameState.main_fleet(), "silver") == 16, "a target quantity is bought on every visit")
	_fresh()
	GameState.start_trade(LOOP)
	f = GameState.main_fleet()
	f["cargo"].append({"good": "tea", "port": "hirado", "day": 0, "qty": 1, "cost": 0, "sea_days": 0.0})
	GameState.set_trade_finishing(true)
	for leg in 4:
		_arrive()
	t.check(not TradeLoop.running(GameState.main_fleet()) and Trade.held(GameState.main_fleet(), "tea") == 0,
		"finishing ends even with cargo that no port on the loop can sell")
