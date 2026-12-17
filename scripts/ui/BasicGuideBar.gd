class_name BasicGuideBar
extends PanelContainer

signal focus_requested

const CAPTIONS := ["Tap a port", "Buy a cheap good", "Sail to another port", "Sell at a higher price",
	"Unlock a new port", "Try automatic trading"]

var _caption: Label
var _step_label: Label
var _focus: Button


func _ready() -> void:
	add_theme_stylebox_override("panel", Hud.box(Hud.C_CREAM, 28, 10, Hud.C_SHADOW, 6))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	add_child(row)
	_step_label = _label(26)
	_step_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_step_label.custom_minimum_size.x = 52
	row.add_child(_step_label)
	_caption = _label(32)
	_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_caption)
	_focus = Button.new()
	_focus.custom_minimum_size = Vector2(88, 88)
	_focus.icon = Hud.art("icon_locate")
	_focus.expand_icon = true
	_focus.tooltip_text = tr("Show guide port")
	Hud.style_button(_focus, Color.WHITE, Hud.C_TEXT)
	_focus.pressed.connect(func() -> void: focus_requested.emit())
	row.add_child(_focus)
	var skip := Button.new()
	skip.text = tr("Skip guide")
	skip.custom_minimum_size = Vector2(112, 88)
	skip.add_theme_font_size_override("font_size", 25)
	Hud.style_button(skip, Color.WHITE, Hud.C_TEXT)
	row.add_child(skip)
	skip.pressed.connect(GameState.guide_skip)
	Hud.place(self, Vector2(1.0, 0.0), Vector2(-756, 8), Vector2(595, 108))
	refresh()


func refresh() -> void:
	var step := BasicGuide.step()
	visible = GameState.active() and step < BasicGuide.DONE
	if visible:
		_focus.visible = BasicGuide.target_port() != ""
		_step_label.text = "%d/6" % (step + 1)
		_caption.text = tr("Wait for your ship to arrive") if step == BasicGuide.SELL and GameState.main_fleet().get("state") == "sailing" else tr(CAPTIONS[step])


func _label(font_size: int) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Hud.C_TEXT)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label
