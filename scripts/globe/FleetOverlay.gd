class_name FleetOverlay
extends Control
## The player's fleets over the globe: route lines while at sea and a ship marker at each position (design.md §8.1);
## the fleet the player controls is drawn in the main colour, the other one (§11.1, two fleets) in OTHER.
## Same projection and visibility rule as PortMarkers; drawn every frame while sailing (the fleet moves).
## Position at sea = fraction of the voyage time along the route's length (great-circle segments).

const LINE := Color("#F6B23C")
const SHIP := Color("#E8605A")
const OTHER := Color("#4A90C8")

var camera: Camera3D
var globe: Node3D
var cam_ctl: GlobeCamera


func setup(cam: Camera3D, globe_node: Node3D, ctl: GlobeCamera) -> void:
	camera = cam
	globe = globe_node
	cam_ctl = ctl
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cam_ctl.view_changed.connect(queue_redraw)


var _drawn_key := ""


## Redraw while a fleet sails (it moves) and once whenever a fleet's state, port or voyage or the selection changes.
func _process(_delta: float) -> void:
	var key := str(GameState.main_fleet().get("id", 0))
	var moving := false
	for f in GameState.world().fleets:
		var wait := _route_wait(f)
		key += "|%s:%s:%s:%s:%s" % [f["id"], f["state"], f["port"], f.get("voyage", {}).get("id", ""), wait]
		moving = moving or str(f["state"]) == "sailing"
	if key != _drawn_key or moving:
		_drawn_key = key
		queue_redraw()


## Fleet position as a unit vector in globe space (for the camera "my position" button too).
static func fleet_vec(f: Dictionary, game_seconds: float) -> Vector3:
	if not f.get("state", "") in ["sailing", "engaged"]:
		return GameData.port_vec(str(f.get("port", "")))
	var v: Dictionary = f["voyage"]
	var pts := GameData.routes.points(str(v["from"]), str(v["to"]))
	if pts.size() < 2:
		return GameData.port_vec(str(v["to"]))
	var at := minf(game_seconds, float(v["battle_at"])) if f["state"] == "engaged" else game_seconds
	var elapsed := at - float(v["depart"]) - float(v.get("battle_delay", 0.0))
	var frac := clampf(elapsed / maxf(0.001, float(v["seconds"])), 0.0, 1.0)
	var vecs: Array = pts.map(func(p: Array) -> Vector3: return GlobeMath.to_vec(float(p[0]), float(p[1])))
	var lens: Array = []
	var total := 0.0
	for i in vecs.size() - 1:
		var l: float = vecs[i].angle_to(vecs[i + 1])
		lens.append(l)
		total += l
	var want := frac * total
	for i in lens.size():
		if want <= lens[i] or i == lens.size() - 1:
			return vecs[i].slerp(vecs[i + 1], clampf(want / maxf(1e-9, lens[i]), 0.0, 1.0))
		want -= lens[i]
	return vecs[-1]


func _project(v: Vector3) -> Variant:
	var n: Vector3 = globe.quaternion * v
	if GlobeMath.visibility(n, camera.global_position.normalized(), 1.0 / cam_ctl.d, 0.0) <= 0.0:
		return null
	return camera.unproject_position(n)


func _draw() -> void:
	if camera == null:
		return
	var sel := int(GameState.main_fleet().get("id", 0))
	for f in GameState.world().fleets:
		if int(f["id"]) != sel:
			_draw_fleet(f, OTHER)
	var main := GameState.main_fleet()
	if not main.is_empty():
		_draw_fleet(main, SHIP)   # on top


func _draw_fleet(f: Dictionary, color: Color) -> void:
	if str(f["state"]) == "sailing":
		var v: Dictionary = f["voyage"]
		var pts := GameData.routes.points(str(v["from"]), str(v["to"]))
		for i in pts.size() - 1:
			var a := GlobeMath.to_vec(float(pts[i][0]), float(pts[i][1]))
			var b := GlobeMath.to_vec(float(pts[i + 1][0]), float(pts[i + 1][1]))
			var steps := maxi(2, int(a.angle_to(b) / 0.01))
			var prev: Variant = null
			for s in steps + 1:
				var q: Variant = _project(a.slerp(b, float(s) / steps))
				if prev != null and q != null:
					draw_line(prev, q, LINE if color == SHIP else color, 4.0, true)
				prev = q
	var pos: Variant = _project(fleet_vec(f, GameState.world().game_seconds))
	if pos != null:
		draw_circle(pos, 14.0, Color.WHITE)
		draw_circle(pos, 10.0, color)
		var wait := _route_wait(f)
		if wait != "":
			var text := AutoRoutePanel.reason(wait)
			var font := ThemeDB.fallback_font
			var text_at: Vector2 = pos + Vector2(20, 8)
			draw_string_outline(font, text_at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 4, Hud.C_TEXT)
			draw_string(font, text_at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)


static func _route_wait(f: Dictionary) -> String:
	if AutoRoutes.running(f) and f["state"] == "waiting":
		return "port_closed"
	return f.get("auto_route", {}).get("run", {}).get("reason", "")
