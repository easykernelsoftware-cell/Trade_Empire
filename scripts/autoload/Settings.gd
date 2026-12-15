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
	# Economy (design.md §4.1, §5.1, §9.3). Premiums in basis points (1000 = 10 %). Wage / supplies in G per sea day.
	"economy": {"startGold": 1000, "premiumBp": 1000, "premiumMinBp": 200, "postCutBp": 300,
		"crewWagePerDay": 1.25, "suppliesPerDay": 2.5, "loadSlowdown": 0.10, "minVoyageSec": 10.0, "portFixedSec": 4.0},
	# Fleets (design.md §9.3, slice §11.1): fleets the player may own, ships per fleet, ships the shipyards sell.
	"fleet": {"maxFleets": 2, "maxShipsPerFleet": 5, "shipyard": ["sloop", "caravel", "junk"]},
	# Ship upgrades (design.md §9.2): levels per kind, price of level n = ship price * costPctPerLevel % * n,
	# effect per level as a fraction (hold +8 % is the design value; the others are slice assumptions).
	# Automatic combat (design.md §10.1, Combat.gd): weak pirates of the slice. Chance = min(maxChance, perDay * sea days).
	"combat": {"enabled": true, "perDay": 0.01, "maxChance": 0.25, "pirateFire": [2.0, 5.0], "pirateHull": [40.0, 100.0],
		"pirateSpeed": [5.5, 7.0], "damagePerGun": 3.0, "fleeSlope": 2.0, "caughtFire": 0.8, "tollBp": 1500,
		"lostCargoBp": 4000, "bountyG": [30, 120]},
	# Transport contracts (design.md §8.3, Contracts.gd): offers per port with a fleet docked, units,
	# fee = (base + perNm * nm) x contractPortMult when either end is a contract-only port for the faction (Joseon's Izuhara).
	"contract": {"offersPerPort": 2, "qty": 20, "feeBaseG": 20.0, "feePerNmG": 0.6, "contractPortMult": 2.4, "maxNm": 150.0},
	"upgrade": {"maxLevel": 5, "costPctPerLevel": 10, "effect": {"hull": 0.10, "sail": 0.03, "hold": 0.08, "cannon": 0.10}},
	# Game calendar (design.md §4.2-4.4): 1 game day = daySeconds real seconds; offline time counted up to offlineMaxHours.
	"clock": {"daySeconds": 4.0, "offlineMaxHours": 12.0},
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
