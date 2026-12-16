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
signal fleet_selected   # the player switched the fleet they control (UI only, nothing saved)
signal tutorial_changed   # SaveData.tutorial moved on (saved)

var selected_fleet := 0   # id of the fleet the player controls; 0 or a missing id = the first fleet
var _selected_epoch := -1   # SaveData.world_epoch `selected_fleet` was chosen in: a new game or a restore forgets it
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
	var now := _now()   # read once: a second boundary between two reads must not settle outside the save
	if w.offline_seconds(now) <= 0.0 and w.clock_unix > 0 and w.gold_due == 0 and not Contracts.missing(w):
		w.resume(now, SaveData.faction)   # clock set back or no time passed: nothing to settle, base handled
		_resume_pending = false
		return
	if not SaveData.commit(func() -> void:
			SaveData.world.resume(now, SaveData.faction)
			Contracts.refresh(SaveData.world, SaveData.faction)
			SaveData.gold += SaveData.world.take_gold_due()):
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
	if SaveData.commit(func() -> void:
			SaveData.world.tick(delta, _now(), SaveData.faction)
			SaveData.gold += SaveData.world.take_gold_due()):
		_pending_fail = false
		changed.emit()
		inbox_ready.emit()
	elif not _pending_fail:
		_pending_fail = true   # retried every frame (time does not move on until the arrival is saved)
		save_failed.emit()


func _event_due(w: World, delta: float) -> bool:
	if w.gold_due > 0:
		return true   # gold won at an arrival but not yet paid (e.g. a restored save): pay it in a save now
	var t_end := w.game_seconds + delta
	for f in w.fleets:
		if str(f["state"]) == "sailing" and float(f["voyage"].get("eta", INF)) <= t_end:
			return true
	for c in w.closures:
		if float(c["end"]) > w.game_seconds and float(c["end"]) <= t_end:
			return true
	return false


## The fleet the player is controlling (design.md §11.1 slice: up to two fleets): the selected one, else the first.
## The selection is not saved: a new launch starts on the first fleet.
func main_fleet() -> Dictionary:
	var f := world().fleet(selected_fleet) if _selected_epoch == SaveData.world_epoch else {}
	if not f.is_empty():
		return f
	return world().fleets[0] if not world().fleets.is_empty() else {}


func select_fleet(id: int) -> void:
	if world().fleet(id).is_empty() or (id == selected_fleet and _selected_epoch == SaveData.world_epoch):
		return
	selected_fleet = id
	_selected_epoch = SaveData.world_epoch
	fleet_selected.emit()


## The next fleet after the selected one (Fleet menu button), wrapping around.
func cycle_fleet() -> void:
	var ids: Array = world().fleets.map(func(f: Dictionary) -> int: return int(f["id"]))
	ids.sort()
	if ids.size() < 2:
		return
	var i := ids.find(int(main_fleet()["id"]))
	select_fleet(int(ids[(i + 1) % ids.size()]))


## Buys `ship_id` at `port_id` (Shipyard rules), saved like a trade; a new fleet becomes the selected one.
func buy_ship(ship_id: String, port_id: String) -> Dictionary:
	var prefer := int(main_fleet().get("id", 0))
	var preview := Shipyard.plan(world(), SaveData.faction, SaveData.gold, port_id, ship_id, prefer)
	if not preview["ok"]:
		return preview
	var res: Dictionary = {}
	var ok := SaveData.commit(func() -> void:
		res.merge(Shipyard.buy(SaveData.world, SaveData.faction, SaveData.gold, port_id, ship_id, prefer))
		if res["ok"]:
			SaveData.gold -= int(res["price"]))
	var out := _finish(res, ok)
	if out.get("ok", false):
		select_fleet(int(out["fleet"]))
	return out


## Upgrades ship `ship_index` of the selected fleet (design.md §9.2): one save, gold and level together.
func upgrade(ship_index: int, kind: String) -> Dictionary:
	var fid := int(main_fleet().get("id", 0))
	var preview := Upgrades.plan(world(), SaveData.gold, fid, ship_index, kind)
	if not preview["ok"]:
		return preview
	var res: Dictionary = {}
	var ok := SaveData.commit(func() -> void:
		res.merge(Upgrades.apply(SaveData.world, SaveData.gold, fid, ship_index, kind))
		if res["ok"]:
			SaveData.gold -= int(res["price"]))
	return _finish(res, ok)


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


## Accepts transport contract `id` with the selected fleet (design.md §8.3): one save.
func accept_contract(id: int) -> Dictionary:
	var fid := int(main_fleet().get("id", 0))
	var preview := Contracts.plan_accept(world(), fid, id, SaveData.faction)
	if not preview["ok"]:
		return preview
	var res: Dictionary = {}
	var ok := SaveData.commit(func() -> void: res.merge(Contracts.accept(SaveData.world, fid, id, SaveData.faction)))
	return _finish(res, ok)


var _tutorial_opened := ""   # the last port screen opened while the guide waits for it (not saved)


## First-session guide (Tutorial.gd): moves the step on from the game state; `opened` = a port screen just opened.
## A failed save leaves the step (it is tried again on the next change).
func tutorial_check(opened: String = "") -> void:
	if not active() or SaveData.tutorial == Tutorial.DONE:
		return
	if opened != "":
		_tutorial_opened = opened   # kept until the step it moves on is saved
	var n := Tutorial.next(SaveData.tutorial, world(), world().fleet(1), SaveData.faction, _tutorial_opened)
	if n != SaveData.tutorial:
		tutorial_set(n)


## Sets the step (LOOK -> OPEN_HOME after the camera moved, "Skip", "OK" on the goal): one save.
func tutorial_set(step: int) -> void:
	if not active() or step == SaveData.tutorial:
		return
	if SaveData.commit(func() -> void: SaveData.tutorial = step):
		_tutorial_opened = ""
		tutorial_changed.emit()
	else:
		save_failed.emit()


## What the selected fleet does if pirates meet it (Combat.POLICIES), chosen on the departure screen. Not saved.
var encounter_policy := "fight"


func depart(to_id: String) -> Dictionary:
	var plan := world().plan_departure(int(main_fleet().get("id", 0)), to_id, SaveData.faction, SaveData.gold)
	if not plan["ok"]:
		return plan
	var res: Dictionary = {}
	var ok := SaveData.commit(func() -> void:
		res.merge(SaveData.world.depart(int(main_fleet()["id"]), to_id, SaveData.faction, SaveData.gold, encounter_policy))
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
