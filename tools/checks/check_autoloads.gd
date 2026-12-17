extends RefCounted
## Stage 1: autoloads load, save round-trip, cloud payload, settings.


func run(t: Node) -> void:
	t.check(SaveData.launched_as_tool() and SaveData.read_only, "a res://tools/ scene starts SaveData on the test profile (player save never read)")
	for n in ["Settings", "Loc", "SaveData", "ShopService", "GodotPlayGameServices", "CloudSave", "GameState", "AdService", "Music", "Sfx"]:
		t.check(t.get_tree().root.has_node(n), "autoload " + n)
	t.check(is_equal_approx(Settings.f("camera", "minDist"), 1.10), "settings camera.minDist = 1.10")
	t.check(Engine.max_fps == Settings.i("display", "fps"), "max fps from settings")
	# save dict round-trip
	SaveData.apply_dict({})
	t.check(SaveData.is_fresh(), "empty save is fresh")
	t.check(SaveData.gold == 100000, "start gold 1,000 G in 0.01 G units")
	SaveData.faction = "joseon"
	SaveData.start_port = "busan"
	SaveData.camera = {"q": [0.0, 0.0, 0.0, 1.0], "dist": 2.0}
	var d := SaveData.to_dict()
	var back: Dictionary = JSON.parse_string(JSON.stringify(d))
	SaveData.apply_dict(back)
	t.check(SaveData.faction == "joseon" and SaveData.start_port == "busan" and not SaveData.is_fresh(), "save round-trip keeps faction")
	t.check(is_equal_approx(float(SaveData.camera["dist"]), 2.0), "save round-trip keeps camera")
	SaveData.apply_dict({"gold": "bad", "camera": {"q": [1, 2], "dist": 1}, "level": null})
	t.check(SaveData.gold == 100000 and SaveData.camera.is_empty() and SaveData.level == 1, "damaged save values fall back")
	# cloud payload encode/decode
	var bytes: PackedByteArray = CloudSave._encode(SaveData.to_dict())
	t.check(CloudSave._decode(bytes).get("version") == float(SaveData.SAVE_VERSION), "cloud payload round-trip")
	t.check(CloudSave._decode("garbage".to_utf8_buffer()).is_empty(), "cloud payload rejects garbage")
	t.check(TranslationServer.get_translation_object("ko") != null, "Korean translation registered")
	_check_save_rules(t)
	_check_cloud_rules(t)
	_check_presets(t)
	SaveData.apply_dict({})


## Codex review fixes: validation, backup recovery, new game, bought gold.
func _check_save_rules(t: Node) -> void:
	t.check(not SaveData.is_valid_save({}), "save without version is invalid")
	t.check(SaveData.is_valid_save({"version": 1}), "unstarted save is valid")
	t.check(SaveData.is_valid_save({"version": 1, "faction": "joseon", "start_port": "busan"}), "known faction + port is valid")
	t.check(not SaveData.is_valid_save({"version": 1, "faction": "joseon", "start_port": "atlantis"}), "unknown start port is invalid")
	t.check(not SaveData.is_valid_save({"version": 1, "faction": "joseon"}), "faction without start port is invalid")
	t.check(not SaveData.is_valid_save({"version": 99}), "newer save version is invalid")
	# a damaged main file ({}) must not hide a good backup
	var paths := ["user://_check_save.json", "user://_check_save.json.tmp", "user://_check_save.json.bak"]
	for p in paths + ["user://_check_save.json.corrupt"]:
		DirAccess.remove_absolute(p)
	_write(paths[0], "{}")
	_write(paths[2], JSON.stringify({"version": 1, "faction": "ming", "start_port": GameData.faction("ming")["start_port"], "gold": 5}))
	var got: Variant = SaveData._read_save(paths)
	t.check(typeof(got) == TYPE_DICTIONARY and got.get("faction") == "ming", "corrupt main save -> recovered from .bak")
	t.check(SaveData.is_valid_save(SaveData._parse_file(paths[0])), "recovered backup copied over the main file")
	for p in paths + ["user://_check_save.json.corrupt"]:
		DirAccess.remove_absolute(p)
	# new game: a reset is not a fresh install; bought gold still unspent survives and is added to the start money
	SaveData.apply_dict({"version": 1, "faction": "joseon", "start_port": "busan", "gold": 900000, "paid_gold": 50000})
	t.check(SaveData.new_game(), "new game saves")
	t.check(SaveData.faction == "" and not SaveData.is_fresh() and SaveData.generation == 1, "after new game: no faction, not fresh, generation 1")
	t.check(SaveData.paid_gold == 50000, "new game keeps bought gold")
	t.check(SaveData.start_faction("ming", str(GameData.faction("ming")["start_port"])), "faction start saves")
	t.check(SaveData.gold == Settings.i("economy", "startGold") * 100 + 50000, "start money + kept bought gold")
	SaveData.apply_dict({"version": 1, "faction": "joseon", "start_port": "busan", "gold": 20000, "paid_gold": 50000})
	SaveData.new_game()
	t.check(SaveData.paid_gold == 20000, "kept bought gold is capped by what was left")
	SaveData.apply_dict({})


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


## Cloud: only this device's own copy is replaced unasked; a reset or another device's save asks.
func _check_cloud_rules(t: Node) -> void:
	var played := {"version": 1, "faction": "joseon", "start_port": "busan", "play_seconds": 9000.0, "level": 3}
	var other := {"version": 1, "faction": "japan", "start_port": str(GameData.faction("japan")["start_port"]), "play_seconds": 100.0, "level": 1}
	var saved_hashes: Array = CloudSave._own_hashes.duplicate()
	SaveData.apply_dict(played)
	CloudSave._own_hashes = []
	CloudSave._base_hash = CloudSave._hash_data(other)
	CloudSave._decide(other)
	t.check(CloudSave.state == CloudSave.State.NEEDS_DECISION, "local ahead of another device's cloud save -> ask (no overwrite)")
	CloudSave._pending_cloud = {}
	CloudSave._own_hashes = [CloudSave._base_hash]
	CloudSave._decide(other)
	t.check(CloudSave.state == CloudSave.State.READY, "cloud holds this device's own copy -> local replaces it")
	SaveData.apply_dict(played)
	SaveData.new_game()
	CloudSave._own_hashes = []
	CloudSave._base_hash = CloudSave._hash_data(played)
	CloudSave._decide(played)
	t.check(CloudSave.state == CloudSave.State.NEEDS_DECISION and SaveData.faction == "", "reset save is not auto-restored from the cloud")
	var bad := played.duplicate()
	bad["start_port"] = "atlantis"
	CloudSave._set_state(CloudSave.State.CHECKING)
	CloudSave._handle_cloud(CloudSave._encode(bad))
	t.check(CloudSave.state == CloudSave.State.ERROR and SaveData.faction == "", "invalid cloud save is never adopted")
	CloudSave._pending_cloud = {}
	CloudSave._waiting_for_menu = false
	CloudSave.set_process(false)
	CloudSave._own_hashes = saved_hashes
	CloudSave._base_hash = ""
	CloudSave._set_state(CloudSave.State.OFF)
	SaveData.apply_dict({})


## The debug APK preset must stay the store preset with only the export format changed.
func _check_presets(t: Node) -> void:
	var cfg := ConfigFile.new()
	t.check(cfg.load("res://export_presets.cfg") == OK, "export_presets.cfg loads")
	t.check(cfg.get_value("preset.0", "name") == "Android" and cfg.get_value("preset.1", "name") == "Android APK", "store (AAB) and debug APK presets exist")
	t.check(int(cfg.get_value("preset.0.options", "gradle_build/export_format")) == 1
		and int(cfg.get_value("preset.1.options", "gradle_build/export_format")) == 0, "AAB / APK export formats")
	var diff: Array = []
	for k in cfg.get_section_keys("preset.0.options"):
		if k != "gradle_build/export_format" and cfg.get_value("preset.0.options", k) != cfg.get_value("preset.1.options", k, null):
			diff.append(k)
	for k in cfg.get_section_keys("preset.0"):
		if not k in ["name", "export_path"] and cfg.get_value("preset.0", k) != cfg.get_value("preset.1", k, null):
			diff.append(k)
	t.check(diff.is_empty() and cfg.get_section_keys("preset.0.options").size() == cfg.get_section_keys("preset.1.options").size(),
		"APK preset matches the store preset %s" % ("" if diff.is_empty() else str(diff)))
