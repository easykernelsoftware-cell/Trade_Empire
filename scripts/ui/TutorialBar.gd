class_name TutorialBar
extends PanelContainer
## The first-session guide line under the gold bar (design.md §8.1): the step's text, "Next" on the first and last
## steps, "Skip" always. Main highlights the step's port on the globe (Tutorial.target_port).

signal step_shown(port_id: String)   # the port the current step points at ("" = none)

var _label: Label
var _next: Button
var _skip: Button


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(Hud.C_CREAM, 0.95)
	sb.set_corner_radius_all(18)
	sb.content_margin_left = 24
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	add_theme_stylebox_override("panel", sb)
	Hud.place(self, Vector2(0.0, 0.0), Vector2(190, 116), Vector2(730, 0))   # left of the port screen (x 930+)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	add_child(row)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 26)
	_label.add_theme_color_override("font_color", Hud.C_TEXT)
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_label)
	_next = _small(tr("Next"), Hud.C_PLUS)
	_next.pressed.connect(_on_next)
	row.add_child(_next)
	_skip = _small(tr("Skip"), Color.WHITE)
	_skip.pressed.connect(func() -> void: GameState.tutorial_set(Tutorial.DONE))
	row.add_child(_skip)
	GameState.tutorial_changed.connect(refresh)
	GameState.changed.connect(_on_game_changed)
	GameState.fleet_selected.connect(_on_game_changed)
	refresh()


func _small(text: String, color: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(120, 56)
	b.add_theme_font_size_override("font_size", 24)
	Hud.style_button(b, color, Hud.C_TEXT)
	return b


func _on_game_changed() -> void:
	GameState.tutorial_check()   # emits tutorial_changed (-> refresh) when the step moved on


func _on_next() -> void:
	match SaveData.tutorial:
		Tutorial.LOOK:
			GameState.tutorial_set(Tutorial.OPEN_HOME)
		Tutorial.GOAL:
			GameState.tutorial_set(Tutorial.DONE)


func refresh() -> void:
	var step := SaveData.tutorial
	visible = step != Tutorial.DONE and SaveData.faction != ""
	if not visible:
		step_shown.emit("")
		return
	_label.text = Tutorial.text(step, SaveData.faction)
	_next.visible = step == Tutorial.LOOK or step == Tutorial.GOAL
	_next.text = tr("OK") if step == Tutorial.GOAL else tr("Next")
	_skip.visible = step != Tutorial.GOAL
	step_shown.emit(Tutorial.target_port(step, SaveData.faction))
