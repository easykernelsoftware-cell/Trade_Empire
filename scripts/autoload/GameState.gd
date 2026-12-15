extends Node
## Runs the saved World (SaveData.world) and is the one place game results are made: trading, departing, arrivals.
## Every result is one SaveData.commit(): compute -> save state + settlement ids in one file -> only then signal the
## UI (design.md §4.4). If the save fails nothing changes and the UI is told so.
##
## Time: the world ticks with the frame delta while the app is in front; on start and on return from the background
## resume() counts the offline time once (World). Arrivals inside a tick or a resume are settled and saved before the
## UI hears of them; the return summary reads World.inbox (kept in the save, so a kill before it was shown loses nothing).

signal changed   # gold, cargo, fleets or markets changed (after a successful save)
signal inbox_ready   # World.inbox has events the player has not seen (return summary)
signal save_failed

var _pending_fail := false
var _resume_pending := false   # a resume whose save failed: retried (same wall-clock base) before any normal tick
const MAX_FRAME_DELTA := 1.0   # a long frame (e.g. the first one after the OS resumes us) is never counted twice


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	CloudSave.restored.connect(resume_now)
	resume_now.call_deferred()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED:   # Android: the main loop was stopped; desktop keeps ticking
		resume_now()


func _now() -> int:
	return int(Time.get_unix_time_from_system())


func active() -> bool:
	return SaveData.faction != ""


func world() -> World:
	return SaveData.world


## Cold start, return from the background, cloud restore: count the offline time once and save the outcome.
func resume_now() -> void:
	if not active():
		return
	var w := world()
	if w.offline_seconds(_now()) <= 0.0 and w.clock_unix > 0:
		w.resume(_now(), SaveData.faction)   # clock set back or no time passed: nothing to settle, base handled
		_resume_pending = false
		return
	if not SaveData.commit(func() -> void: SaveData.world.resume(_now(), SaveData.faction)):
		if not _resume_pending:
			save_failed.emit()
		_resume_pending = true   # nothing counted and no tick moves the base until this succeeds
		return
	_resume_pending = false
	changed.emit()
	if not w.inbox.is_empty():
		inbox_ready.emit()


func _process(delta: float) -> void:
	if not active():
		return
	if _resume_pending:
		resume_now()
		return
	delta = minf(delta, MAX_FRAME_DELTA)
	var w := world()
	if not _event_due(w, delta):
		w.tick(delta, _now(), SaveData.faction)
		return
	if SaveData.commit(func() -> void: SaveData.world.tick(delta, _now(), SaveData.faction)):
		_pending_fail = false
		changed.emit()
		inbox_ready.emit()
	elif not _pending_fail:
		_pending_fail = true   # retried every frame (time does not move on until the arrival is saved)
		save_failed.emit()


func _event_due(w: World, delta: float) -> bool:
	var t_end := w.game_seconds + delta
	for f in w.fleets:
		if str(f["state"]) == "sailing" and float(f["voyage"].get("eta", INF)) <= t_end:
			return true
	for c in w.closures:
		if float(c["end"]) > w.game_seconds and float(c["end"]) <= t_end:
			return true
	return false


## Fleet the player controls in the slice (one fleet, design.md §11.1).
func main_fleet() -> Dictionary:
	return world().fleets[0] if not world().fleets.is_empty() else {}


func buy(good_id: String, qty: int) -> Dictionary:
	var preview := Trade.buy(world(), int(main_fleet().get("id", 0)), good_id, qty, SaveData.faction, SaveData.gold, false)
	if not preview["ok"]:
		return preview
	var res: Dictionary = {}   # filled inside the commit (a lambda can mutate, not reassign, a captured local)
	var ok := SaveData.commit(func() -> void:
		res.merge(Trade.buy(SaveData.world, int(main_fleet()["id"]), good_id, qty, SaveData.faction, SaveData.gold))
		if res["ok"]:
			SaveData.gold -= int(res["total"]))
	return _finish(res, ok)


func sell(good_id: String, qty: int) -> Dictionary:
	var preview := Trade.sell(world(), int(main_fleet().get("id", 0)), good_id, qty, SaveData.faction, false)
	if not preview["ok"]:
		return preview
	var res: Dictionary = {}
	var ok := SaveData.commit(func() -> void:
		res.merge(Trade.sell(SaveData.world, int(main_fleet()["id"]), good_id, qty, SaveData.faction))
		if res["ok"]:
			SaveData.gold += int(res["total"]))
	return _finish(res, ok)


func depart(to_id: String) -> Dictionary:
	var plan := world().plan_departure(int(main_fleet().get("id", 0)), to_id, SaveData.faction, SaveData.gold)
	if not plan["ok"]:
		return plan
	var res: Dictionary = {}
	var ok := SaveData.commit(func() -> void:
		res.merge(SaveData.world.depart(int(main_fleet()["id"]), to_id, SaveData.faction, SaveData.gold))
		if res["ok"]:
			SaveData.gold -= int(res["cost"]))
	return _finish(res, ok)


## The player confirmed the first `count` inbox entries (the ones the summary showed): remove exactly those, saved.
## False when the save failed (nothing removed: the summary stays up).
func ack_inbox(count: int) -> bool:
	if count <= 0:
		return true
	if not SaveData.commit(func() -> void:
			var inbox: Array = SaveData.world.inbox
			SaveData.world.inbox = inbox.slice(mini(count, inbox.size()))):
		save_failed.emit()
		return false
	return true


func _finish(res: Dictionary, saved: bool) -> Dictionary:
	if not saved:
		save_failed.emit()
		return {"ok": false, "reason": "save_failed", "total": 0}
	if res.get("ok", false):
		changed.emit()
	return res
