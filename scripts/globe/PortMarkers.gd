class_name PortMarkers
extends Control
## Port dots and names over the globe (design.md §2.2). Whenever the view or the viewport size changes, the ports are
## projected to screen space and a "visible list" is built; drawing and tap tests use the same list, so a port that is not drawn can never be tapped.
## Visibility: n·c > R/d visible, R/d < n·c <= R/d + fade band drawn faded and not tappable.
## Tap: nearest visible port within markers.tapRadius (logical units); 2+ ports in range -> a choice list.
## Ports projected outside the viewport are dropped (a dot partly over the edge is drawn, but only on-screen ports are tappable).
## All positions are in the viewport's logical coordinates (the same space as touch events).

signal port_tapped(port_id: String)
signal projection_changed

const DOT_COLOR := Color("#1F5E63")
const DOT_RIM := Color.WHITE
const NAME_OUTLINE := Color("#2E6E72")
const LOCKED_TINT := Color(0.55, 0.55, 0.55, 0.7)   # dot of a port in a closed sea: grey, see-through
const DOT_RADIUS := {0: 9.0, 1: 10.0, 2: 12.0}
const LABEL_LIMIT := {0: 0, 1: 6, 2: 99}   # names shown per zoom level, biggest ports first

var camera: Camera3D
var globe: Node3D
var cam_ctl: GlobeCamera
var visible_ports: Array = []   # [{"id", "pos": Vector2, "alpha": float, "tappable": bool, "size": int}]
var highlight_id := ""
var guide_id := ""
var dot_texture: Texture2D = null   # assets/art/map/port_dot.png once the approved art exists
var _font: Font
var _chooser: PanelContainer


func setup(cam: Camera3D, globe_node: Node3D, ctl: GlobeCamera) -> void:
	camera = cam
	globe = globe_node
	cam_ctl = ctl
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_font = get_theme_default_font()
	if ResourceLoader.exists("res://assets/art/map/port_dot.png"):
		dot_texture = load("res://assets/art/map/port_dot.png")
	cam_ctl.view_changed.connect(refresh)
	cam_ctl.double_tapped.connect(func(_p: Vector2) -> void: close_chooser())
	GameState.changed.connect(refresh)
	get_viewport().size_changed.connect(refresh)   # a new aspect ratio moves every projected point
	refresh()


## Zoom level (design.md §2.1 table): 0 = whole globe, 1 = region, 2 = close.
func zoom_level() -> int:
	if cam_ctl.d > 2.4:
		return 0
	if cam_ctl.d > 1.6:
		return 1
	return 2


func refresh() -> void:
	visible_ports = compute_visible()
	queue_redraw()
	projection_changed.emit()


## The visible list for the current view. Level 0 shows only the major ports (size >= 4).
func compute_visible(all_sizes: bool = false) -> Array:
	var out: Array = []
	var r_over_d := 1.0 / cam_ctl.d
	var band := Settings.f("markers", "fadeBand")
	var c := camera.global_position.normalized()
	var lvl := zoom_level()
	var screen_rect := camera.get_viewport().get_visible_rect()
	var drawn_rect := screen_rect.grow(DOT_RADIUS[2] + 4.0)
	for p in GameData.ports:
		var size := int(p.get("size", 1))
		if not all_sizes and lvl == 0 and size < 4 and p["port_id"] != guide_id:
			continue
		var n: Vector3 = globe.quaternion * GameData.port_vec(str(p["port_id"]))
		var vis := GlobeMath.visibility(n, c, r_over_d, band)
		if vis <= 0.0:
			continue
		var screen := camera.unproject_position(n)
		if not drawn_rect.has_point(screen):
			continue
		out.append({"id": str(p["port_id"]), "pos": screen, "alpha": 1.0 if vis >= 1.0 else 0.45,
			"tappable": vis >= 1.0 and screen_rect.has_point(screen), "size": size,
			"locked": _is_locked(str(p["port_id"]))})
	return out


func _is_locked(id: String) -> bool:
	if SaveData.faction == "":
		return false
	if Release.BASIC_GAME:
		return not GameState.world().port_unlocked(id)
	return not AccessRules.sea_open(SaveData.faction, id)


static func draw_lock(target: CanvasItem, center: Vector2, size: float, color: Color) -> void:
	target.draw_arc(center - Vector2(0, size * 0.12), size * 0.27, PI, TAU, 12, color, size * 0.10, true)
	target.draw_rect(Rect2(center - Vector2(size * 0.38, size * 0.10), Vector2(size * 0.76, size * 0.60)), color)


## Tappable ports within the tap radius of a screen position, nearest first.
func ports_at(screen_pos: Vector2) -> Array:
	var radius := Settings.f("markers", "tapRadius")
	var hits: Array = []
	for v in visible_ports:
		if not v["tappable"]:
			continue
		var dist: float = (v["pos"] as Vector2).distance_to(screen_pos)
		if dist <= radius:
			hits.append({"id": v["id"], "dist": dist})
	hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
	return hits.map(func(h: Dictionary) -> String: return h["id"])


## Called with GlobeCamera.tapped. Returns true when the tap hit a port (one, or a choice list for several).
func handle_tap(screen_pos: Vector2) -> bool:
	close_chooser()
	var ids := ports_at(screen_pos)
	if ids.is_empty():
		return false
	if ids.size() == 1:
		_select(ids[0])
	else:
		_open_chooser(ids, screen_pos)
	return true


func _select(id: String) -> void:
	close_chooser()
	highlight_id = id
	queue_redraw()
	port_tapped.emit(id)


func _open_chooser(ids: Array, at: Vector2) -> void:
	_chooser = PanelContainer.new()
	_chooser.add_theme_stylebox_override("panel", Hud.box(Color("#F7EEDD"), 24, 16))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_chooser.add_child(vb)
	var title := Label.new()
	title.text = tr("Choose a port")
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color("#4A3B2A"))
	vb.add_child(title)
	for id in ids:
		var b := Button.new()
		b.text = GameData.port_name(id)
		b.custom_minimum_size = Vector2(280, 88)
		b.add_theme_font_size_override("font_size", 28)
		Hud.style_button(b, Color("#FFFFFF"), Color("#4A3B2A"))
		b.pressed.connect(_select.bind(id))
		vb.add_child(b)
	add_child(_chooser)
	_chooser.mouse_filter = Control.MOUSE_FILTER_STOP
	_chooser.reset_size()
	var vp := get_viewport_rect().size
	var sz := _chooser.get_combined_minimum_size()
	_chooser.position = Vector2(clampf(at.x + 24, 48, vp.x - sz.x - 48), clampf(at.y - sz.y * 0.5, 48, vp.y - sz.y - 48))


func close_chooser() -> void:
	if _chooser != null:
		_chooser.queue_free()
		_chooser = null


func chooser_open() -> bool:
	return _chooser != null


func _draw() -> void:
	var lvl := zoom_level()
	var r: float = DOT_RADIUS[lvl]
	var ordered := visible_ports.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["size"] > b["size"])
	var labels_left: int = LABEL_LIMIT[lvl]
	var taken: Array[Rect2] = []   # dots and labels already placed: a label that would overlap one is skipped
	for v in ordered:
		taken.append(Rect2(v["pos"] - Vector2(r, r), Vector2(r, r) * 2.0))
	for v in ordered:
		var pos: Vector2 = v["pos"]
		var a: float = v["alpha"]
		var tint: Color = LOCKED_TINT if v.get("locked", false) else Color.WHITE   # a closed sea (design.md §7.4)
		if v["id"] == guide_id:
			draw_arc(pos, r + 9.0, 0, TAU, 32, Hud.C_SELECTED, 5.0, true)
		var rr := r * (1.25 if v["id"] == highlight_id else 1.0)
		if Release.BASIC_GAME and SaveData.faction != "":
			_draw_basic_marker(v, pos, rr, a)
		elif dot_texture != null:
			var s := Vector2(rr, rr) * 2.6
			draw_texture_rect(dot_texture, Rect2(pos - s * 0.5, s), false, Color(tint, a * tint.a))
		else:
			draw_circle(pos, rr + 3.0, Color(DOT_RIM * tint, a * tint.a))
			draw_circle(pos, rr, Color(DOT_COLOR * tint, a * tint.a))
		if labels_left > 0 and v["tappable"] and (not Release.BASIC_GAME or not v["locked"]):
			var rect := _name_rect(GameData.port_name(v["id"]), pos, rr)
			if taken.all(func(o: Rect2) -> bool: return not o.grow(4).intersects(rect)):
				taken.append(rect)
				labels_left -= 1
				_draw_name(GameData.port_name(v["id"]), rect, a * tint.a)


func _draw_basic_marker(v: Dictionary, pos: Vector2, r: float, alpha: float) -> void:
	var row := GameData.port(v["id"])
	var controller := str(row["controller"]) if row.get("controller") != null else str(row.get("ruler", ""))
	var faction_color := Color(str(GameData.faction(controller).get("color", "#1F5E63")))
	draw_circle(pos, r + 2.0, Color(Color.WHITE, alpha))
	draw_circle(pos, r, Color(Color("#737D7C") if v["locked"] else faction_color, alpha))
	if v["locked"]:
		draw_lock(self, pos, r * 1.55, Color(Color.WHITE, alpha))


const NAME_FS := 24


## Screen rect of a port name drawn above its dot.
func _name_rect(text: String, dot: Vector2, r: float) -> Rect2:
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_FS).x
	var h := _font.get_height(NAME_FS)
	return Rect2(dot.x - w * 0.5, dot.y - r - 10 - h, w, h)


func _draw_name(text: String, rect: Rect2, a: float) -> void:
	var fs := NAME_FS
	var p := Vector2(rect.position.x, rect.position.y + _font.get_ascent(fs))
	draw_string_outline(_font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 8, Color(NAME_OUTLINE, a))
	draw_string(_font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, a))
