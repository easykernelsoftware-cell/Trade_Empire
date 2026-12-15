extends "res://scripts/cloud/CloudBackend.gd"
# In-memory cloud for tests and the editor. Answers synchronously; the flags force the failure cases.

var store: PackedByteArray = PackedByteArray()
var has_store: bool = false
var login_ok: bool = true
var load_fails: bool = false
var save_fails: bool = false
var save_count: int = 0
var load_count: int = 0


func start() -> void:
	is_signed_in = login_ok
	signed_in.emit(login_ok)


func sign_in(_interactive: bool) -> void:
	is_signed_in = login_ok
	signed_in.emit(login_ok)


func load_latest() -> void:
	load_count += 1
	if load_fails:
		loaded.emit(LoadStatus.ERROR, PackedByteArray(), {})
	elif has_store:
		loaded.emit(LoadStatus.OK, store, {})
	else:
		loaded.emit(LoadStatus.NOT_FOUND, PackedByteArray(), {})


func save(bytes: PackedByteArray, _progress: int, _description: String) -> void:
	save_count += 1
	if save_fails:
		saved.emit(false)
		return
	store = bytes
	has_store = true
	saved.emit(true)
