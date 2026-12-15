class_name GlobeMath
extends RefCounted
## Shared globe conventions (globe.gdshader uses the same): R = 1, +Y = north pole, lon 0 / lat 0 = +Z, lon +90 = +X.


## Unit vector on the globe (object space) for a latitude / longitude in degrees.
static func to_vec(lat_deg: float, lon_deg: float) -> Vector3:
	var lat := deg_to_rad(lat_deg)
	var lon := deg_to_rad(lon_deg)
	return Vector3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon))


## [lat, lon] in degrees of an object-space direction.
static func to_latlon(v: Vector3) -> Vector2:
	var n := v.normalized()
	return Vector2(rad_to_deg(asin(clampf(n.y, -1.0, 1.0))), rad_to_deg(atan2(n.x, n.z)))


## Globe orientation that puts (lat, lon) facing the camera (+Z) with north up.
static func facing(lat_deg: float, lon_deg: float) -> Quaternion:
	var q_lon := Quaternion(Vector3.UP, deg_to_rad(-lon_deg))
	var q_lat := Quaternion(Vector3.RIGHT, deg_to_rad(lat_deg))
	return (q_lat * q_lon).normalized()


## Visibility of a surface point (design.md §2.2). n = world-space unit normal, c = unit vector to the camera,
## r_over_d = R / d. Returns 1 = visible, 0.5 = fading (near the horizon, not tappable), 0 = hidden.
static func visibility(n: Vector3, c: Vector3, r_over_d: float, fade_band: float) -> float:
	var nc := n.dot(c)
	if nc > r_over_d + fade_band:
		return 1.0
	if nc > r_over_d:
		return 0.5
	return 0.0
