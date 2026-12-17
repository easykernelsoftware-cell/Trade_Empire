class_name PortPriceBubbles
extends Control
## Screen-space price labels use the marker projection and the same rectangles for drawing and tapping.

const LOW := Color("#28764D")
const HIGH := Color("#A46B06")
const EDGE := Color("#5C9FBC")
const HEADER := Color("#174364")
const PAPER := Color("#FFF8E9")
const INK := Color("#183B53")
const ANCHOR_ART := preload("res://assets/art/map/price_anchor.png")
const COMPACT_HEIGHT := 72.0
const DETAIL_HEIGHT := 88.0
const LOCK_ART := preload("res://assets/art/map/price_padlock.png")
const LOCK_SIZE := 30.0
const ANCHOR_SIZE := 18.0
const PAD := 10.0
const COLUMN_GAP := 8.0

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
	var label_ids := {}
	for item in bubbles:
		label_ids[item["id"]] = true
	_markers.set_price_label_ids(label_ids)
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
	if width > bounds.size.x:
		return Rect2()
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
	var price_width := _text_width(_price_label(item["price"]), 26 if compact else 32)
	var badge_width := _text_width(_edge_label(item["edge"]), 16 if compact else 18)
	var header_width := ANCHOR_SIZE + COLUMN_GAP + _text_width(GameData.port_name(item["id"]), 20 if compact else 23)
	var body_width := (32.0 if compact else 40.0) + COLUMN_GAP + maxf(price_width, badge_width)
	if item["locked"]:
		body_width += (24.0 if compact else LOCK_SIZE) + COLUMN_GAP
	return ceilf(maxf(header_width, body_width) + PAD * 2.0)


func _text_width(label: String, font_size: int) -> float:
	return _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x


static func _price_label(cents: int) -> String:
	return PortPanel.gold_text(cents).trim_suffix("G")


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
		var rect: Rect2 = item["rect"]
		var dot: Vector2 = item["pos"]
		var alpha := float(item["alpha"])
		var fill := PAPER if rect.get_center().y < dot.y else HEADER
		_draw_tail(rect, dot, Color(fill, alpha), Color(_bubble_color(item), alpha))
	for item in bubbles:
		_draw_bubble(item)


func _bubble_color(item: Dictionary) -> Color:
	var edge: int = item["edge"]
	return LOW if edge < 0 else (HIGH if edge > 0 else EDGE)


func _draw_bubble(item: Dictionary) -> void:
	var rect: Rect2 = item["rect"]
	var compact: bool = item["compact"]
	var alpha := float(item["alpha"])
	var color := _bubble_color(item)
	var sb := Hud.box(Color(PAPER, alpha), 14)
	sb.border_color = Color(color, alpha)
	sb.set_border_width_all(2)
	sb.shadow_color = Color(INK, 0.22 * alpha)
	sb.shadow_size = 3
	sb.shadow_offset = Vector2(0, 2)
	draw_style_box(sb, rect)

	var header_height := 27.0 if compact else 32.0
	var header_rect := Rect2(rect.position + Vector2(2, 2), Vector2(rect.size.x - 4, header_height))
	var header := Hud.box(Color(HEADER, alpha), 12)
	header.corner_radius_bottom_left = 0
	header.corner_radius_bottom_right = 0
	draw_style_box(header, header_rect)
	var header_center := header_rect.get_center().y
	var content_x := rect.position.x + PAD
	var anchor_rect := Rect2(Vector2(content_x, header_center - ANCHOR_SIZE * 0.5), Vector2.ONE * ANCHOR_SIZE)
	draw_texture_rect(ANCHOR_ART, anchor_rect, false, Color(Color.WHITE, alpha))
	_draw_centered_line(GameData.port_name(item["id"]), Vector2(anchor_rect.end.x + COLUMN_GAP, header_center),
		20 if compact else 23, Color(Color.WHITE, alpha))
	_draw_price_row(item, header_rect.end.y, alpha)


func _draw_price_row(item: Dictionary, body_top: float, alpha: float) -> void:
	var rect: Rect2 = item["rect"]
	var compact: bool = item["compact"]
	var icon_size := 32.0 if compact else 40.0
	var body_center := (body_top + rect.end.y - 2.0) * 0.5
	var content_x := rect.position.x + PAD
	if _icon != null:
		var icon_rect := Rect2(Vector2(content_x, body_center - icon_size * 0.5), Vector2.ONE * icon_size)
		draw_texture_rect(_icon, icon_rect, false, Color(Color.WHITE, alpha))
	var label := _edge_label(item["edge"])
	var text_x := content_x + icon_size + COLUMN_GAP
	var price_y := body_center if label.is_empty() else body_center - (7.0 if compact else 9.0)
	_draw_centered_line(_price_label(item["price"]), Vector2(text_x, price_y), 26 if compact else 32, Color(INK, alpha))
	if not label.is_empty():
		var badge_y := body_center + (12.0 if compact else 14.0)
		_draw_centered_line(label, Vector2(text_x, badge_y), 16 if compact else 18, Color(_bubble_color(item), alpha))
	if item["locked"]:
		var lock_height := 24.0 if compact else LOCK_SIZE
		var size := LOCK_ART.get_size() * (lock_height / LOCK_ART.get_height())
		var center := Vector2(rect.end.x - PAD - lock_height * 0.5, body_center)
		draw_texture_rect(LOCK_ART, Rect2(center - size * 0.5, size), false, Color(Color.WHITE, alpha))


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
