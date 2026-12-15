extends Node
## The one save file (design.md §4.4). Atomic write (temp file -> swap, previous file kept as .bak) and the
## read-with-fallback order are ported from Infinity Balls; the fields are Trade Empire's own.
## Gold is stored in 0.01 G fixed-point units (design.md §5.2): 1,000 G = 100000.

signal saved   # a save() reached the disk (CloudSave schedules its backup from this)

const PATH := "user://save.json"
const TMP_PATH := PATH + ".tmp"
const BAK_PATH := PATH + ".bak"
const SAVE_VERSION := 1

var faction: String = ""   # "" = first launch: the faction panel is shown
var start_port: String = ""   # port_id the chosen faction starts at
var gold: int = 0   # 0.01 G units
var paid_gold: int = 0   # 0.01 G units of `gold` that came from purchases: survives new_game() (capped by what is left)
var generation: int = 0   # +1 on every new_game(): a reset save is a choice, not a fresh install (CloudSave must not undo it)
var level: int = 1
var play_seconds: float = 0.0   # total time in game, shown in the cloud conflict dialog
var last_saved_unix: int = 0
var camera: Dictionary = {}   # {"q": [x, y, z, w], "dist": float} globe orientation and zoom, restored on launch
var entitlements: Dictionary = {}   # "remove_ads" -> true (a cache: the store is the source of truth)
var purchased: Dictionary = {}   # one-time product id -> true
var granted_tokens: Dictionary = {}   # purchase token -> product id, so a replayed purchase is never granted twice
var ad_elapsed: float = 0.0   # seconds of play since the last interstitial (AdService)
var read_only: bool = false   # set by test tools: save() writes nothing
var _batch_depth: int = 0
var _batch_dirty: bool = false


func _ready() -> void:
	load_save()


func _process(delta: float) -> void:
	if faction != "":
		play_seconds += delta


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		if faction != "":
			save()


## Test tools: an empty in-memory profile that never touches the player's file.
func use_test_profile() -> void:
	read_only = true
	apply_dict({})


## The first file that holds a valid save (is_valid_save): the main file, then the swap-in temp file, then the last good backup.
## A corrupt main file is set aside (.corrupt) instead of being overwritten by the next save.
## `paths` = [main, temp, backup] (tests pass their own files).
func _read_save(paths: Array = [PATH, TMP_PATH, BAK_PATH]) -> Variant:
	var main_path: String = paths[0]
	for p in paths:
		if not FileAccess.file_exists(p):
			continue
		var parsed: Variant = _parse_file(p)
		if is_valid_save(parsed):
			if p != main_path:
				push_warning("SaveData: main save unreadable, recovered from %s" % p)
				if DirAccess.copy_absolute(p, main_path) != OK:
					push_warning("SaveData: cannot restore %s from %s" % [main_path, p])
			return parsed
		push_warning("SaveData: corrupt save %s, skipping" % p)
		if p == main_path:
			DirAccess.copy_absolute(main_path, main_path + ".corrupt")
	return null


func _parse_file(p: String) -> Variant:
	var parser := JSON.new()   # not JSON.parse_string: that prints an engine error for every damaged file
	if parser.parse(FileAccess.get_file_as_string(p)) != OK:
		return null
	return parser.data


## A save this build can load: a known version, and a faction / start port that exist in the game data (both empty =
## not started yet). Used for disk files and cloud payloads alike, so a damaged copy is never adopted over a good one.
func is_valid_save(d: Variant) -> bool:
	if typeof(d) != TYPE_DICTIONARY:
		return false
	var ver: Variant = d.get("version")
	if not _is_num(ver) or int(ver) < 1 or int(ver) > SAVE_VERSION:
		return false
	var f: Variant = d.get("faction", "")
	var sp: Variant = d.get("start_port", "")
	if typeof(f) != TYPE_STRING or typeof(sp) != TYPE_STRING:
		return false
	if f == "":
		return sp == ""
	return not GameData.faction(f).is_empty() and not GameData.port(sp).is_empty()


func load_save() -> void:
	var parsed: Variant = _read_save()
	apply_dict(parsed if typeof(parsed) == TYPE_DICTIONARY else {})


## Replaces every persisted field from a save dictionary (disk or cloud). Every value is type-checked first, so a
## damaged file cannot stop the script half-way and leave a half-applied save.
func apply_dict(d: Dictionary) -> void:
	faction = _str_of(d.get("faction"), "")
	start_port = _str_of(d.get("start_port"), "")
	gold = _int_of(d.get("gold"), Settings.i("economy", "startGold") * 100)
	paid_gold = maxi(0, _int_of(d.get("paid_gold"), 0))
	generation = maxi(0, _int_of(d.get("generation"), 0))
	level = maxi(1, _int_of(d.get("level"), 1))
	play_seconds = maxf(0.0, _float_of(d.get("play_seconds"), 0.0))
	last_saved_unix = _int_of(d.get("last_saved_unix"), 0)
	camera = _camera_of(d.get("camera"))
	entitlements = _flags_of(d.get("entitlements"))
	purchased = _flags_of(d.get("purchased"))
	granted_tokens = _dict_of(d.get("granted_tokens"))
	ad_elapsed = maxf(0.0, _float_of(d.get("ad_elapsed"), 0.0))


## Starts over: back to the faction panel. Purchases, their tokens and the bought gold still unspent stay (they were paid
## for); choose_faction adds that gold to the start money. Returns false (and changes nothing) when the reset could not
## be written.
func new_game() -> bool:
	var before := to_dict()
	var keep := {"version": SAVE_VERSION, "entitlements": entitlements, "purchased": purchased,
		"granted_tokens": granted_tokens, "ad_elapsed": ad_elapsed, "generation": generation + 1,
		"paid_gold": clampi(paid_gold, 0, maxi(0, gold)), "gold": clampi(paid_gold, 0, maxi(0, gold))}
	apply_dict(keep)
	if save():
		return true
	apply_dict(before)
	return false


## The faction choice of a new profile: start money plus the bought gold kept by new_game(). Returns false (and changes
## nothing) when it could not be written.
func start_faction(id: String, port_id: String) -> bool:
	var before := to_dict()
	faction = id
	start_port = port_id
	gold = Settings.i("economy", "startGold") * 100 + paid_gold
	if save():
		return true
	apply_dict(before)
	return false


func begin_batch() -> void:
	_batch_depth += 1


func end_batch() -> bool:
	_batch_depth = maxi(0, _batch_depth - 1)
	if _batch_depth > 0 or not _batch_dirty:
		return true
	_batch_dirty = false
	return save()


## Writes to a temp file first and swaps it in, so a kill mid-write can't truncate the only copy.
## Returns false when nothing was persisted. The previous file is kept as .bak.
func save() -> bool:
	if read_only:
		return true
	if _batch_depth > 0:
		_batch_dirty = true
		return true
	last_saved_unix = int(Time.get_unix_time_from_system())
	var file := FileAccess.open(TMP_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("SaveData: cannot write %s" % TMP_PATH)
		return false
	file.store_string(JSON.stringify(to_dict()))
	var ok := file.get_error() == OK
	file.close()
	if not ok:
		push_warning("SaveData: write failed (%s)" % TMP_PATH)
		return false
	if FileAccess.file_exists(PATH) and not is_valid_save(_parse_file(PATH)):
		DirAccess.remove_absolute(PATH)   # a damaged main file must not push the last good backup out
	if FileAccess.file_exists(PATH):
		if FileAccess.file_exists(BAK_PATH):
			DirAccess.remove_absolute(BAK_PATH)
		if DirAccess.rename_absolute(PATH, BAK_PATH) != OK:
			push_warning("SaveData: cannot back up %s; new data stays in %s" % [PATH, TMP_PATH])
			return false
	if DirAccess.rename_absolute(TMP_PATH, PATH) != OK:
		push_warning("SaveData: cannot replace %s; new data stays in %s" % [PATH, TMP_PATH])
		return false
	saved.emit()
	return true


## Everything save() persists (also the cloud backup payload).
func to_dict() -> Dictionary:
	return {"version": SAVE_VERSION, "faction": faction, "start_port": start_port, "gold": gold, "paid_gold": paid_gold, "generation": generation, "level": level,
		"play_seconds": play_seconds, "last_saved_unix": last_saved_unix, "camera": camera,
		"entitlements": entitlements, "purchased": purchased, "granted_tokens": granted_tokens, "ad_elapsed": ad_elapsed}


## True for a save that has never been played, reset or bought into: the only state a cloud restore may overwrite without asking.
func is_fresh() -> bool:
	return faction == "" and generation == 0 and granted_tokens.is_empty() and purchased.is_empty()


func has_entitlement(id: String) -> bool:
	return bool(entitlements.get(id, false))


func gold_whole() -> int:
	return int(floor(gold / 100.0))


func _camera_of(v: Variant) -> Dictionary:
	if typeof(v) != TYPE_DICTIONARY:
		return {}
	var q: Variant = v.get("q")
	if typeof(q) != TYPE_ARRAY or q.size() != 4:
		return {}
	for c in q:
		if not _is_num(c):
			return {}
	if not _is_num(v.get("dist")):
		return {}
	return {"q": [float(q[0]), float(q[1]), float(q[2]), float(q[3])], "dist": float(v["dist"])}


func _is_num(v: Variant) -> bool:
	return (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) and is_finite(float(v))


func _str_of(v: Variant, default: String) -> String:
	return v if typeof(v) == TYPE_STRING else default


func _int_of(v: Variant, default: int) -> int:
	return int(v) if _is_num(v) else default


func _float_of(v: Variant, default: float) -> float:
	return float(v) if _is_num(v) else default


func _dict_of(v: Variant) -> Dictionary:
	return v if typeof(v) == TYPE_DICTIONARY else {}


func _flags_of(v: Variant) -> Dictionary:
	var out := {}
	if typeof(v) == TYPE_DICTIONARY:
		for k in v:
			if typeof(k) == TYPE_STRING and v[k] == true:
				out[k] = true
	return out
