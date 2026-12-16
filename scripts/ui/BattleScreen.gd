class_name BattleScreen
extends Control
## Naval encounter and real-time steering. The world owns the battle state.

const SEA := Color("#194D62")
const ARENA := Vector2(1000, 580)

var _field: ColorRect
var _title: Label
var _hint: Label
var _actions: HBoxContainer
var _phase := ""
var _error := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var backdrop := ColorRect.new()
	backdrop.color = Color("#142C3B")
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	_title = _label(44)
	add_child(_title)
	Hud.place(_title, Vector2(0.5, 0.5), Vector2(-500, -450), Vector2(1000, 64))
	_field = ColorRect.new()
	_field.color = SEA
	add_child(_field)
	Hud.place(_field, Vector2(0.5, 0.5), -ARENA / 2.0, ARENA)
	_field.gui_input.connect(_steer)
	_field.draw.connect(_draw_arena)
	_hint = _label(28)
	add_child(_hint)
	Hud.place(_hint, Vector2(0.5, 0.5), Vector2(-500, 410), Vector2(1000, 42))
	_actions = HBoxContainer.new()
	_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	_actions.add_theme_constant_override("separation", 14)
	add_child(_actions)
	Hud.place(_actions, Vector2(0.5, 0.5), Vector2(-500, 306), Vector2(1000, 88))
	_process(0.0)


func _process(_delta: float) -> void:
	var f := GameState.world().engaged_fleet()
	if f.is_empty():
		hide()
		return
	var b: Dictionary = f["voyage"]["battle"]
	_title.text = tr("Fleet %d at sea") % int(f["id"])
	if f["voyage"].get("opponent") == "patrol":
		_title.text += " · " + tr("Portuguese patrol")
	_hint.text = _error if _error != "" else tr("Tap the water to steer") if b["phase"] == "fight" else tr("Choose how to respond")
	if b["phase"] != _phase:
		_phase = b["phase"]
		_show_actions()
	_field.queue_redraw()


func _show_actions() -> void:
	for child in _actions.get_children():
		_actions.remove_child(child)
		child.queue_free()
	var entries := [["fight", "Fight"], ["flee", "Flee"], ["toll", "Pay toll"]] if _phase == "offer" else (
		[["volley", "Focused volley"], ["smoke", "Smoke screen"], ["board", "Board"]])
	for pair in entries:
		var button := Button.new()
		button.text = tr(pair[1])
		button.custom_minimum_size = Vector2(210, 88)
		button.add_theme_font_size_override("font_size", 31)
		Hud.style_button(button, Hud.C_CREAM, Hud.C_TEXT)
		_actions.add_child(button)
		button.pressed.connect(_action.bind(pair[0]))


func _action(key: String) -> void:
	var result := GameState.battle_action(key)
	_error = "" if result["ok"] else tr({
		"board_range": "Close in and weaken the enemy hull to board",
		"skill_pending": "This skill is already active or used",
		"save_failed": "Could not save. Check free storage and try again.",
	}.get(result["reason"], "Choose how to respond"))


func _steer(event: InputEvent) -> void:
	if _phase != "fight":
		return
	var pressed: bool = (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed) \
		or (event is InputEventScreenTouch and event.pressed)
	if pressed or event is InputEventScreenDrag:
		var b: Dictionary = GameState.world().engaged_fleet().get("voyage", {}).get("battle", {})
		if not b.is_empty():
			GameState.steer_battle((event.position - Vector2(float(b["x"]), float(b["y"]))).angle())
			_error = ""
			_field.accept_event()


func _draw_arena() -> void:
	var f := GameState.world().engaged_fleet()
	if f.is_empty():
		return
	var v: Dictionary = f["voyage"]
	var b: Dictionary = v["battle"]
	for i in range(1, 10):
		_field.draw_line(Vector2(i * 100.0, 0), Vector2(i * 100.0, ARENA.y), Color("#28637A"))
	for i in range(1, 6):
		_field.draw_line(Vector2(0, i * 100.0), Vector2(ARENA.x, i * 100.0), Color("#28637A"))
	var wind := Vector2.from_angle(float(b["wind"]))
	var at := Vector2(110, 70)
	_field.draw_line(at, at + wind * 54.0, Color.WHITE, 5, true)
	_field.draw_line(at + wind * 54.0, at + wind.rotated(0.28) * 34.0, Color.WHITE, 5, true)
	_field.draw_line(at + wind * 54.0, at + wind.rotated(-0.28) * 34.0, Color.WHITE, 5, true)
	_field.draw_string(ThemeDB.fallback_font, Vector2(35, 45), tr("Wind"), HORIZONTAL_ALIGNMENT_LEFT, -1, 25)
	var player := Vector2(float(b["x"]), float(b["y"]))
	if float(b["smoke"]) > 0.0:
		_field.draw_circle(player, 54.0, Color(0.92, 0.95, 0.97, 0.35))
	_ship(player, float(b["angle"]), float(b["hp"]) / Combat.fleet_hull(f), Color("#71DFB4"))
	_ship(Vector2(float(b["enemy_x"]), float(b["enemy_y"])), float(b["enemy_angle"]),
		float(b["enemy_hp"]) / float(Combat.pirate(int(v["seed"]))["hull"]), Color("#F29A80"))


func _ship(at: Vector2, heading: float, health: float, color: Color) -> void:
	var shape := PackedVector2Array([Vector2(29, 0), Vector2(-11, -17), Vector2(-24, -10),
		Vector2(-24, 10), Vector2(-11, 17)])
	for i in shape.size():
		shape[i] = at + shape[i].rotated(heading)
	_field.draw_colored_polygon(shape, color)
	_field.draw_rect(Rect2(at + Vector2(-30, -40), Vector2(60, 7)), Color("#142C3B"))
	_field.draw_rect(Rect2(at + Vector2(-30, -40), Vector2(60 * clampf(health, 0.0, 1.0), 7)), color)


func _label(font_size: int) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
