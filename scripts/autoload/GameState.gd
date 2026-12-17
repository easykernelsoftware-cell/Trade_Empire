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
		if not Release.BASIC_GAME and (Contracts.missing(world()) or world().gold_due > 0 or float(world().progression["due"]) > 0.0) and not SaveData.commit(func() -> void:
				Contracts.refresh(world(), SaveData.faction)
				_apply_world_income()):
			if not _restore_pending:
				save_failed.emit()
			_restore_pending = true
			return
		_restore_pending = false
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
	elif SaveData.commit(_advance_and_trade.bind(delta)):
		_pending_fail = false
		changed.emit()
		inbox_ready.emit()
	else:
		if not _pending_fail:
			_pending_fail = true   # time does not move on until the arrival is saved
			save_failed.emit()
		return
	_tick_auto_routes()


func _advance_and_trade(delta: float) -> void:
	world().advance(delta, SaveData.faction)
	_apply_world_income()
	_step_trade_if_ready()


func _step_trade_if_ready() -> void:
	if not Release.BASIC_GAME:
		return
	for fleet in world().fleets:
		if TradeLoop.ready(fleet, SaveData.gold):
			SaveData.gold = TradeLoop.step(world(), fleet, SaveData.faction, SaveData.gold)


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
	return not Release.BASIC_GAME and active() and world().first_round_trip and Release.unlocked("auto_routes", SaveData.level)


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
		return true   # pending arrival income (e.g. a restored save): pay it in a save now
	var t_end := w.game_seconds + delta
	for f in w.fleets:
		if Release.BASIC_GAME and TradeLoop.ready(f, SaveData.gold):
			return true
		if f["state"] == "sailing" and float(f["voyage"].get("eta", INF)) <= t_end:
			return true
	for c in w.closures:
		if not Release.BASIC_GAME and float(c["end"]) > w.game_seconds and float(c["end"]) <= t_end:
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
	if Release.BASIC_GAME and SaveData.start_port != "":
		port_id = SaveData.start_port   # basic game: bought anywhere, the new ship appears at the home port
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
	if Release.BASIC_GAME:
		return {"ok": false, "reason": "feature_locked"}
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
	if TradeLoop.running(main_fleet()):
		return {"ok": false, "reason": "trade_running"}
	if AutoRoutes.running(main_fleet()):
		return {"ok": false, "reason": "route_running"}
	var preview := Trade.buy(world(), int(main_fleet().get("id", 0)), good_id, qty, SaveData.faction, SaveData.gold, false)
	if not preview["ok"]:
		return preview
	var res: Dictionary = {}   # filled inside the commit (a lambda can mutate, not reassign, a captured local)
	var ok := SaveData.commit(func() -> void:
		res.merge(Trade.buy(SaveData.world, int(main_fleet()["id"]), good_id, qty, SaveData.faction, SaveData.gold))
		if res["ok"]:
			SaveData.gold -= int(res["total"])
			BasicGuide.reach(BasicGuide.SAIL))
	return _finish(res, ok)


func sell(good_id: String, qty: int) -> Dictionary:
	if TradeLoop.running(main_fleet()):
		return {"ok": false, "reason": "trade_running"}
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
			BasicGuide.record_sale(str(main_fleet()["port"]), good_id, res)
			if not Release.BASIC_GAME:
				Experience.sold(main_fleet(), res))
	return _finish(res, ok)


## Accepts transport contract `id` with the selected fleet (design.md §8.3): one save.
func accept_contract(id: int) -> Dictionary:
	if Release.BASIC_GAME:
		return {"ok": false, "reason": "feature_locked"}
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
	if Release.BASIC_GAME or not active() or SaveData.tutorial == Tutorial.DONE:
		return
	if opened != "":
		_tutorial_opened = opened   # kept until the step it moves on is saved
	var n := Tutorial.next(SaveData.tutorial, world(), world().fleet(1), SaveData.faction, _tutorial_opened)
	if n != SaveData.tutorial:
		tutorial_set(n)


## Sets the step (LOOK -> OPEN_HOME after the camera moved, "Skip", "OK" on the goal): one save.
func tutorial_set(step: int) -> void:
	if Release.BASIC_GAME or not active() or step == SaveData.tutorial:
		return
	if SaveData.commit(func() -> void: SaveData.tutorial = step):
		_tutorial_opened = ""
		tutorial_changed.emit()
	else:
		save_failed.emit()


func save_trade_draft(spec: Dictionary) -> Dictionary:
	spec = TradeLoop.normalize(spec)
	var fleet := main_fleet()
	var reason := _trade_setup_error(fleet, spec)
	if reason != "":
		return {"ok": false, "reason": reason}
	var saved := SaveData.commit(func() -> void:
		fleet["trade_loop"] = {"spec": spec.duplicate(true), "run": {}})
	return _finish({"ok": true}, saved)


func _trade_setup_error(fleet: Dictionary, spec: Dictionary) -> String:
	if not Release.BASIC_GAME or fleet.is_empty():
		return "missing_fleet"
	if TradeLoop.running(fleet):
		return "trade_running"
	return "" if TradeLoop.draft_valid(spec, world().unlocked_ports) else "trade_pick_ports"


func trade_start_error(spec: Dictionary) -> String:
	spec = TradeLoop.normalize(spec)
	var fleet := main_fleet()
	var reason := _trade_setup_error(fleet, spec)
	if reason != "":
		return reason
	reason = TradeLoop.spec_error(spec)
	if reason != "":
		return reason
	if fleet["state"] != "docked":
		return "not_docked"
	var home := TradeLoop.start_port(fleet["port"], spec)
	if fleet["port"] != home and not world().plan_departure(int(fleet["id"]), home, SaveData.faction, SaveData.gold)["ok"]:
		return "no_route"
	return ""


func start_trade(spec: Dictionary) -> Dictionary:
	spec = TradeLoop.normalize(spec)
	var reason := trade_start_error(spec)
	if reason != "":
		return {"ok": false, "reason": reason}
	var fleet := main_fleet()
	var home := TradeLoop.start_port(fleet["port"], spec)
	var saved := SaveData.commit(func() -> void:
		fleet["cargo"] = TradeLoop.kept_cargo(fleet, spec)
		fleet["trade_loop"] = {"spec": spec.duplicate(true), "run": TradeLoop.new_run(home)}
		BasicGuide.reach(BasicGuide.DONE)
		_step_trade_if_ready())
	return _finish({"ok": true}, saved)


func set_trade_finishing(finishing: bool) -> Dictionary:
	var fleet := main_fleet()
	if not TradeLoop.running(fleet):
		return {"ok": false, "reason": "locked_route"}
	var run := TradeLoop.run_state(fleet)
	if run["finishing"] == finishing:
		return {"ok": true}
	var saved := SaveData.commit(func() -> void:
		run["finishing"] = finishing
		_step_trade_if_ready())
	var result := _finish({"ok": true}, saved)
	if saved:
		inbox_ready.emit()
	return result


func guide_opened_port(port: String) -> void:
	if BasicGuide.step() == BasicGuide.OPEN and port == SaveData.start_port:
		_finish({"ok": true}, SaveData.commit(BasicGuide.reach.bind(BasicGuide.BUY)))


func guide_show_tip() -> bool:
	if BasicGuide.step() == BasicGuide.DONE or SaveData.basic_guide.get("tip_seen", false):
		return false
	return SaveData.commit(func() -> void: SaveData.basic_guide["tip_seen"] = true)


func guide_skip() -> void:
	if BasicGuide.step() != BasicGuide.DONE:
		_finish({"ok": true}, SaveData.commit(BasicGuide.reach.bind(BasicGuide.DONE)))


func guide_opened_trade() -> void:
	if BasicGuide.step() != BasicGuide.AUTO:
		return
	var fleet := main_fleet()
	var draft: Dictionary = TradeLoop.normalize(BasicGuide.prefill())
	var saved := SaveData.commit(func() -> void:
		var spec: Dictionary = fleet.get("trade_loop", {}).get("spec", {})
		if (spec.is_empty() or spec == TradeLoop.draft()) and TradeLoop.draft_valid(draft, world().unlocked_ports):
			fleet["trade_loop"] = {"spec": draft, "run": {}}
		BasicGuide.reach(BasicGuide.DONE))
	_finish({"ok": true}, saved)


func unlock_port(port_id: String) -> Dictionary:
	var cost := World.port_unlock_cost(port_id)
	if not active() or cost == 0:
		return {"ok": false, "reason": "inactive"}
	if world().port_unlocked(port_id):
		return {"ok": false, "reason": "already_unlocked"}
	if SaveData.gold < cost:
		return {"ok": false, "reason": "no_gold"}
	var saved := SaveData.commit(func() -> void:
		SaveData.gold -= cost
		world().unlocked_ports.append(port_id)
		BasicGuide.reach(BasicGuide.AUTO))
	return _finish({"ok": true, "total": cost}, saved)


func depart(to_id: String) -> Dictionary:
	if TradeLoop.running(main_fleet()):
		return {"ok": false, "reason": "trade_running"}
	if AutoRoutes.running(main_fleet()):
		return {"ok": false, "reason": "route_running"}
	var plan := world().plan_departure(int(main_fleet().get("id", 0)), to_id, SaveData.faction, SaveData.gold)
	if not plan["ok"]:
		return plan
	var res: Dictionary = {}
	var ok := SaveData.commit(func() -> void:
		res.merge(world().depart(int(main_fleet()["id"]), to_id, SaveData.faction, SaveData.gold))
		if res["ok"]:
			SaveData.gold -= int(res["cost"])
			BasicGuide.reach(BasicGuide.SELL)
			_apply_world_income())
	return _finish(res, ok)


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
	if Release.BASIC_GAME:
		return
	SaveData.xp += float(world().progression["due"])
	world().progression["due"] = 0.0
	while SaveData.level < Release.level_cap() and SaveData.xp >= Experience.needed(SaveData.level):
		SaveData.xp -= Experience.needed(SaveData.level)
		SaveData.level += 1
	if SaveData.level == Release.level_cap():
		SaveData.xp = 0.0


func _finish(res: Dictionary, saved: bool) -> Dictionary:
	if not saved:
		save_failed.emit()
		return {"ok": false, "reason": "save_failed", "total": 0}
	if res.get("ok", false):
		changed.emit()
	return res
