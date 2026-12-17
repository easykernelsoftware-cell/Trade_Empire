class_name PortMarkers
extends Control
## Port badges and names over the globe (design.md §2.2). Whenever the view or the viewport size changes, the ports are
## projected to screen space and a "visible list" is built; drawing and tap tests use the same list, so a port that is not drawn can never be tapped.
## Visibility: n·c > R/d visible, R/d < n·c <= R/d + fade band drawn faded and not tappable.
## Tap: nearest visible port within markers.tapRadius (logical units); 2+ ports in range -> a choice list.
## Ports projected outside the viewport are dropped (a dot partly over the edge is drawn, but only on-screen ports are tappable).
## All positions are in the viewport's logical coordinates (the same space as touch events).

signal port_tapped(port_id: String)
signal projection_changed

const BADGE_NORMAL := preload("res://assets/art/map/port_badge_normal.png")
const BADGE_SELECTED := preload("res://assets/art/map/port_badge_selected.png")
const BADGE_LOCKED := preload("res://assets/art/map/port_badge_locked.png")
const DOT_RADIUS := {0: 9.0, 1: 10.0, 2: 12.0}
const BADGE_CULL_MARGIN := 46.0
const LABEL_LIMIT := {0: 0, 1: 6, 2: 99}   # names shown per zoom level, biggest ports first

var camera: Camera3D
var globe: Node3D
var cam_ctl: GlobeCamera
var visible_ports: Array = []   # [{"id", "pos": Vector2, "alpha": float, "tappable": bool, "size": int}]
var highlight_id := ""
var guide_id := ""
var _font: Font
var _name_plate: StyleBoxFlat
var _selected_name_plate: StyleBoxFlat
var _chooser: PanelContainer
var _price_label_ids: Dictionary = {}


func setup(cam: Camera3D, globe_node: Node3D, ctl: GlobeCamera) -> void:
	camera = cam
	globe = globe_node
	cam_ctl = ctl
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_font = get_theme_default_font()
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_name_plate = Hud.box(Color("#FFF0CA"), 7)
	_name_plate.border_color = Color("#79522D")
	_name_plate.set_border_width_all(2)
	_selected_name_plate = Hud.box(Color("#FFF0CA"), 7)
	_selected_name_plate.border_color = Color("#D99124")
	_selected_name_plate.set_border_width_all(3)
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


func set_price_label_ids(ids: Dictionary) -> void:
	if _price_label_ids == ids:
		return
	_price_label_ids = ids
	queue_redraw()


## The visible list for the current view. Level 0 shows only the major ports (size >= 4).
func compute_visible(all_sizes: bool = false) -> Array:
	var out: Array = []
	var r_over_d := 1.0 / cam_ctl.d
	var band := Settings.f("markers", "fadeBand")
	var c := camera.global_position.normalized()
	var lvl := zoom_level()
	var screen_rect := camera.get_viewport().get_visible_rect()
	var drawn_rect := screen_rect.grow(BADGE_CULL_MARGIN)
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
	var taken: Array[Rect2] = []   # Badges and labels already placed.
	for v in ordered:
		var rr := r * (1.25 if v["id"] == highlight_id else 1.0)
		taken.append(_badge_rect(v["pos"], rr))
		_draw_badge(v, taken.back())
	for i in ordered.size():
		var v: Dictionary = ordered[i]
		if _price_label_ids.has(v["id"]):
			continue
		if labels_left > 0 and v["tappable"] and (not Release.BASIC_GAME or not v["locked"]):
			var name_text := GameData.port_name(v["id"])
			var rect := _name_rect(name_text, taken[i])
			if not _label_fits(rect, taken):
				rect.position.x = taken[i].position.x - rect.size.x - 5.0
			if _label_fits(rect, taken):
				taken.append(rect)
				labels_left -= 1
				_draw_name(name_text, rect, v["id"] == highlight_id)


func _badge_rect(pos: Vector2, r: float) -> Rect2:
	var size := Vector2(1.0, 1.1) * r * 3.1
	# The pointer tip, rather than the center of the badge, marks the port coordinate.
	return Rect2(pos - size * Vector2(0.5, 0.87), size)


func _draw_badge(v: Dictionary, rect: Rect2) -> void:
	if v["id"] == guide_id:
		var center := rect.position + rect.size * Vector2(0.5, 0.41)
		draw_arc(center, rect.size.x * 0.52, 0, TAU, 32, Hud.C_SELECTED, 4.0, true)
	var badge := BADGE_NORMAL
	if v["locked"]:
		badge = BADGE_LOCKED
	elif v["id"] == highlight_id:
		badge = BADGE_SELECTED
	draw_texture_rect(badge, rect, false, Color(Color.WHITE, float(v["alpha"])))


const NAME_FS := 24


func _name_rect(text: String, badge: Rect2) -> Rect2:
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_FS).x + 18.0
	var h := _font.get_height(NAME_FS) + 4.0
	return Rect2(badge.end.x + 5.0, badge.position.y + badge.size.y * 0.41 - h * 0.5, w, h)


func _label_fits(rect: Rect2, taken: Array[Rect2]) -> bool:
	return get_viewport_rect().encloses(rect) and taken.all(
		func(other: Rect2) -> bool: return not other.grow(4).intersects(rect))


func _draw_name(text: String, rect: Rect2, selected: bool) -> void:
	draw_style_box(_selected_name_plate if selected else _name_plate, rect)
	var p := rect.position + Vector2(9.0, 2.0 + _font.get_ascent(NAME_FS))
	draw_string(_font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_FS, Hud.C_TEXT)
