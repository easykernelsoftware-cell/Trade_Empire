class_name Cartaz
extends RefCounted
## Gameplay boundary for Portuguese patrols around the Arabian Sea and western Indian coast.

const PRICE := 30000
const DAYS := 360
const PATROL_BONUS := 0.20
const ZONE := Rect2(49.0, 5.0, 30.0, 22.0)   # x = longitude, y = latitude
static var _zone_routes := {}


static func exempt(faction: String) -> bool:
	return faction == "portugal" or "portugal" in GameData.faction(faction).get("allies", [])


static func initial_expiry(faction: String) -> float:
	return DAYS * World.day_seconds() if faction == "mughal" else 0.0


static func active(w: World) -> bool:
	return w.game_seconds < w.cartaz_expires


static func cross(origin: String, destination: String) -> bool:
	if GameData.port(origin).get("region") != "indian_ocean" and GameData.port(destination).get("region") != "indian_ocean":
		return false
	var key := "%s>%s" % [origin, destination]
	if not _zone_routes.has(key):
		_zone_routes[key] = _cross_route(origin, destination)
	return _zone_routes[key]


static func _cross_route(origin: String, destination: String) -> bool:
	var points := GameData.routes.points(origin, destination)
	var top_left := ZONE.position
	var bottom_right := ZONE.end
	var top_right := Vector2(bottom_right.x, top_left.y)
	var bottom_left := Vector2(top_left.x, bottom_right.y)
	var corners := [top_left, top_right, bottom_right, bottom_left]
	for i in points.size():
		var one := Vector2(float(points[i][1]), float(points[i][0]))
		if ZONE.has_point(one):
			return true
		if i == 0:
			continue
		var two := Vector2(float(points[i - 1][1]), float(points[i - 1][0]))
		for j in corners.size():
			if Geometry2D.segment_intersects_segment(one, two, corners[j], corners[(j + 1) % corners.size()]) != null:
				return true
	return false


static func risk(w: World, faction: String, origin: String, destination: String) -> float:
	return PATROL_BONUS if not exempt(faction) and not active(w) and cross(origin, destination) else 0.0
