extends Node
## The one save file (design.md §4.4). Atomic write (temp file -> swap, previous file kept as .bak) and the
## read-with-fallback order are ported from Infinity Balls; the fields are Trade Empire's own.
## Gold is stored in 0.01 G fixed-point units (design.md §5.2): 1,000 G = 100000.

signal saved   # a save() reached the disk (CloudSave schedules its backup from this)

const PATH := "user://save.json"
const TMP_PATH := PATH + ".tmp"
const BAK_PATH := PATH + ".bak"
const SAVE_VERSION := 5
const START_SHIPS := ["sloop"]
const AUTO_SAVE_SECONDS := 10.0

var faction: String = ""   # "" = first launch: the faction panel is shown
var start_port: String = ""   # port_id the chosen faction starts at
var gold: int = 0   # 0.01 G units
var paid_gold: int = 0   # 0.01 G units of `gold` that came from purchases: survives new_game() (capped by what is left)
var generation: int = 0   # +1 on every new_game(): a reset save is a choice, not a fresh install (CloudSave must not undo it)
var level: int = 1
var xp := 0.0
var basic_guide: Dictionary = {}
var tutorial: int = -1   # first-session guide step (Tutorial.gd); -1 = done or skipped. A new faction choice starts it at 0
var play_seconds: float = 0.0   # total time in game, shown in the cloud conflict dialog
var last_saved_unix: int = 0
var camera: Dictionary = {}   # {"q": [x, y, z, w], "dist": float} globe orientation and zoom, restored on launch
var entitlements: Dictionary = {}   # "remove_ads" -> true (a cache: the store is the source of truth)
var purchased: Dictionary = {}   # one-time product id -> true
var granted_tokens: Dictionary = {}   # purchase token -> product id, so a replayed purchase is never granted twice
var ad_elapsed: float = 0.0   # seconds of play since the last interstitial (AdService)
var world := World.new()   # markets, fleets, voyages, settlement ledger (design.md §4.4): saved in the same file
var world_epoch: int = 0   # +1 whenever another world replaces this one (load, restore, new game); a rollback keeps it
var read_only: bool = false   # set by test tools: save() writes nothing
var fail_next_saves: int = 0   # test tools: the next n save() calls fail as if the disk refused the write
var _inject_fail: String = ""   # test tools: "final_rename" / "final_rename_no_cleanup" make _save_to fail at the last step
var _batch_depth: int = 0
var _batch_dirty: bool = false
var foreground_epoch := 0   # incremented on return so the first frame delta can be discarded
var _app_paused := false
var _app_focused := true
var _background_save_pending := false
var _auto_save_elapsed := 0.0
var _skip_save_frame := false


func _ready() -> void:
	if launched_as_tool():
		use_test_profile()   # BuildCheck, Snap, EconSim: never read (or repair) the player's save before they switch
		return
	load_save()


## A scene under tools/ was given on the command line (the headless checks and tools), as res://tools/x.tscn or as a
## plain path such as tools/x.tscn. The game itself is never started with a scene argument.
static func launched_as_tool() -> bool:
	for a in OS.get_cmdline_args():
		var p := a.replace("\\", "/").trim_prefix("res://").trim_prefix("./")
		if p.begins_with("tools/") or (p.ends_with(".tscn") and p.contains("/tools/")):
			return true
	return false


func _process(delta: float) -> void:
	if faction == "" or not in_foreground():
		return
	if _skip_save_frame:
		_skip_save_frame = false
		return
	play_seconds += delta
	_auto_save_elapsed += delta
	if _auto_save_elapsed >= AUTO_SAVE_SECONDS:
		save()


func in_foreground() -> bool:
	return _app_focused and not _app_paused


func _notification(what: int) -> void:
	var was_foreground := in_foreground()
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			_app_paused = true
		NOTIFICATION_APPLICATION_RESUMED:
			_app_paused = false
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			_app_focused = false
		NOTIFICATION_APPLICATION_FOCUS_IN:
			_app_focused = true
		NOTIFICATION_WM_CLOSE_REQUEST:
			if faction != "":
				save()
			return
		_:
			return
	if in_foreground() and not was_foreground:
		foreground_epoch += 1
		_skip_save_frame = true
	elif not in_foreground() and faction != "" and (was_foreground or _background_save_pending):
		_background_save_pending = not save()


## Test tools: an empty in-memory profile that never touches the player's file.
func use_test_profile() -> void:
	read_only = true
	apply_dict({})


## The first file that holds a valid save (is_valid_save): the main file, then the last good backup. The temp file is
## never adopted: it only ever holds a save whose write did not finish (the caller was told it failed, or never heard).
## A corrupt main file is set aside (.corrupt) instead of being overwritten by the next save.
## `paths` = [main, temp, backup] (tests pass their own files).
func _read_save(paths: Array = [PATH, BAK_PATH]) -> Variant:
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
	if not _is_num(d.get("xp", 0.0)) or float(d.get("xp", 0.0)) < 0.0:
		return false
	if not BasicGuide.valid(d.get("basic_guide", {})):
		return false
	var tut: Variant = d.get("tutorial", -1)
	if not _is_num(tut) or float(tut) != floorf(float(tut)) or float(tut) < -1.0 or float(tut) > float(Tutorial.GOAL):
		return false
	if f == "":
		return sp == ""
	if GameData.faction(f).is_empty() or GameData.port(sp).is_empty():
		return false
	if int(ver) >= 2:
		return World.validate(_loadable_world(d)) == ""
	return true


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
	level = Release.clamp_level(_int_of(d.get("level"), 1))   # the stage cap (design.md §10.2): never past it
	xp = maxf(0.0, _float_of(d.get("xp"), 0.0))
	basic_guide = _dict_of(d.get("basic_guide")).duplicate(true)
	tutorial = clampi(_int_of(d.get("tutorial"), -1), -1, Tutorial.GOAL)   # saves from before M3-6: no guide
	play_seconds = maxf(0.0, _float_of(d.get("play_seconds"), 0.0))
	last_saved_unix = _int_of(d.get("last_saved_unix"), 0)
	camera = _camera_of(d.get("camera"))
	entitlements = _flags_of(d.get("entitlements"))
	purchased = _flags_of(d.get("purchased"))
	granted_tokens = _dict_of(d.get("granted_tokens"))
	ad_elapsed = maxf(0.0, _float_of(d.get("ad_elapsed"), 0.0))
	world = World.new()
	world_epoch += 1
	if faction != "":
		var data := _loadable_world(d)
		if _int_of(d.get("version"), 1) >= 2 and World.validate(data) == "":
			world.from_dict(data)
			if _int_of(d.get("version"), 1) < 4 and tutorial == Tutorial.GOAL:
				world.first_round_trip = true
		else:   # version 1 (M1) save: the fleet starts at the start port with the start ship, markets at target
			world.start(start_port, START_SHIPS)
			world.unlocked_ports = _starting_ports(faction, start_port)


func _starting_ports(id: String, home_port: String) -> Array:
	var ports := [home_port]
	for port in GameData.faction(id).get("first_route", []):
		if port not in ports:
			ports.append(port)
	return ports


func _loadable_world(save_dict: Dictionary) -> Dictionary:
	var raw: Variant = save_dict.get("world")
	if not raw is Dictionary:
		return {}
	var data: Dictionary = raw.duplicate(true)
	data.erase("market")
	if _int_of(save_dict.get("version"), 1) == SAVE_VERSION:
		return data if data.get("unlocked_ports") is Array else {}
	_migrate_legacy_world(data, str(save_dict.get("faction", "")), str(save_dict.get("start_port", "")))
	return data


func _migrate_legacy_world(data: Dictionary, id: String, home_port: String) -> void:
	var unlocked := _starting_ports(id, home_port)
	var progress := _dict_of(data.get("progression"))
	for port in _dict_of(progress.get("visited")):
		if port not in unlocked:
			unlocked.append(port)
	var clock := _float_of(data.get("game_seconds"), 0.0)
	data["closures"] = []
	data["contracts"] = []
	data["inbox"] = _legacy_arrivals(data)
	data["gold_due"] = 0
	for fleet in World._arr(data.get("fleets")):
		if not fleet is Dictionary:
			continue
		var port: Variant = fleet.get("port")
		if port is String and port not in unlocked:
			unlocked.append(port)
		_migrate_legacy_fleet(fleet, clock)
	data["unlocked_ports"] = unlocked


func _legacy_arrivals(data: Dictionary) -> Array:
	var result: Array = []
	var fleets := World._arr(data.get("fleets"))
	if fleets.is_empty() or not fleets[0] is Dictionary:
		return result
	for item in World._arr(data.get("inbox")):
		if item is Dictionary and item.get("kind") == "arrival" and item.get("fleet") == fleets[0].get("id"):
			result.append({"kind": "arrival", "fleet": item["fleet"], "port": item.get("port", ""), "t": item.get("t")})
	return result


func _migrate_legacy_fleet(fleet: Dictionary, clock: float) -> void:
	fleet.erase("auto_route")
	for lot in World._arr(fleet.get("cargo")):
		if lot is Dictionary:
			lot.erase("contract")
	var voyage := _dict_of(fleet.get("voyage"))
	var delay := _float_of(voyage.get("battle_delay"), 0.0)
	if fleet.get("state") == "engaged":
		var paused := maxf(0.0, clock - _float_of(voyage.get("battle_at"), clock))
		voyage["eta"] = _float_of(voyage.get("eta"), clock) + paused
		delay += paused
		fleet["state"] = "sailing"
	elif fleet.get("state") == "waiting":
		fleet["state"] = "docked"
	if delay > 0.0:
		voyage["depart"] = _float_of(voyage.get("depart"), 0.0) + delay
	for key in ["battle", "battle_at", "battle_delay", "encounter", "opponent", "prize", "auto_route", "seed"]:
		voyage.erase(key)
	fleet.erase("hull_bp")


## Starts over: back to the faction panel. Purchases, their tokens and the bought gold still unspent stay (they were paid
## for); choose_faction adds that gold to the start money. Returns false (and changes nothing) when the reset could not
## be written.
func new_game() -> bool:
	var before := to_dict()
	var market_before := world.market.to_dict()
	var keep := {"version": SAVE_VERSION, "entitlements": entitlements, "purchased": purchased,
		"granted_tokens": granted_tokens, "ad_elapsed": ad_elapsed, "generation": generation + 1,
		"paid_gold": clampi(paid_gold, 0, maxi(0, gold)), "gold": clampi(paid_gold, 0, maxi(0, gold))}
	var epoch := world_epoch
	apply_dict(keep)
	if save():
		return true
	apply_dict(before)
	world.market.from_dict(market_before)
	world_epoch = epoch
	return false


## The faction choice of a new profile: start money plus the bought gold kept by new_game(). Returns false (and changes
## nothing) when it could not be written.
func start_faction(id: String, port_id: String) -> bool:
	var before := to_dict()
	var market_before := world.market.to_dict()
	faction = id
	start_port = port_id
	gold = Settings.i("economy", "startGold") * 100 + paid_gold
	tutorial = Tutorial.LOOK
	basic_guide = BasicGuide.fresh() if Release.BASIC_GAME else {}
	var epoch := world_epoch
	world = World.new()
	world_epoch += 1
	world.start(port_id, START_SHIPS)
	world.unlocked_ports = _starting_ports(id, port_id)
	if save():
		return true
	apply_dict(before)
	world.market.from_dict(market_before)
	world_epoch = epoch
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
## Returns false when nothing was persisted; then the disk holds exactly the previous save (a failed write never
## leaves a temp file that a later launch would adopt). The previous file is kept as .bak.
## Inside begin_batch() / end_batch() it only marks the save as pending: use commit() for game results.
func save() -> bool:
	if _batch_depth > 0:
		_batch_dirty = true
		return true
	if fail_next_saves > 0:
		fail_next_saves -= 1
		return false
	if read_only:
		_auto_save_elapsed = 0.0
		return true
	var previous_timestamp := last_saved_unix
	last_saved_unix = int(Time.get_unix_time_from_system())
	if not _save_to([PATH, TMP_PATH, BAK_PATH]):
		last_saved_unix = previous_timestamp
		return false
	_auto_save_elapsed = 0.0
	saved.emit()
	return true


## A game result (trade, departure, settlement): `change` edits the state, then everything is saved in one file.
## If the save fails, every field (gold, world, ...) goes back to what it was and false is returned; the caller
## shows nothing (design.md §4.4: compute -> save state + ids -> show). Never inside a batch.
func commit(change: Callable) -> bool:
	if _batch_depth > 0:
		push_error("SaveData.commit inside a batch")
		return false
	var before := to_dict()
	var market_before := world.market.to_dict()
	var epoch := world_epoch
	change.call()
	if save():
		return true
	apply_dict(before)
	world.market.from_dict(market_before)
	world_epoch = epoch   # the same world, rolled back: the fleet selection stays
	return false


## Writes to_dict() to paths = [main, temp, backup]: temp first, then main -> backup, temp -> main. On any failure
## the temp file is removed and the main file is the previous save again.
func _save_to(paths: Array) -> bool:
	var file := FileAccess.open(paths[1], FileAccess.WRITE)
	if file == null:
		push_warning("SaveData: cannot write %s" % paths[1])
		return false
	file.store_string(JSON.stringify(to_dict()))
	var ok := file.get_error() == OK
	file.close()
	if not ok:
		push_warning("SaveData: write failed (%s)" % paths[1])
		DirAccess.remove_absolute(paths[1])
		return false
	if FileAccess.file_exists(paths[0]) and not is_valid_save(_parse_file(paths[0])):
		DirAccess.remove_absolute(paths[0])   # a damaged main file must not push the last good backup out
	if FileAccess.file_exists(paths[0]):
		if FileAccess.file_exists(paths[2]):
			DirAccess.remove_absolute(paths[2])
		if DirAccess.rename_absolute(paths[0], paths[2]) != OK:
			push_warning("SaveData: cannot back up %s; keeping the previous save" % paths[0])
			DirAccess.remove_absolute(paths[1])
			return false
	var renamed := DirAccess.rename_absolute(paths[1], paths[0]) == OK if not _inject_fail.begins_with("final_rename") else false
	if not renamed:
		push_warning("SaveData: cannot replace %s; keeping the previous save" % paths[0])
		if _inject_fail != "final_rename_no_cleanup":
			if DirAccess.remove_absolute(paths[1]) != OK:
				push_warning("SaveData: cannot remove %s (it is never read back)" % paths[1])
			if not FileAccess.file_exists(paths[0]) and FileAccess.file_exists(paths[2]) and DirAccess.copy_absolute(paths[2], paths[0]) != OK:
				push_warning("SaveData: cannot restore %s from the backup (the backup is read instead)" % paths[0])
		return false
	return true


## Basic-game saves omit the old market stock field.
func _saved_world() -> Dictionary:
	var state := world.to_dict()
	state.erase("market")
	return state


## Everything save() persists (also the cloud backup payload).
func to_dict() -> Dictionary:
	return {"version": SAVE_VERSION, "faction": faction, "start_port": start_port, "gold": gold, "paid_gold": paid_gold, "generation": generation, "level": level, "xp": xp, "tutorial": tutorial, "basic_guide": basic_guide.duplicate(true),
		"play_seconds": play_seconds, "last_saved_unix": last_saved_unix, "camera": camera,
		"entitlements": entitlements, "purchased": purchased, "granted_tokens": granted_tokens, "ad_elapsed": ad_elapsed,
		"world": _saved_world()}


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
