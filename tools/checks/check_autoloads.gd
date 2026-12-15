extends RefCounted
## Stage 1: autoloads load, save round-trip, cloud payload, settings.


func run(t: Node) -> void:
	for n in ["Settings", "Loc", "SaveData", "ShopService", "GodotPlayGameServices", "CloudSave", "AdService", "Music", "Sfx"]:
		t.check(t.get_tree().root.has_node(n), "autoload " + n)
	t.check(is_equal_approx(Settings.f("camera", "minDist"), 1.18), "settings camera.minDist = 1.18")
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
	SaveData.apply_dict({})
