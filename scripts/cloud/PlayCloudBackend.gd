extends "res://scripts/cloud/CloudBackend.gd"
# Google Play Games saved games through the GodotPlayGameServices plugin. The plugin is looked up at run time, so the
# project still loads where it is not installed (desktop, or an Android build without it): create() then returns null.
#
# Plugin behaviour measured on a device (docs/plans/CLOUD_SPIKE_PLAN.md):
# - save_game answers ok=true as soon as the snapshot is cached on the phone (also offline): it is not a server confirmation.
# - load_game right after a save can return the snapshot from before it: callers must not read back to verify a write.
# - load_game answers null for "no such save"; whether other failures also give null is unknown, so a null is double-checked
#   against the snapshot list before it is called NOT_FOUND (an unreadable save must never look like an empty cloud).
# - there is no way to resolve a conflict from the app; a conflict is reported as a failed load / save.
# - callbacks carry no request id: the late answer of a timed-out request would look like the next request's answer. So each
#   timeout leaves an "owed" entry; a callback while an answer is owed is ambiguous (old or current?) and ends the running
#   request as a failure (the caller retries), keeping one answer owed with the SAME expiry. It never turns into a false
#   success. An owed answer that never comes expires STALE_MSEC after its timeout (retries do not push that back), so the
#   backend cannot stay deaf for good. An answer later than that can still be taken for a new request's (no request ids).

const SELF_PATH := "res://scripts/cloud/PlayCloudBackend.gd"
const ADDON := "res://addons/GodotPlayGameServices/scripts/"
const SLOT := "main_save"
const TIMEOUT_SEC := 20.0
const STALE_MSEC := 300000   # how long a timed-out request's answer is still expected; after that it counts as lost

var _gpgs: Node
var _sign: Node
var _snaps: Node
var _load_pending: bool = false
var _probing: bool = false   # a null load is being checked against the snapshot list
var _load_gen: int = 0
var _save_pending: bool = false
var _save_gen: int = 0
var _stale := {"load": [], "snaps": [], "save": []}   # kind -> expiry msec of each answer the plugin still owes a finished request


## Returns the backend, or null when this is not an Android build that has the plugin.
static func create() -> Object:
	if not OS.has_feature("android"):
		return null
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root.get_node_or_null("GodotPlayGameServices") == null:
		return null
	if load(ADDON + "snapshots/snapshots_client.gd") == null:
		return null
	return load(SELF_PATH).new()


func start() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	_gpgs = tree.root.get_node_or_null("GodotPlayGameServices")
	if _gpgs == null:
		signed_in.emit(false)
		return
	_gpgs.call("initialize")   # returns 1 on a second call, which is fine: what matters is that the plugin object exists
	if _gpgs.get("android_plugin") == null:
		signed_in.emit(false)
		return
	_sign = _make_client("sign_in/sign_in_client.gd", tree)
	_snaps = _make_client("snapshots/snapshots_client.gd", tree)
	await tree.process_frame   # the clients hook the Android plugin in their _ready()
	await tree.process_frame
	if _sign == null or _snaps == null:
		signed_in.emit(false)
		return
	_sign.connect("user_authenticated", _on_authenticated)
	_snaps.connect("game_loaded", _on_game_loaded)
	_snaps.connect("game_saved", _on_game_saved)
	_snaps.connect("snapshots_loaded", _on_snapshots)
	_snaps.connect("conflict_emitted", _on_conflict)
	_sign.call("is_authenticated")


func sign_in(interactive: bool) -> void:
	if _sign == null:
		signed_in.emit(false)
		return
	_sign.call("sign_in" if interactive else "is_authenticated")


func load_latest() -> void:
	if _snaps == null or not is_signed_in:
		loaded.emit(LoadStatus.ERROR, PackedByteArray(), {})
		return
	if _load_pending:
		return   # one read at a time: the running one answers
	_load_gen += 1
	_load_pending = true
	_probing = false
	_arm_timeout(true, _load_gen)
	_snaps.call("load_game", SLOT, false)


func save(bytes: PackedByteArray, progress: int, description: String) -> void:
	if _snaps == null or not is_signed_in or _save_pending:
		saved.emit(false)
		return
	_save_gen += 1
	_save_pending = true
	_arm_timeout(false, _save_gen)
	_snaps.call("save_game", SLOT, description, bytes, 0, progress)


# ---- plugin signals ----
func _on_authenticated(ok: bool) -> void:
	is_signed_in = ok
	signed_in.emit(ok)


func _on_game_loaded(snap: Variant) -> void:
	var owed := _take_stale("load")
	if not _load_pending or _probing:
		return
	if owed > 0:
		_owe("load", owed)
		_finish_load(LoadStatus.ERROR, PackedByteArray(), {})
		return
	if snap == null:
		_probing = true   # "not found", or a failure the plugin maps to null: ask the list before believing it
		_snaps.call("load_snapshots", true)
		return
	var meta := {}
	if snap.metadata != null:
		meta = {"progress": int(snap.metadata.progress_value), "modified": int(snap.metadata.last_modified_timestamp), "device": str(snap.metadata.device_name)}
	_finish_load(LoadStatus.OK, snap.content, meta)


func _on_snapshots(list: Array) -> void:
	var owed := _take_stale("snaps")
	if not _load_pending or not _probing:
		return
	if owed > 0:   # an old empty list must never read as NOT_FOUND
		_owe("snaps", owed)
		_finish_load(LoadStatus.ERROR, PackedByteArray(), {})
		return
	for m in list:
		if str(m.unique_name) == SLOT:
			_finish_load(LoadStatus.ERROR, PackedByteArray(), {})   # the save exists but could not be read
			return
	_finish_load(LoadStatus.NOT_FOUND, PackedByteArray(), {})


func _on_game_saved(ok: bool, _name: String, _desc: String) -> void:
	var owed := _take_stale("save")
	if not _save_pending:
		return
	_save_pending = false
	if owed > 0:
		_owe("save", owed)
		ok = false
	saved.emit(ok)


func _on_conflict(_conflict: Variant) -> void:
	# The app has no way to pick a side (plugin limitation), so a conflict is a failure the caller must not write through.
	# It does not say which request it belongs to: every request it ends still owes its answer (it may come later).
	if _load_pending:
		_owe("snaps" if _probing else "load")
		_finish_load(LoadStatus.ERROR, PackedByteArray(), {})
	if _save_pending:
		_owe("save")
		_save_pending = false
		saved.emit(false)


# ---- helpers ----
func _finish_load(status: int, bytes: PackedByteArray, meta: Dictionary) -> void:
	_load_pending = false
	_probing = false
	loaded.emit(status, bytes, meta)


func _arm_timeout(is_load: bool, gen: int) -> void:
	var t := (Engine.get_main_loop() as SceneTree).create_timer(TIMEOUT_SEC)
	t.timeout.connect(_on_timeout.bind(is_load, gen))


func _on_timeout(is_load: bool, gen: int) -> void:
	if is_load and _load_pending and gen == _load_gen:
		_owe("snaps" if _probing else "load")
		_finish_load(LoadStatus.ERROR, PackedByteArray(), {})
	elif not is_load and _save_pending and gen == _save_gen:
		_owe("save")
		_save_pending = false
		saved.emit(false)


## `until` = keep an earlier expiry (an answer still owed after an ambiguous callback); 0 = a new one from now.
func _owe(kind: String, until: int = 0) -> void:
	var q: Array = _stale[kind]
	q.append(until if until > 0 else Time.get_ticks_msec() + STALE_MSEC)
	q.sort()


## The expiry of one owed answer of this kind, used up (0 = none owed): the callback may be a finished request's late answer.
func _take_stale(kind: String) -> int:
	var now := Time.get_ticks_msec()
	var q: Array = (_stale[kind] as Array).filter(func(t: int) -> bool: return t > now)   # never came: stop waiting for it
	_stale[kind] = q
	if q.is_empty():
		return 0
	return int(q.pop_front())


func _make_client(rel: String, tree: SceneTree) -> Node:
	var script: Script = load(ADDON + rel)
	if script == null:
		return null
	var n: Node = script.new()
	tree.root.add_child.call_deferred(n)
	return n
