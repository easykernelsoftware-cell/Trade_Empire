extends RefCounted
## M3-3: departure screen (design.md §8.2). Forecast numbers (range, cargo cost, voyage cost, goods the destination
## does not buy, no free trade), the real sale landing in the range, the pirate line and policy choice on the screen,
## the chosen policy stored in the voyage, and the screen fitting 1080 px.

var t: Node


func run(tester: Node) -> void:
	t = tester
	_check_forecast()
	_check_same_as_sale()
	_check_actual()
	await _check_screen()
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})
	GameState.encounter_policy = "fight"


func _world(fid: String, port: String) -> World:
	var w := World.new()
	w.start(port, ["sloop"], 1)
	w.pirates = false
	return w


func _check_forecast() -> void:
	var w := _world("japan", "nagasaki")
	var plan := w.plan_departure(1, "kagoshima", "japan", 9999999)
	var e := Forecast.estimate(w, w.fleet(1), "kagoshima", "japan", plan)
	t.check(int(e["units"]) == 0 and int(e["net_lo"]) == -int(plan["cost"]) and int(e["net_hi"]) == -int(plan["cost"]),
		"empty hold: net = minus the voyage cost")
	Trade.buy(w, 1, "silver", 10, "japan", 9999999)
	Trade.buy(w, 1, "copper", 5, "japan", 9999999)
	var f := w.fleet(1)
	plan = w.plan_departure(1, "kagoshima", "japan", 9999999)
	e = Forecast.estimate(w, f, "kagoshima", "japan", plan)
	var paid := 0
	for lot in f["cargo"]:
		paid += int(lot["cost"])
	t.check(int(e["units"]) == 15 and int(e["cargo_cost"]) == paid and int(e["unsold"]) == 5,
		"silver 10 + copper 5 to Kagoshima: 15 units, cost %s, copper (not bought there) unsold" % PortPanel.gold_text_exact(paid))
	t.check(int(e["value_lo"]) > 0 and int(e["value_lo"]) <= int(e["value_hi"])
		and int(e["net_lo"]) == int(e["value_lo"]) - paid - int(plan["cost"]), "value range low <= high; net = value - cargo - voyage cost")
	t.check(int(e["arrive_day"]) == int(floor((w.game_seconds + float(plan["seconds"])) / World.day_seconds())), "arrival day from the plan")
	var j := _world("joseon", "busan")
	Trade.buy(j, 1, "ginseng", 5, "joseon", 9999999)
	var jp := j.plan_departure(1, "izuhara", "joseon", 9999999)
	var je := Forecast.estimate(j, j.fleet(1), "izuhara", "joseon", jp)
	t.check(not je["free_trade"] and int(je["unsold"]) == 5 and int(je["value_hi"]) == 0, "Joseon to Izuhara: contracts only, nothing sells")


## Same pricing as Trade.sell: several lots of one good at different freshness, several goods, the market's room.
func _check_same_as_sale() -> void:
	var w := _world("ming", "macau")
	var f := w.fleet(1)
	f["cargo"] = [{"good": "ginger", "port": "guangzhou", "day": 0, "qty": 7, "cost": 700, "sea_days": 9.0},
		{"good": "silk", "port": "guangzhou", "day": 0, "qty": 4, "cost": 900, "sea_days": 1.0},
		{"good": "ginger", "port": "guangzhou", "day": 0, "qty": 5, "cost": 500, "sea_days": 0.0}]
	var want := 0
	for g in ["ginger", "silk"]:
		want += int(Trade.sell(w, 1, g, Trade.held(f, g), "ming", false)["total"])
	var got: Array = Forecast._sell_day(w, f, "macau", true, w.day(), 0.0)
	t.check(int(got[0]) == want and int(got[1]) == 0, "forecast of a day = Trade.sell of the whole hold (lots at their freshness): %d = %d" % [got[0], want])
	w.market.stocks["macau"]["silk"] = Market.MAX_STOCK - 2.5
	var full: Array = Forecast._sell_day(w, f, "macau", true, w.day(), 0.0)
	t.check(int(full[1]) == 2 and int(full[0]) > 0, "market almost full: 2 silk fit, 2 unsold, the rest still counted")
	var c := _world("japan", "nagasaki")
	var plan := c.plan_departure(1, "sakai", "japan", 9999999)
	var eta := c.game_seconds + float(plan["seconds"])
	c.closures.append({"port": "sakai", "start": 0.0, "end": eta + 3.0 * World.day_seconds()})
	var ce := Forecast.estimate(c, c.fleet(1), "sakai", "japan", plan)
	t.check(ce["closed_on_arrival"] and int(ce["sell_day"]) == int(floor((eta + 3.0 * World.day_seconds()) / World.day_seconds())),
		"closed on arrival: flagged, selling from the day it reopens")


## The forecast holds for the real sale: depart, arrive, sell everything at once.
func _check_actual() -> void:
	var bad: Array = []
	for route in [["japan", "nagasaki", "sakai", "copper"], ["japan", "nagasaki", "hirado", "raw_silk"], ["ming", "guangzhou", "macau", "silk"]]:
		var w := _world(route[0], route[1])
		var q := 20
		var b := Trade.buy(w, 1, route[3], q, route[0], 9999999)
		if not b["ok"]:
			bad.append("%s buy %s" % [route, b["reason"]])
			continue
		var plan := w.plan_departure(1, route[2], route[0], 9999999)
		var e := Forecast.estimate(w, w.fleet(1), route[2], route[0], plan)
		w.depart(1, route[2], route[0], 9999999)
		w.advance(float(w.fleet(1)["voyage"]["eta"]) - w.game_seconds + 0.001, false, route[0])
		var s := Trade.sell(w, 1, route[3], q, route[0])
		var lo := int(e["value_lo"])
		var hi := int(e["value_hi"])
		if not s["ok"] or int(s["total"]) < lo * 95 / 100 or int(s["total"]) > hi * 105 / 100:
			bad.append("%s>%s sold %s, forecast %s..%s" % [route[1], route[2], s.get("total", 0), lo, hi])
	t.check(bad.is_empty(), "real sale on arrival within 5 %% of the forecast range %s" % [bad])


func _check_screen() -> void:
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})
	SaveData.start_faction("japan", "nagasaki")
	SaveData.gold = 500000
	GameState.encounter_policy = "fight"
	GameState.buy("copper", 10)
	var pp := PortPanel.new()
	t.add_child(pp)
	pp.open("sakai")
	t.check(_label_with(pp, tr("Pirates: %d%% chance").split("%")[0]),
		"departure screen: pirate line")
	t.check(_label_with(pp, tr("Expected net %s to %s (cargo %d, bought for %s)").split("%")[0]), "departure screen: expected net range")
	var flee := _find(pp, tr("Flee"))
	t.check(flee != null and _find(pp, tr("Fight")) != null and _find(pp, tr("Pay toll")) != null, "policy buttons: Fight / Flee / Pay toll")
	flee.pressed.emit()
	t.check(GameState.encounter_policy == "flee", "pressing Flee chooses it")
	_find(pp, tr("Pay toll")).pressed.emit()
	flee.pressed.emit()   # a button of the build before
	t.check(GameState.encounter_policy == "toll", "Pay toll chosen; a stale Flee button changes nothing")
	pp.size = Vector2(1920, 1080)
	for i in 3:
		await t.get_tree().process_frame
	var panel: Control = pp.get_child(0)
	var need := panel.get_combined_minimum_size().y
	var room := 1080.0 - panel.offset_top + panel.offset_bottom
	t.check(need <= room, "departure screen fits (%.0f of %.0f px)" % [need, room])
	var sail := _find(pp, tr("Set sail"))
	sail.pressed.emit()
	var v: Dictionary = SaveData.world.fleet(1)["voyage"]
	t.check(str(SaveData.world.fleet(1)["state"]) == "sailing" and str(v["encounter"].get("policy", "")) == "toll",
		"Set sail departs with the chosen policy stored in the voyage (toll)")
	var g := SaveData.gold
	sail.pressed.emit()   # a second press
	t.check(SaveData.gold == g and int(SaveData.world.fleet(1)["voyage"]["id"]) == int(v["id"]), "a second Set sail press does nothing")
	if is_instance_valid(pp):
		pp.free()


func _label_with(n: Node, part: String) -> bool:
	if n is Label and (n as Label).text.contains(part):
		return true
	for c in n.get_children():
		if _label_with(c, part):
			return true
	return false


static func _find(n: Node, text: String) -> Button:
	if n is Button and (n as Button).text == text:
		return n
	for c in n.get_children():
		var b := _find(c, text)
		if b != null:
			return b
	return null
