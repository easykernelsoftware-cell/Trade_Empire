extends RefCounted
## M2-5: port screen, return summary (design.md §4.3, §5.2). Builds the panels headless and presses their real buttons
## (pressed.emit); no pixels checked (Snap does that).

var t: Node


func run(tester: Node) -> void:
	t = tester
	_check_every_port()
	await _check_fits()
	_check_max_qty()
	_check_buttons()
	_check_unlock_button()
	_check_summary()
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})


func _start(fid: String) -> void:
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})
	SaveData.start_faction(fid, str(GameData.faction(fid)["start_port"]))


func _panel(port_id: String) -> PortPanel:
	var pp := PortPanel.new()
	t.add_child(pp)
	pp.open(port_id)
	return pp


static func find_button(n: Node, text: String) -> Button:
	if n is Button and (n as Button).text == text:
		return n
	for c in n.get_children():
		var b := find_button(c, text)
		if b != null:
			return b
	return null


## Docked port: a market (or the contract-only notice); any other port: a departure plan with Set sail or a reason.
func _check_every_port() -> void:
	var bad := []
	for fd in GameData.playable_factions():
		var fid := str(fd["id"])
		_start(fid)
		var home := str(fd["start_port"])
		for pd in GameData.ports:
			var pid := str(pd["port_id"])
			var pp := _panel(pid)
			var ok := false
			if pid == home:
				ok = pp._rows.size() == GameData.port(pid)["trades"].size()
			else:
				var plan := GameState.world().plan_departure(1, pid, fid, SaveData.gold)
				ok = (find_button(pp, pp.tr("Set sail")) != null) == bool(plan["ok"])
			if not ok:
				bad.append("%s@%s" % [fid, pid])
			pp.free()
	t.check(bad.is_empty(), "every faction x port: market rows at home, Set sail exactly when departure is possible %s" % [bad])
	var most := 0
	for pd in GameData.ports:
		most = maxi(most, pd["trades"].size())
	t.check(most <= PortPanel.MAX_GOODS, "no port trades more goods (%d) than the port screen fits (%d, checked with Snap)" % [most, PortPanel.MAX_GOODS])


## The tallest port screen (most goods, selling a held good: two preview lines) fits the 1080 px screen.
func _check_fits() -> void:
	_start("japan")
	var f := GameState.main_fleet()
	var busiest := ""
	for pd in GameData.ports:
		if busiest == "" or pd["trades"].size() > GameData.port(busiest)["trades"].size():
			busiest = str(pd["port_id"])
	f["port"] = busiest
	if not SaveData.world.port_unlocked(busiest):
		SaveData.world.unlocked_ports.append(busiest)
	SaveData.world.add_fleet(busiest, ["caravel"])   # two fleets (M3): the fleet buttons take their row too
	var gid := str(GameData.port(busiest)["trades"][0])
	f["cargo"] = [{"good": gid, "port": "nagasaki", "day": 0, "qty": 5, "cost": 500, "sea_days": 1.0}]
	var pp := _panel(busiest)
	pp._good = gid
	pp._side = Market.SELL
	pp._rebuild()
	pp.size = Vector2(1920, 1080)   # headless: no parent Control gives it the screen size
	for i in 3:
		await t.get_tree().process_frame   # containers lay out (wrapping labels need their width)
	var panel: Control = pp.get_child(0)
	var need := panel.get_combined_minimum_size().y
	var room := 1080.0 - panel.offset_top + panel.offset_bottom
	t.check(need > 400.0 and need <= room, "tallest port screen (%s, %d goods, sell preview, two fleets) needs %.0f px of %.0f" % [busiest,
		GameData.port(busiest)["trades"].size(), need, room])
	pp.free()


## The binary search finds the same largest affordable quantity as counting down one by one.
func _check_max_qty() -> void:
	_start("japan")
	var f := GameState.main_fleet()
	var w := GameState.world()
	var pp := _panel("nagasaki")
	var bad := 0
	for gold in [0, 999, 8_700, 50_000, 100_000, 1_000_000]:
		SaveData.gold = gold
		for g in GameData.port("nagasaki")["trades"]:
			pp._good = str(g)
			pp._side = Market.BUY
			var n := mini(Voyage.capacity(f["ships"]) - w.cargo_units(f), w.market.max_qty("nagasaki", pp._good, Market.BUY))
			while n > 0 and not Trade.buy(w, int(f["id"]), pp._good, n, SaveData.faction, SaveData.gold, false)["ok"]:
				n -= 1
			if pp._max_qty(f) != n:
				bad += 1
	t.check(bad == 0, "largest buyable quantity: binary search = linear count (%d differ)" % bad)
	pp._good = "silver"
	SaveData.gold = 100_000
	pp._rebuild()
	t.check(pp._slider != null and pp._slider.max_value == float(pp._max_qty(f)), "slider range = largest buyable quantity")
	pp.free()


## Confirm charges exactly the preview; an old build's button does nothing; a stale preview charges nothing.
func _check_buttons() -> void:
	_start("japan")
	var pp := _panel("nagasaki")
	pp._good = "silver"
	pp._side = Market.BUY
	pp._rebuild()
	pp._slider.value = 3
	var shown := pp._shown_total
	var g0 := SaveData.gold
	var old := find_button(pp, pp.tr("Confirm"))
	old.pressed.emit()
	t.check(shown > 0 and SaveData.gold == g0 - shown and Trade.held(GameState.main_fleet(), "silver") == 3,
		"Confirm button buys and charges exactly the preview total")
	var g1 := SaveData.gold
	old.pressed.emit()   # the panel rebuilt after the trade: this button belongs to the old build
	t.check(SaveData.gold == g1 and Trade.held(GameState.main_fleet(), "silver") == 3, "a second press on the old Confirm buys nothing")
	pp._shown_total += 1   # as if the price moved after the preview was drawn
	find_button(pp, pp.tr("Confirm")).pressed.emit()
	t.check(SaveData.gold == g1 and pp._message.text == pp.tr("Prices changed: check the new total"),
		"preview total differs from the real one: nothing charged, the new total shown")
	pp.free()
	pp = _panel("hirado")
	var sail := find_button(pp, pp.tr("Set sail"))
	sail.pressed.emit()
	var vid := int(GameState.main_fleet().get("voyage", {}).get("id", 0))
	t.check(GameState.main_fleet()["state"] == "sailing", "Set sail button departs")
	if is_instance_valid(pp):
		pp.free()
	sail = null
	t.check(int(GameState.main_fleet()["voyage"]["id"]) == vid, "one departure for one press")


func _check_unlock_button() -> void:
	_start("japan")
	SaveData.gold = World.port_unlock_cost("sakai") - 100
	var pp := _panel("sakai")
	var label := pp.tr("Unlock %s") % PortPanel.gold_text_exact(World.port_unlock_cost("sakai"))
	var unlock := find_button(pp, label)
	t.check(unlock != null and unlock.disabled, "locked port shows an unaffordable unlock button")
	SaveData.gold += 100
	pp._rebuild()
	unlock = find_button(pp, label)
	if unlock == null:
		pp.free()
		return
	unlock.pressed.emit()
	var dialog: ConfirmationDialog
	for child in pp.get_children():
		if child is ConfirmationDialog:
			dialog = child
	t.check(dialog != null and not SaveData.world.port_unlocked("sakai"), "unlock button opens confirmation without spending")
	if dialog != null:
		dialog.confirmed.emit()
	t.check(SaveData.world.port_unlocked("sakai") and find_button(pp, pp.tr("Set sail")) != null,
		"confirming unlock replaces the unlock button with departure")
	pp.free()


## A new game day refreshes the prices on screen in place (rows and preview) without GameState.changed.
func _check_day_change() -> void:
	_start("japan")
	var pp := _panel("nagasaki")
	pp._good = "silver"
	pp._rebuild()
	pp._slider.value = 5
	var w := GameState.world()
	var day0 := w.day()
	var row0: String = pp._rows["silver"].text
	var moved := false
	for i in 40:   # step whole days until the daily variation moves the silver price
		w.game_seconds += World.day_seconds()
		pp._process(0.0)
		if pp._rows["silver"].text != row0:
			moved = true
			break
	var q := Trade.buy(w, 1, "silver", 5, SaveData.faction, SaveData.gold, false)
	t.check(moved and w.day() > day0 and pp._shown_day == w.day() and pp._shown_total == int(q["total"]),
		"new game day: row and preview show that day's prices")
	pp.free()


## Selling the whole of an old lot: the next unit comes from a fresher lot and is priced as such.
func _check_next_unit_lots() -> void:
	_start("joseon")
	var f := GameState.main_fleet()
	f["cargo"] = [{"good": "rice", "port": "naha", "day": 0, "qty": 3, "cost": 300, "sea_days": 200.0},
		{"good": "rice", "port": "naha", "day": 5, "qty": 5, "cost": 500, "sea_days": 0.0}]
	var pp := _panel("busan")
	pp._good = "rice"
	pp._side = Market.SELL
	pp._rebuild()
	pp._slider.value = 3
	var w := GameState.world()
	var r3 := Trade.sell(w, 1, "rice", 3, "joseon", false)
	var r4 := Trade.sell(w, 1, "rice", 4, "joseon", false)
	var want := int(r4["total"]) - int(r3["total"])
	t.check(pp._next_unit(r3) == want and want > int(r3["next_sell"]), "next unit after an old lot is priced from the fresher lot")
	pp.free()


func _check_summary() -> void:
	_start("japan")
	GameState.depart("hirado")
	SaveData.world.advance(600.0, "japan")
	var s := ReturnSummary.new()
	t.add_child(s)
	t.check(s._item.get("kind") == "arrival" and SaveData.world.inbox.size() == 1, "summary shows the saved arrival")
	SaveData.world.inbox.append({"kind": "docked", "fleet": 1, "port": "hirado", "t": 1.0})   # came in while it was open
	var ok := find_button(s, s.tr("OK"))
	SaveData.fail_next_saves = 1
	ok.pressed.emit()
	t.check(is_instance_valid(s) and not s.is_queued_for_deletion() and SaveData.world.inbox.size() == 2, "summary stays when its save fails")
	ok.pressed.emit()
	ok.pressed.emit()   # double tap in one frame
	t.check(s.is_queued_for_deletion() and SaveData.world.inbox.size() == 1 and SaveData.world.inbox[0]["kind"] == "docked",
		"OK clears only what it showed, once, even pressed twice")
	var stale := ReturnSummary.new()
	t.add_child(stale)
	SaveData.apply_dict(SaveData.to_dict())
	find_button(stale, stale.tr("OK")).pressed.emit()
	t.check(stale.is_queued_for_deletion() and SaveData.world.inbox.size() == 1,
		"a notification from before the save was replaced cannot dismiss the new world's event")
