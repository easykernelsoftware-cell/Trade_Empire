extends RefCounted
## M3-5: transport contracts (design.md §8.3, §7.2 Joseon's first route). Offers, accepting, the client paying the
## voyage, delivery and fee once, partial delivery after pirates, contract cargo never sold, saved contracts and their
## checks, the Contracts tab, and Joseon's first round trip by contract (25-40 % of the start money).

var t: Node


func run(tester: Node) -> void:
	t = tester
	_check_offers()
	_check_flow()
	_check_partial()
	_check_joseon_round()
	_check_two_fleets()
	_check_save()
	await _check_panel()
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})


func _start(fid: String) -> void:
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})
	SaveData.start_faction(fid, str(GameData.faction(fid)["start_port"]))
	SaveData.world.pirates = false


func _check_offers() -> void:
	_start("joseon")
	var w := SaveData.world
	var offers := Contracts.open_at(w, "busan")
	t.check(offers.size() == 2, "a new game: two offers at the start port")
	t.check(str(offers[0]["to"]) == "izuhara" and str(offers[0]["good"]) in ["ginseng", "rice"] and int(offers[0]["qty"]) == 20
		and int(offers[0]["fee"]) == Contracts.fee_cents("busan", "izuhara", "joseon") and Contracts.fee_cents("busan", "izuhara", "joseon") > Contracts.fee_cents("busan", "izuhara"), "Joseon: the first offer is Busan -> Izuhara with ginseng or rice (%s, %s)"
		% [offers[0]["good"], PortPanel.gold_text_exact(int(offers[0]["fee"]))])
	var ok := true
	for c in offers:
		ok = ok and GameData.routes.distance_nm("busan", str(c["to"])) <= Contracts.cfg("maxNm") \
			and AccessRules.entry_block("joseon", str(c["to"]), ["sloop"]) == ""
	t.check(ok, "offers go to ports Joseon may enter within %d nm" % int(Contracts.cfg("maxNm")))
	t.check(str(offers[0]["to"]) != str(offers[1]["to"]) or str(offers[0]["good"]) != str(offers[1]["good"]),
		"two offers differ (%s / %s)" % [offers[0]["good"], offers[1]["good"]])
	var w2 := World.new()
	w2.start("busan", ["sloop"], 1)
	Contracts.refresh(w2, "joseon")
	t.check(JSON.stringify(w2.contracts) == JSON.stringify(w.contracts), "offers are the same on every device (deterministic)")


func _check_flow() -> void:
	_start("joseon")
	var w := SaveData.world
	var c: Dictionary = Contracts.open_at(w, "busan")[0]
	var id := int(c["id"])
	var g0 := SaveData.gold
	SaveData.fail_next_saves = 1
	var before := JSON.stringify(SaveData.to_dict())
	t.check(not GameState.accept_contract(id)["ok"] and JSON.stringify(SaveData.to_dict()) == before, "failed save: contract not taken")
	var r := GameState.accept_contract(id)
	w = SaveData.world   # the failed save rolled back into a new World object
	var f := GameState.main_fleet()
	t.check(r["ok"] and str(Contracts.get_contract(w, id)["state"]) == "active" and Contracts.units(f) == 20 and SaveData.gold == g0
		and Contracts.open_at(w, "busan").size() == 2, "accepted: 20 units loaded free, offers topped up to two")
	var good := str(c["good"])
	t.check(Trade.held(f, good) == 0 and Trade.sell(w, int(f["id"]), good, 1, "joseon", false)["reason"] == "not_held",
		"contract cargo is not the player's: cannot be sold")
	t.check(not GameState.accept_contract(id)["ok"], "the same contract cannot be taken twice")
	var second := GameState.accept_contract(int(Contracts.open_at(w, "busan")[0]["id"]))
	t.check(not second["ok"] and second["reason"] == "has_contract", "one contract per fleet at a time")
	var plan := w.plan_departure(int(f["id"]), "izuhara", "joseon", 0)
	var other := w.plan_departure(int(f["id"]), "naha", "joseon", 999999)
	t.check(plan["ok"] and int(plan["cost"]) == 0 and int(other["cost"]) > 0, "to the contract port the client pays (0G, even with no gold); elsewhere not")
	SaveData.gold = 0
	t.check(GameState.depart("izuhara")["ok"], "a fleet with 0 gold can sail a contract")
	var v: Dictionary = f["voyage"]
	v["eta"] = w.game_seconds + 0.5
	GameState._process(1.0)
	t.check(SaveData.gold == int(c["fee"]) and Contracts.units(f) == 0 and Contracts.get_contract(w, id).is_empty()
		and int(w.inbox[-1]["contract_paid"]) == int(c["fee"]), "delivered at Izuhara: the fee paid once (%s)" % PortPanel.gold_text_exact(int(c["fee"])))
	t.check(Contracts.open_at(w, "izuhara").size() == 2 and str(Contracts.open_at(w, "izuhara")[0]["to"]) == "busan",
		"Izuhara offers two contracts, the first back to Busan")
	GameState._process(1.0)
	t.check(SaveData.gold == int(c["fee"]), "no second fee")


func _check_partial() -> void:
	var lw := World.new()
	lw.start("busan", ["sloop"], 1)
	lw.pirates = false
	Contracts.refresh(lw, "joseon")
	var lc: Dictionary = Contracts.open_at(lw, "busan")[0]
	Contracts.accept(lw, 1, int(lc["id"]), "joseon")
	lw.depart(1, "izuhara", "joseon", 0)
	lw.closures.append({"port": "izuhara", "start": 0.0, "end": 99999.0})
	lw.fleet(1)["voyage"]["encounter"] = {"met": true, "policy": "fight", "result": "lost", "cargo_bp": 10000, "bounty": 0, "lost": true}
	lw.advance(float(lw.fleet(1)["voyage"]["eta"]) - lw.game_seconds + 0.01, false, "joseon")
	t.check(Contracts.active_for(lw, 1).is_empty() and World.validate(lw.to_dict()) == "" and lw.gold_due == 0,
		"all contract cargo lost: the contract ends at once, no fee, the save stays valid")
	var sea := World.new()
	sea.start("busan", ["sloop"], 1)
	Contracts.refresh(sea, "joseon")
	sea.depart(1, "izuhara", "joseon", 999999)
	sea.fleet(1)["state"] = "sailing"
	Contracts.refresh(sea, "joseon")
	t.check(Contracts.open_at(sea, "busan").is_empty(), "offers at a port no fleet lies in are dropped")
	var w := World.new()
	w.start("busan", ["sloop"], 1)
	w.pirates = false
	Contracts.refresh(w, "joseon")
	var c: Dictionary = Contracts.open_at(w, "busan")[0]
	Contracts.accept(w, 1, int(c["id"]), "joseon")
	w.depart(1, "izuhara", "joseon", 0)
	w.fleet(1)["voyage"]["encounter"] = {"met": true, "policy": "toll", "result": "paid", "cargo_bp": 1500, "bounty": 0, "lost": false}
	w.advance(float(w.fleet(1)["voyage"]["eta"]) - w.game_seconds + 0.01, false, "joseon")
	t.check(w.gold_due == int(c["fee"]) * 17 / 20, "a toll took 3 of 20: 17/20 of the fee")
	var d := World.new()
	d.start("busan", ["sloop"], 1)
	d.pirates = false
	Contracts.refresh(d, "joseon")
	var dc: Dictionary = Contracts.open_at(d, "busan")[0]
	Contracts.accept(d, 1, int(dc["id"]), "joseon")
	d.depart(1, "izuhara", "joseon", 0)
	d.fleet(1)["voyage"]["encounter"] = {"lost": true}
	d.advance(float(d.fleet(1)["voyage"]["eta"]) - d.game_seconds + 0.01, false, "joseon")
	t.check(d.gold_due == 0 and Contracts.units(d.fleet(1)) == 20 and str(d.fleet(1)["port"]) != "izuhara",
		"driven to another port: the cargo stays aboard, no fee yet")
	var p := d.plan_departure(1, "izuhara", "joseon", 0)
	d.depart(1, "izuhara", "joseon", 0)
	d.advance(float(d.fleet(1)["voyage"]["eta"]) - d.game_seconds + 0.01, false, "joseon")
	t.check(int(p["cost"]) == 0 and d.gold_due == int(dc["fee"]), "... delivered on reaching Izuhara later (that voyage free too)")


## Two fleets with contracts dock together when a closure ends, inside one offline resume whose first save fails.
func _check_two_fleets() -> void:
	_start("joseon")
	SaveData.gold = 500000
	GameState.buy_ship("caravel", "busan")   # fleet 2, selected
	var w := SaveData.world
	var fees := 0
	for fid in [1, 2]:
		GameState.select_fleet(fid)
		var c: Dictionary = Contracts.open_at(w, "busan")[0]
		fees += int(c["fee"])
		t.check(GameState.accept_contract(int(c["id"]))["ok"], "fleet %d takes a contract" % fid)
		GameState.depart("izuhara")
	var last := maxf(float(w.fleet(1)["voyage"]["eta"]), float(w.fleet(2)["voyage"]["eta"]))
	w.closures.append({"port": "izuhara", "start": 0.0, "end": last + 2.0})
	var g0 := SaveData.gold
	w.clock_unix = int(Time.get_unix_time_from_system()) - int(ceil(last - w.game_seconds + 10.0))
	SaveData.fail_next_saves = 1
	GameState.resume_now()
	t.check(SaveData.gold == g0 and SaveData.world.fleet(1)["state"] == "sailing", "first save fails: nothing settled")
	SaveData.fail_next_saves = 0
	GameState.resume_now()
	w = SaveData.world
	t.check(SaveData.gold == g0 + fees and Contracts.units(w.fleet(1)) == 0 and Contracts.units(w.fleet(2)) == 0
		and w.fleet(1)["state"] == "docked" and w.fleet(2)["state"] == "docked",
		"both fleets wait, dock when the port reopens and are paid once (%s)" % PortPanel.gold_text_exact(fees))
	var d: Dictionary = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	SaveData.apply_dict(d)
	GameState._process(1.0)
	t.check(SaveData.gold == g0 + fees, "reloading the save pays nothing more")
	# a stale Accept button after switching fleets
	var pp := PortPanel.new()
	t.add_child(pp)
	GameState.select_fleet(1)
	pp.open("izuhara")
	pp._tab = "contracts"
	pp._rebuild()
	var acc := _find(pp, tr("Accept"))
	GameState.select_fleet(2)
	var snap := JSON.stringify(SaveData.world.to_dict())
	acc.pressed.emit()
	t.check(JSON.stringify(SaveData.world.to_dict()) == snap, "fleet 1's Accept button after switching to fleet 2 takes nothing")
	pp.free()


## §7.2 Joseon: Busan -> Izuhara -> Busan by contract from a new game, one-way 10-20 s, 25-40 % of the start money.
func _check_joseon_round() -> void:
	_start("joseon")
	var w := SaveData.world
	var g0 := SaveData.gold
	var secs: Array = []
	for leg in [["busan", "izuhara"], ["izuhara", "busan"]]:
		var c: Dictionary = Contracts.open_at(w, leg[0])[0]
		GameState.accept_contract(int(c["id"]))
		var plan := w.plan_departure(int(GameState.main_fleet()["id"]), leg[1], "joseon", SaveData.gold)
		secs.append(float(plan["seconds"]))
		GameState.depart(leg[1])
		GameState.main_fleet()["voyage"]["eta"] = w.game_seconds + 0.5
		GameState._process(1.0)
	var pct := 100.0 * float(SaveData.gold - g0) / float(g0)
	t.check(str(GameState.main_fleet()["port"]) == "busan" and pct >= 25.0 and pct <= 40.0,
		"Joseon first round trip by contract: +%.1f %% of the start money (25-40 %%)" % pct)
	t.check(secs.all(func(s: float) -> bool: return s >= 10.0 and s <= 20.0), "one way %.1f / %.1f s (10-20 s)" % [secs[0], secs[1]])
	# a free-trade first route: carrying contracts both ways pays less than trading the tutorial cargo (§5.4)
	for fid in ["ming", "japan"]:
		var fr: Array = GameData.faction(fid)["first_route"]
		var tc: Dictionary = GameData.faction(fid)["tutorial_cargo"]
		var trade := int(EconSim.new(fid).guided_round_trip(fr[0], fr[1], tc["out"], tc["back"])["profit"])
		if not str(fr[1]) in Contracts.destinations(fid, str(fr[0])):
			t.check(GameData.routes.distance_nm(fr[0], fr[1]) > Contracts.cfg("maxNm"), "%s: the first route is too long for contracts" % fid)
			continue
		var fees := Contracts.fee_cents(fr[0], fr[1], fid) + Contracts.fee_cents(fr[1], fr[0], fid)
		t.check(fees < trade, "%s: contracts both ways on the first route %s < trading it %s" % [fid, PortPanel.gold_text_exact(fees),
			PortPanel.gold_text_exact(trade)])


func _check_save() -> void:
	_start("joseon")
	var w := SaveData.world
	GameState.accept_contract(int(Contracts.open_at(w, "busan")[0]["id"]))
	var d: Dictionary = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	t.check(SaveData.is_valid_save(d), "a save with contracts is valid")
	SaveData.apply_dict(d)
	var lot: Dictionary = GameState.main_fleet()["cargo"][0]
	t.check(typeof(lot["contract"]) == TYPE_INT and typeof(SaveData.world.contracts[0]["fee"]) == TYPE_INT, "ids and fees load as integers")
	var cases := []
	var b: Dictionary = d.duplicate(true)
	b["world"]["fleets"][0]["cargo"][0]["contract"] = 99999
	cases.append(b)
	b = d.duplicate(true)
	b["world"]["fleets"][0]["cargo"][0]["cost"] = 5
	cases.append(b)
	b = d.duplicate(true)
	b["world"]["contracts"][0]["state"] = "done"
	cases.append(b)
	b = d.duplicate(true)
	b["world"]["contracts"][0]["fee"] = -1
	cases.append(b)
	b = d.duplicate(true)
	b["world"]["contracts"][1]["id"] = b["world"]["contracts"][0]["id"]
	cases.append(b)
	b = d.duplicate(true)
	for c in b["world"]["contracts"]:
		if str(c["state"]) == "active":
			c["fleet"] = 7
	cases.append(b)
	b = d.duplicate(true)
	b["world"]["fleets"][0]["cargo"][0]["qty"] = 40
	cases.append(b)
	b = d.duplicate(true)
	b["world"]["fleets"][0]["cargo"].append(b["world"]["fleets"][0]["cargo"][0].duplicate())
	cases.append(b)
	b = d.duplicate(true)
	b["world"]["fleets"][0]["cargo"][0]["contract"] = float(b["world"]["fleets"][0]["cargo"][0]["contract"]) + 0.9
	cases.append(b)
	b = d.duplicate(true)
	b["world"]["fleets"][0]["cargo"] = []
	cases.append(b)
	b = d.duplicate(true)
	b["world"].erase("contracts")
	cases.append(b)
	b = d.duplicate(true)
	b["world"]["next_id"] = float(b["world"]["next_id"]) + 0.5
	cases.append(b)
	b = d.duplicate(true)
	b["world"]["fleets"][0]["cargo"][0]["good"] = "silver"
	cases.append(b)
	var passed := 0
	for c in cases:
		if SaveData.is_valid_save(c):
			passed += 1
	t.check(passed == 0, "damaged contracts are refused (%d of %d passed)" % [passed, cases.size()])
	var old: Dictionary = d.duplicate(true)
	old["world"].erase("contracts")
	old["world"]["fleets"][0]["cargo"] = []
	t.check(SaveData.is_valid_save(old), "a save from before M3-5 (no contracts) loads")
	SaveData.apply_dict(old)
	t.check(Contracts.missing(SaveData.world), "... with no offers yet")
	SaveData.world.clock_unix = int(Time.get_unix_time_from_system()) + 60
	GameState.resume_now()
	t.check(Contracts.open_at(SaveData.world, "busan").size() == 2, "the next resume adds the offers (saved)")


func _check_panel() -> void:
	_start("joseon")
	var pp := PortPanel.new()
	t.add_child(pp)
	pp.open("busan")
	var tab := _find(pp, tr("Contracts"))
	t.check(tab != null, "port screen: a Contracts tab")
	tab.pressed.emit()
	var acc := _find(pp, tr("Accept"))
	t.check(pp._tab == "contracts" and acc != null and not acc.disabled, "Contracts tab: Accept buttons")
	acc.pressed.emit()
	t.check(Contracts.active_for(SaveData.world, 1).size() == 1, "pressing Accept takes the contract")
	acc.pressed.emit()
	t.check(Contracts.active_for(SaveData.world, 1).size() == 1, "a stale Accept button takes nothing more")
	pp.size = Vector2(1920, 1080)
	for i in 3:
		await t.get_tree().process_frame
	var panel: Control = pp.get_child(0)
	var need := panel.get_combined_minimum_size().y
	var room := 1080.0 - panel.offset_top + panel.offset_bottom
	t.check(need <= room and panel.get_combined_minimum_size().x <= panel.size.x + 1.0,
		"Contracts tab fits (%.0f of %.0f px high)" % [need, room])
	pp.free()


static func _find(n: Node, text: String) -> Button:
	if n is Button and (n as Button).text == text:
		return n
	for c in n.get_children():
		var b := _find(c, text)
		if b != null:
			return b
	return null
