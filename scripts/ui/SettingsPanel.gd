class_name SettingsPanel
extends Control
## Settings (top-right button) instead of a main menu (design.md §8.0): language, cloud save, new game.
## Slides in from the right, at most 45% of the screen width (art-direction.md §5).

signal new_game_requested
signal closed

const WIDTH := 620.0

var _confirm: Control
var cloud_label: Label
var cloud_button: Button   # null when the cloud backup is off (desktop, no Play Games)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.2)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			close())
	add_child(dim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Hud.box(Hud.C_CREAM, 40, 36, Hud.C_SHADOW, 8))
	panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -WIDTH - Hud.SAFE
	panel.offset_right = -Hud.SAFE
	panel.offset_top = 140
	panel.offset_bottom = -140
	add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 22)
	panel.add_child(vb)
	vb.add_child(_label(tr("Settings"), 48))
	if not Release.BASIC_GAME and GameState.active():
		var level := _label("", 26)
		vb.add_child(level)
		var refresh := func() -> void:
			level.text = tr("Level %d · XP %.0f / %.0f") % [SaveData.level, SaveData.xp, Experience.needed(SaveData.level)]
		GameState.changed.connect(refresh)
		tree_exiting.connect(func() -> void: GameState.changed.disconnect(refresh))
		refresh.call()
	vb.add_child(_label(tr("Language"), 28))
	var langs := HBoxContainer.new()
	langs.add_theme_constant_override("separation", 16)
	vb.add_child(langs)
	for l in Loc.LANGS:
		var b := _button(str(l[1]), Hud.C_SELECTED if Loc.lang == l[0] else Color.WHITE)
		b.pressed.connect(_set_lang.bind(str(l[0])))
		langs.add_child(b)
	cloud_label = _label("", 24)
	vb.add_child(cloud_label)
	if CloudSave.is_active():
		cloud_button = _button("", Color.WHITE)
		cloud_button.pressed.connect(func() -> void: CloudSave.act())
		vb.add_child(cloud_button)
	_refresh_cloud()
	CloudSave.state_changed.connect(_refresh_cloud)   # disconnected automatically when the panel is freed
	if OS.is_debug_build():
		_add_debug(vb)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(spacer)
	var ng := _button(tr("New game"), Color("#E8605A"))
	ng.add_theme_color_override("font_color", Color.WHITE)
	ng.pressed.connect(_ask_new_game)
	vb.add_child(ng)
	var close_b := _button(tr("Close"), Color.WHITE)
	close_b.pressed.connect(close)
	vb.add_child(close_b)


func _refresh_cloud() -> void:
	cloud_label.text = CloudSave.status_text() if CloudSave.is_active() else ""
	if cloud_button != null:
		cloud_button.text = CloudSave.action_text()
		cloud_button.disabled = not CloudSave.can_act()


## Debug builds only: globe texture comparison (design.md §2.1, §12.4) and a frame-time readout.
func _add_debug(vb: VBoxContainer) -> void:
	vb.add_child(_label("DEBUG  globe SDF", 24))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	vb.add_child(row)
	var globe: GlobeView = get_tree().current_scene.get_node_or_null("Globe")
	for key in ["4k", "2k", "4k_etc2", "2k_etc2"]:
		var b := _button(key, Hud.C_SELECTED if Settings.data["globe"]["sdf"] == key else Color.WHITE)
		b.custom_minimum_size = Vector2(120, 88)
		b.add_theme_font_size_override("font_size", 22)
		b.pressed.connect(func() -> void:
			Settings.data["globe"]["sdf"] = key
			if globe != null:
				globe.set_sdf(key)
			close())
		row.add_child(b)
	var fps_row := HBoxContainer.new()
	fps_row.add_theme_constant_override("separation", 8)
	vb.add_child(fps_row)
	for f in [30, 60]:
		var b := _button("%d fps" % f, Hud.C_SELECTED if Engine.max_fps == f else Color.WHITE)
		b.custom_minimum_size = Vector2(120, 88)
		b.add_theme_font_size_override("font_size", 22)
		b.pressed.connect(func() -> void:
			Engine.max_fps = f
			close())
		fps_row.add_child(b)
	var perf := _label("", 22)
	vb.add_child(perf)
	var timer := Timer.new()
	timer.wait_time = 0.5
	timer.autostart = true
	timer.timeout.connect(func() -> void:
		perf.text = "%d fps  %.1f ms  vram %.1f MiB" % [Performance.get_monitor(Performance.TIME_FPS),
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	add_child(timer)


func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Hud.C_TEXT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _button(text: String, color: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(200, 88)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 30)
	Hud.style_button(b, color, Hud.C_TEXT, 26)
	return b


func _set_lang(code: String) -> void:
	Loc.set_lang(code)
	get_tree().reload_current_scene.call_deferred()   # every label was built in the old language


func _ask_new_game() -> void:
	if _confirm != null:
		return
	_confirm = CenterContainer.new()
	_confirm.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_confirm)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Hud.box(Color.WHITE, 36, 36, Hud.C_SHADOW, 8))
	_confirm.add_child(p)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(720, 0)
	vb.add_theme_constant_override("separation", 24)
	p.add_child(vb)
	vb.add_child(_label(tr("Start a new game? Your current progress is lost."), 30))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 20)
	vb.add_child(hb)
	var yes := _button(tr("YES"), Color("#E8605A"))
	yes.pressed.connect(func() -> void:
		new_game_requested.emit()
		close())
	hb.add_child(yes)
	var no := _button(tr("NO"), Hud.C_CREAM)
	no.pressed.connect(func() -> void:
		_confirm.queue_free()
		_confirm = null)
	hb.add_child(no)


func close() -> void:
	closed.emit()
	queue_free()
