class_name PortPriceBubbles
extends Control
## Screen-space price labels use the marker projection and the same rectangles for drawing and tapping.

const LOW := Color("#28764D")
const HIGH := Color("#A46B06")
const EDGE := Color("#408183")
const COMPACT_HEIGHT := 72.0
const DETAIL_HEIGHT := 88.0

var selected_good := ""
var bubbles: Array[Dictionary] = []
var _markers: PortMarkers
var _hud: Hud
var _font: Font
var _icon: Texture2D
var _prices: Dictionary = {}
var _lowest := 0
var _highest := 0


func setup(markers: PortMarkers, hud: Hud) -> void:
	_markers = markers
	_hud = hud
	_font = get_theme_default_font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_markers.projection_changed.connect(refresh)
	var goods_bar: Control = _hud.get_node("GoodsBar")
	goods_bar.item_rect_changed.connect(refresh)


func set_good(id: String) -> void:
	selected_good = id
	_icon = Hud.good_art(id) if id != "" else null
	_prices.clear()
	_lowest = 0
	_highest = 0
	if id != "":
		for port in GameData.ports:
			var pid: String = port["port_id"]
			if GameData.market(pid, id).is_empty():
				continue
			var price := Market.fixed_price(pid, id)
			if _prices.is_empty():
				_lowest = price
				_highest = price
			_prices[pid] = price
			_lowest = mini(_lowest, price)
			_highest = maxi(_highest, price)
	refresh()


func refresh() -> void:
	bubbles.clear()
	if not _prices.is_empty():
		var compact := _markers.zoom_level() == 0
		var reserved: Array[Rect2] = []
		for name in ["GoodsBar", "GoldBar", "Menu", "Zoom", "Settings"]:
			var control: Control = _hud.get_node(name)
			if control.visible:
				reserved.append(control.get_global_rect().grow(6.0))
		var bounds := get_viewport_rect().grow(-12.0)
		bubbles = _place_bubbles(_markers.compute_visible(true), compact, bounds, reserved)
	queue_redraw()


func _place_bubbles(projected: Array, compact: bool, bounds: Rect2, reserved: Array[Rect2]) -> Array[Dictionary]:
	var choices: Array[Dictionary] = []
	for point in projected:
		var id: String = point["id"]
		if not _prices.has(id):
			continue
		var item: Dictionary = point.duplicate()
		var price := int(_prices[id])
		item["price"] = price
		item["edge"] = _price_edge(price)
		item["compact"] = compact
		choices.append(item)
	choices.sort_custom(_higher_priority)

	var placed: Array[Dictionary] = []
	var occupied := reserved.duplicate()
	for choice in choices:
		var rect := _find_rect(choice, bounds, occupied)
		if not rect.has_area():
			continue
		choice["rect"] = rect
		placed.append(choice)
		occupied.append(rect.grow(2.0))
	return placed


func _price_edge(price: int) -> int:
	if _lowest == _highest:
		return 0
	if price == _lowest:
		return -1
	return 1 if price == _highest else 0


func _higher_priority(a: Dictionary, b: Dictionary) -> bool:
	var a_edge: bool = a["edge"] != 0
	var b_edge: bool = b["edge"] != 0
	if a_edge != b_edge:
		return a_edge
	if a["locked"] != b["locked"]:
		return not a["locked"]
	if a["size"] != b["size"]:
		return a["size"] > b["size"]
	return a["id"] < b["id"]


func _find_rect(item: Dictionary, bounds: Rect2, occupied: Array[Rect2]) -> Rect2:
	var compact: bool = item["compact"]
	var width := _bubble_width(item)
	var height := COMPACT_HEIGHT if compact else DETAIL_HEIGHT
	var dot: Vector2 = item["pos"]
	var gap := 19.0 if compact or item["locked"] else 50.0
	var first := Vector2(dot.x - width * 0.5, dot.y - gap - height)
	var offsets := [Vector2.ZERO, Vector2(0.0, height + gap + 20.0)]
	if not compact:
		offsets.append(Vector2(-width * 0.7, 0.0))
		offsets.append(Vector2(width * 0.7, 0.0))
		offsets.append(Vector2(0.0, -height - 8.0))
		offsets.append(Vector2(-width * 0.7, height + gap + 20.0))
		offsets.append(Vector2(width * 0.7, height + gap + 20.0))
	for offset in offsets:
		var pos: Vector2 = first + offset
		pos.x = clampf(pos.x, bounds.position.x, bounds.end.x - width)
		var rect := Rect2(pos, Vector2(width, height))
		if bounds.encloses(rect) and occupied.all(func(other: Rect2) -> bool: return not other.intersects(rect)):
			return rect
	return Rect2()


func _bubble_width(item: Dictionary) -> float:
	var compact: bool = item["compact"]
	var price_width := _font.get_string_size(PortPanel.gold_text(item["price"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 28 if compact else 36).x
	var badge_width := _font.get_string_size(_edge_label(item["edge"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x
	var icon_width := 40.0 if compact else 48.0
	var lock_width := 25.0 if item["locked"] else 0.0
	return ceili(maxf(price_width, badge_width) + icon_width + lock_width + 28.0)


func _edge_label(edge: int) -> String:
	if edge < 0:
		return tr("Lowest price")
	return tr("Highest price") if edge > 0 else ""


func port_at(screen_position: Vector2) -> String:
	for item in bubbles:
		var rect: Rect2 = item["rect"]
		if rect.has_point(screen_position):
			return item["id"]
	# Preserve a minimum 88-unit target in the compact view. A visible card always wins over expanded targets.
	for item in bubbles:
		var rect: Rect2 = item["rect"]
		if item["compact"] and rect.grow_individual(0.0, 8.0, 0.0, 8.0).has_point(screen_position):
			return item["id"]
	return ""


func _draw() -> void:
	for item in bubbles:
		var alpha := _bubble_alpha(item)
		_draw_tail(item["rect"], item["pos"], Color(Color("#FFF9E9"), alpha), Color(_bubble_color(item), alpha))
	for item in bubbles:
		_draw_bubble(item)


func _bubble_color(item: Dictionary) -> Color:
	var edge: int = item["edge"]
	return LOW if edge < 0 else (HIGH if edge > 0 else EDGE)


func _bubble_alpha(item: Dictionary) -> float:
	return (0.67 if item["locked"] else 1.0) * float(item["alpha"])


func _draw_bubble(item: Dictionary) -> void:
	var rect: Rect2 = item["rect"]
	var compact: bool = item["compact"]
	var locked: bool = item["locked"]
	var edge := int(item["edge"])
	var alpha := _bubble_alpha(item)
	var color := _bubble_color(item)
	var sb := Hud.box(Color(Color("#FFF9E9"), alpha), 16)
	sb.border_color = Color(color, alpha)
	sb.set_border_width_all(3 if edge == 0 else 5)
	draw_style_box(sb, rect)

	var icon_size := 40.0 if compact else 48.0
	var content_x := rect.position.x + 12.0
	if _icon != null:
		var icon_rect := Rect2(Vector2(content_x, rect.get_center().y - icon_size * 0.5), Vector2.ONE * icon_size)
		draw_texture_rect(_icon, icon_rect, false, Color(Color.WHITE, alpha))
	var price_size := 28 if compact else 36
	var text_x := content_x + icon_size + 6.0
	var price_y := rect.get_center().y if edge == 0 else rect.get_center().y - 10.0
	_draw_centered_line(PortPanel.gold_text(item["price"]), Vector2(text_x, price_y), price_size, Color(Hud.C_TEXT, alpha))
	if edge != 0:
		_draw_centered_line(_edge_label(edge), Vector2(text_x, price_y + 24.0), 21, Color(color, alpha))
	if locked:
		PortMarkers.draw_lock(self, Vector2(rect.end.x - 16.0, rect.get_center().y), 18.0, Color(Hud.C_TEXT, alpha))


func _draw_centered_line(label: String, at: Vector2, font_size: int, color: Color) -> void:
	var baseline := at.y + (_font.get_ascent(font_size) - _font.get_descent(font_size)) * 0.5
	draw_string(_font, Vector2(at.x, baseline), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _draw_tail(rect: Rect2, dot: Vector2, fill: Color, edge: Color) -> void:
	var above := rect.get_center().y < dot.y
	var y := rect.end.y - 1.0 if above else rect.position.y + 1.0
	var x := clampf(dot.x, rect.position.x + 18.0, rect.end.x - 18.0)
	var direction := 1.0 if above else -1.0
	var tip := Vector2(move_toward(x, dot.x, 15.0), y + 12.0 * direction)
	var triangle := PackedVector2Array([Vector2(x - 9.0, y), tip, Vector2(x + 9.0, y)])
	if tip.distance_to(dot) > 48.0:
		draw_line(tip, tip.move_toward(dot, tip.distance_to(dot) - 12.0), edge, 1.8, true)
	draw_colored_polygon(triangle, fill)
	draw_polyline(triangle, edge, 2.0, true)
