extends RefCounted
## M3-4: automatic combat (design.md §10.1 item 5). Chance and draws fixed by the voyage seed, outcomes by policy and
## fleet strength (upgrades count), the arrival settlement applying them once (cargo taken, bounty gold, nearest
## port), the saved encounter checks, and the return summary text.

var t: Node


func run(tester: Node) -> void:
	t = tester
	_check_rules()
	_check_odds()
	_check_settlement()
	_check_cost_and_closure()
	_check_gamestate()
	_check_save()
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})


func _fleet(ships: Array, ups: Array = []) -> Dictionary:
	return {"id": 1, "ships": ships, "upgrades": ups, "port": "nagasaki", "state": "docked", "cargo": [], "voyage": {}}


func _check_rules() -> void:
	t.check(Combat.chance(0.0) == 0.0 and is_equal_approx(Combat.chance(10.0), 0.1) and Combat.chance(1000.0) == Combat.cfg("maxChance"),
		"meeting chance = 1 % a sea day, at most 25 %")
	var f := _fleet(["sloop"])
	var seed := 1
	while not Combat.resolve(seed, f, 100.0, 6.5, "fight")["met"]:
		seed += 1
	var a := Combat.resolve(seed, f, 100.0, 6.5, "fight")
	t.check(a["met"] and a == Combat.resolve(seed, f, 100.0, 6.5, "fight") and Combat.resolve(seed, f, 100.0, 6.5, "flee")["met"],
		"a seed that meets pirates gives the same result every time (seed %d: %s)" % [seed, a["result"]])
	var met := 0
	var paid_ok := true
	for s in 2000:
		var e := Combat.resolve(s * 7919, f, 100.0, 6.5, "toll")
		if e["met"]:
			met += 1
			paid_ok = paid_ok and e["result"] == "paid" and int(e["cargo_bp"]) == 1500 and not e["lost"] and int(e["bounty"]) == 0
		else:
			paid_ok = paid_ok and e["result"] == "none" and int(e["cargo_bp"]) == 0
	t.check(absf(met / 2000.0 - 0.25) < 0.03 and paid_ok, "long voyage: about 25 %% meet pirates (%.1f %%); a toll takes 15 %% of the cargo" % (met / 20.0))
	t.check(not Combat.resolve(1, f, 0.0, 6.5, "fight")["met"], "no sea days: no pirates")
	var outcomes_ok := true
	for s in 3000:
		var e := Combat.resolve(s * 104729 + 3, f, 100.0, 6.5, "fight")
		match str(e["result"]):
			"won":
				outcomes_ok = outcomes_ok and int(e["bounty"]) >= 3000 and int(e["bounty"]) <= 12000 and int(e["bounty"]) % 100 == 0 \
					and int(e["cargo_bp"]) == 0 and not e["lost"]
			"lost":
				outcomes_ok = outcomes_ok and int(e["cargo_bp"]) == 4000 and e["lost"] and int(e["bounty"]) == 0
			"none":
				outcomes_ok = outcomes_ok and not e["met"]
			_:
				outcomes_ok = false
	t.check(outcomes_ok and Combat.bad(a) == "", "fight: won = 30-120G bounty, lost = 40 % cargo and the nearest port")
	var saved: bool = Settings.data["combat"]["enabled"]
	Settings.data["combat"]["enabled"] = false
	var off := true
	for s in 200:
		off = off and not Combat.resolve(s, f, 100.0, 6.5, "fight")["met"]
	var off_risk := Combat.risk(f, 100.0, 6.5, "fight", 10)
	Settings.data["combat"]["enabled"] = saved
	t.check(off and float(off_risk["chance"]) == 0.0, "combat disabled in the settings: no encounters, risk shows 0 %")


## Win rates over many seeds: bigger and upgraded fleets do better; a faster fleet escapes more often.
func _check_odds() -> void:
	var sloop := Combat.risk(_fleet(["sloop"]), 100.0, 6.5, "fight", 1000)
	var guns := Combat.risk(_fleet(["sloop"], [{"cannon": 5, "hull": 5}]), 100.0, 6.5, "fight", 1000)
	var caravel := Combat.risk(_fleet(["caravel"]), 100.0, 6.0, "fight", 1000)
	var two := Combat.risk(_fleet(["sloop", "caravel"]), 100.0, 6.0, "fight", 1000)
	t.check(float(sloop["bad"]) > 0.05 and float(sloop["bad"]) < 0.6, "a lone sloop loses some fights to weak pirates (%.0f %%)" % (100.0 * float(sloop["bad"])))
	t.check(float(guns["bad"]) < float(sloop["bad"]) and float(caravel["bad"]) < float(sloop["bad"]) and float(two["bad"]) <= float(caravel["bad"]),
		"upgraded cannons / hull, a caravel and two ships lose less (%.0f / %.0f / %.0f %%)" % [100.0 * float(guns["bad"]),
		100.0 * float(caravel["bad"]), 100.0 * float(two["bad"])])
	var slow := Combat.risk(_fleet(["sloop"]), 100.0, 5.5, "flee", 1000)
	var fast := Combat.risk(_fleet(["sloop"]), 100.0, 7.5, "flee", 1000)
	t.check(float(fast["bad"]) < float(slow["bad"]), "a faster fleet is caught less when fleeing (%.0f vs %.0f %%)" % [100.0 * float(fast["bad"]), 100.0 * float(slow["bad"])])
	var toll := Combat.risk(_fleet(["sloop"]), 10.0, 6.5, "toll")
	t.check(float(toll["bad"]) == 1.0 and int(toll["loss_bp"]) == 1500 and is_equal_approx(float(toll["chance"]), 0.1),
		"risk shown for a toll: 10 % chance on a 10-day voyage, then 15 % of the cargo")


func _encounter(result: String, bp: int, bounty: int, lost: bool) -> Dictionary:
	return {"met": true, "policy": "fight", "result": result, "cargo_bp": bp, "bounty": bounty, "lost": lost}


func _check_settlement() -> void:
	var w := World.new()
	w.start("nagasaki", ["sloop"], 1)
	w.pirates = false
	w.fleet(1)["cargo"] = [{"good": "silver", "port": "nagasaki", "day": 0, "qty": 20, "cost": 2000, "sea_days": 0.0},
		{"good": "copper", "port": "nagasaki", "day": 0, "qty": 2, "cost": 300, "sea_days": 0.0}]
	var p := w.depart(1, "sakai", "japan", 9999999)
	t.check(p["ok"] and w.fleet(1)["voyage"]["encounter"].is_empty(), "pirates off (EconSim): no encounter stored")
	w.fleet(1)["voyage"]["encounter"] = _encounter("lost", 4000, 0, true)
	w.advance(float(w.fleet(1)["voyage"]["eta"]) - w.game_seconds + 0.01, false, "japan")
	var f := w.fleet(1)
	var e: Dictionary = w.inbox[-1]
	t.check(f["cargo"].size() == 2 and int(f["cargo"][0]["qty"]) == 12 and int(f["cargo"][0]["cost"]) == 1200
		and int(f["cargo"][1]["qty"]) == 2 and int(e["taken"]) == 8,
		"lost: 40 % of each lot, floored per lot (silver 20 -> 12, cost 20.00G -> 12.00G; copper 2 keeps 2)")
	t.check(str(f["port"]) != "sakai" and e["lost"] and e["combat"] == "lost" and w.gold_due == 0, "lost: put in at the nearest port, no gold")
	var w2 := World.new()
	w2.start("nagasaki", ["sloop"], 1)
	w2.depart(1, "sakai", "japan", 9999999)
	w2.fleet(1)["voyage"]["encounter"] = _encounter("won", 0, 7500, false)
	var snap := w2.to_dict()
	w2.advance(float(w2.fleet(1)["voyage"]["eta"]) - w2.game_seconds + 0.01, false, "japan")
	t.check(w2.gold_due == 7500 and w2.take_gold_due() == 7500 and w2.gold_due == 0 and str(w2.fleet(1)["port"]) == "sakai"
		and w2.inbox[-1]["combat"] == "won" and int(w2.inbox[-1]["bounty"]) == 7500, "won: 75.00G due once, arrival as planned")
	w2.advance(100.0, false, "japan")
	t.check(w2.gold_due == 0, "no second bounty later")
	var w3 := World.new()
	w3.from_dict(JSON.parse_string(JSON.stringify(snap)))
	t.check(World.validate(JSON.parse_string(JSON.stringify(snap))) == "" and w3.fleet(1)["voyage"]["encounter"]["result"] == "won"
		and typeof(w3.fleet(1)["voyage"]["encounter"]["bounty"]) == TYPE_INT, "a saved encounter loads with integer amounts")


func _check_cost_and_closure() -> void:
	var w := World.new()
	w.start("nagasaki", ["sloop"], 1)
	w.fleet(1)["cargo"] = [{"good": "silver", "port": "nagasaki", "day": 0, "qty": 10000, "cost": 1000000000000000, "sea_days": 0.0}]
	var n := w._take_cargo(w.fleet(1), 9999)
	var lot: Dictionary = w.fleet(1)["cargo"][0]
	t.check(n == 9999 and int(lot["qty"]) == 1 and int(lot["cost"]) == 100000000000, "huge lot: cost shrinks without overflow (1 unit keeps 1/10000)")
	t.check(w._take_cargo(w.fleet(1), 10000) == 1 and w.fleet(1)["cargo"].is_empty(), "10000 bp takes the last unit; the empty lot goes")
	# a fleet driven to a closed port that reopens in the same span: arrival, then docked, once each
	var c := World.new()
	c.start("nagasaki", ["sloop"], 1)
	c.pirates = false
	c.depart(1, "sakai", "japan", 9999999)
	var v: Dictionary = c.fleet(1)["voyage"]
	v["encounter"] = _encounter("lost", 4000, 0, true)
	var port := c._nearest_enterable("sakai", "japan", ["sloop"])
	c.closures.append({"port": port, "start": 0.0, "end": float(v["eta"]) + 5.0})
	c.advance(float(v["eta"]) - c.game_seconds + 20.0, true, "japan")
	var kinds: Array = []
	for e in c.inbox:
		kinds.append(str(e["kind"]))
	t.check(kinds == ["arrival", "docked"] and c.fleet(1)["state"] == "docked" and str(c.fleet(1)["port"]) == port,
		"driven to a closed port that reopens in one span: arrival then docked (%s)" % [kinds])


## Through GameState: the bounty reaches the gold in the arrival's save; a failed save keeps neither.
func _check_gamestate() -> void:
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})
	SaveData.start_faction("japan", "nagasaki")
	SaveData.gold = 500000
	GameState.encounter_policy = "flee"
	var d := GameState.depart("hirado")
	var v: Dictionary = SaveData.world.fleet(1)["voyage"]
	t.check(d["ok"] and (v["encounter"].is_empty() or v["encounter"]["policy"] == "flee"), "the departure stores the chosen policy")
	GameState.encounter_policy = "fight"
	v["encounter"] = _encounter("won", 0, 5000, false)
	v["eta"] = SaveData.world.game_seconds + 0.5
	var g0 := SaveData.gold
	SaveData.fail_next_saves = 1
	GameState._process(1.0)
	t.check(SaveData.gold == g0 and SaveData.world.gold_due == 0 and str(SaveData.world.fleet(1)["state"]) == "sailing",
		"failed arrival save: no bounty, still at sea")
	SaveData.fail_next_saves = 0
	GameState._process(1.0)
	t.check(SaveData.gold == g0 + 5000 and SaveData.world.gold_due == 0 and str(SaveData.world.fleet(1)["state"]) == "docked",
		"arrival saved: 50.00G bounty added once")
	var txt := ReturnSummary._event_text(SaveData.world.inbox[-1])
	t.check(txt.contains("50.00G"), "the return summary names the bounty (%s)" % txt.replace("\n", " / "))
	GameState._process(1.0)
	t.check(SaveData.gold == g0 + 5000, "no second bounty on the next frame")
	SaveData.world.gold_due = 1234   # as in a restored save: gold won but not paid yet
	var g1 := SaveData.gold
	SaveData.fail_next_saves = 1
	GameState._process(0.1)
	t.check(SaveData.gold == g1 and SaveData.world.gold_due == 1234, "unpaid gold with a failed save: kept for the next try")
	GameState._process(0.1)
	t.check(SaveData.gold == g1 + 1234 and SaveData.world.gold_due == 0, "unpaid gold is paid in the next frame's save, without an arrival")


func _check_save() -> void:
	var w := World.new()
	w.start("nagasaki", ["sloop"], 1)
	w.depart(1, "sakai", "japan", 9999999)
	var base := w.to_dict()
	t.check(World.validate(base) == "", "a world with a stored encounter validates")
	var bad_cases := [{"result": "won"}, _encounter("eaten", 0, 0, false), _encounter("won", 0, -5, false),
		_encounter("lost", 10001, 0, true), {"met": true, "policy": "fight", "result": "won", "cargo_bp": 0, "bounty": 1.5, "lost": false}, {"met": true, "policy": "fight", "result": "lost",
		"cargo_bp": 4000, "bounty": 0, "lost": "yes"}, "x",
		{"met": false, "policy": "fight", "result": "none", "cargo_bp": 4000, "bounty": 1000000000, "lost": true},
		_encounter("paid", 1500, 0, false), _encounter("won", 0, 2000000, false), _encounter("won", 4000, 5000, false),
		{"met": true, "policy": "toll", "result": "won", "cargo_bp": 0, "bounty": 5000, "lost": false}, {"lost": true, "x": 1}]
	var passed: Array = []
	for c in bad_cases:
		var b: Dictionary = base.duplicate(true)
		b["fleets"][0]["voyage"]["encounter"] = c
		if World.validate(b) == "":
			passed.append(c)
	t.check(passed.is_empty(), "damaged encounters are refused %s" % [passed])
	var g := base.duplicate(true)
	g["gold_due"] = -1
	t.check(World.validate(g) == "bad gold_due", "negative gold due is refused")
	g.erase("gold_due")
	t.check(World.validate(g) == "", "a world saved before M3-4 (no gold_due) loads")
	var legacy: Dictionary = base.duplicate(true)
	legacy["fleets"][0]["voyage"]["encounter"] = {"lost": true}
	legacy = JSON.parse_string(JSON.stringify(legacy))
	var lw := World.new()
	lw.pirates = false
	t.check(World.validate(legacy) == "", "the M2 form {\"lost\": true} still loads")
	lw.from_dict(legacy)
	lw.advance(float(lw.fleet(1)["voyage"]["eta"]) - lw.game_seconds + 0.01, false, "japan")
	t.check(str(lw.fleet(1)["port"]) != "sakai" and lw.inbox[-1]["lost"] and lw.gold_due == 0, "... and is settled as before: the nearest port")
	var ib: Dictionary = base.duplicate(true)
	var bad_inbox: Array = []
	for e in [{"kind": "arrival", "t": 1.0, "taken": []}, {"kind": "arrival", "t": 1.0, "combat": "won", "bounty": {}},
			{"kind": "arrival", "t": 1.0, "combat": "eaten"}, {"kind": "arrival", "t": 1.0, "bounty": -1}]:
		ib["inbox"] = [e]
		if World.validate(ib) == "":
			bad_inbox.append(e)
	ib["inbox"] = [{"kind": "arrival", "t": 1.0, "port": "sakai"}]
	t.check(bad_inbox.is_empty() and World.validate(ib) == "", "inbox combat fields are checked when present %s" % [bad_inbox])
