class_name Hud
extends Control
## Landscape HUD skeleton (art-direction.md §5, 1920x1080 logical units, 48 safe margin left / right).
## Gold bar (top center), settings (top right), 4 menu buttons (left), zoom in / out / my position (right),
## goods bar (bottom center). M1: placement and signals only; the menus open nothing yet.
## Buttons use approved art from assets/art/ui/ when it exists, otherwise palette-coloured placeholder styles.

signal menu_pressed(id: String)
signal settings_pressed
signal shop_pressed
signal goods_selected(good_id: String)
signal routes_pressed
signal zoom_in_pressed
signal zoom_out_pressed
signal locate_pressed

const SAFE := 48.0
const MENU_SIZE := 120.0
const ROUND_SIZE := 96.0
const C_CREAM := Color("#F7EEDD")
const C_SHADOW := Color("#CDBFA6")
const C_MENU_BORDER := Color("#79522D")
const C_SELECTED := Color("#F6B23C")
const C_TEAL := Color("#2E6E72")
const C_GOLD := Color("#F7C531")
const C_PLUS := Color("#4CC35A")
const C_TEXT := Color("#4A3B2A")
const MENUS := [["fleet", "Fleet", "icon_ship"], ["cargo", "Cargo", "icon_crate"],
	["market", "Market", "icon_scales"], ["ledger", "Ledger", "icon_ledger"]]
const BASIC_MENUS := [["fleet", "Fleet", "icon_ship"], ["cargo", "Cargo", "icon_crate"], ["trade", "Trade", ""]]
const GOODS_SLOTS := 7
const GOOD_ART := "res://assets/art/goods/%s.png"

var gold_label: Label
var routes_button: Button
var menu_buttons: Dictionary = {}
var selected_menu := ""
var guide_trade := false
var goods_slots: Array[Button] = []
var selected_good := ""
var goods_page := 0
var _goods_ids: Array[String] = []
var _goods_epoch := -1
var _goods_prev: Button
var _goods_next: Button
var _goods_dots: Label


static func box(color: Color, radius: int, margin: int = 0, shadow: Color = Color(0, 0, 0, 0), shadow_px: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	if shadow_px > 0:
		sb.border_color = shadow
		sb.border_width_bottom = shadow_px
	sb.anti_aliasing = true
	return sb


static func style_button(b: Button, color: Color, font_color: Color, radius: int = 24) -> void:
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_color_override("font_color", font_color)
	b.add_theme_color_override("font_hover_color", font_color)
	b.add_theme_color_override("font_pressed_color", font_color)
	b.add_theme_stylebox_override("normal", box(color, radius, 8, C_SHADOW, 6))
	b.add_theme_stylebox_override("hover", box(color.lightened(0.05), radius, 8, C_SHADOW, 6))
	b.add_theme_stylebox_override("pressed", box(color.darkened(0.06), radius, 8, C_SHADOW, 2))
	b.add_theme_stylebox_override("disabled", box(color, radius, 8, C_SHADOW, 6))


static func art(name: String) -> Texture2D:
	var path := "res://assets/art/ui/%s.png" % name
	return load(path) if ResourceLoader.exists(path) else null


static func good_art(id: String) -> Texture2D:
	var path := GOOD_ART % id
	return load(path) if ResourceLoader.exists(path) else null


## Pins `c` to an anchor point of the screen (0..1 each axis) with its top-left at `offset` from that point.
## Containers are sized to their minimum size; the anchor keeps them in place on any aspect ratio.
static func place(c: Control, anchor: Vector2, offset: Vector2, size: Vector2 = Vector2.ZERO) -> void:
	var sz := size if size != Vector2.ZERO else c.get_combined_minimum_size()
	c.anchor_left = anchor.x
	c.anchor_right = anchor.x
	c.anchor_top = anchor.y
	c.anchor_bottom = anchor.y
	c.offset_left = offset.x
	c.offset_top = offset.y
	c.offset_right = offset.x + sz.x
	c.offset_bottom = offset.y + sz.y


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE   # empty HUD space passes touches to the globe
	_build_gold_bar()
	_build_routes_button()
	_build_settings()
	_build_menu()
	_build_zoom()
	_build_goods_bar()
	update_gold()
	update_routes()


func _build_routes_button() -> void:
	routes_button = Button.new()
	routes_button.text = tr("Auto routes")
	routes_button.add_theme_font_size_override("font_size", 30)
	style_button(routes_button, C_CREAM, C_TEXT)
	routes_button.pressed.connect(func() -> void: routes_pressed.emit())
	add_child(routes_button)
	place(routes_button, Vector2(0.5, 0.0), Vector2(220, 24), Vector2(220, 88))


func update_routes() -> void:
	routes_button.visible = GameState.auto_routes_open()


func _icon_button(size: float, icon: String, fallback: String, font_size: int, color: Color = C_CREAM) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(size, size)
	b.size = Vector2(size, size)
	style_button(b, color, C_TEXT, int(size * 0.3))
	var tex := art(icon)
	if tex != null:
		b.icon = tex
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		b.text = fallback
		b.add_theme_font_size_override("font_size", font_size)
	return b


func _build_gold_bar() -> void:
	var bar := PanelContainer.new()
	bar.name = "GoldBar"
	bar.add_theme_stylebox_override("panel", box(C_TEAL, 40, 10, C_SHADOW, 0))
	add_child(bar)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	bar.add_child(hb)
	var coin := TextureRect.new()
	coin.custom_minimum_size = Vector2(60, 60)
	coin.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	coin.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	coin.texture = art("icon_coin")
	if coin.texture == null:
		var dot := Panel.new()
		dot.custom_minimum_size = Vector2(60, 60)
		dot.add_theme_stylebox_override("panel", box(C_GOLD, 30))
		hb.add_child(dot)
	else:
		hb.add_child(coin)
	gold_label = Label.new()
	gold_label.custom_minimum_size = Vector2(220, 0)
	gold_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gold_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	gold_label.add_theme_font_size_override("font_size", 40)
	gold_label.add_theme_color_override("font_color", Color.WHITE)
	hb.add_child(gold_label)
	var plus := _icon_button(60, "icon_plus", "+", 40, C_PLUS)
	plus.add_theme_color_override("font_color", Color.WHITE)
	plus.pressed.connect(func() -> void: shop_pressed.emit())
	hb.add_child(plus)
	var sz := bar.get_combined_minimum_size()
	place(bar, Vector2(0.5, 0.0), Vector2(-sz.x * 0.5, 24))
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH


func _build_settings() -> void:
	var b := _icon_button(ROUND_SIZE, "icon_settings", "⚙", 44)
	b.name = "Settings"
	place(b, Vector2(1.0, 0.0), Vector2(-SAFE - ROUND_SIZE, 24), Vector2(ROUND_SIZE, ROUND_SIZE))
	b.pressed.connect(func() -> void: settings_pressed.emit())
	add_child(b)


func _build_menu() -> void:
	var vb := VBoxContainer.new()
	vb.name = "Menu"
	vb.add_theme_constant_override("separation", 20)
	add_child(vb)
	var menus := BASIC_MENUS if Release.BASIC_GAME else MENUS
	for m in menus:
		var b := _icon_button(MENU_SIZE, m[2], tr(m[1]), 30)
		b.tooltip_text = tr(m[1])
		b.pressed.connect(_on_menu.bind(m[0]))
		vb.add_child(b)
		menu_buttons[m[0]] = b
	set_selected_menu(selected_menu)
	var h := menus.size() * MENU_SIZE + (menus.size() - 1) * 20
	place(vb, Vector2(0.0, 0.5), Vector2(SAFE, -h * 0.5), Vector2(MENU_SIZE, h))


func _on_menu(id: String) -> void:
	set_selected_menu("" if selected_menu == id else id)
	menu_pressed.emit(id)


func set_selected_menu(id: String) -> void:
	selected_menu = id
	for k in menu_buttons:
		var button: Button = menu_buttons[k]
		style_button(button, C_SELECTED if k == selected_menu or (guide_trade and k == "trade") else C_CREAM, C_TEXT, int(MENU_SIZE * 0.3))
		for state in ["normal", "hover", "pressed", "disabled"]:
			var panel := button.get_theme_stylebox(state) as StyleBoxFlat
			panel.border_color = C_MENU_BORDER
			panel.set_border_width_all(3)
			panel.shadow_color = Color(C_MENU_BORDER, 0.25)
			panel.shadow_size = 4
			panel.shadow_offset = Vector2(0, 2 if state == "pressed" else 4)


func _build_zoom() -> void:
	var vb := VBoxContainer.new()
	vb.name = "Zoom"
	vb.add_theme_constant_override("separation", 16)
	add_child(vb)
	var defs := [["icon_zoom_in", "+", zoom_in_pressed], ["icon_zoom_out", "−", zoom_out_pressed], ["icon_locate", "◎", locate_pressed]]
	for z in defs:
		var b := _icon_button(ROUND_SIZE, z[0], z[1], 48)
		var sig: Signal = z[2]
		b.pressed.connect(func() -> void: sig.emit())
		vb.add_child(b)
	var h := 3 * ROUND_SIZE + 2 * 16
	place(vb, Vector2(1.0, 0.5), Vector2(-SAFE - ROUND_SIZE, -h * 0.5), Vector2(ROUND_SIZE, h))


func _build_goods_bar() -> void:
	var bar := PanelContainer.new()
	bar.name = "GoodsBar"
	var sb := box(Color("#E6F4F1"), 56, 14)
	sb.border_color = C_TEAL
	sb.set_border_width_all(6)
	bar.add_theme_stylebox_override("panel", sb)
	add_child(bar)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	bar.add_child(vb)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	vb.add_child(hb)
	_goods_prev = _icon_button(88, "icon_arrow_left", "‹", 46)
	_goods_prev.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_goods_prev.pressed.connect(change_goods_page.bind(-1))
	hb.add_child(_goods_prev)
	for i in GOODS_SLOTS:
		var slot := Button.new()
		slot.custom_minimum_size = Vector2(126, 116)
		slot.expand_icon = true
		slot.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		slot.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		slot.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		slot.add_theme_constant_override("icon_max_width", 64)
		slot.add_theme_font_size_override("font_size", 28)
		style_button(slot, Color.WHITE, C_TEXT, 22)
		slot.pressed.connect(_pick_goods_slot.bind(i))
		hb.add_child(slot)
		goods_slots.append(slot)
	_goods_next = _icon_button(88, "icon_arrow_right", "›", 46)
	_goods_next.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_goods_next.pressed.connect(change_goods_page.bind(1))
	hb.add_child(_goods_next)
	_goods_dots = Label.new()
	_goods_dots.text = "●"
	_goods_dots.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_goods_dots.add_theme_font_size_override("font_size", 22)
	_goods_dots.add_theme_color_override("font_color", C_TEAL)
	vb.add_child(_goods_dots)
	var sz := bar.get_combined_minimum_size()
	place(bar, Vector2(0.5, 1.0), Vector2(-sz.x * 0.5, -sz.y - 16))

	GameState.changed.connect(update_goods)
	update_goods()


func update_goods() -> void:
	var ids := {}
	for port in GameState.world().unlocked_ports:
		for good in GameData.port(port).get("trades", []):
			ids[good] = true
	var all_goods: Array[String] = []
	for good in GameData.goods:
		var id: String = good["id"]
		if ids.has(id):
			all_goods.append(id)
	if _goods_epoch != SaveData.world_epoch:
		_goods_epoch = SaveData.world_epoch
		goods_page = 0
		if selected_good != "":
			selected_good = ""
			goods_selected.emit("")
	if _goods_ids != all_goods:
		_goods_ids = all_goods
		goods_page = mini(goods_page, _page_count() - 1)
	_render_goods_page()


func _page_count() -> int:
	return maxi(1, ceili(float(_goods_ids.size()) / GOODS_SLOTS))


func change_goods_page(step: int) -> void:
	goods_page = clampi(goods_page + step, 0, _page_count() - 1)
	_render_goods_page()


## Also used by Snap to drive the same selection as a slot press.
func toggle_good(id: String) -> void:
	if GameData.good(id).is_empty():
		return
	selected_good = "" if selected_good == id else id
	_render_goods_page()
	goods_selected.emit(selected_good)


func _pick_goods_slot(slot: int) -> void:
	var index := goods_page * GOODS_SLOTS + slot
	if index < _goods_ids.size():
		toggle_good(_goods_ids[index])


func _render_goods_page() -> void:
	for i in goods_slots.size():
		var index := goods_page * GOODS_SLOTS + i
		var id := _goods_ids[index] if index < _goods_ids.size() else ""
		var button := goods_slots[i]
		button.disabled = id == ""
		button.modulate.a = 0.0 if id == "" else 1.0
		button.text = GameData.good_name(id)
		button.tooltip_text = button.text
		button.icon = good_art(id) if id != "" else null
		style_button(button, C_SELECTED if id == selected_good else Color.WHITE, C_TEXT, 22)
	_goods_prev.disabled = goods_page == 0
	_goods_next.disabled = goods_page == _page_count() - 1
	var dots := PackedStringArray()
	for page in _page_count():
		dots.append("●" if page == goods_page else "○")
	_goods_dots.text = "  ".join(dots)
	get_node("GoodsBar").visible = not _goods_ids.is_empty()


func update_gold() -> void:
	if gold_label != null:
		gold_label.text = _thousands(SaveData.gold_whole())


static func _thousands(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out
