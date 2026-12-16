extends Node
## Runs the saved World (SaveData.world) and is the one place game results are made: trading, departing, arrivals.
## Every result is one SaveData.commit(): compute -> save state + settlement ids in one file -> only then signal the
## UI (design.md §4.4). If the save fails nothing changes and the UI is told so.
##
## Time advances only with foreground frames. Saved inbox entries are shown after settlement.

signal changed   # gold, cargo, fleets or markets changed (after a successful save)
signal inbox_ready   # World.inbox has game notifications the player has not confirmed
signal save_failed
signal fleet_selected   # the player switched the fleet they control (UI only, nothing saved)
signal tutorial_changed   # SaveData.tutorial moved on (saved)

const MAX_FRAME_DELTA := 1.0

var selected_fleet := 0   # id of the fleet the player controls; 0 or a missing id = the first fleet
var _selected_epoch := -1   # SaveData.world_epoch when selected_fleet was chosen
var _pending_fail := false
var _restore_pending := false
var _foreground_epoch := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	CloudSave.restored.connect(restore_world)
	restore_world.call_deferred()


func active() -> bool:
	return SaveData.faction != ""


func world() -> World:
	return SaveData.world


## Cold start or cloud restore: initialize older saves without moving the game clock.
func restore_world() -> void:
	if not active():
		_restore_pending = false
	elif not SaveData.in_foreground():
		_restore_pending = true
	else:
		if (Contracts.missing(world()) or world().gold_due > 0 or float(world().progression["due"]) > 0.0) and not SaveData.commit(func() -> void:
				Contracts.refresh(world(), SaveData.faction)
				_apply_world_income()):
			if not _restore_pending:
				save_failed.emit()
			_restore_pending = true
			return
		_restore_pending = false
		battle_heading = NAN
		changed.emit()
		inbox_ready.emit()


func _process(delta: float) -> void:
	if not SaveData.in_foreground():
		return
	if _foreground_epoch != SaveData.foreground_epoch:
		_foreground_epoch = SaveData.foreground_epoch
		return   # the frame delta can include the time the application was suspended
	if not active():
		return
	if _restore_pending:
		restore_world()
		return
	delta = minf(delta, MAX_FRAME_DELTA)
	var w := world()
	if not _event_due(w, delta):
		w.advance(delta, SaveData.faction)
	elif SaveData.commit(func() -> void:
			world().advance(delta, SaveData.faction)
			_apply_world_income()):
		_pending_fail = false
		changed.emit()
		inbox_ready.emit()
	else:
		if not _pending_fail:
			_pending_fail = true   # time does not move on until the arrival is saved
			save_failed.emit()
		return
	_tick_auto_routes()
	_tick_battle(delta)


func _tick_auto_routes() -> void:
	var ids := AutoRoutes.ready_fleets(world())
	if ids.is_empty() or not auto_routes_open():
		return
	if SaveData.commit(func() -> void:
			for id in ids:
				SaveData.gold = AutoRoutes.visit(world(), id, SaveData.faction, SaveData.gold)
			_apply_world_income()):
		changed.emit()
		_auto_save_failed = false
	elif not _auto_save_failed:
		_auto_save_failed = true
		save_failed.emit()


var _auto_save_failed := false


func auto_routes_open() -> bool:
	return active() and world().first_round_trip and Release.unlocked("auto_routes", SaveData.level)


func configure_auto_route(id: int, spec: Dictionary, start: bool) -> Dictionary:
	if not auto_routes_open():
		return {"ok": false, "reason": "locked_route"}
	var fleet := world().fleet(id)
	var error := AutoRoutes.spec_error(spec)
	if error == "":
		error = AutoRoutes.access_error(fleet, spec, SaveData.faction)
	if error != "":
		return {"ok": false, "reason": error}
	if start and AutoRoutes.running(fleet):
		return {"ok": false, "reason": "route_running"}
	if start and (fleet["state"] != "docked" or fleet["port"] != spec["stops"][0]["port"]):
		return {"ok": false, "reason": "route_start"}
	var saved := SaveData.commit(func() -> void:
		fleet["auto_route"] = {"spec": spec.duplicate(true), "run": AutoRoutes.new_run() if start else {}})
	return _finish({"ok": true}, saved)


func stop_auto_route(id: int) -> Dictionary:
	var fleet := world().fleet(id)
	if not fleet.has("auto_route") or not AutoRoutes.running(fleet):
		return {"ok": true}
	var saved := SaveData.commit(func() -> void: fleet["auto_route"]["run"] = {})
	return _finish({"ok": true}, saved)


func _event_due(w: World, delta: float) -> bool:
	if w.gold_due > 0:
		return true   # gold won at an arrival but not yet paid (e.g. a restored save): pay it in a save now
	var t_end := w.game_seconds + delta
	for f in w.fleets:
		if f["state"] == "sailing" and minf(float(f["voyage"].get("eta", INF)), float(f["voyage"].get("battle_at", INF))) <= t_end:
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
	if AutoRoutes.running(main_fleet()):
		return {"ok": false, "reason": "route_running"}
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
	if AutoRoutes.running(main_fleet()):
		return {"ok": false, "reason": "route_running"}
	var preview := Trade.sell(world(), int(main_fleet().get("id", 0)), good_id, qty, SaveData.faction, false)
	if not preview["ok"]:
		return preview
	var res: Dictionary = {}
	var ok := SaveData.commit(func() -> void:
		res.merge(Trade.sell(SaveData.world, int(main_fleet()["id"]), good_id, qty, SaveData.faction))
		if res["ok"]:
			SaveData.gold += int(res["total"])
			Experience.sold(main_fleet(), res))
	return _finish(res, ok)


## Accepts transport contract `id` with the selected fleet (design.md §8.3): one save.
func accept_contract(id: int) -> Dictionary:
	if AutoRoutes.running(main_fleet()):
		return {"ok": false, "reason": "route_running"}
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
	if AutoRoutes.running(main_fleet()):
		return {"ok": false, "reason": "route_running"}
	var plan := world().plan_departure(int(main_fleet().get("id", 0)), to_id, SaveData.faction, SaveData.gold)
	if not plan["ok"]:
		return plan
	var res: Dictionary = {}
	var ok := SaveData.commit(func() -> void:
		res.merge(world().depart(int(main_fleet()["id"]), to_id, SaveData.faction, SaveData.gold, encounter_policy,
			Release.unlocked("realtime_combat", SaveData.level)))
		if res["ok"]:
			SaveData.gold -= int(res["cost"])
			_apply_world_income())
	return _finish(res, ok)


var battle_heading := NAN
var _battle_pending := false


func steer_battle(heading: float) -> void:
	if SaveData.in_foreground() and is_finite(heading):
		battle_heading = heading


func _tick_battle(delta: float) -> void:
	var f := world().engaged_fleet()
	if f.is_empty():
		battle_heading = NAN
		return
	var v: Dictionary = f["voyage"]
	var b: Dictionary = v["battle"].duplicate()
	var heading := battle_heading if is_finite(battle_heading) else float(b["angle"])
	var result := NavalBattle.step(b, f, v, minf(delta, 0.1), heading)
	if result == "":
		v["battle"] = b
		return
	var saved := SaveData.commit(func() -> void:
		v["battle"] = b
		world().finish_battle(int(f["id"]), result, SaveData.faction)
		_apply_world_income())
	if saved:
		_battle_pending = false
		battle_heading = NAN
		changed.emit()
		inbox_ready.emit()
	elif not _battle_pending:
		_battle_pending = true
		save_failed.emit()


func battle_action(action: String) -> Dictionary:
	var f := world().engaged_fleet()
	if f.is_empty() or not SaveData.in_foreground():
		return {"ok": false, "reason": "wrong_phase"}
	var v: Dictionary = f["voyage"]
	var draft := v.duplicate(true)
	var b: Dictionary = draft["battle"]
	var result: String
	if b["phase"] == "offer":
		if not action in Combat.POLICIES:
			return {"ok": false, "reason": "wrong_phase"}
		result = NavalBattle.choose(draft, action)
	else:
		result = NavalBattle.skill(b, draft, action)
	if result != "" and not result in ["paid", "fled", "captured", "won", "lost"]:
		return {"ok": false, "reason": result}
	var saved := SaveData.commit(func() -> void:
		v["battle"] = b
		if result != "":
			world().finish_battle(int(f["id"]), result, SaveData.faction)
			_apply_world_income())
	if saved and result != "":
		battle_heading = NAN
		inbox_ready.emit()
	return _finish({"ok": true}, saved)


func resolve_prize(id: int, register: bool, port: String, stage_name: String = Release.STAGE) -> Dictionary:
	var w := world()
	if not Release.unlocked("capture", SaveData.level, stage_name):
		return {"ok": false, "reason": "locked_capture"}
	if Shipyard.docked_fleets(w, port).is_empty():
		return {"ok": false, "reason": "no_fleet_here"}
	var prize := {}
	for candidate in w.prizes:
		if int(candidate["id"]) == id:
			prize = candidate
			break
	if prize.is_empty():
		return {"ok": false, "reason": "missing_prize"}
	var ship: String = prize["ship"]
	var price := Shipyard.price_cents(ship)
	var charge := -(price / 5)
	if register:
		if SaveData.level < NavalBattle.registration_level(ship):
			return {"ok": false, "reason": "locked_ship"}
		charge = price * 3 / 5
		if SaveData.gold < charge:
			return {"ok": false, "reason": "no_gold"}
		var plan := Shipyard.plan(w, SaveData.faction, price, port, ship, int(main_fleet().get("id", 0)), stage_name)
		if not plan["ok"]:
			return plan
	var saved := SaveData.commit(func() -> void:
		if register:
			Shipyard.buy(w, SaveData.faction, price, port, ship, int(main_fleet().get("id", 0)))
		SaveData.gold -= charge
		w.prizes.erase(prize))
	return _finish({"ok": true}, saved)


func repair_fleet(port: String) -> Dictionary:
	var f := main_fleet()
	var damage := 10000 - int(f.get("hull_bp", 10000))
	if damage == 0 or f.get("state") != "docked" or f.get("port") != port:
		return {"ok": false, "reason": "no_fleet_here"}
	var cost := NavalBattle.repair_cents(f)
	if SaveData.gold < cost:
		return {"ok": false, "reason": "no_gold"}
	var saved := SaveData.commit(func() -> void:
		f.erase("hull_bp")
		SaveData.gold -= cost)
	return _finish({"ok": true}, saved)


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


func _apply_world_income() -> void:
	SaveData.gold += world().take_gold_due()
	SaveData.xp += float(world().progression["due"])
	world().progression["due"] = 0.0
	while SaveData.level < Release.level_cap() and SaveData.xp >= Experience.needed(SaveData.level):
		SaveData.xp -= Experience.needed(SaveData.level)
		SaveData.level += 1
	if SaveData.level == Release.level_cap():
		SaveData.xp = 0.0


func buy_cartaz(stage_name: String = Release.STAGE) -> Dictionary:
	if not Release.unlocked("cartaz", SaveData.level, stage_name) or Cartaz.exempt(SaveData.faction):
		return {"ok": false, "reason": "locked_cartaz"}
	if main_fleet().get("state") != "docked":
		return {"ok": false, "reason": "not_docked"}
	if SaveData.gold < Cartaz.PRICE:
		return {"ok": false, "reason": "no_gold"}
	var saved := SaveData.commit(func() -> void:
		SaveData.gold -= Cartaz.PRICE
		world().cartaz_expires = world().game_seconds + Cartaz.DAYS * World.day_seconds())
	return _finish({"ok": true}, saved)


func _finish(res: Dictionary, saved: bool) -> Dictionary:
	if not saved:
		save_failed.emit()
		return {"ok": false, "reason": "save_failed", "total": 0}
	if res.get("ok", false):
		changed.emit()
	return res
