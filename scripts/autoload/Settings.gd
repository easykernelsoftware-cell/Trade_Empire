extends Node
## Loads res://config/game_settings.json over code defaults. Missing keys fall back to defaults.
## Ported from Infinity Balls (load / merge / F5 reload); the defaults are Trade Empire's own.

const CONFIG_PATH := "res://config/game_settings.json"

const DEFAULTS := {
	# Globe camera (design.md §2.2-2.3). Distances are in globe radii (R = 1).
	"camera": {"minDist": 1.18, "maxDist": 4.0, "startDist": 3.0, "fov": 35.0,
		"inertiaDamping": 4.0, "dragThreshold": 10.0, "doubleTapMs": 300, "doubleTapZoom": 0.6,
		"zoomStep": 0.8, "wheelStep": 0.9, "focusTime": 0.8, "focusDist": 1.6},
	# Globe display texture (design.md §2.1): "4k" or "2k" land SDF, chosen by the M1 device comparison.
	"globe": {"sdf": "4k"},
	# Port markers (design.md §2.2). Screen distances in 1920x1080 logical units.
	"markers": {"tapRadius": 44.0, "fadeBand": 0.05},
	# 30 fps by default, 60 as an option (design.md §12.1).
	"display": {"fps": 30},
	"economy": {"startGold": 1000},
	# Interstitials: none for the first intervalSeconds of play, then again intervalSeconds after each ad.
	"ads": {"enabled": true, "intervalSeconds": 600},
	# IAP catalog (ShopService). Each product: {"id", "once", "gold", "entitlements": [...]}. Empty until Play products exist.
	"shop": {"products": []},
	"debug": {"overlay": false},
}

var data: Dictionary = {}


func _ready() -> void:
	load_settings()


func _input(event: InputEvent) -> void:
	if OS.is_debug_build() and event is InputEventKey and event.pressed and event.keycode == KEY_F5:
		load_settings()


func load_settings() -> void:
	data = DEFAULTS.duplicate(true)
	if FileAccess.file_exists(CONFIG_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if typeof(parsed) == TYPE_DICTIONARY:
			_merge(data, parsed, "")
		else:
			push_warning("Settings: JSON parse failed, using defaults")
	else:
		push_warning("Settings: %s not found, using defaults" % CONFIG_PATH)
	if not OS.is_debug_build():
		data["debug"] = DEFAULTS["debug"].duplicate(true)   # test tools never reach a release build
	Engine.max_fps = i("display", "fps")


func _merge(base: Dictionary, over: Dictionary, path: String) -> void:
	for k in over:
		var full := "%s/%s" % [path, k]
		if not base.has(k):
			push_warning("Settings: unknown key %s (kept)" % full)
			base[k] = over[k]
		elif typeof(base[k]) == TYPE_DICTIONARY and typeof(over[k]) == TYPE_DICTIONARY:
			_merge(base[k], over[k], full)
		else:
			base[k] = over[k]


func f(section: String, key: String) -> float:
	return float(data[section][key])


func i(section: String, key: String) -> int:
	return int(data[section][key])


func b(section: String, key: String) -> bool:
	return bool(data[section][key])
