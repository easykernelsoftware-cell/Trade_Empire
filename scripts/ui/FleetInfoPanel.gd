class_name FleetInfoPanel
extends PanelContainer

signal closed
signal good_pressed(id: String)
signal locate_pressed

const WIDTH := 510.0
const TOUCH := Vector2(88, 88)

var cargo_mode := false
var _body: VBoxContainer
var _heading: Label
var _status: Label
var _key: Array = []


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
	_heading = _label("", 34)
	box.add_child(_heading)
	_status = _label("", 28)
	box.add_child(_status)
	if cargo_mode:
		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		box.add_child(scroll)
		_body = VBoxContainer.new()
		_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_body.add_theme_constant_override("separation", 8)
		scroll.add_child(_body)
	else:
		var locate := _button(tr("Locate ship"))
		box.add_child(locate)
		locate.pressed.connect(func() -> void: locate_pressed.emit())
	GameState.changed.connect(refresh)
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
		var names := PackedStringArray()
		for ship in f["ships"]:
			names.append(GameData.ship_name(ship))
		_heading.text = " / ".join(names)
		_update_location(f)


func _refresh_cargo(f: Dictionary) -> void:
	var totals := {}
	for lot in f["cargo"]:
		var good: String = lot["good"]
		totals[good] = int(totals.get(good, 0)) + int(lot["qty"])
	if _key == [SaveData.world_epoch, totals]:
		return
	_key = [SaveData.world_epoch, totals]
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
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


func _process(_delta: float) -> void:
	if not cargo_mode and is_visible_in_tree():
		var f := GameState.main_fleet()
		if not f.is_empty():
			_update_location(f)


func _update_location(f: Dictionary) -> void:
	var location := tr("Docked at %s") % GameData.port_name(f["port"])
	if f["state"] == "sailing":
		var v: Dictionary = f["voyage"]
		var remaining := maxi(0, ceili(float(v["eta"]) - GameState.world().game_seconds))
		location = tr("Sailing to %s · %d s left") % [GameData.port_name(str(v["to"])), remaining]
	if _status.text != location:
		_status.text = location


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
