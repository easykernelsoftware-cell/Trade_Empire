class_name FleetInfoPanel
extends PanelContainer

signal closed
signal good_pressed(id: String)
signal locate_pressed(id: int)

const WIDTH := 510.0
const TOUCH := Vector2(88, 88)
const SHIP_ART := {
	"sloop": preload("res://assets/art/ships/sloop.png"),
	"caravel": preload("res://assets/art/ships/caravel.png"),
	"junk": preload("res://assets/art/ships/junk.png"),
}

var cargo_mode := false
var _body: VBoxContainer
var _heading: Label
var _status: Label
var _key: Array = []
var _buy_button: Button
var _buying := false


func _ready() -> void:
	add_theme_stylebox_override("panel", Hud.box(Hud.C_CREAM, 32, 22, Hud.C_SHADOW, 8))
	anchor_bottom = 1.0
	offset_left = Hud.SAFE + Hud.MENU_SIZE + 24
	offset_right = offset_left + WIDTH
	offset_top = 208
	offset_bottom = -200
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var header := HBoxContainer.new()
	box.add_child(header)
	var title := _label(tr("Cargo") if cargo_mode else tr("Fleet"), 44)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var x := _button("×")
	header.add_child(x)
	x.pressed.connect(close)
	if cargo_mode:
		_heading = _label("", 34)
		box.add_child(_heading)
		_status = _label("", 28)
		box.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 8)
	scroll.add_child(_body)
	if not cargo_mode:
		_status = _label("", 24)
		box.add_child(_status)
		_buy_button = _button(tr("Buy ship"))
		box.add_child(_buy_button)
		_buy_button.pressed.connect(_toggle_shipyard)
	GameState.changed.connect(refresh)
	GameState.fleet_selected.connect(refresh)
	refresh()


func close() -> void:
	hide()
	closed.emit()
	queue_free()


func refresh() -> void:
	var f := GameState.main_fleet()
	if f.is_empty():
		return
	if cargo_mode:
		var capacity := Voyage.capacity(f["ships"], f.get("upgrades", []))
		_heading.text = tr("Hold %d / %d") % [GameState.world().cargo_units(f), capacity]
		_refresh_cargo(f)
	else:
		_refresh_fleets(f)


func _refresh_cargo(f: Dictionary) -> void:
	var totals := {}
	for lot in f["cargo"]:
		var good: String = lot["good"]
		totals[good] = int(totals.get(good, 0)) + int(lot["qty"])
	if _key == [SaveData.world_epoch, f["id"], totals]:
		return
	_key = [SaveData.world_epoch, f["id"], totals]
	_clear_rows()
	_status.text = tr("The hold is empty") if totals.is_empty() else ""
	_status.visible = totals.is_empty()
	for item in GameData.goods:
		var id: String = item["id"]
		if not totals.has(id):
			continue
		var row := _button("%s   ×%d" % [GameData.good_name(id), totals[id]])
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.icon = Hud.good_art(id)
		row.expand_icon = true
		row.add_theme_constant_override("icon_max_width", 60)
		_body.add_child(row)
		row.pressed.connect(func() -> void: good_pressed.emit(id))


func _clear_rows() -> void:
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()


func _refresh_fleets(selected: Dictionary) -> void:
	_clear_rows()
	_status.text = ""
	_status.hide()
	_buy_button.text = tr("Back to fleet") if _buying else tr("Buy ship")
	if _buying:
		_show_shipyard(selected)
		return
	for f in GameState.world().fleets:
		for i in f["ships"].size():
			_add_ship_row(f, i, f["id"] == selected["id"])


func _add_ship_row(f: Dictionary, index: int, selected: bool) -> void:
	var row := HBoxContainer.new()
	_body.add_child(row)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var id := int(f["id"])
	var name_text := "%s %d" % [GameData.ship_name(f["ships"][index]), id]
	if f["ships"].size() > 1:
		name_text += "-%d" % (index + 1)
	info.add_child(_label(name_text, 30))
	var state := tr("Docked")
	if TradeLoop.running(f) or AutoRoutes.running(f):
		state = tr("Trading")
	elif f["state"] == "sailing":
		state = tr("Sailing")
	elif f["state"] == "waiting":
		state = tr("Waiting to dock")
	info.add_child(_label(state, 24))
	var locate := _button(tr("Locate ship"))
	if selected:
		Hud.style_button(locate, Hud.C_SELECTED, Hud.C_TEXT)
	row.add_child(locate)
	locate.pressed.connect(func() -> void: locate_pressed.emit(id))


func _toggle_shipyard() -> void:
	_buying = not _buying
	refresh()


func _show_shipyard(f: Dictionary) -> void:
	if GameState.world().fleets.size() >= World.MAX_FLEETS:
		_body.add_child(_label(tr("Ship limit reached"), 28))
		return
	var port := SaveData.start_port if SaveData.start_port != "" else str(f.get("port", ""))
	_body.add_child(_label(tr("New ship appears at %s") % GameData.port_name(port), 28))
	_body.add_child(_label(tr("Gold %s") % PortPanel.gold_text_exact(SaveData.gold), 26))
	for ship in Shipyard.catalog():
		var plan := Shipyard.plan(GameState.world(), SaveData.faction, SaveData.gold, port, ship, int(f["id"]))
		var offer := _button("%s · %s" % [GameData.ship_name(ship), PortPanel.gold_text_exact(int(plan["price"]))])
		var capacity := Voyage.capacity([ship])
		var speed := float(GameData.ship(ship).get("speed", 0.0))
		offer.text += "\n" + tr("Cargo %d · Base speed %.1f kn") % [capacity, speed]
		offer.alignment = HORIZONTAL_ALIGNMENT_LEFT
		offer.icon = SHIP_ART.get(ship)
		offer.expand_icon = true
		offer.add_theme_constant_override("icon_max_width", 72)
		offer.add_theme_constant_override("h_separation", 12)
		offer.disabled = not plan["ok"]
		_body.add_child(offer)
		offer.pressed.connect(func() -> void: _buy_ship(ship, port))


func _buy_ship(ship: String, port: String) -> void:
	if not _buying:
		return
	_buying = false
	var result := GameState.buy_ship(ship, port)
	if not result.get("ok", false):
		_buying = true
		refresh()
		_status.text = PortPanel.reason_text(str(result.get("reason", "")))
		_status.show()


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Hud.C_TEXT)
	return label


func _button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = TOUCH
	button.add_theme_font_size_override("font_size", 28)
	Hud.style_button(button, Color.WHITE, Hud.C_TEXT)
	return button
