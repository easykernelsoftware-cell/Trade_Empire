extends RefCounted
## M3-1: shipyard and two fleets (design.md §9.1, §9.3, §11.1). Rules on a World, the GameState purchase (saved, rolled
## back when the save fails), the port screen's shipyard tab and fleet buttons, and the saved world with two fleets.

var t: Node


func run(tester: Node) -> void:
	t = tester
	_check_rules()
	_check_purchase()
	_check_save_load()
	await _check_panel()
	_check_fleet_ops()
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})
	GameState.selected_fleet = 0


func _start(fid: String, gold_g: int = 20000) -> void:
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})
	SaveData.start_faction(fid, str(GameData.faction(fid)["start_port"]))
	SaveData.gold = gold_g * 100
	GameState.selected_fleet = 0


func _check_rules() -> void:
	t.check(Shipyard.catalog() == ["sloop", "caravel", "junk"], "the slice shipyard sells sloop, caravel and junk")
	var w := World.new()
	w.start("nagasaki", ["sloop"], 1)
	var p := Shipyard.plan(w, "japan", 4500 * 100, "nagasaki", "caravel")
	t.check(p["ok"] and int(p["fleet"]) == 0 and int(p["price"]) == 450000, "first purchase: a new fleet, price from ships.json")
	t.check(Shipyard.plan(w, "japan", 4500 * 100 - 1, "nagasaki", "caravel")["reason"] == "no_gold", "one cent short: no_gold")
	t.check(Shipyard.plan(w, "japan", 999999, "hirado", "caravel")["reason"] == "no_fleet_here", "no fleet in that port: no_fleet_here")
	t.check(Shipyard.plan(w, "japan", 9999999, "nagasaki", "galleon")["reason"] == "not_for_sale", "a ship outside the slice: not_for_sale")
	var r := Shipyard.buy(w, "japan", 4500 * 100, "nagasaki", "caravel")
	t.check(r["ok"] and w.fleets.size() == 2 and w.fleet(int(r["fleet"]))["ships"] == ["caravel"] and int(r["fleet"]) == 2,
		"buy: fleet 2 with the caravel, docked in the same port")
	var j := Shipyard.plan(w, "japan", 9999999, "nagasaki", "junk", 2)
	t.check(j["ok"] and int(j["fleet"]) == 2, "two fleets: the next ship joins the preferred fleet docked here")
	t.check(int(Shipyard.plan(w, "japan", 9999999, "nagasaki", "junk")["fleet"]) == 1, "no preference: the lowest docked fleet")
	for i in 3:
		Shipyard.buy(w, "japan", 9999999, "nagasaki", "sloop", 2)
	t.check(w.fleet(2)["ships"].size() == 4, "ships join fleet 2")
	Shipyard.buy(w, "japan", 9999999, "nagasaki", "sloop", 2)
	for i in 4:
		Shipyard.buy(w, "japan", 9999999, "nagasaki", "sloop", 1)
	t.check(w.fleet(1)["ships"].size() == 5 and w.fleet(2)["ships"].size() == 5, "five ships per fleet")
	t.check(Shipyard.plan(w, "japan", 9999999, "nagasaki", "sloop")["reason"] == "fleet_full", "every fleet full: fleet_full")
	t.check(World.validate(w.to_dict()) == "", "a world with two full fleets validates")
	var bad := w.to_dict()
	bad["fleets"][1]["ships"].append("sloop")
	t.check(World.validate(bad) == "too many ships in a fleet", "six ships in a fleet: refused (%s)" % World.validate(bad))
	bad = w.to_dict()
	for k in range(3, World.MAX_FLEETS + 2):
		bad["fleets"].append({"id": k, "ships": ["sloop"], "port": "nagasaki", "state": "docked", "cargo": [], "voyage": {}})
	t.check(World.validate(bad) == "too many fleets", "%d fleets (one over the load limit): refused" % (World.MAX_FLEETS + 1))
	var w2 := World.new()
	w2.start("nagasaki", ["sloop"], 1)
	w2.depart(1, "hirado", "japan", 999999)
	t.check(Shipyard.plan(w2, "japan", 999999, "nagasaki", "caravel")["reason"] == "no_fleet_here", "the fleet left port: no_fleet_here")


func _check_purchase() -> void:
	_start("japan")
	var g0 := SaveData.gold
	var before := JSON.stringify(SaveData.to_dict())
	SaveData.fail_next_saves = 1
	var f := GameState.buy_ship("caravel", "nagasaki")
	t.check(not f["ok"] and f["reason"] == "save_failed" and JSON.stringify(SaveData.to_dict()) == before
		and int(GameState.main_fleet()["id"]) == 1, "failed save: no ship, no gold taken, selection unchanged")
	var r := GameState.buy_ship("caravel", "nagasaki")
	t.check(r["ok"] and SaveData.gold == g0 - 450000 and SaveData.world.fleets.size() == 2 and int(GameState.main_fleet()["id"]) == 2,
		"purchase saved: 4,500G paid, fleet 2 exists and is the selected fleet")
	var d := GameState.depart("hirado")
	t.check(d["ok"] and SaveData.world.fleet(2)["state"] == "sailing" and SaveData.world.fleet(1)["state"] == "docked",
		"the selected fleet sails, the other stays")
	GameState.select_fleet(1)
	var b := GameState.buy("silver", 3)
	t.check(b["ok"] and Trade.held(SaveData.world.fleet(1), "silver") == 3 and Trade.held(SaveData.world.fleet(2), "silver") == 0,
		"trading goes to the selected fleet")
	GameState.cycle_fleet()
	t.check(int(GameState.main_fleet()["id"]) == 2, "Fleet menu: the next fleet")
	GameState.cycle_fleet()
	t.check(int(GameState.main_fleet()["id"]) == 1, "... and back to the first")
	GameState.selected_fleet = 7
	t.check(int(GameState.main_fleet()["id"]) == 1, "a missing selection falls back to the first fleet")
	# a join purchase whose save fails: fleet 2 (selected) is away, the ship would join fleet 1
	GameState.select_fleet(2)
	var before_join := JSON.stringify(SaveData.to_dict())
	SaveData.fail_next_saves = 1
	var jf := GameState.buy_ship("junk", "nagasaki")
	t.check(not jf["ok"] and JSON.stringify(SaveData.to_dict()) == before_join and SaveData.world.fleet(1)["ships"] == ["sloop"]
		and int(GameState.main_fleet()["id"]) == 2, "failed join purchase: fleet 1 unchanged, no gold taken, fleet 2 still selected")
	var jok := GameState.buy_ship("junk", "nagasaki")
	t.check(jok["ok"] and int(jok["fleet"]) == 1 and SaveData.world.fleet(1)["ships"] == ["sloop", "junk"],
		"the selected fleet is away: the ship joins fleet 1 docked here")
	# another world (restore / new game) forgets the selection
	GameState.select_fleet(2)
	var two := SaveData.to_dict()
	_start("japan")
	t.check(int(GameState.main_fleet()["id"]) == 1, "a new game forgets the old selection")
	SaveData.apply_dict(JSON.parse_string(JSON.stringify(two)))
	t.check(int(GameState.main_fleet()["id"]) == 1, "a restored save does not inherit the selection of another world")
	# the load check does not follow the release settings
	var lim := World.validate(SaveData.world.to_dict())
	t.check(lim == "" and World.MAX_FLEETS >= Settings.i("fleet", "maxFleets")
		and World.MAX_SHIPS_PER_FLEET >= Settings.i("fleet", "maxShipsPerFleet"), "load limits are fixed, not below the settings")


func _check_save_load() -> void:
	_start("ming")
	GameState.buy_ship("caravel", "guangzhou")
	var d := SaveData.to_dict()
	t.check(SaveData.is_valid_save(JSON.parse_string(JSON.stringify(d))), "a save with two fleets passes the save check")
	SaveData.apply_dict(JSON.parse_string(JSON.stringify(d)))
	t.check(SaveData.world.fleets.size() == 2 and SaveData.world.fleet(2)["ships"] == ["caravel"] and SaveData.world.fleet(2)["port"] == "guangzhou",
		"two fleets survive a save and load")
	var w := World.new()
	w.start("guangzhou", ["sloop"], 1)
	var id := w.add_fleet("guangzhou", ["junk"])
	var id2 := w.add_fleet("guangzhou", ["junk"])
	t.check(id == 2 and id2 == 3, "fleet ids: one more than the largest")


func _check_panel() -> void:
	_start("japan")
	var pp := PortPanel.new()
	t.add_child(pp)
	pp.open("nagasaki")
	var tab := find_button(pp, tr("Shipyard"))
	t.check(tab != null and find_button(pp, tr("Fleet %d") % 1) == null, "one fleet in port: Market / Shipyard tabs, no fleet buttons")
	tab.pressed.emit()
	var buy := _button_starting(pp, PortPanel.gold_text_exact(450000))
	t.check(pp._tab == "shipyard" and buy != null and not buy.disabled, "shipyard tab: the caravel's price button is enabled")
	buy.pressed.emit()
	t.check(SaveData.world.fleets.size() == 2 and find_button(pp, tr("Fleet %d") % 2) != null, "pressing it buys the caravel; fleet buttons appear")
	SaveData.gold = 0
	pp._rebuild()
	var none := _button_starting(pp, PortPanel.gold_text_exact(450000))
	t.check(none != null and none.disabled, "no gold: the buy button is disabled")
	var g := SaveData.gold
	none.pressed.emit()
	t.check(SaveData.gold == g and SaveData.world.fleets.size() == 2, "a disabled buy does nothing")
	SaveData.gold = 999999 * 100
	pp._rebuild()
	var fresh := _button_starting(pp, PortPanel.gold_text_exact(450000))
	var old_world := JSON.stringify(SaveData.world.to_dict())
	none.pressed.emit()   # a button of an older build, with enough gold now
	t.check(SaveData.gold == 999999 * 100 and JSON.stringify(SaveData.world.to_dict()) == old_world, "a stale buy button pays nothing")
	t.check(fresh != null and not fresh.disabled, "the rebuilt button is live")
	SaveData.gold = 449999
	pp._rebuild()
	t.check(_button_starting(pp, PortPanel.gold_text_exact(450000)).disabled and find_label(pp, "4,499.99G"),
		"one cent short: the gold shows 4,499.99G and the 4,500.00G button is disabled")
	pp.size = Vector2(1920, 1080)
	for i in 3:
		await t.get_tree().process_frame
	var panel: Control = pp.get_child(0)
	var need := panel.get_combined_minimum_size().y
	var room := 1080.0 - panel.offset_top + panel.offset_bottom
	t.check(need <= room, "shipyard tab with two fleets fits the screen (%.0f of %.0f px)" % [need, room])
	pp.free()
	_start("japan")
	GameState.buy_ship("caravel", "nagasaki")
	GameState.depart("hirado")   # fleet 2 sails; fleet 1 stays in Nagasaki
	var p2 := PortPanel.new()
	t.add_child(p2)
	p2.open("nagasaki")
	t.check(int(GameState.main_fleet()["id"]) == 1 and p2._rows.size() > 0, "opening a port selects the fleet lying there (its market)")
	p2.free()
	# switching fleets: buttons built for fleet 1 must not act on fleet 2
	_start("japan")
	GameState.buy_ship("caravel", "nagasaki")
	GameState.select_fleet(1)
	var p3 := PortPanel.new()
	t.add_child(p3)
	p3.open("nagasaki")
	p3._good = "silver"
	p3._side = Market.BUY
	p3._rebuild()
	p3._slider.value = 3
	var conf := find_button(p3, tr("Confirm"))
	var sail := find_button(p3, tr("Set sail"))
	find_button(p3, tr("Fleet %d") % 2).pressed.emit()
	var snap := JSON.stringify(SaveData.to_dict())
	conf.pressed.emit()
	if sail != null:
		sail.pressed.emit()
	t.check(int(GameState.main_fleet()["id"]) == 2 and conf != null and JSON.stringify(SaveData.to_dict()) == snap,
		"after switching to fleet 2, fleet 1's Confirm / Set sail buttons change nothing")
	p3.free()


## FleetOverlay draws every fleet; the Fleet menu cycles them (Main wiring is exercised by GameState.cycle_fleet()).
func _check_fleet_ops() -> void:
	_start("japan")
	GameState.buy_ship("caravel", "nagasaki")
	var ov := FleetOverlay.new()
	t.add_child(ov)
	ov._process(0.0)
	var k1 := ov._drawn_key
	GameState.select_fleet(1)
	ov._process(0.0)
	t.check(k1 != ov._drawn_key and k1.count("|") == 2, "overlay tracks both fleets and redraws when the selection changes")
	ov.free()


static func find_button(n: Node, text: String) -> Button:
	if n is Button and (n as Button).text == text:
		return n
	for c in n.get_children():
		var b := find_button(c, text)
		if b != null:
			return b
	return null


static func find_label(n: Node, part: String) -> bool:
	if n is Label and (n as Label).text.contains(part):
		return true
	for c in n.get_children():
		if find_label(c, part):
			return true
	return false


static func _button_starting(n: Node, prefix: String) -> Button:
	if n is Button and (n as Button).text.begins_with(prefix):
		return n
	for c in n.get_children():
		var b := _button_starting(c, prefix)
		if b != null:
			return b
	return null
