extends RefCounted
## B-1: basic-game entry and v4 -> v5 migration on the normal load and save paths.

const PATHS := ["user://_check_basic_save.json", "user://_check_basic_save.json.tmp", "user://_check_basic_save.json.bak"]


func run(t: Node) -> void:
	SaveData.start_faction("joseon", "busan")
	var w := SaveData.world
	t.check(w.unlocked_ports == ["busan", "izuhara"], "new game records both starting ports")
	w.unlocked_ports.append("nagasaki")
	t.check(w.plan_departure(1, "nagasaki", "joseon", 0)["ok"], "basic departure bypasses faction permits and fees")
	t.check(not GameState.auto_routes_open() and not GameState.accept_contract(1)["ok"]
		and not GameState.upgrade(0, "hold")["ok"] and not GameState.buy_ship("junk", "busan")["ok"],
		"basic game disables old routes, contracts, upgrades and shipyard actions")
	_check_v4(t)
	SaveData.apply_dict({})


func _check_v4(t: Node) -> void:
	var old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/checks/fixtures/save_v4_m5.json"))
	t.check(SaveData.is_valid_save(old), "M5 v4 fixture is accepted")
	SaveData.apply_dict(old)
	var w := SaveData.world
	var f := w.fleet(1)
	var v: Dictionary = f.get("voyage", {})
	t.check(SaveData.gold == int(old["gold"]) and w.cargo_units(f) == 25 and w.cargo_units(w.fleet(2)) == 7,
		"v4 gold and both fleets' cargo are carried forward")
	t.check(w.unlocked_ports == ["busan", "izuhara", "hirado"], "v4 unlocks starting ports and recorded visits")
	t.check(f.get("state") == "sailing" and v.get("to") == "izuhara"
		and is_equal_approx(float(v.get("eta", 0)) - w.game_seconds, 5.0),
		"v4 battle resumes the original voyage with the remaining sailing time")
	var old_fleet: Dictionary = old["world"]["fleets"][0].duplicate(true)
	old_fleet["state"] = "sailing"
	var expected_position := FleetOverlay.fleet_vec(old_fleet, float(old_fleet["voyage"]["battle_at"]))
	t.check(w.market.stock("busan", "rice") != 1.0,
		"v4 market stock is discarded")
	var snapshot := SaveData.to_dict()
	t.check(int(snapshot["version"]) == 5 and not snapshot["world"].has("market")
		and not f.has("auto_route") and not v.has("battle") and not v.has("encounter"),
		"v5 has no market, old route assignment or combat data")
	GameState.select_fleet(2)
	t.check(GameState.main_fleet().get("id") == 1, "legacy extra fleet is preserved but cannot be selected")
	_write_and_resume(t, expected_position)


func _write_and_resume(t: Node, position: Vector3) -> void:
	for path in PATHS:
		DirAccess.remove_absolute(path)
	var saved := SaveData._save_to(PATHS)
	var loaded: Variant = SaveData._read_save([PATHS[0]])
	for path in PATHS:
		DirAccess.remove_absolute(path)
	t.check(saved and loaded is Dictionary, "migrated v5 save writes to disk and loads")
	if not loaded is Dictionary:
		return
	SaveData.apply_dict(loaded)
	var w := SaveData.world
	t.check(w.unlocked_ports == ["busan", "izuhara", "hirado"]
		and FleetOverlay.fleet_vec(w.fleet(1), w.game_seconds).is_equal_approx(position),
		"v5 reload preserves unlocks and sailing position")
	var gold := SaveData.gold
	w.advance(6.0, SaveData.faction)
	w.advance(6.0, SaveData.faction)
	t.check(w.fleet(1)["port"] == "izuhara" and w.cargo_units(w.fleet(1)) == 25
		and SaveData.gold == gold and w.ledger.size() == 1 and w.inbox.size() == 1,
		"migrated voyage arrives once without bounty or cargo loss")
