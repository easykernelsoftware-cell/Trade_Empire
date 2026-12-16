extends RefCounted
## M5-1: app lifecycle, autosaves and cold starts under the foreground-only clock.

const FIXTURE := "res://tools/checks/fixtures/save_v3_m4.json"
const PATHS := ["user://_check_foreground.json", "user://_check_foreground.json.tmp", "user://_check_foreground.json.bak"]


func run(t: Node) -> void:
	_check_fixture(t)
	_check_lifecycle(t)
	_check_autosave(t)
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})


func _check_fixture(t: Node) -> void:
	var old: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	var valid := SaveData.is_valid_save(old) and int(old["version"]) == 3
	t.check(valid, "unmodified M4 v3 fixture validates")
	if not valid:
		return
	SaveData.apply_dict(old)
	var saved_seconds := SaveData.world.game_seconds
	var saved_position := FleetOverlay.fleet_vec(SaveData.world.fleet(1), saved_seconds)
	var saved_eta := float(SaveData.world.fleet(1)["voyage"]["eta"])
	var saved_stock := SaveData.world.market.stocks.duplicate(true)
	var gold_before := SaveData.gold
	var fee := 0
	for offer in SaveData.world.contracts:
		if offer["state"] == "active":
			fee = int(offer["fee"])
	for offset in [0, -86400, 86400 * 30]:
		var copy: Dictionary = old.duplicate(true)
		copy["last_saved_unix"] = int(Time.get_unix_time_from_system()) + offset
		copy["world"]["clock_unix"] = copy["last_saved_unix"]
		SaveData.apply_dict(copy)
		GameState.restore_world()
		var w := SaveData.world
		var fleet := w.fleet(1)
		t.check(fleet["state"] == "sailing" and w.game_seconds == saved_seconds and w.market.stocks == saved_stock
			and float(fleet["voyage"]["eta"]) == saved_eta and FleetOverlay.fleet_vec(fleet, w.game_seconds) == saved_position
			and w.inbox.is_empty(), "cold start ignores wall-clock offset %d s and preserves position, ETA and stock" % offset)
	for i in int(ceil(saved_eta - saved_seconds)) - 1:
		GameState._process(1.0)
	t.check(SaveData.world.fleet(1)["state"] == "sailing", "M4 fleet still sailing before its saved ETA")
	GameState._process(1.0)
	t.check(fee > 0 and SaveData.gold == gold_before + fee and SaveData.world.fleet(1)["state"] == "docked"
		and SaveData.world.ledger.size() == 1 and SaveData.world.inbox.size() == 1, "M4 arrival pays its contract exactly once")
	for path in PATHS:
		DirAccess.remove_absolute(path)
	var written := SaveData._save_to(PATHS)
	var read_back: Variant = SaveData._read_save([PATHS[0], PATHS[2]])
	for path in PATHS:
		DirAccess.remove_absolute(path)
	t.check(written and read_back is Dictionary, "continued M4 save can be written and read again")
	if not read_back is Dictionary:
		return
	SaveData.apply_dict(read_back)
	GameState.restore_world()
	GameState._process(1.0)
	t.check(SaveData.gold == gold_before + fee and SaveData.world.inbox.size() == 1
		and SaveData.world.ledger.size() == 1, "reopening the written arrival does not settle it again")


func _check_lifecycle(t: Node) -> void:
	SaveData.start_faction("japan", "nagasaki")
	GameState.buy("silver", 1)
	GameState.depart("hirado")
	GameState._process(0.75)
	var before := JSON.stringify(SaveData.world.to_dict())
	var played := SaveData.play_seconds
	SaveData._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	SaveData._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_tick(3600.0)
	SaveData._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	_tick(3600.0)
	t.check(not SaveData.in_foreground() and before == JSON.stringify(SaveData.world.to_dict())
		and played == SaveData.play_seconds, "background and focus-in while suspended freeze the entire world")
	SaveData._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_tick(3600.0)
	t.check(SaveData.in_foreground() and before == JSON.stringify(SaveData.world.to_dict()), "first resume frame drops suspended delta")
	var seconds := SaveData.world.game_seconds
	_tick(5.0)
	t.check(SaveData.world.game_seconds == seconds + 1.0, "foreground frame advances by at most one second")
	SaveData._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_tick(120.0)
	t.check(SaveData.world.game_seconds == seconds + 1.0, "desktop focus loss alone freezes the clock")
	SaveData._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	_tick(120.0)
	_tick(0.25)
	t.check(SaveData.world.game_seconds == seconds + 1.25, "desktop focus return continues with the next foreground delta")


func _check_autosave(t: Node) -> void:
	SaveData.start_faction("japan", "nagasaki")
	SaveData.fail_next_saves = 2
	SaveData._process(9.5)
	t.check(SaveData.fail_next_saves == 2, "no periodic save before 10 foreground seconds")
	SaveData._process(0.5)
	SaveData._process(0.01)
	t.check(SaveData.fail_next_saves == 0, "10-second periodic save retries after a write failure")
	SaveData._process(0.01)
	SaveData.fail_next_saves = 1
	SaveData._process(1.0)
	t.check(SaveData.fail_next_saves == 1, "successful periodic save resets the timer")
	SaveData._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	t.check(SaveData.fail_next_saves == 0, "background transition attempts an immediate save")
	SaveData.fail_next_saves = 1
	SaveData._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	t.check(SaveData.fail_next_saves == 0, "suspension retries a failed focus-loss save")
	SaveData._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	SaveData._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_tick(10.0)
	SaveData.fail_next_saves = 1
	SaveData._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	t.check(SaveData.fail_next_saves == 0, "window close attempts an immediate save")


func _tick(delta: float) -> void:
	SaveData._process(delta)
	GameState._process(delta)
