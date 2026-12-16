extends RefCounted
## M3-2: ship upgrades (design.md §9.2). Rules and prices, effects on hold and speed, the GameState purchase (saved,
## rolled back when the save fails), saved levels and their checks, and the port screen's Upgrade tab.

var t: Node


func run(tester: Node) -> void:
	t = tester
	_check_rules()
	_check_effects()
	_check_purchase()
	_check_save()
	await _check_panel()
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})


func _start(fid: String, gold_g: int = 20000) -> void:
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})
	SaveData.start_faction(fid, str(GameData.faction(fid)["start_port"]))
	SaveData.gold = gold_g * 100


func _check_rules() -> void:
	var w := World.new()
	w.start("nagasaki", ["sloop"])
	var p := Upgrades.plan(w, 999999, 1, 0, "hold")
	t.check(p["ok"] and int(p["level"]) == 1 and int(p["price"]) == 8000, "sloop hold level 1: 800G x 10 % = 80.00G")
	t.check(Upgrades.price("caravel", 5) == 225000, "caravel level 5: 4,500G x 50 % = 2,250.00G")
	t.check(Upgrades.plan(w, 7999, 1, 0, "hold")["reason"] == "no_gold", "one cent short: no_gold")
	t.check(Upgrades.plan(w, 999999, 1, 1, "hold")["reason"] == "bad_ship", "no second ship: bad_ship")
	t.check(Upgrades.plan(w, 999999, 1, 0, "cabin")["reason"] == "bad_kind", "not a slice upgrade: bad_kind")
	var total := 0
	for i in 5:
		var r := Upgrades.apply(w, 9999999, 1, 0, "sail")
		total += int(r["price"])
	t.check(Upgrades.level(w.fleet(1), 0, "sail") == 5 and total == 8000 * 15, "five levels cost 10+20+30+40+50 % of the price")
	t.check(Upgrades.plan(w, 9999999, 1, 0, "sail")["reason"] == "max_level", "level 5: max_level")
	t.check(Upgrades.level(w.fleet(1), 0, "hull") == 0, "other kinds stay at 0")
	w.depart(1, "hirado", "japan", 9999999)
	t.check(Upgrades.plan(w, 9999999, 1, 0, "hull")["reason"] == "no_fleet_here", "at sea: no upgrades")


func _check_effects() -> void:
	t.check(Upgrades.ship_cargo("sloop", 0) == 40 and Upgrades.ship_cargo("sloop", 1) == 43 and Upgrades.ship_cargo("sloop", 5) == 56
		and Upgrades.ship_cargo("caravel", 5) == 98, "hold +8 % a level, floored per ship (40 -> 43 -> 56, caravel 70 -> 98)")
	var ships := ["sloop", "caravel"]
	t.check(Voyage.capacity(ships) == 110 and Voyage.capacity(ships, [{"hold": 1}]) == 113
		and Voyage.capacity(ships, [{}, {"hold": 2}]) == 40 + 81, "fleet hold sums the upgraded ships")
	var base := Voyage.fleet_speed(["sloop"], 0, "japan", "nagasaki", "hirado")
	var fast := Voyage.fleet_speed(["sloop"], 0, "japan", "nagasaki", "hirado", [{"sail": 5}])
	t.check(is_equal_approx(fast, base * 1.15), "sails +3 % a level (level 5: x1.15)")
	var slow := Voyage.fleet_speed(["sloop", "caravel"], 0, "japan", "nagasaki", "hirado", [{"sail": 5}])
	t.check(is_equal_approx(slow, Voyage.fleet_speed(["caravel"], 0, "japan", "nagasaki", "hirado")),
		"the slowest ship still sets the fleet speed")
	var w := World.new()
	w.start("nagasaki", ["sloop"])
	var p0 := w.plan_departure(1, "hirado", "japan", 9999999)
	Upgrades.apply(w, 9999999, 1, 0, "sail")
	var p1 := w.plan_departure(1, "hirado", "japan", 9999999)
	t.check(is_equal_approx(float(p1["speed"]), float(p0["speed"]) * 1.03) and float(p1["seconds"]) <= float(p0["seconds"]),
		"departure plan uses the upgraded speed (x1.03)")
	var tw := World.new()
	tw.start("nagasaki", ["sloop"])
	Upgrades.apply(tw, 9999999, 1, 0, "hold")
	var gid := ""
	for g in GameData.port("nagasaki")["trades"]:
		if gid == "" and tw.market.max_qty("nagasaki", str(g), Market.BUY) >= 44 and Trade.buy(tw, 1, str(g), 1, "japan", 99999999, false)["ok"]:
			gid = str(g)
	var r := Trade.buy(tw, 1, gid, 43, "japan", 99999999)
	var r2 := Trade.buy(tw, 1, gid, 1, "japan", 99999999, false)
	t.check(gid != "" and r["ok"] and Trade.held(tw.fleet(1), gid) == 43 and str(r2.get("reason", "")) == "no_space",
		"trading fills the upgraded hold: 43 %s bought, one more is no_space" % gid)
	tw.fleet(1)["upgrades"] = []   # as if the hold level were lost: 43 units in a 40-unit hold
	t.check(tw.plan_departure(1, "hirado", "japan", 99999999)["reason"] == "overloaded", "an overfull hold cannot sail: overloaded")
	tw.fleet(1)["upgrades"] = [{"hold": 1}]
	t.check(tw.plan_departure(1, "hirado", "japan", 99999999)["ok"], "... and sails again with the hold that fits")
	# a ship joining an upgraded fleet keeps the others' levels and starts at 0
	var jw := World.new()
	jw.start("nagasaki", ["sloop"])
	Upgrades.apply(jw, 9999999, 1, 0, "sail")
	jw.add_fleet("nagasaki", ["junk"])
	Shipyard.buy(jw, "japan", 9999999, "nagasaki", "caravel", 1)
	var jf := jw.fleet(1)
	t.check(jf["ships"] == ["sloop", "caravel"] and Upgrades.level(jf, 0, "sail") == 1 and Upgrades.level(jf, 1, "sail") == 0
		and World.validate(jw.to_dict()) == "", "a joining ship starts at level 0; the others keep theirs")
	t.check(is_equal_approx(Upgrades.ship_hull(jf, 0), 80.0) and is_equal_approx(Upgrades.ship_firepower(jf, 0), 4.0),
		"hull and firepower read the levels (base values at level 0)")
	Upgrades.apply(jw, 9999999, 1, 0, "hull")
	Upgrades.apply(jw, 9999999, 1, 0, "cannon")
	t.check(is_equal_approx(Upgrades.ship_hull(jf, 0), 88.0) and is_equal_approx(Upgrades.ship_firepower(jf, 0), 4.4), "... +10 % at level 1")
	# the buyable level never passes what a save may hold
	var keep: int = Settings.data["upgrade"]["maxLevel"]
	Settings.data["upgrade"]["maxLevel"] = 6
	var mw := World.new()
	mw.start("nagasaki", ["sloop"])
	for i in 6:
		Upgrades.apply(mw, 99999999, 1, 0, "hull")
	Settings.data["upgrade"]["maxLevel"] = keep
	t.check(Upgrades.level(mw.fleet(1), 0, "hull") == Upgrades.LOAD_MAX_LEVEL and World.validate(mw.to_dict()) == "",
		"maxLevel 6 in the settings: buying stops at %d, the save stays loadable" % Upgrades.LOAD_MAX_LEVEL)


func _check_purchase() -> void:
	_start("japan")
	var g0 := SaveData.gold
	var before := JSON.stringify(SaveData.to_dict())
	SaveData.fail_next_saves = 1
	var f := GameState.upgrade(0, "hold")
	t.check(not f["ok"] and f["reason"] == "save_failed" and JSON.stringify(SaveData.to_dict()) == before, "failed save: no level, no gold taken")
	var r := GameState.upgrade(0, "hold")
	t.check(r["ok"] and SaveData.gold == g0 - 8000 and Upgrades.level(GameState.main_fleet(), 0, "hold") == 1, "upgrade saved: 80G paid, hold 1")
	GameState.buy_ship("caravel", "nagasaki")
	GameState.select_fleet(2)
	GameState.upgrade(0, "cannon")
	t.check(Upgrades.level(SaveData.world.fleet(2), 0, "cannon") == 1 and Upgrades.level(SaveData.world.fleet(1), 0, "cannon") == 0,
		"the upgrade goes to the selected fleet's ship")


func _check_save() -> void:
	_start("joseon")
	GameState.upgrade(0, "hull")
	GameState.upgrade(0, "hull")
	var d: Dictionary = JSON.parse_string(JSON.stringify(SaveData.to_dict()))
	t.check(int(d["version"]) == SaveData.SAVE_VERSION and SaveData.is_valid_save(d), "a save with upgrades uses the current version and is valid")
	SaveData.apply_dict(d)
	var lv: Variant = SaveData.world.fleet(1)["upgrades"][0]["hull"]
	t.check(typeof(lv) == TYPE_INT and int(lv) == 2, "levels survive save and load as integers")
	var v2: Dictionary = d.duplicate(true)
	v2["version"] = 2
	v2["world"]["fleets"][0].erase("upgrades")
	t.check(SaveData.is_valid_save(v2), "a version 2 save (no upgrades) still loads")
	SaveData.apply_dict(v2)
	t.check(Upgrades.level(GameState.main_fleet(), 0, "hull") == 0, "... with every level 0")
	var bad := {}
	for c in [[{"hull": 6}], [{"hull": -1}], [{"hull": 1.5}], [{"cabin": 1}], [{}, {}], "x", [3], [{"hull": NAN}], [{"hull": INF}],
			[{"hull": 1e300}], [{"hull": "2"}], [{1: 2}]]:
		bad = d.duplicate(true)
		bad["world"]["fleets"][0]["upgrades"] = c
		if SaveData.is_valid_save(bad):
			t.check(false, "a bad upgrades value is refused: %s" % [c])
			return
	t.check(true, "bad upgrades values are refused (level 6, -1, 1.5, NaN, inf, 1e300, \"2\", key 1, unknown kind, more entries than ships)")
	_check_cloud_migration(v2)
	var future := d.duplicate(true)
	future["version"] = SaveData.SAVE_VERSION + 1
	t.check(not SaveData.is_valid_save(future), "a save from a newer build is refused")


## A version 2 cloud save is migrated on restore: the cloud's hash stays the base until the migrated form is backed up.
func _check_cloud_migration(v2: Dictionary) -> void:
	var keep_hashes: Array = CloudSave._own_hashes.duplicate()
	var cloud: Dictionary = JSON.parse_string(JSON.stringify(v2))
	var cloud_hash := CloudSave._hash_data(cloud)
	CloudSave._set_state(CloudSave.State.CHECKING)
	CloudSave._restore(cloud)
	var local_hash := CloudSave._hash_data(SaveData.to_dict())
	t.check(CloudSave.state == CloudSave.State.READY and local_hash != cloud_hash and CloudSave._base_hash == cloud_hash,
		"v2 cloud restore: the local v3 save differs, the cloud's hash stays the base (an upload is due)")
	CloudSave._own_hashes = keep_hashes
	CloudSave._base_hash = ""
	CloudSave._set_state(CloudSave.State.OFF)


func _check_panel() -> void:
	_start("japan")
	GameState.buy_ship("caravel", "nagasaki")
	GameState.select_fleet(2)
	GameState.buy_ship("sloop", "nagasaki")   # fleet 2: caravel + sloop
	var pp := PortPanel.new()
	t.add_child(pp)
	pp.open("nagasaki")
	GameState.select_fleet(2)
	var tab := _find(pp, tr("Upgrade"))
	t.check(tab != null, "port screen: an Upgrade tab")
	tab.pressed.emit()
	var hold := _starting(pp, "%s 0/5  %s" % [tr("Hold"), PortPanel.gold_text_exact(45000)])
	t.check(pp._tab == "upgrade" and hold != null and not hold.disabled, "Upgrade tab: the caravel's hold 0/5 for 450.00G")
	var g := SaveData.gold
	hold.pressed.emit()
	t.check(SaveData.gold == g - 45000 and Upgrades.level(SaveData.world.fleet(2), 0, "hold") == 1, "pressing it buys hold level 1")
	hold.pressed.emit()   # a button of the build before the purchase
	t.check(Upgrades.level(SaveData.world.fleet(2), 0, "hold") == 1 and SaveData.gold == g - 45000, "a stale button buys nothing")
	SaveData.gold = 0
	pp._rebuild()
	var none := _starting(pp, "%s 1/5" % tr("Hold"))
	t.check(none != null and none.disabled, "no gold: the upgrade buttons are disabled")
	pp.size = Vector2(1920, 1080)
	for i in 3:
		await t.get_tree().process_frame
	var panel: Control = pp.get_child(0)
	var need := panel.get_combined_minimum_size().y
	var room := 1080.0 - panel.offset_top + panel.offset_bottom
	t.check(need <= room, "Upgrade tab with two ships fits the screen (%.0f of %.0f px)" % [need, room])
	SaveData.gold = 9999999
	for i in 3:
		GameState.buy_ship("sloop", "nagasaki")
	pp._rebuild()
	for i in 3:
		await t.get_tree().process_frame
	need = panel.get_combined_minimum_size().y
	t.check(GameState.main_fleet()["ships"].size() == 5 and need <= room, "Upgrade tab with five ships fits the screen (%.0f of %.0f px)" % [need, room])
	pp.free()


static func _find(n: Node, text: String) -> Button:
	if n is Button and (n as Button).text == text:
		return n
	for c in n.get_children():
		var b := _find(c, text)
		if b != null:
			return b
	return null


static func _starting(n: Node, prefix: String) -> Button:
	if n is Button and (n as Button).text.begins_with(prefix):
		return n
	for c in n.get_children():
		var b := _starting(c, prefix)
		if b != null:
			return b
	return null
