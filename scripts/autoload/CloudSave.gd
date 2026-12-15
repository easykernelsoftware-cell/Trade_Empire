extends Node
# Cloud backup of the save (Google Play Games saved games behind a CloudBackend).
# Ported from Infinity Balls. Trade Empire changes: one scene (no rounds), progress = play time / gold / level / purchases,
# and the conflict dialog shows play time, gold, level and last save time side by side (design.md §4.4).
#
# Rules, in order of importance:
# 1. The local save is the truth; the cloud is a mirror. The game works the same when signed out, offline or on desktop.
# 2. Nothing is uploaded until the cloud has been read successfully once this session (state READY). A failed read is
#    ERROR, never "empty": it must not let a fresh install overwrite the player's cloud save.
# 3. A cloud save replaces the local one only without asking when the local save is fresh (never played or bought into).
#    When the cloud is ahead of / differs from a played local save, the player chooses (NEEDS_DECISION, a dialog).
# 4. A write is never verified by reading it back (the plugin can return the previous snapshot right after a save).
# 5. Unreadable or newer-version cloud data is never overwritten.

signal state_changed
signal restored   # a cloud save replaced the local progress

const Backend := preload("res://scripts/cloud/CloudBackend.gd")
const PlayBackend := preload("res://scripts/cloud/PlayCloudBackend.gd")
const STATE_PATH := "user://cloud_state.json"
const MAIN_SCENE := "res://scenes/Main.tscn"
const PAYLOAD_VERSION := 1
const DEBOUNCE_SEC := 30.0
const MIN_UPLOAD_GAP_MSEC := 60000
const RETRY_SEC := 90.0
const RESUME_RECHECK_MSEC := 600000
const VOLATILE_KEYS := ["ad_elapsed", "last_saved_unix", "camera"]   # change on every save, carry no progress: ignored when comparing
enum State { OFF, SIGNED_OUT, CHECKING, READY, NEEDS_DECISION, ERROR }
enum Cmp { SAME, LOCAL_AHEAD, CLOUD_AHEAD, MIXED }

var state: int = State.OFF
var last_backup_unix: int = 0
var backend: Backend
var _base_hash: String = ""   # hash of the data last known to be in the cloud (read or written)
var _synced_hash: String = ""   # hash of the cloud data this device last wrote or adopted (kept in STATE_PATH across launches)
var _own_hashes: Array = []   # the last OWN_HASHES_MAX of those, newest last: a read can return an older snapshot right after a save
const OWN_HASHES_MAX := 10
var _pending_hash: String = ""
var _uploading: bool = false
var _dirty: bool = false
var _last_upload_msec: int = -MIN_UPLOAD_GAP_MSEC
var _last_reconcile_msec: int = 0
var _timer: Timer
var _pending_cloud: Dictionary = {}
var _deferred_cloud: Dictionary = {}   # cloud save for a fresh local save that arrived mid-round: decided after the round
var _dialog: CanvasLayer
var _waiting_for_menu: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # the debounce timer must run while the game is paused
	_load_state()
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_upload)
	add_child(_timer)
	set_process(false)
	SaveData.saved.connect(_on_local_saved)
	var b: Object = PlayBackend.create()
	if b != null:
		use_backend.call_deferred(b)   # after every autoload (and the Play Games clients' parent) is ready


func use_backend(b: Backend) -> void:
	backend = b
	backend.signed_in.connect(_on_signed_in)
	backend.loaded.connect(_on_loaded)
	backend.saved.connect(_on_saved)
	_set_state(State.SIGNED_OUT)
	backend.start()


# ---- UI helpers (OptionsMenu) ----
func is_active() -> bool:
	return state != State.OFF


func status_text() -> String:
	match state:
		State.SIGNED_OUT:
			return tr("Not signed in")
		State.CHECKING:
			return tr("Checking...")
		State.NEEDS_DECISION:
			return tr("Choose which save to keep")
		State.ERROR:
			return tr("Cloud unavailable. Try again later.")
		State.READY:
			if last_backup_unix > 0:
				var local_unix := last_backup_unix + int(Time.get_time_zone_from_system()["bias"]) * 60
				return tr("Last backup: %s") % Time.get_datetime_string_from_unix_time(local_unix, true).substr(0, 16).replace("T", " ")
			return tr("Connected")
	return ""


func action_text() -> String:
	return tr("Sign in") if state == State.SIGNED_OUT else tr("Sync now")


func can_act() -> bool:
	return state != State.OFF and state != State.CHECKING


## The settings button: sign in when signed out, otherwise read the cloud again (which also backs up / asks as needed).
func act() -> void:
	if backend == null:
		return
	match state:
		State.SIGNED_OUT:
			backend.sign_in(true)
		State.NEEDS_DECISION:
			_show_dialog()
		State.READY, State.ERROR:
			reconcile()


# ---- reconcile ----
func reconcile() -> void:
	if backend == null or SaveData.read_only or not backend.is_signed_in:
		return
	_last_reconcile_msec = Time.get_ticks_msec()
	_set_state(State.CHECKING)
	backend.load_latest()


func _on_signed_in(ok: bool) -> void:
	if state == State.OFF:
		return
	if not ok:
		if state != State.READY:
			_set_state(State.SIGNED_OUT)
		return
	if state == State.SIGNED_OUT or state == State.ERROR:
		reconcile()


func _on_loaded(status: int, bytes: PackedByteArray, _meta: Dictionary) -> void:
	if state != State.CHECKING:
		return
	match status:
		Backend.LoadStatus.OK:
			_handle_cloud(bytes)
		Backend.LoadStatus.NOT_FOUND:
			_base_hash = ""
			_set_state(State.READY)
			_force_upload()
		_:
			_set_state(State.ERROR)


func _handle_cloud(bytes: PackedByteArray) -> void:
	var cloud := _decode(bytes)
	if cloud.is_empty():
		push_warning("CloudSave: cloud data unreadable or from a newer version; leaving it untouched")
		_set_state(State.ERROR)
		return
	_base_hash = _hash_data(cloud)
	_decide(cloud)


## What to do with a readable cloud save (`_base_hash` already holds its hash).
func _decide(cloud: Dictionary) -> void:
	var local := SaveData.to_dict()
	if _hash_data(local) == _base_hash:
		_mark_synced(_base_hash)
		_set_state(State.READY)
		return
	if SaveData.is_fresh():
		if _in_round():
			# A round started before the cloud answered: swapping the save under it would let the round's own writes
			# (picked-up items) overwrite the restored values. Decide again once the round is over; CHECKING uploads nothing.
			_deferred_cloud = cloud
			set_process(true)
			return
		_restore(cloud)
		return
	var c := _compare(local, cloud)
	# Same counters but different data (stock, open blocks, coins...): only this device's own older backup may be replaced unasked
	# (any recent one: the plugin can still return the snapshot from before this device's last upload).
	if c == Cmp.LOCAL_AHEAD or (c == Cmp.SAME and _base_hash != "" and _own_hashes.has(_base_hash)):
		_set_state(State.READY)
		_force_upload()
		return
	_pending_cloud = cloud
	_set_state(State.NEEDS_DECISION)
	_show_dialog()


## `carry` = this device's granted_tokens when its progress is being replaced: purchases made only here are re-granted
## onto the cloud save (paid goods must not vanish with the old progress), and that merged save is then backed up.
func _restore(cloud: Dictionary, carry: Dictionary = {}) -> void:
	var cloud_hash := _hash_data(cloud)   # before apply_dict: its migrations can change parts of `cloud` in place (shared references)
	SaveData.apply_dict(cloud)
	var carried := not carry.is_empty() and is_instance_valid(ShopService) and ShopService.carry_purchases(carry)
	var on_disk := SaveData.save()
	if not on_disk:
		push_warning("CloudSave: restored data could not be written to disk")
	_base_hash = cloud_hash if carried else _hash_data(SaveData.to_dict())
	if on_disk:   # otherwise the next launch loads the old save, which must not count as this cloud's own copy
		_mark_synced(cloud_hash)   # the cloud now holds a state this device adopted
	_set_state(State.READY)
	if carried:
		_force_upload()
	restored.emit()
	if is_instance_valid(ShopService):
		ShopService.restore()   # entitlements in a save are only a cache: re-check them against the store
	var scene := get_tree().current_scene if is_inside_tree() else null
	if scene != null and scene.scene_file_path == MAIN_SCENE:
		get_tree().reload_current_scene.call_deferred()   # the screen was built from the old values


# ---- upload ----
func _on_local_saved() -> void:
	if state != State.READY or SaveData.read_only or SaveData.is_fresh():
		return
	_dirty = true
	if _timer.is_stopped():
		_timer.start(DEBOUNCE_SEC)


func _force_upload() -> void:
	_last_upload_msec = -MIN_UPLOAD_GAP_MSEC
	_upload()


func _upload() -> void:
	if state != State.READY or _uploading or backend == null or not backend.is_signed_in or SaveData.read_only or SaveData.is_fresh():
		return
	var wait_msec := MIN_UPLOAD_GAP_MSEC - (Time.get_ticks_msec() - _last_upload_msec)
	if wait_msec > 0:
		_timer.start(wait_msec / 1000.0 + 1.0)
		return
	var data := SaveData.to_dict()
	var h := _hash_data(data)
	if h == _base_hash:
		_dirty = false
		return
	_uploading = true
	_pending_hash = h
	_dirty = false
	backend.save(_encode(data), int(data.get("play_seconds", 0)), "Trade Empire  Lv %d" % int(data.get("level", 1)))


func _on_saved(ok: bool) -> void:
	_uploading = false
	if ok:
		_base_hash = _pending_hash   # "ok" only means the phone cached it; the plugin syncs it to the account by itself
		last_backup_unix = int(Time.get_unix_time_from_system())
		_last_upload_msec = Time.get_ticks_msec()
		_remember(_pending_hash)
		_save_state()
		if _hash_data(SaveData.to_dict()) != _base_hash:
			_dirty = true
			_timer.start(DEBOUNCE_SEC)
	else:
		_dirty = true
		_timer.start(RETRY_SEC)
	state_changed.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		if _dirty and state == State.READY:
			_force_upload()   # the app may be killed in the background: push the pending backup now
	elif what == NOTIFICATION_APPLICATION_RESUMED and backend != null:
		if state == State.SIGNED_OUT:
			backend.sign_in(false)
		elif state == State.ERROR or (state == State.READY and Time.get_ticks_msec() - _last_reconcile_msec > RESUME_RECHECK_MSEC):
			reconcile()   # another device may have progressed meanwhile


# ---- data ----
func _encode(data: Dictionary) -> PackedByteArray:
	return JSON.stringify({"version": PAYLOAD_VERSION, "data": data}).to_utf8_buffer()


## The save dictionary inside a cloud payload, or {} when the bytes are not a payload this build understands.
func _decode(bytes: PackedByteArray) -> Dictionary:
	var parser := JSON.new()   # not JSON.parse_string: that prints an engine error for every unreadable payload
	if parser.parse(bytes.get_string_from_utf8()) != OK:
		return {}
	var v: Variant = parser.data
	if typeof(v) != TYPE_DICTIONARY:
		return {}
	var ver: Variant = v.get("version")
	var data: Variant = v.get("data")
	if (typeof(ver) != TYPE_FLOAT and typeof(ver) != TYPE_INT) or int(ver) > PAYLOAD_VERSION or typeof(data) != TYPE_DICTIONARY:
		return {}
	return data


## Hash of a save's progress: round-trips through JSON first (disk and cloud data come back as floats) and drops the volatile keys.
func _hash_data(data: Dictionary) -> String:
	var norm: Variant = JSON.parse_string(JSON.stringify(data))
	if typeof(norm) != TYPE_DICTIONARY:
		return ""
	for k in VOLATILE_KEYS:
		norm.erase(k)
	return JSON.stringify(norm, "", true).sha256_text()


## Counters that only ever grow with play, so "who is ahead" is decidable without clocks.
func _progress(d: Dictionary) -> Dictionary:
	return {
		"time": _num_of(d.get("play_seconds")),   # cloud data is not cleaned yet: int() of a null would stop the script
		"level": _num_of(d.get("level")),
		"tokens": _size_of(d.get("granted_tokens")),
	}


func _num_of(v: Variant) -> int:
	return int(v) if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT else 0


func _size_of(v: Variant) -> int:
	return (v as Dictionary).size() if typeof(v) == TYPE_DICTIONARY else 0


func _compare(local: Dictionary, cloud: Dictionary) -> int:
	var a := _progress(local)
	var b := _progress(cloud)
	var up := false
	var down := false
	for k in a:
		if a[k] > b[k]:
			up = true
		elif a[k] < b[k]:
			down = true
	if up and down:
		return Cmp.MIXED
	if up:
		return Cmp.LOCAL_AHEAD
	if down:
		return Cmp.CLOUD_AHEAD
	return Cmp.SAME


func _set_state(s: int) -> void:
	if OS.is_debug_build() and s != state:
		print("CloudSave: ", State.keys()[state], " -> ", State.keys()[s])
	state = s
	state_changed.emit()


func _load_state() -> void:
	if not FileAccess.file_exists(STATE_PATH):
		return
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(STATE_PATH))
	if typeof(v) != TYPE_DICTIONARY:
		return
	if typeof(v.get("last_backup")) == TYPE_FLOAT or typeof(v.get("last_backup")) == TYPE_INT:
		last_backup_unix = int(v["last_backup"])
	if typeof(v.get("synced_hashes")) == TYPE_ARRAY:
		for h in v["synced_hashes"]:
			if typeof(h) == TYPE_STRING and h != "":
				_remember(h)
	if typeof(v.get("synced_hash")) == TYPE_STRING and v["synced_hash"] != "":
		_remember(v["synced_hash"])   # files from before synced_hashes hold only this one; it is also the newest


func _save_state() -> void:
	var f := FileAccess.open(STATE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"last_backup": last_backup_unix, "synced_hash": _synced_hash, "synced_hashes": _own_hashes}))


## `h` becomes the newest hash this device wrote or adopted (not saved to STATE_PATH here).
func _remember(h: String) -> void:
	_synced_hash = h
	_own_hashes.erase(h)
	_own_hashes.append(h)
	while _own_hashes.size() > OWN_HASHES_MAX:
		_own_hashes.pop_front()


func _mark_synced(h: String) -> void:
	if h != _synced_hash:
		_remember(h)
		_save_state()


# ---- the "which save?" dialog ----
func _show_dialog() -> void:
	if _dialog != null:
		return
	_waiting_for_menu = true
	set_process(true)


## Trade Empire has no rounds: the globe screen is always a safe moment.
func _in_round() -> bool:
	return false


func _process(_delta: float) -> void:
	if not _deferred_cloud.is_empty():
		var cloud := _deferred_cloud
		_deferred_cloud = {}
		if state == State.CHECKING:
			_decide(cloud)
		return
	if not _waiting_for_menu:
		set_process(false)
		return
	var scene := get_tree().current_scene
	if scene != null and scene.scene_file_path == MAIN_SCENE:
		_waiting_for_menu = false
		set_process(false)
		_build_dialog()


static func _box(color: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(24)
	return sb


func _summary(d: Dictionary) -> String:
	var secs := _num_of(d.get("play_seconds"))
	var t := "%d:%02d" % [secs / 3600, (secs / 60) % 60]
	var g := str(_num_of(d.get("gold")) / 100)
	var saved_unix := _num_of(d.get("last_saved_unix"))
	var when := "-"
	if saved_unix > 0:
		var local_unix := saved_unix + int(Time.get_time_zone_from_system()["bias"]) * 60
		when = Time.get_datetime_string_from_unix_time(local_unix, true).substr(0, 16).replace("T", " ")
	return tr("Play time %s · Gold %s · Level %d · Saved %s") % [t, g, maxi(1, _num_of(d.get("level"))), when]


func _build_dialog() -> void:
	_dialog = CanvasLayer.new()
	_dialog.layer = 100
	add_child(_dialog)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dialog.add_child(dim)   # STOP by default: taps cannot reach the globe underneath
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dialog.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(Color("#F7EEDD"), 36))
	center.add_child(panel)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(900, 0)
	vb.add_theme_constant_override("separation", 20)
	panel.add_child(vb)
	vb.add_child(_dialog_label(tr("Cloud save found"), 44))
	vb.add_child(_dialog_label(tr("The cloud save differs from the one on this device."), 28))
	vb.add_child(_dialog_label("%s: %s" % [tr("Cloud"), _summary(_pending_cloud)], 26))
	vb.add_child(_dialog_label("%s: %s" % [tr("This device"), _summary(SaveData.to_dict())], 26))
	vb.add_child(_dialog_label(tr("Keeping this device replaces the cloud save."), 24))
	vb.add_child(_dialog_button(tr("Use cloud save"), _on_use_cloud))
	vb.add_child(_dialog_button(tr("Keep this device"), _on_keep_local))


func _dialog_label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color("#4A3B2A"))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(900, 0)
	return l


func _dialog_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 96)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 34)
	b.add_theme_color_override("font_color", Color.WHITE)
	for st in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(st, _box(Color("#2E6E72") if st != "pressed" else Color("#1E5458"), 28))
	b.pressed.connect(cb)
	return b


func _close_dialog() -> void:
	if _dialog != null:
		_dialog.queue_free()
		_dialog = null


func _on_use_cloud() -> void:
	_close_dialog()
	var cloud := _pending_cloud
	_pending_cloud = {}
	_restore(cloud, SaveData.granted_tokens.duplicate())


func _on_keep_local() -> void:
	_close_dialog()
	_pending_cloud = {}
	_set_state(State.READY)
	_force_upload()   # the player chose this device: the cloud save is replaced
