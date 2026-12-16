class_name PortPanel
extends Control
## Port screen (M2 minimum, no new art): the market of the port the fleet is docked in (buy / sell with a quantity
## slider and a live preview of total, average unit price and the price after the trade, design.md §5.2), or the
## departure plan to this port (distance, time, cost, or why it is not possible, §8.2). In port a second tab is the
## shipyard (§9.1, M3). With two fleets (§11.1) a row of fleet buttons picks the fleet the screen is for. Every action
## goes through GameState, which saves before the panel shows the result.

signal closed

const WIDTH := 820.0
const MAX_GOODS := 7   # market rows that fit 1080 px with the sell preview (Snap: naha); more needs a scrolling list
const REASONS := {
	"route_running": "Stop the automatic route to control this fleet",
	"locked_ship": "This ship is still locked",
	"missing_prize": "This ship has already been handled",
	"not_docked": "The fleet is not in port", "no_free_trade": "Transport contracts only here (coming soon)",
	"not_traded": "Not traded here", "no_space": "Not enough hold space", "no_gold": "Not enough gold",
	"no_stock": "Not enough stock", "not_held": "Not in the hold", "save_failed": "Could not save. Check free storage and try again.",
	"denied": "This port refuses your ships", "permit_needed": "Needs a trade licence (coming soon)", "too_deep": "Your ship draws too much water",
	"sea_locked": "This sea opens later",
	"inactive": "Closed to shipping", "no_route": "No sea route", "same_port": "Already here", "closed": "Port closed",
	"bad_qty": "Choose a quantity", "market_full": "The market cannot take more",
	"not_for_sale": "Not sold here", "no_fleet_here": "Your fleet must be in this port", "no_contract": "No longer offered", "has_contract": "This fleet already carries a contract", "fleet_full": "Every fleet is full",
	"max_level": "Fully upgraded", "overloaded": "The hold is overfull: sell some cargo first", "bad_ship": "No such ship", "bad_kind": "No such upgrade",
}

var port_id := ""
var _side := Market.BUY
var _good := ""
var _vb: VBoxContainer
var _slider: HSlider
var _preview: Label
var _message: Label
var _gen := 0   # bumped by every rebuild: a press from a button of an older build is ignored
var _shown_day := -1   # game day the prices on screen are for; a new day refreshes them in place
var _dep_seconds := -1.0   # departure screen: voyage seconds of the forecast shown (-1: none shown)
var _dep_arrive_day := -1   # ... and the arrival day it was made for: when "now + voyage" crosses a day, it is rebuilt
var _shown_total := -1   # cents of the preview on screen; confirm refuses if the real total differs
var _rows := {}   # good id -> its row button (text refreshed on a new day)
var _eta_label: Label
var _tab := "market"   # in port: "market", "contracts", "shipyard" or "upgrade"


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Hud.box(Hud.C_CREAM, 40, 32, Hud.C_SHADOW, 8))
	panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -WIDTH - Hud.SAFE - 140.0
	panel.offset_right = -Hud.SAFE - 140.0
	panel.offset_top = 120
	panel.offset_bottom = -24
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)
	_vb = VBoxContainer.new()
	_vb.add_theme_constant_override("separation", 6)
	panel.add_child(_vb)
	GameState.changed.connect(_rebuild)
	GameState.fleet_selected.connect(_rebuild)
	_rebuild()


## Prices change at every day boundary and the time left at sea every frame, without GameState.changed.
func _process(_delta: float) -> void:
	var f := GameState.main_fleet()
	if _eta_label != null and not f.is_empty() and str(f["state"]) == "sailing":
		_eta_label.text = _eta_text(f)
	if GameState.world().day() != _shown_day:
		_shown_day = GameState.world().day()
		_refresh_prices()
	if _dep_seconds >= 0.0 and int(floor((GameState.world().game_seconds + _dep_seconds) / World.day_seconds())) != _dep_arrive_day:
		_rebuild()   # the forecast was for another arrival day


func _refresh_prices() -> void:
	var f := GameState.main_fleet()
	if f.is_empty():
		return
	for gid in _rows:
		if is_instance_valid(_rows[gid]):
			_rows[gid].text = _row_text(f, gid)
	_update_preview()


func open(id: String) -> void:
	port_id = id
	_good = ""
	_tab = "market"
	var here := Shipyard.docked_fleets(GameState.world(), id)
	if not here.is_empty() and not int(GameState.main_fleet().get("id", 0)) in here:
		GameState.select_fleet(int(here[0]))   # the screen of a port is for the fleet lying there
	if is_inside_tree():
		_rebuild()


func close() -> void:
	closed.emit()
	queue_free()


static func reason_text(r: String) -> String:
	return TranslationServer.translate(REASONS.get(r, r))


static func gold_text(cents: int) -> String:
	return "%sG" % Hud._thousands(int(round(cents / 100.0)))


## Exact amount (what is charged): 1,234.56G.
static func gold_text_exact(cents: int) -> String:
	var a := absi(cents)
	return "%s%s.%02dG" % ["-" if cents < 0 else "", Hud._thousands(a / 100), a % 100]


func _rebuild() -> void:
	_gen += 1
	_dep_seconds = -1.0
	_shown_day = GameState.world().day()
	_shown_total = -1
	_rows = {}
	_eta_label = null
	for c in _vb.get_children():
		_vb.remove_child(c)   # out of the tree now: an old button can no longer be pressed this frame
		c.queue_free()
	_slider = null
	_preview = null
	var p := GameData.port(port_id)
	if p.is_empty():
		return
	var f := GameState.main_fleet()
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_vb.add_child(head)
	var title := _label(GameData.port_name(port_id), 44)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	if not f.is_empty():
		_build_tabs(f, head)
	var x := _button("X", Color.WHITE, Vector2(72, 72))
	x.pressed.connect(close)
	head.add_child(x)
	var lang := "ko" if TranslationServer.get_locale().begins_with("ko") else "en"
	var sub := HBoxContainer.new()
	sub.add_theme_constant_override("separation", 10)
	_vb.add_child(sub)
	var near := GameData.nearby_city(port_id)
	var old := _label(tr("1602 port of call: %s (now %s)") % [str(p["name_1602"][lang]), near] if near != ""
		else tr("1602: %s") % str(p["name_1602"][lang]), 22)
	old.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub.add_child(old)
	if not f.is_empty():
		_build_fleet_buttons(f, sub)
	_message = _label("", 24)
	_message.add_theme_color_override("font_color", Color("#B0413E"))
	var state := str(f.get("state", ""))
	# a port in a closed sea (design.md §7.4): the card opens and says why, with no departure plan
	var locked := not AccessRules.sea_open(SaveData.faction, port_id)
	if locked:
		_vb.add_child(_label(reason_text("sea_locked"), 28))
	if f.is_empty():
		return
	if state == "sailing":
		_eta_label = _label(_eta_text(f), 28)
		_vb.add_child(_eta_label)
	elif str(f["port"]) == port_id and state == "docked":
		if _tab == "shipyard":
			_build_shipyard(f)
		elif _tab == "upgrade":
			_build_upgrades(f)
		elif _tab == "contracts":
			_build_contracts(f)
		else:
			_build_market(f)
	elif str(f["port"]) == port_id:
		_vb.add_child(_label(tr("Waiting outside: the port is closed"), 28))
	elif not locked:
		_build_departure()
	_vb.add_child(_message)


## Market / Shipyard tabs in the title row, when the fleet lies in this port.
func _build_tabs(f: Dictionary, row: HBoxContainer) -> void:
	if not (str(f["state"]) == "docked" and str(f["port"]) == port_id):
		return
	for t in [["market", "Market"], ["contracts", "Contracts"], ["shipyard", "Shipyard"], ["upgrade", "Upgrade"]]:
		var b := _button(tr(t[1]), Hud.C_SELECTED if _tab == t[0] else Color.WHITE, Vector2(124, 64))
		b.add_theme_font_size_override("font_size", 24)
		b.pressed.connect(func() -> void:
			_tab = t[0]
			_rebuild())
		row.add_child(b)


## With two fleets (design.md §11.1): a small button per fleet next to the 1602 name, the selected one highlighted.
func _build_fleet_buttons(f: Dictionary, row: HBoxContainer) -> void:
	var w := GameState.world()
	if w.fleets.size() < 2:
		return
	for fl in w.fleets:
		var id := int(fl["id"])
		var b := _button(tr("Fleet %d") % id, Hud.C_SELECTED if id == int(f["id"]) else Color.WHITE, Vector2(130, 48))
		b.add_theme_font_size_override("font_size", 22)
		b.pressed.connect(func() -> void: GameState.select_fleet(id))
		row.add_child(b)


## Shipyard (design.md §9.1): every ship on sale with its numbers, its price and where it would go.
func _build_shipyard(f: Dictionary) -> void:
	var names := []
	for s in f["ships"]:
		names.append(GameData.ship_name(str(s)))
	_vb.add_child(_label(tr("Gold %s   Fleet %d: %s") % [gold_text_exact(SaveData.gold), int(f["id"]), ", ".join(names)], 26))
	_build_battle_services(f)
	_build_cartaz()
	var gen := _gen
	for sid in Shipyard.catalog():
		var sh := GameData.ship(sid)
		var p := Shipyard.plan(GameState.world(), SaveData.faction, SaveData.gold, port_id, sid, int(f["id"]))
		var where := ""
		if p["ok"]:
			where = tr("new fleet") if int(p["fleet"]) == 0 else tr("joins fleet %d") % int(p["fleet"])
		else:
			where = reason_text(str(p["reason"]))
		_vb.add_child(_label("%s   %s" % [GameData.ship_name(sid), tr("hold %d, %.1f kn, hull %d, cannons %d, crew %d") % [int(sh["cargo"]),
			float(sh["speed"]), int(sh["hull"]), int(sh["cannons"]), int(sh["crew"])]], 26))
		var b := _button("%s   %s" % [gold_text_exact(int(p["price"])), where], Hud.C_PLUS if p["ok"] else Color.WHITE, Vector2(0, 64))
		b.add_theme_font_size_override("font_size", 26)
		b.disabled = not p["ok"]
		b.pressed.connect(func() -> void:
			if gen != _gen:
				return   # a press from an older build of this panel
			var r := GameState.buy_ship(sid, port_id)
			if not r.get("ok", false):
				_rebuild()
				_message.text = reason_text(str(r.get("reason", ""))))
		_vb.add_child(b)


func _build_battle_services(f: Dictionary) -> void:
	var gen := _gen
	if int(f.get("hull_bp", 10000)) < 10000:
		var repair := _button(tr("Repair hull %s") % gold_text_exact(NavalBattle.repair_cents(f)), Color.WHITE, Vector2(0, 64))
		_vb.add_child(repair)
		repair.pressed.connect(func() -> void:
			if gen == _gen:
				_show_battle_service_result(GameState.repair_fleet(port_id)))
	var prizes := GameState.world().prizes
	if prizes.is_empty() or not Release.unlocked("capture", SaveData.level):
		return
	var prize: Dictionary = prizes[0]
	var ship: String = prize["ship"]
	var price := Shipyard.price_cents(ship)
	_vb.add_child(_label(tr("Captured ship: %s") % GameData.ship_name(ship), 26))
	var actions := HBoxContainer.new()
	_vb.add_child(actions)
	for register in [true, false]:
		var cost := gold_text_exact(price * 3 / 5 if register else price / 5)
		var button := _button(tr("Register %s" if register else "Sell ship %s") % cost, Color.WHITE, Vector2(0, 64))
		actions.add_child(button)
		button.disabled = register and SaveData.level < NavalBattle.registration_level(ship)
		button.pressed.connect(func() -> void:
			if gen == _gen:
				_show_battle_service_result(GameState.resolve_prize(int(prize["id"]), register, port_id)))


func _build_cartaz() -> void:
	if not Release.unlocked("cartaz", SaveData.level) or Cartaz.exempt(SaveData.faction):
		return
	var days_left := ceili((GameState.world().cartaz_expires - GameState.world().game_seconds) / World.day_seconds())
	if days_left > 0:
		_vb.add_child(_label(tr("Cartaz: %d days left") % days_left, 24))
	var button := _button(tr("Buy cartaz %s") % gold_text_exact(Cartaz.PRICE), Color.WHITE, Vector2(0, 64))
	_vb.add_child(button)
	var gen := _gen
	button.pressed.connect(func() -> void:
		if _gen == gen:
			_show_battle_service_result(GameState.buy_cartaz()))


func _show_battle_service_result(result: Dictionary) -> void:
	if not result["ok"]:
		_message.text = reason_text(result["reason"])


## Transport contracts (design.md §8.3): offers from this port with Accept, then the fleet's accepted ones.
func _build_contracts(f: Dictionary) -> void:
	var w := GameState.world()
	_vb.add_child(_label(tr("Carry the client's goods; the client pays the voyage. Fee on delivery."), 24))
	var gen := _gen
	for c in Contracts.open_at(w, port_id):
		var id := int(c["id"])
		_vb.add_child(_label(_contract_text(c), 26))
		var p := Contracts.plan_accept(w, int(f["id"]), id, SaveData.faction)
		var b := _button(tr("Accept") if p["ok"] else reason_text(str(p["reason"])), Hud.C_PLUS if p["ok"] else Color.WHITE, Vector2(0, 64))
		b.add_theme_font_size_override("font_size", 26)
		b.disabled = not p["ok"]
		b.pressed.connect(func() -> void:
			if gen != _gen:
				return   # a press from an older build of this panel
			var r := GameState.accept_contract(id)   # success rebuilds through GameState.changed
			if not r.get("ok", false):
				_rebuild()
				_message.text = reason_text(str(r.get("reason", ""))))
		_vb.add_child(b)
	var mine := Contracts.active_for(w, int(f["id"]))
	if not mine.is_empty():
		_vb.add_child(_label(tr("Accepted:"), 24))
		for c in mine:
			_vb.add_child(_label(_contract_text(c), 24))


func _contract_text(c: Dictionary) -> String:
	return tr("%s to %s: %s x%d, fee %s") % [GameData.port_label(str(c["from"])), GameData.port_label(str(c["to"])),
		GameData.good_name(str(c["good"])), int(c["qty"]), gold_text_exact(int(c["fee"]))]


const UPGRADE_NAMES := {"hull": "Hull", "sail": "Sails", "hold": "Hold", "cannon": "Cannons"}


## Upgrades (design.md §9.2): a row per ship of the selected fleet, a button per kind with its level and next price.
func _build_upgrades(f: Dictionary) -> void:
	_vb.add_child(_label(tr("Gold %s") % gold_text_exact(SaveData.gold), 26))
	var gen := _gen
	for i in f["ships"].size():
		var sid := str(f["ships"][i])
		_vb.add_child(_label("%d. %s   %s" % [i + 1, GameData.ship_name(sid), tr("hold %d") % Upgrades.ship_cargo(sid,
			Upgrades.level(f, i, "hold"))], 26))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		for kind in Upgrades.KINDS:
			var p := Upgrades.plan(GameState.world(), SaveData.gold, int(f["id"]), i, kind)
			var lv := Upgrades.level(f, i, kind)
			var txt: String = "%s %d/%d" % [tr(UPGRADE_NAMES[kind]), lv, Upgrades.max_level()]
			if str(p["reason"]) != "max_level":
				txt += "  " + gold_text_exact(int(p["price"]))
			var b := _button(txt, Hud.C_PLUS if p["ok"] else Color.WHITE, Vector2(0, 56))
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.add_theme_font_size_override("font_size", 22)
			b.disabled = not p["ok"]
			var idx: int = i
			b.pressed.connect(func() -> void:
				if gen != _gen:
					return   # a press from an older build of this panel
				var r := GameState.upgrade(idx, kind)   # success rebuilds through GameState.changed
				if not r.get("ok", false):
					_rebuild()
					_message.text = reason_text(str(r.get("reason", ""))))
			row.add_child(b)
		_vb.add_child(row)


func _eta_text(f: Dictionary) -> String:
	var v: Dictionary = f["voyage"]
	var left := maxf(0.0, float(v["eta"]) - GameState.world().game_seconds)
	return tr("At sea to %s, %d s left") % [GameData.port_name(str(v["to"])), int(ceil(left))]


func _row_text(f: Dictionary, gid: String) -> String:
	var w := GameState.world()
	var buy1 := w.market.quote(port_id, gid, 1, Market.BUY, w.day(), PriceCalc.premium_bp(SaveData.faction, gid, false))
	var sell1 := w.market.quote(port_id, gid, 1, Market.SELL, w.day(), PriceCalc.MIN_PREMIUM_BP)
	return "%s   %s %s   %s %s   %s %d   %s %d" % [GameData.good_name(gid), tr("Buy"), gold_text(int(buy1["total"])) if buy1["ok"] else "-",
		tr("Sell"), gold_text(int(sell1["total"])), tr("Stock"), int(floor(w.market.stock(port_id, gid))), tr("Held"), Trade.held(f, gid)]


func _build_market(f: Dictionary) -> void:
	var cap := Voyage.capacity(f["ships"], f.get("upgrades", []))
	_vb.add_child(_label(tr("Hold %d / %d   Gold %s") % [GameState.world().cargo_units(f), cap, gold_text(SaveData.gold)], 26))
	if not AccessRules.can_trade(SaveData.faction, port_id):
		_vb.add_child(_label(reason_text("no_free_trade"), 26))
		return
	for g in GameData.port(port_id)["trades"]:
		var gid := str(g)
		var row := _button(_row_text(f, gid), Hud.C_SELECTED if gid == _good else Color.WHITE, Vector2(0, 48))
		_rows[gid] = row
		row.add_theme_font_size_override("font_size", 24)
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.pressed.connect(func() -> void:
			_good = gid
			_rebuild())
		_vb.add_child(row)
	if _good == "":
		_vb.add_child(_label(tr("Choose a good"), 26))
		return
	var sides := HBoxContainer.new()
	sides.add_theme_constant_override("separation", 12)
	_vb.add_child(sides)
	for s in [[Market.BUY, "Buy"], [Market.SELL, "Sell"]]:
		var b := _button(tr(s[1]), Hud.C_SELECTED if _side == s[0] else Color.WHITE, Vector2(180, 72))
		b.pressed.connect(func() -> void:
			_side = s[0]
			_rebuild())
		sides.add_child(b)
	var max_q := _max_qty(f)
	_slider = HSlider.new()
	_slider.min_value = 1
	_slider.max_value = maxi(1, max_q)
	_slider.step = 1
	_slider.value = mini(maxi(1, max_q), 10)
	_slider.editable = max_q > 0
	_slider.custom_minimum_size = Vector2(0, 64)
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.add_theme_icon_override("grabber", _grabber_icon())
	_slider.add_theme_icon_override("grabber_highlight", _grabber_icon())
	_slider.value_changed.connect(func(_v: float) -> void: _update_preview())
	var qrow := HBoxContainer.new()
	qrow.add_theme_constant_override("separation", 12)
	_vb.add_child(qrow)
	for step in [-1, 1]:
		var sb := _button("-" if step < 0 else "+", Color.WHITE, Vector2(72, 64))
		sb.disabled = max_q <= 0
		sb.pressed.connect(func() -> void: _slider.value += step)
		qrow.add_child(sb)
		if step < 0:
			qrow.add_child(_slider)
	var mb := _button(tr("Max"), Color.WHITE, Vector2(110, 64))
	mb.disabled = max_q <= 0
	mb.pressed.connect(func() -> void: _slider.value = _slider.max_value)
	qrow.add_child(mb)
	_preview = _label("", 26)
	_vb.add_child(_preview)
	var go := _button(tr("Confirm"), Hud.C_PLUS, Vector2(0, 80))
	go.disabled = max_q <= 0
	var gen := _gen
	go.pressed.connect(func() -> void: _confirm(gen))
	_vb.add_child(go)
	_update_preview()


## Largest quantity possible now: stock, hold space and gold for buying; units held for selling.
func _max_qty(f: Dictionary) -> int:
	if _side == Market.SELL:
		return Trade.held(f, _good)
	var w := GameState.world()
	var lo := 0   # largest affordable quantity found so far; affordability only falls as the quantity rises
	var hi := mini(Voyage.capacity(f["ships"], f.get("upgrades", [])) - w.cargo_units(f), w.market.max_qty(port_id, _good, Market.BUY))
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if Trade.buy(w, int(f["id"]), _good, mid, SaveData.faction, SaveData.gold, false)["ok"]:
			lo = mid
		else:
			hi = mid - 1
	return lo


static var _grabber: ImageTexture


## A 44 px round grabber: the default one is too small for a finger.
static func _grabber_icon() -> ImageTexture:
	if _grabber == null:
		var img := Image.create(44, 44, false, Image.FORMAT_RGBA8)
		for y in 44:
			for x in 44:
				var d := Vector2(x - 21.5, y - 21.5).length()
				if d <= 21.5:
					img.set_pixel(x, y, Hud.C_SHADOW if d > 18.0 else Hud.C_SELECTED)
		_grabber = ImageTexture.create_from_image(img)
	return _grabber


func _quote() -> Dictionary:
	var f := GameState.main_fleet()
	var q := int(_slider.value)
	if _side == Market.BUY:
		return Trade.buy(GameState.world(), int(f["id"]), _good, q, SaveData.faction, SaveData.gold, false)
	return Trade.sell(GameState.world(), int(f["id"]), _good, q, SaveData.faction, false)


func _update_preview() -> void:
	_shown_total = -1
	if _slider == null or not _slider.editable:
		if _preview != null:
			_preview.text = reason_text("no_stock" if _side == Market.BUY else "not_held")
		return
	var r := _quote()
	if not r["ok"]:
		_preview.text = reason_text(str(r["reason"]))
		return
	_shown_total = int(r["total"])
	_preview.text = tr("%d units: total %s, average %s, next unit %s") % [int(_slider.value), gold_text_exact(int(r["total"])),
		gold_text_exact(int(round(float(r["avg"])))), gold_text_exact(_next_unit(r))]
	if _side == Market.SELL:
		_preview.text += "\n" + tr("Profit %s") % gold_text_exact(int(r["profit"]))


## Price of one more unit after this trade. Selling: the next unit comes from the next lot, whose freshness may differ,
## so it is priced as the real (q + 1)-unit sale minus the q-unit one.
func _next_unit(r: Dictionary) -> int:
	if _side == Market.BUY:
		return int(r.get("next_buy", 0))
	var f := GameState.main_fleet()
	var q := int(_slider.value)
	if q + 1 > Trade.held(f, _good):
		return int(r.get("next_sell", 0))
	var r2 := Trade.sell(GameState.world(), int(f["id"]), _good, q + 1, SaveData.faction, false)
	return int(r2["total"]) - int(r["total"]) if r2["ok"] else int(r.get("next_sell", 0))


func _confirm(gen: int) -> void:
	if gen != _gen or _slider == null:
		return   # a press from an older build of this panel
	var check := _quote()
	if not check["ok"] or int(check["total"]) != _shown_total:
		_update_preview()   # the price moved since the preview was drawn: show the real one, charge nothing
		_message.text = tr("Prices changed: check the new total")
		return
	var q := int(_slider.value)
	var r := GameState.buy(_good, q) if _side == Market.BUY else GameState.sell(_good, q)
	if not r.get("ok", false):
		_rebuild()   # prices may have moved (new game day): show the fresh numbers and why it failed
		_message.text = reason_text(str(r.get("reason", "")))


func _build_departure() -> void:
	var f := GameState.main_fleet()
	var plan := GameState.world().plan_departure(int(f["id"]), port_id, SaveData.faction, SaveData.gold)
	_vb.add_child(_label(tr("From %s") % GameData.port_name(str(f["port"])), 26))
	if plan["nm"] > 0.0:
		_build_forecast(f, plan)
	if not plan["ok"]:
		_vb.add_child(_label(reason_text(str(plan["reason"])), 28))
		return
	_build_policy(f, plan)
	var go := _button(tr("Set sail"), Hud.C_PLUS, Vector2(0, 96))
	var gen := _gen
	go.pressed.connect(func() -> void:
		if gen != _gen:
			return
		var r := GameState.depart(port_id)
		if r.get("ok", false):
			close()
		else:
			_message.text = reason_text(str(r.get("reason", ""))))
	_vb.add_child(go)


const POLICY_NAMES := {"fight": "Fight", "flee": "Flee", "toll": "Pay toll"}


## §8.2: arrival, voyage cost, expected net range and trade-rule warnings for the selected fleet's hold.
func _build_forecast(f: Dictionary, plan: Dictionary) -> void:
	var w := GameState.world()
	var e := Forecast.estimate(w, f, port_id, SaveData.faction, plan)
	_dep_seconds = float(plan["seconds"])
	_dep_arrive_day = int(e["arrive_day"])
	_vb.add_child(_label(tr("%d nm, arrives in %d s (day %d), voyage cost %s") % [int(plan["nm"]), int(ceil(plan["seconds"])),
		int(e["arrive_day"]), gold_text_exact(int(plan["cost"]))], 26))
	if e["closed_on_arrival"]:
		_vb.add_child(_label(tr("Port closed on arrival: waits at sea until day %d") % int(e["sell_day"]), 24))
	if int(e["units"]) == 0:
		_vb.add_child(_label(tr("Empty hold: net %s") % gold_text_exact(int(e["net_hi"])), 26))
	else:
		var l := _label(tr("Expected net %s to %s (cargo %d, bought for %s)") % [gold_text_exact(int(e["net_lo"])),
			gold_text_exact(int(e["net_hi"])), int(e["units"]), gold_text_exact(int(e["cargo_cost"]))], 26)
		if int(e["net_hi"]) < 0:
			l.add_theme_color_override("font_color", Color("#B0413E"))
		_vb.add_child(l)
	if int(e.get("contract_fee", 0)) > 0:
		_vb.add_child(_label(tr("Contract delivery here: fee %s, the client pays the voyage") % gold_text_exact(int(e["contract_fee"])), 24))
	if not e["free_trade"]:
		_vb.add_child(_label(reason_text("no_free_trade"), 24))
	elif int(e["unsold"]) > 0:
		_vb.add_child(_label(tr("%d units cannot be sold there") % int(e["unsold"]), 24))
	if int(e["units"]) > 0:
		_vb.add_child(_label(tr("At today's stock there; the market recovers on the way"), 22))


## Pirate risk (Combat.risk) and the choice of what the fleet does if it meets them.
func _build_policy(f: Dictionary, plan: Dictionary) -> void:
	if Release.unlocked("realtime_combat", SaveData.level):
		var patrol := float(plan.get("patrol", 0.0))
		var chance := int(round(100.0 * Combat.chance(float(plan["days"]), patrol)))
		_vb.add_child(_label(tr("Pirates: %d%% chance") % chance + " · " + tr("Choose how to respond at sea"), 24))
		if patrol > 0.0:
			_vb.add_child(_label(tr("No cartaz: Portuguese patrol risk"), 24))
		return
	var pol := GameState.encounter_policy
	var r := Combat.risk(f, float(plan["days"]), float(plan["speed"]), pol)
	var txt := tr("Pirates: %d%% chance") % int(round(100.0 * float(r["chance"])))
	if float(r["chance"]) > 0.0:
		match pol:
			"toll":
				txt += "   " + tr("then %d%% of the cargo as toll") % int(int(r["loss_bp"]) / 100)
			_:
				txt += "   " + tr("then %d%% to lose %d%% of the cargo") % [int(round(100.0 * float(r["bad"]))), int(int(r["loss_bp"]) / 100)]
	_vb.add_child(_label(txt, 24))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var gen := _gen
	for p in Combat.POLICIES:
		var b := _button(tr(POLICY_NAMES[p]), Hud.C_SELECTED if p == pol else Color.WHITE, Vector2(0, 56))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 24)
		var choice: String = p
		b.pressed.connect(func() -> void:
			if gen != _gen:
				return   # a press from an older build of this panel
			GameState.encounter_policy = choice   # a session choice for every fleet (not saved)
			_rebuild())
		row.add_child(b)
	_vb.add_child(row)


func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Hud.C_TEXT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _button(text: String, color: Color, min_size: Vector2 = Vector2(0, 88)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.add_theme_font_size_override("font_size", 30)
	Hud.style_button(b, color, Hud.C_TEXT)
	return b
