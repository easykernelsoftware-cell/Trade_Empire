class_name FleetOverlay
extends Control
## The player's fleets over the globe: route lines while at sea and a ship marker at each position (design.md §8.1);
## the fleet the player controls is drawn in the main colour, the other one (§11.1, two fleets) in OTHER.
## Same projection and visibility rule as PortMarkers; drawn every frame while sailing (the fleet moves).
## Position at sea = fraction of the voyage time along the route's length (great-circle segments).

const LINE := Color("#F6B23C")
const SHIP := Color("#E8605A")
const OTHER := Color("#4A90C8")
const SAILING_SHIPS := {
	"sloop": preload("res://assets/art/ships/sloop_sailing.png"),
	"caravel": preload("res://assets/art/ships/caravel_sailing.png"),
	"junk": preload("res://assets/art/ships/junk_sailing.png"),
}
const SAIL_FLUTTER := preload("res://shaders/sail_flutter.gdshader")
const SAIL_AREAS := {
	"sloop": Vector4(0.31, 0.54, 0.16, 0.20),
	"caravel": Vector4(0.45, 0.45, 0.14, 0.21),
	"junk": Vector4(0.46, 0.40, 0.21, 0.23),
}
const SHIP_SIZE_CLOSE := 90.0
const SHIP_SIZE_ZOOMED_OUT := 46.0

var camera: Camera3D
var globe: GlobeView
var cam_ctl: GlobeCamera
var _ship_sprites: Dictionary = {}
var _coast_image: Image
var _water_routes: Dictionary = {}


func setup(cam: Camera3D, globe_node: GlobeView, ctl: GlobeCamera) -> void:
	camera = cam
	globe = globe_node
	cam_ctl = ctl
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cam_ctl.view_changed.connect(queue_redraw)
	GameState.changed.connect(queue_redraw)
	GameState.fleet_selected.connect(queue_redraw)


func _create_ship_sprite() -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var sail_material := ShaderMaterial.new()
	sail_material.shader = SAIL_FLUTTER
	sprite.material = sail_material
	add_child(sprite)
	return sprite


var _drawn_key := ""
const POPUP_SECONDS := 1.2
const POPUP_GAP := 0.3
const POPUP_SLOT := 150.0
var _popups: Array = []   # load / unload popups over ships (§0.1.8): {fleet, good, qty, start (real seconds), slot}
var _popup_world: World   # popups belong to this world; a replaced world drops them


## Redraw while a fleet sails (it moves) and once whenever a fleet's state, port or voyage or the selection changes.
func _process(_delta: float) -> void:
	var key := str(GameState.main_fleet().get("id", 0))
	var moving := false
	for f in GameState.world().fleets:
		var wait := _route_wait(f)
		key += "|%s:%s:%s:%s:%s" % [f["id"], f["state"], f["port"], f.get("voyage", {}).get("id", ""), wait]
		moving = moving or str(f["state"]) == "sailing"
	if _take_cargo_events():
		moving = true
	if key != _drawn_key or moving:
		_drawn_key = key
		queue_redraw()


## Moves World.cargo_events into staggered popups; true while any popup is still showing.
func _take_cargo_events() -> bool:
	var w := GameState.world()
	var now := Time.get_ticks_msec() / 1000.0
	if w != _popup_world:
		_popup_world = w
		_popups.clear()
	if not w.cargo_events.is_empty():
		var start := now
		for popup in _popups:
			start = maxf(start, float(popup["start"]) + POPUP_GAP)
		for event in w.cargo_events:
			var fleet := int(event["fleet"])
			var slot := 0   # side by side while an earlier popup of the same ship is still up
			for popup in _popups:
				if int(popup["fleet"]) == fleet and float(popup["start"]) + POPUP_SECONDS > start:
					slot = maxi(slot, int(popup["slot"]) + 1)
			_popups.append({"fleet": fleet, "good": str(event["good"]), "qty": int(event["qty"]), "start": start, "slot": slot})
			start += POPUP_GAP
		w.cargo_events.clear()
	_popups = _popups.filter(func(popup: Dictionary) -> bool: return now - float(popup["start"]) <= POPUP_SECONDS)
	return not _popups.is_empty()


## Fleet position along the original voyage geometry.
static func fleet_vec(f: Dictionary, game_seconds: float) -> Vector3:
	if f.get("state", "") != "sailing":
		return GameData.port_vec(str(f.get("port", "")))
	var v: Dictionary = f["voyage"]
	var pts := GameData.routes.points(str(v["from"]), str(v["to"]))
	if pts.size() < 2:
		return GameData.port_vec(str(v["to"]))
	var segments := PackedVector3Array()
	for i in pts.size() - 1:
		segments.append(_point_vec(pts[i]))
		segments.append(_point_vec(pts[i + 1]))
	return _voyage_position(v, game_seconds, segments)


func map_position(f: Dictionary, game_seconds: float) -> Vector3:
	if f.get("state") == "sailing":
		var segments := _water_route(f["voyage"])
		if not segments.is_empty():
			return _voyage_position(f["voyage"], game_seconds, segments)
	return fleet_vec(f, game_seconds)


static func _point_vec(p: Array) -> Vector3:
	return GlobeMath.to_vec(float(p[0]), float(p[1]))


static func _voyage_position(v: Dictionary, game_seconds: float, segments: PackedVector3Array) -> Vector3:
	var elapsed := game_seconds - float(v["depart"])
	var frac := clampf(elapsed / maxf(0.001, float(v["seconds"])), 0.0, 1.0)
	var lens: Array = []
	var total := 0.0
	for i in range(0, segments.size(), 2):
		var l := segments[i].angle_to(segments[i + 1])
		lens.append(l)
		total += l
	var want := frac * total
	for i in lens.size():
		if want <= lens[i] or i == lens.size() - 1:
			return segments[i * 2].slerp(segments[i * 2 + 1], clampf(want / maxf(1e-9, lens[i]), 0.0, 1.0))
		want -= lens[i]
	return segments[-1]


func _water_route(v: Dictionary) -> PackedVector3Array:
	if _coast_image != globe.coast_image:
		_coast_image = globe.coast_image
		_water_routes.clear()
	var key := RouteDb.key(str(v["from"]), str(v["to"]))
	if not _water_routes.has(key):
		_water_routes[key] = _clip_route(GameData.routes.points(str(v["from"]), str(v["to"])), _coast_image)
	return _water_routes[key]


static func _clip_route(pts: Array, coast: Image) -> PackedVector3Array:
	var segments := PackedVector3Array()
	for i in pts.size() - 1:
		var a := _point_vec(pts[i])
		var b := _point_vec(pts[i + 1])
		var steps := maxi(2, ceili(a.angle_to(b) * coast.get_width() / PI))
		var prev := a
		var was_water := _is_water(coast, a)
		var start := a
		for j in range(1, steps + 1):
			var point := a.slerp(b, float(j) / steps)
			var water := _is_water(coast, point)
			if water and not was_water:
				start = _shore_point(coast, point, prev)
			elif was_water and not water:
				segments.append(start)
				segments.append(_shore_point(coast, prev, point))
			prev = point
			was_water = water
		if was_water:
			segments.append(start)
			segments.append(b)
	return segments


static func _shore_point(coast: Image, water: Vector3, land: Vector3) -> Vector3:
	for i in 8:
		var mid := water.slerp(land, 0.5)
		if _is_water(coast, mid):
			water = mid
		else:
			land = mid
	return water


static func _is_water(coast: Image, point: Vector3) -> bool:
	var ll := GlobeMath.to_latlon(point)
	var w := coast.get_width()
	var h := coast.get_height()
	var x := (ll.y / 360.0 + 0.5) * w - 0.5
	var y := clampf((0.5 - ll.x / 180.0) * h - 0.5, 0.0, h - 1.0)
	var x0 := posmod(floori(x), w)
	var x1 := (x0 + 1) % w
	var y0 := floori(y)
	var y1 := mini(y0 + 1, h - 1)
	var top := lerpf(coast.get_pixel(x0, y0).r, coast.get_pixel(x1, y0).r, fposmod(x, 1.0))
	var bottom := lerpf(coast.get_pixel(x0, y1).r, coast.get_pixel(x1, y1).r, fposmod(x, 1.0))
	# Leave a fraction of a texel for the antialiased shoreline in the globe shader.
	return lerpf(top, bottom, y - y0) < 0.48


func _project(v: Vector3) -> Variant:
	var n: Vector3 = globe.quaternion * v
	if GlobeMath.visibility(n, camera.global_position.normalized(), 1.0 / cam_ctl.d, 0.0) <= 0.0:
		return null
	return camera.unproject_position(n)


func _draw() -> void:
	if camera == null:
		return
	var main := GameState.main_fleet()
	for id in _ship_sprites.keys():
		var sprite: Sprite2D = _ship_sprites[id]
		if GameState.world().fleet(id).is_empty():
			sprite.queue_free()
			_ship_sprites.erase(id)
		else:
			sprite.hide()
	for f in GameState.world().fleets:
		if f["id"] != main.get("id"):
			_draw_fleet(f, OTHER)
	if not main.is_empty():
		_draw_fleet(main, SHIP)   # on top
	_draw_popups()


func _draw_popups() -> void:
	var w := GameState.world()
	var now := Time.get_ticks_msec() / 1000.0
	var font := ThemeDB.fallback_font
	for popup in _popups:
		var age := now - float(popup["start"])
		var f := w.fleet(int(popup["fleet"]))
		if age < 0.0 or age > POPUP_SECONDS or f.is_empty():
			continue
		var pos: Variant = _project(map_position(f, w.game_seconds))
		if pos == null or not get_viewport_rect().has_point(pos):
			continue   # the ship itself is off screen
		var alpha := 1.0 - clampf((age - 0.8) / 0.4, 0.0, 1.0)
		var at: Vector2 = pos + Vector2(-44.0 + POPUP_SLOT * int(popup["slot"]), -96.0 - 48.0 * age / POPUP_SECONDS)
		var art := Hud.good_art(str(popup["good"]))
		if art != null:
			draw_texture_rect(art, Rect2(at, Vector2(52, 52)), false, Color(1, 1, 1, alpha))
		var qty := int(popup["qty"])
		var text := ("+%d" if qty > 0 else "−%d") % absi(qty)
		var color := Color("#4CC35A") if qty > 0 else Color("#E8605A")
		color.a = alpha
		var outline := Color(Hud.C_TEXT, alpha)
		draw_string_outline(font, at + Vector2(58, 40), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, 6, outline)
		draw_string(font, at + Vector2(58, 40), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, color)


func _draw_fleet(f: Dictionary, color: Color) -> void:
	var sailing := str(f["state"]) == "sailing"
	var segments := PackedVector3Array()
	if sailing:
		segments = _water_route(f["voyage"])
		if segments.is_empty():
			return
		for i in range(0, segments.size(), 2):
			var a := segments[i]
			var b := segments[i + 1]
			var steps := maxi(2, int(a.angle_to(b) / 0.01))
			var prev: Variant = null
			for s in steps + 1:
				var q: Variant = _project(a.slerp(b, float(s) / steps))
				if prev != null and q != null:
					draw_line(prev, q, LINE if color == SHIP else color, 4.0, true)
				prev = q
	var now := GameState.world().game_seconds
	var point := _voyage_position(f["voyage"], now, segments) if sailing else fleet_vec(f, now)
	var pos: Variant = _project(point)
	if pos != null:
		if sailing:
			_show_sailing_ship(f, pos, now, segments)
		else:
			draw_circle(pos, 14.0, Color.WHITE)
			draw_circle(pos, 10.0, color)
		var wait := _route_wait(f)
		var run := TradeLoop.run_state(f)
		if not run.is_empty() or wait != "":
			var text := TradePanel.run_summary(run) if not run.is_empty() else AutoRoutePanel.reason(wait)
			var font := ThemeDB.fallback_font
			var text_at: Vector2 = pos + Vector2(20, 8)
			draw_string_outline(font, text_at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 4, Hud.C_TEXT)
			draw_string(font, text_at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)


func _show_sailing_ship(f: Dictionary, pos: Vector2, now: float, segments: PackedVector3Array) -> void:
	var id := int(f["id"])
	if not _ship_sprites.has(id):
		_ship_sprites[id] = _create_ship_sprite()
	var sprite: Sprite2D = _ship_sprites[id]
	var ships: Array = f["ships"]
	var ship_id: String = ships[0] if not ships.is_empty() else "sloop"
	var texture: Texture2D = SAILING_SHIPS.get(ship_id, SAILING_SHIPS["sloop"])
	if sprite.texture != texture:
		sprite.texture = texture
		var material := sprite.material as ShaderMaterial
		material.set_shader_parameter("sail_area", SAIL_AREAS.get(ship_id, SAIL_AREAS["sloop"]))
		material.set_shader_parameter("phase", float(id) * 1.7)
	var v: Dictionary = f["voyage"]
	var sample_seconds := maxf(0.001, float(v["seconds"]) * 0.005)
	var before := camera.unproject_position(globe.quaternion * _voyage_position(v, now - sample_seconds, segments))
	var after := camera.unproject_position(globe.quaternion * _voyage_position(v, now + sample_seconds, segments))
	var heading := after - before
	# Keep the previous facing on near-vertical legs to avoid flipping as the camera moves.
	if absf(heading.x) > maxf(0.01, absf(heading.y) * 0.15):
		sprite.flip_h = heading.x < 0.0
	# The route crosses the waterline, below the texture center.
	var zoom := inverse_lerp(Settings.f("camera", "startDist"), cam_ctl.min_dist(), cam_ctl.d)
	var ship_size := lerpf(SHIP_SIZE_ZOOMED_OUT, SHIP_SIZE_CLOSE, clampf(zoom, 0.0, 1.0))
	sprite.scale = Vector2.ONE * (ship_size / sprite.texture.get_width())
	sprite.position = pos - Vector2(0.0, sprite.texture.get_height() * sprite.scale.y * 0.45)
	sprite.show()


static func _route_wait(f: Dictionary) -> String:
	if AutoRoutes.running(f) and f["state"] == "waiting":
		return "port_closed"
	return f.get("auto_route", {}).get("run", {}).get("reason", "")
