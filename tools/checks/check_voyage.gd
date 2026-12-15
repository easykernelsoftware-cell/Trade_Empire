extends RefCounted
## M2-4: voyages, access, trading with cargo lots, settlement exactly once, return processing order, save commit
## (design.md §4.1, §4.3-4.4, §5.5, §7.3, §11.4 "a voyage settles once across restarts").

var t: Node


func run(tester: Node) -> void:
	t = tester
	_check_time_and_cost()
	_check_access()
	_check_trade()
	_check_exactly_once()
	_check_commit_failure()
	_check_order()
	_check_closure_and_encounter()
	_check_clock_tricks()
	_check_save_versions()
	SaveData.apply_dict({})


func _start(faction_id: String) -> void:
	SaveData.fail_next_saves = 0
	GameState._resume_pending = false
	SaveData.apply_dict({})
	SaveData.start_faction(faction_id, str(GameData.faction(faction_id)["start_port"]))


func _check_time_and_cost() -> void:
	t.check(is_equal_approx(Voyage.sail_seconds(300.0, 5.0), 4.0 + 0.55 * pow(300.0, 0.75) / 5.0) and Voyage.sail_seconds(10.0, 6.5) == 10.0,
		"sailing time formula with the 10 s floor")
	t.check(Voyage.fleet_speed(["sloop"], 0, "japan", "nagasaki", "hirado") == 6.5, "empty sloop: 6.5 kn")
	t.check(is_equal_approx(Voyage.fleet_speed(["sloop"], 40, "japan", "nagasaki", "hirado"), 6.5 * 0.9), "full hold: -10 %")
	t.check(is_equal_approx(Voyage.fleet_speed(["sloop"], 0, "joseon", "busan", "shanghai"), 6.5 * 1.1), "Joseon East Asia +10 %")
	t.check(is_equal_approx(Voyage.fleet_speed(["junk"], 0, "joseon", "busan", "shanghai"), 5.0 * 1.15 * 1.1), "junk +15 % and Joseon +10 % multiply")
	t.check(Voyage.fleet_speed(["sloop", "junk"], 0, "japan", "nagasaki", "hirado") == 5.0 * 1.15, "fleet speed = slowest ship")
	t.check(Voyage.cost_cents(["sloop"], 2.5) == 3125, "voyage cost: (8 crew x 1.25 G + 2.5 G supplies) x 2.5 days")
	_start("japan")
	var plan := SaveData.world.plan_departure(1, "sakai", "japan", SaveData.gold)
	var nm := GameData.routes.distance_nm("nagasaki", "sakai")
	t.check(plan["ok"] and is_equal_approx(plan["nm"], nm) and is_equal_approx(plan["seconds"], Voyage.sail_seconds(nm, 6.5))
		and is_equal_approx(plan["days"], plan["seconds"] / World.day_seconds()), "departure plan uses the baked distance (%.0f nm, %.1f s)" % [nm, plan["seconds"]])


func _check_access() -> void:
	t.check(AccessRules.entry_block("japan", "guangzhou", ["sloop"]) == "denied", "Ming ports refuse Japanese ships")
	t.check(AccessRules.entry_block("joseon", "nagasaki", ["sloop"]) == "permit_needed", "Joseon needs a licence for Japan")
	t.check(AccessRules.entry_block("joseon", "izuhara", ["sloop"]) == "" and not AccessRules.can_trade("joseon", "izuhara"),
		"Joseon may enter Izuhara but not trade freely (contract only)")
	t.check(AccessRules.entry_block("japan", "nagasaki", ["sloop"]) == "" and AccessRules.can_trade("japan", "nagasaki"), "Japan trades at Nagasaki")
	var w := World.new()
	w.start("izuhara", ["sloop"], 1)
	t.check(Trade.buy(w, 1, "copper", 1, "joseon", 1000000)["reason"] == "no_free_trade", "free trade refused at a contract port")
	_start("ming")
	t.check(SaveData.world.plan_departure(1, "nagasaki", "ming", SaveData.gold)["reason"] == "denied", "Ming cannot sail to Japan")


func _check_trade() -> void:
	_start("japan")
	var g0 := SaveData.gold
	var r := GameState.buy("copper", 10)
	var f := GameState.main_fleet()
	t.check(r["ok"] and SaveData.gold == g0 - int(r["total"]) and Trade.held(f, "copper") == 10, "buy: gold paid, 10 units in a lot")
	GameState.buy("copper", 5)
	t.check(f["cargo"].size() == 1 and int(f["cargo"][0]["qty"]) == 15, "same port, same day: one lot")
	var cost_all := int(f["cargo"][0]["cost"])
	var preview := Trade.sell(SaveData.world, 1, "copper", 4, "japan", false)
	t.check(int(f["cargo"][0]["qty"]) == 15 and preview["ok"], "sale preview changes nothing")
	var s := GameState.sell("copper", 4)
	t.check(int(s["total"]) > 0 and s["total"] == preview["total"] and int(f["cargo"][0]["qty"]) == 11 and int(s["cost"]) == cost_all * 4 / 15
		and int(f["cargo"][0]["cost"]) == cost_all - int(s["cost"]), "partial sale: lot cost split by units, no cent lost")
	t.check(s["profit"] < 0, "selling straight back loses money")
	t.check(not GameState.buy("silver", 41)["ok"] and GameState.buy("silver", 41)["reason"] == "no_space", "hold limit")
	var w := SaveData.world
	f["cargo"] = [{"good": "silver", "port": "nagasaki", "day": 0, "qty": 5, "cost": 40000, "sea_days": 1.0},
		{"good": "silver", "port": "nagasaki", "day": 1, "qty": 5, "cost": 40000, "sea_days": 0.0}]
	w.market.stocks["nagasaki"]["silver"] = Market.MAX_STOCK - 7.0
	var g1 := SaveData.gold
	var full := GameState.sell("silver", 10)
	t.check(not full["ok"] and full["reason"] == "market_full" and Trade.held(f, "silver") == 10 and SaveData.gold == g1
		and w.market.stock("nagasaki", "silver") == Market.MAX_STOCK - 7.0, "a sale refused on the second lot undoes the first")
	w.market.reset()
	f["cargo"] = []
	SaveData.gold = 100
	t.check(GameState.buy("copper", 5)["reason"] == "no_gold", "cannot buy without the gold")
	t.check(GameState.sell("lacquerware", 1)["reason"] == "not_held", "cannot sell what is not held")


func _check_exactly_once() -> void:
	_start("japan")
	GameState.buy("copper", 10)
	var d := GameState.depart("hirado")
	var gold_after := SaveData.gold
	t.check(d["ok"] and GameState.main_fleet()["state"] == "sailing", "departure: fleet at sea, cost paid (%d cents)" % int(d.get("cost", 0)))
	var before_arrival: Dictionary = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	SaveData.world.advance(float(d["seconds"]) + 1.0, false, "japan")
	var f := GameState.main_fleet()
	t.check(f["state"] == "docked" and f["port"] == "hirado" and SaveData.world.inbox.size() == 1
		and ("arr:%d" % int(d["voyage"])) in SaveData.world.ledger, "arrival settled once, id in the ledger")
	var after_arrival: Dictionary = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	for i in 3:   # "close and reopen" the saved state three times
		SaveData.apply_dict(after_arrival)
		SaveData.world.advance(500.0, true, "japan")
	t.check(SaveData.world.inbox.size() == 1 and SaveData.gold == gold_after and float(GameState.main_fleet()["cargo"][0]["sea_days"]) == float(d["days"]),
		"reopening a settled save never settles again")
	SaveData.apply_dict(before_arrival)   # killed before the arrival was saved: settles once from the older save
	SaveData.world.resume(SaveData.world.clock_unix + 300, "japan")
	t.check(SaveData.world.inbox.size() == 1 and GameState.main_fleet()["port"] == "hirado", "an unsaved arrival settles once from the last save")
	var forged := after_arrival.duplicate(true)
	forged["world"]["fleets"][0]["state"] = "sailing"
	forged["world"]["fleets"][0]["voyage"]["state"] = "sailing"
	forged["world"]["inbox"] = []
	t.check(SaveData.is_valid_save(forged), "forged sailing save still validates (the ledger is the guard)")
	SaveData.apply_dict(forged)
	SaveData.world.advance(500.0, false, "japan")
	t.check(SaveData.world.inbox.is_empty() and float(GameState.main_fleet()["cargo"][0]["sea_days"]) == float(d["days"]),
		"a voyage marked sailing but in the ledger is not settled again")
	SaveData.apply_dict(after_arrival)
	SaveData.world.inbox.append({"kind": "docked", "fleet": 1, "port": "hirado", "t": 1.0})   # arrived after the summary opened
	SaveData.fail_next_saves = 1
	t.check(not GameState.ack_inbox(1) and SaveData.world.inbox.size() == 2, "summary confirm whose save fails removes nothing")
	t.check(GameState.ack_inbox(1) and SaveData.world.inbox.size() == 1 and SaveData.world.inbox[0]["kind"] == "docked",
		"summary confirm removes exactly the entries it showed")


func _check_commit_failure() -> void:
	_start("japan")
	var before := JSON.stringify(SaveData.to_dict())
	SaveData.fail_next_saves = 1
	var r := GameState.buy("silver", 10)
	t.check(not r["ok"] and r["reason"] == "save_failed" and JSON.stringify(SaveData.to_dict()) == before, "failed save: trade rolled back (gold, stock, cargo)")
	SaveData.fail_next_saves = 1
	t.check(not GameState.depart("hirado")["ok"] and GameState.main_fleet()["state"] == "docked", "failed save: no departure")
	GameState.depart("hirado")
	SaveData.world.game_seconds = float(SaveData.world.fleet(1)["voyage"]["eta"]) - 0.5   # frames are capped at 1 s
	SaveData.fail_next_saves = 1
	GameState._process(1.0)
	t.check(SaveData.fail_next_saves == 0 and GameState.main_fleet()["state"] == "sailing" and SaveData.world.inbox.is_empty(),
		"failed save: arrival not applied, retried later")
	GameState._process(1.0)
	t.check(GameState.main_fleet()["state"] == "docked" and SaveData.world.inbox.size() == 1, "next tick settles it")
	_check_disk_files()
	_check_resume_retry()


func _check_resume_retry() -> void:
	_start("japan")
	var w := SaveData.world
	w.clock_unix = int(Time.get_unix_time_from_system()) - 3600
	var g := w.game_seconds
	SaveData.fail_next_saves = 1
	GameState.resume_now()
	t.check(SaveData.world.game_seconds == g and GameState._resume_pending, "resume whose save fails counts nothing and stays pending")
	GameState._process(0.016)
	t.check(not GameState._resume_pending and SaveData.world.game_seconds - g >= 3599.0, "next frame retries the resume: the hour is counted once")
	GameState._process(5.0)
	t.check(SaveData.world.game_seconds - g < 3600.0 + 1.0 + 2.0, "a long frame is capped (%.1f s)" % (SaveData.world.game_seconds - g))


## save() on real files (test paths): a write leaves exactly main + backup, no temp file a later launch could adopt.
func _check_disk_files() -> void:
	var paths := ["user://_check_commit.json", "user://_check_commit.json.tmp", "user://_check_commit.json.bak"]
	for p in paths:
		DirAccess.remove_absolute(p)
	var ok1 := SaveData._save_to(paths)
	var ok2 := SaveData._save_to(paths)
	t.check(ok1 and ok2 and FileAccess.file_exists(paths[0]) and FileAccess.file_exists(paths[2]) and not FileAccess.file_exists(paths[1]),
		"atomic save leaves main + backup and no temp file")
	var got: Variant = SaveData._read_save([paths[0], paths[2]])
	t.check(typeof(got) == TYPE_DICTIONARY and World.validate(got.get("world")) == "", "saved world reads back valid")
	var gold_a := SaveData.gold
	SaveData.gold += 777
	SaveData._inject_fail = "final_rename_no_cleanup"
	var failed := not SaveData._save_to(paths)
	SaveData._inject_fail = ""
	got = SaveData._read_save([paths[0], paths[2]])
	t.check(failed and FileAccess.file_exists(paths[1]) and typeof(got) == TYPE_DICTIONARY and int(got["gold"]) == gold_a,
		"last rename and cleanup fail: the next launch reads the previous save, never the temp file")
	SaveData.gold = gold_a
	for p in paths + [paths[0] + ".corrupt"]:
		DirAccess.remove_absolute(p)


## §4.3: same time -> closure end before arrivals, fleets by id.
func _check_order() -> void:
	var w := World.new()
	w.start("nagasaki", ["sloop"], 1)
	w.fleets.append({"id": 3, "ships": ["sloop"], "port": "nagasaki", "state": "docked", "cargo": [], "voyage": {}})
	w.fleets.append({"id": 2, "ships": ["sloop"], "port": "hakata", "state": "waiting", "cargo": [], "voyage": {}})
	w.next_id = 4
	w.closures = [{"port": "hakata", "start": 0.0, "end": 10.0}]
	for id in [3, 1]:
		w.fleet(id)["state"] = "sailing"
		w.fleet(id)["voyage"] = {"id": 10 + id, "from": "nagasaki", "to": "hirado", "depart": 0.0, "eta": 10.0, "seconds": 10.0,
			"days": 2.5, "nm": 80.0, "speed": 6.5, "cost": 0, "state": "sailing", "encounter": {}}
	w.next_id = 20
	w.advance(30.0, true, "japan")
	var order: Array = []
	for e in w.inbox:
		order.append("%s:%d" % [e["kind"], e["fleet"]])
	t.check(order == ["docked:2", "arrival:1", "arrival:3"], "same time: closure end, then fleets by id %s" % str(order))


func _check_closure_and_encounter() -> void:
	var w := World.new()
	w.start("nagasaki", ["sloop"], 1)
	w.depart(1, "hirado", "japan", 1 << 40)
	var eta := float(w.fleet(1)["voyage"]["eta"])
	w.closures = [{"port": "hirado", "start": 0.0, "end": eta + 40.0}]
	w.advance(eta + 5.0, true, "japan")
	t.check(w.fleet(1)["state"] == "waiting" and w.fleet(1)["port"] == "hirado", "offline arrival at a closed port: waiting at sea")
	t.check(Trade.buy(w, 1, "raw_silk", 1, "japan", 1 << 40)["reason"] == "not_docked", "no trading while waiting")
	w.advance(100.0, true, "japan")
	t.check(w.fleet(1)["state"] == "docked" and w.inbox[-1]["kind"] == "docked" and is_equal_approx(float(w.inbox[-1]["t"]), eta + 40.0),
		"closure ends offline: docked at that time")
	var w2 := World.new()
	w2.start("nagasaki", ["sloop"], 1)
	w2.depart(1, "sakai", "japan", 1 << 40)
	w2.fleet(1)["voyage"]["encounter"] = {"lost": true}
	w2.advance(9999.0, true, "japan")
	var p := str(w2.fleet(1)["port"])
	t.check(p != "sakai" and AccessRules.entry_block("japan", p, ["sloop"]) == "" and w2.inbox[0]["lost"], "lost encounter: nearest enterable port (%s)" % p)


func _check_clock_tricks() -> void:
	_start("japan")
	GameState.depart("sakai")
	var w := SaveData.world
	var base := w.clock_unix
	var g := w.game_seconds
	w.resume(base - 86400, "japan")
	t.check(w.game_seconds == g and w.fleet(1)["state"] == "sailing", "clock set back a day: nothing happens")
	w.resume(base + 7 * 86400, "japan")
	t.check(is_equal_approx(w.game_seconds - g, 12.0 * 3600.0) and w.fleet(1)["state"] == "docked", "clock forward a week: 12 h counted, voyage arrived once")
	var n := w.inbox.size()
	w.resume(base + 7 * 86400 + 60, "japan")
	t.check(w.inbox.size() == n, "repeated resume: nothing new")


func _check_save_versions() -> void:
	SaveData.apply_dict({"version": 1, "faction": "joseon", "start_port": "busan", "gold": 12345})
	var f := GameState.main_fleet()
	t.check(f.get("port") == "busan" and f.get("ships") == ["sloop"] and SaveData.gold == 12345, "version 1 save migrates: sloop at the start port")
	var d := SaveData.to_dict()
	t.check(int(d["version"]) == SaveData.SAVE_VERSION and SaveData.is_valid_save(d), "migrated save writes as the current version")
	var bad := d.duplicate(true)
	bad["world"]["fleets"][0]["port"] = "atlantis"
	t.check(not SaveData.is_valid_save(bad), "a world with an unknown port is invalid")
	bad = d.duplicate(true)
	bad["world"]["fleets"][0]["cargo"] = [{"good": "silver", "qty": -3, "cost": 0, "day": 0, "port": "busan", "sea_days": 0}]
	t.check(not SaveData.is_valid_save(bad), "a world with a negative cargo lot is invalid")
	bad = d.duplicate(true)
	bad["world"]["closures"] = [{"port": "busan", "start": 5.0}]
	t.check(not SaveData.is_valid_save(bad), "a closure without an end is invalid")
	bad = d.duplicate(true)
	var v := {"id": 3, "from": "busan", "to": "naha", "depart": 0.0, "eta": 10.0, "seconds": 10.0, "days": 2.5, "nm": 500.0,
		"speed": 6.5, "cost": 0, "state": "sailing", "encounter": {}}
	bad["world"]["next_id"] = 9
	bad["world"]["fleets"][0]["state"] = "sailing"
	bad["world"]["fleets"][0]["voyage"] = v
	bad["world"]["fleets"].append({"id": 2, "ships": ["sloop"], "port": "busan", "state": "sailing", "cargo": [], "voyage": v.duplicate()})
	t.check(not SaveData.is_valid_save(bad), "two fleets with the same voyage id are invalid")
	bad = d.duplicate(true)
	bad.erase("world")
	t.check(not SaveData.is_valid_save(bad), "a version 2 save without a world is invalid")
