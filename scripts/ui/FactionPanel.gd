class_name FactionPanel
extends Control
## First-launch faction choice (design.md §8.0, art-direction.md §5): a big panel over the globe with one card per
## faction in a horizontal scroll. Choosing emits `chosen(faction_id)`; Main saves it and zooms to the start port.

signal chosen(faction_id: String)

var cards: Dictionary = {}   # faction id -> start Button
var error_label: Label   # shown when the choice could not be saved


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP   # the globe underneath does not react while the panel is open
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.2, 0.25, 0.25)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Hud.box(Hud.C_CREAM, 48, 36, Hud.C_SHADOW, 10))
	center.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 28)
	panel.add_child(vb)
	var title := Label.new()
	title.text = tr("Choose your nation")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 56)
	title.add_theme_color_override("font_color", Hud.C_TEXT)
	vb.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(1320, 520)
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 30)
	scroll.add_child(row)
	for f in GameData.playable_factions(stage_name):
		row.add_child(_card(f))
	error_label = _label("", 28, Color("#C0453F"))
	error_label.visible = false
	vb.add_child(error_label)


var stage_name := Release.STAGE


func show_error(text: String) -> void:
	error_label.text = text
	error_label.visible = true


func _card(f: Dictionary) -> Control:
	var id := str(f["id"])
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(420, 500)
	card.add_theme_stylebox_override("panel", Hud.box(Color.WHITE, 36, 28, Hud.C_SHADOW, 8))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 18)
	card.add_child(vb)
	var emblem := Panel.new()   # M3: faction emblem art (art-direction.md §6)
	emblem.custom_minimum_size = Vector2(0, 150)
	emblem.add_theme_stylebox_override("panel", Hud.box(Color(str(f.get("color", "#7CC47F"))), 28))
	vb.add_child(emblem)
	vb.add_child(_label(GameData.faction_name(id), 44, Hud.C_TEXT))
	vb.add_child(_label(tr("Start port: %s") % GameData.port_name(str(f["start_port"])), 28, Hud.C_TEAL))
	var bonus := _label(tr(str(f.get("bonus", ""))), 24, Hud.C_TEXT)
	bonus.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bonus.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(bonus)
	var b := Button.new()
	b.text = tr("Start here")
	b.custom_minimum_size = Vector2(0, 96)
	b.add_theme_font_size_override("font_size", 36)
	Hud.style_button(b, Hud.C_SELECTED, Color.WHITE, 30)
	b.pressed.connect(func() -> void: chosen.emit(id))
	vb.add_child(b)
	cards[id] = b
	return card


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
