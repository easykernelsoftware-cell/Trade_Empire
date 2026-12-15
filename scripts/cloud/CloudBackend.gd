extends RefCounted
# Cloud storage interface. CloudSave talks only to this; PlayCloudBackend implements it with Google Play Games saved games,
# MockCloudBackend with a variable (tests). Every request ends in exactly one answer signal, even on failure or timeout,
# so CloudSave's state machine can never hang waiting for a backend.

enum LoadStatus { OK, NOT_FOUND, ERROR }   # NOT_FOUND = the cloud definitely holds no save; ERROR = unknown, never treat it as "empty"

signal signed_in(ok: bool)
signal loaded(status: int, bytes: PackedByteArray, meta: Dictionary)   # meta: {"progress": int, "modified": int (ms), "device": String}
signal saved(ok: bool)

var is_signed_in: bool = false


## Starts the backend and reports the sign-in state (silent sign-in only: it never opens a dialog the player did not ask for).
func start() -> void:
	pass


## interactive = the player asked to sign in (a dialog may open).
func sign_in(_interactive: bool) -> void:
	pass


## Reads the newest cloud save; answers with `loaded`.
func load_latest() -> void:
	loaded.emit(LoadStatus.ERROR, PackedByteArray(), {})


## Writes `bytes` as the cloud save; answers with `saved`. progress = a number that only grows with play (shown by Play Games).
func save(_bytes: PackedByteArray, _progress: int, _description: String) -> void:
	saved.emit(false)
