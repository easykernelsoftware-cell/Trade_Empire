class_name GlobeCamera
extends Node
## Globe touch / mouse control (design.md §2.2-2.3).
## The camera stays on +Z looking at the origin; the globe node is rotated (orientation `q`) and the camera distance `d`
## changes. R = 1, so distances are in globe radii; d >= camera.minDist.
##
## Touch: per-finger state (NONE / ROTATE / PINCH). One finger pans by latitude and longitude with north up;
## release continues the pan with inertia. Two fingers = pinch zoom;
## the pinch keeps its two finger ids; when one of them lifts, the pinch re-bases on the next pair (or the rotation
## resumes from the last finger): no jump. Tap vs drag: 10 logical units. Double tap = zoom to that point; a single tap is
## only reported (`tapped`) once the double-tap window has passed, so a double tap never also selects a port.
## Presses come through _unhandled_input (the HUD can take them); moves and releases of fingers this camera already owns
## come through _input, before the GUI, so a finger lifted over a button or a lost window never leaves a stuck gesture.
## Focus loss / app pause / a canceled touch ends every gesture without a tap.
## Mouse (desktop): left drag = one finger, wheel = zoom, double click = double tap. Mouse events emulated from touch
## (DEVICE_ID_EMULATION) are ignored, so a touch is never handled twice.

signal view_changed
signal tapped(screen_pos: Vector2)
signal double_tapped(screen_pos: Vector2)

enum Mode { NONE, ROTATE, PINCH }
const MOUSE_ID := -100
const INERTIA_MIN := 3.0   # degrees/s below which inertia stops
const MAX_VIEW_LAT := 89.5
const RELEASE_STILL_MS := 80   # a finger held still this long before lifting gets no inertia

var globe: Node3D
var camera: Camera3D
var q := Quaternion.IDENTITY
var d := 3.0
var mode: int = Mode.NONE

var _fingers: Dictionary = {}   # id -> current position
var _press_pos: Dictionary = {}   # id -> press position
var _dragged := false
var _anchor_id := 0
var _last_pos := Vector2.ZERO
var _pinch_ids: Array = []   # the two finger ids the pinch measures
var _pinch_span0 := 1.0
var _pinch_alt0 := 1.0
var _velocity := Vector2.ZERO   # latitude and longitude degrees per second
var _last_move_ms := 0
var _last_tap_ms := -100000
var _last_tap_pos := Vector2(-1e6, -1e6)
var _tap_pending := false   # a single tap waiting for the double-tap window to pass
var _tween: Tween


func setup(globe_node: Node3D, cam: Camera3D) -> void:
	globe = globe_node
	camera = cam
	camera.fov = Settings.f("camera", "fov")
	camera.near = 0.01
	camera.far = 20.0
	d = clampf(Settings.f("camera", "startDist"), min_dist(), max_dist())
	_apply()


func min_dist() -> float:
	return Settings.f("camera", "minDist")


func max_dist() -> float:
	return Settings.f("camera", "maxDist")


func _apply() -> void:
	q = q.normalized()
	globe.quaternion = q
	camera.position = Vector3(0, 0, d)
	camera.look_at(Vector3.ZERO, Vector3.UP)
	view_changed.emit()


func set_view(orientation: Quaternion, dist: float) -> void:
	_stop_motion()
	var center := _view_center(orientation.normalized())
	q = GlobeMath.facing(center.x, center.y)
	d = clampf(dist, min_dist(), max_dist())
	_apply()


# ---- geometry ----

## Camera-space unit vector of the sphere point under a screen position, or Vector3.ZERO when the ray misses.
func sphere_hit(screen_pos: Vector2) -> Vector3:
	var o := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var b := o.dot(dir)
	var c := o.dot(o) - 1.0
	var disc := b * b - c
	if disc < 0.0:
		return Vector3.ZERO
	var t := -b - sqrt(disc)
	if t < 0.0:
		return Vector3.ZERO
	return (o + dir * t).normalized()


## Radians of globe rotation per logical pixel at the point facing the camera (smaller when zoomed in).
func rad_per_px() -> float:
	var h := camera.get_viewport().get_visible_rect().size.y
	return 2.0 * (d - 1.0) * tan(deg_to_rad(camera.fov) * 0.5) / maxf(h, 1.0)


static func _view_center(orientation: Quaternion) -> Vector2:
	var center := GlobeMath.to_latlon(orientation.inverse() * Vector3.BACK)
	center.x = clampf(center.x, -MAX_VIEW_LAT, MAX_VIEW_LAT)
	return center


func _pan(delta: Vector2) -> Vector2:
	var center := _view_center(q)
	var lat := clampf(center.x + delta.x, -MAX_VIEW_LAT, MAX_VIEW_LAT)
	var lon := wrapf(center.y + delta.y, -180.0, 180.0)
	q = GlobeMath.facing(lat, lon)
	return Vector2(lat - center.x, delta.y)


# ---- input ----

## Before the GUI: moves and releases of fingers this camera owns (never consumed here, so buttons still see them).
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and not event.pressed:
		if event.canceled:
			_cancel_finger(event.index)
		else:
			_on_touch(event.index, event.position, false)
	elif event is InputEventScreenDrag:
		_on_drag(event.index, event.position)
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_on_touch(MOUSE_ID, event.position, false)
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION:
		_on_drag(MOUSE_ID, event.position)


## After the GUI: presses that no control took start a gesture; the wheel zooms.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed:
		_on_touch(event.index, event.position, true)
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION and event.pressed:
		_on_mouse_button(event)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED \
			or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		cancel_gestures()


## Drops every finger, the waiting tap and the inertia (focus lost, app paused): the next touch starts clean.
func cancel_gestures() -> void:
	_fingers.clear()
	_press_pos.clear()
	_pinch_ids.clear()
	mode = Mode.NONE
	_velocity = Vector2.ZERO
	_tap_pending = false   # a tap waiting for the double-tap window is dropped too


func _cancel_finger(id: int) -> void:
	if not _fingers.has(id):
		return
	_dragged = true   # a canceled touch is never a tap
	_on_touch(id, _fingers[id], false)


func _on_mouse_button(e: InputEventMouseButton) -> void:
	if e.button_index == MOUSE_BUTTON_LEFT:
		_on_touch(MOUSE_ID, e.position, true)
	elif e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		var step := Settings.f("camera", "wheelStep")
		zoom_by(step if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / step, false)


func _on_touch(id: int, pos: Vector2, pressed: bool) -> void:
	if pressed:
		if _fingers.has(id):
			return   # a press for a finger already down (its release was lost): keep the gesture
		_stop_motion()
		_fingers[id] = pos
		_press_pos[id] = pos
		if _fingers.size() == 1:
			_dragged = false
			_begin_rotate(id, pos)
		elif _fingers.size() == 2:
			_dragged = true   # a second finger cancels the tap
			_begin_pinch()
		return
	if not _fingers.has(id):
		return
	_fingers.erase(id)
	_press_pos.erase(id)
	if _fingers.size() >= 2:
		if _pinch_ids.has(id):
			_begin_pinch()   # one of the pinch pair lifted: measure the next pair from the current distance
	elif _fingers.size() == 1:
		var other: int = _fingers.keys()[0]
		_begin_rotate(other, _fingers[other])
		_velocity = Vector2.ZERO
	elif _fingers.is_empty():
		_end_gesture(pos)


func _on_drag(id: int, pos: Vector2) -> void:
	if not _fingers.has(id):
		return
	_fingers[id] = pos
	if not _dragged and pos.distance_to(_press_pos.get(id, pos)) >= Settings.f("camera", "dragThreshold"):
		_dragged = true
	if mode == Mode.PINCH and _fingers.size() >= 2 and _pinch_ids.has(id):
		_update_pinch()
	elif mode == Mode.ROTATE and id == _anchor_id and _dragged:
		_update_rotate(pos)


func _begin_rotate(id: int, pos: Vector2) -> void:
	mode = Mode.ROTATE
	_anchor_id = id
	_last_pos = pos
	_last_move_ms = Time.get_ticks_msec()


func _update_rotate(pos: Vector2) -> void:
	var delta := pos - _last_pos
	_last_pos = pos
	var moved := _pan(Vector2(delta.y, -delta.x) * rad_to_deg(rad_per_px()))
	var now := Time.get_ticks_msec()
	var dt := maxf((now - _last_move_ms) / 1000.0, 1.0 / 120.0)
	_last_move_ms = now
	_velocity = _velocity.lerp(moved / dt, 0.5)
	_apply()


func _begin_pinch() -> void:
	mode = Mode.PINCH
	_velocity = Vector2.ZERO
	_pinch_ids = _fingers.keys().slice(0, 2)
	_pinch_span0 = _pinch_span()
	_pinch_alt0 = d - 1.0


func _pinch_span() -> float:
	return maxf((_fingers[_pinch_ids[0]] as Vector2).distance_to(_fingers[_pinch_ids[1]]), 1.0)


func _update_pinch() -> void:
	var span := _pinch_span()
	d = clampf(1.0 + _pinch_alt0 * _pinch_span0 / span, min_dist(), max_dist())
	_apply()


func _end_gesture(pos: Vector2) -> void:
	var was := mode
	mode = Mode.NONE
	_pinch_ids.clear()
	if _dragged:
		if was == Mode.ROTATE and Time.get_ticks_msec() - _last_move_ms > RELEASE_STILL_MS:
			_velocity = Vector2.ZERO
		return
	_velocity = Vector2.ZERO
	var now := Time.get_ticks_msec()
	if now - _last_tap_ms <= Settings.i("camera", "doubleTapMs") \
			and pos.distance_to(_last_tap_pos) <= Settings.f("markers", "tapRadius"):
		_last_tap_ms = -100000
		_tap_pending = false   # the first tap was half of this double tap: it selects nothing
		double_tapped.emit(pos)
		zoom_to_point(pos)
		return
	_last_tap_ms = now
	_last_tap_pos = pos
	_tap_pending = true


## Reports a waiting single tap now (tests; the double-tap window is otherwise awaited in _process).
func flush_tap() -> void:
	if _tap_pending:
		_tap_pending = false
		tapped.emit(_last_tap_pos)


func _process(delta: float) -> void:
	if _tap_pending and Time.get_ticks_msec() - _last_tap_ms > Settings.i("camera", "doubleTapMs"):
		flush_tap()   # the double-tap window passed: it was a single tap
	if mode != Mode.NONE or delta <= 0.0 or _velocity.length() < INERTIA_MIN:
		return
	_velocity = _pan(_velocity * delta) / delta
	_velocity *= exp(-Settings.f("camera", "inertiaDamping") * delta)
	_apply()


func _stop_motion() -> void:
	_velocity = Vector2.ZERO
	if _tween != null and _tween.is_valid():
		_tween.kill()


# ---- programmatic moves (buttons, faction start, double tap) ----

## factor < 1 zooms in (altitude above the surface scales by factor).
func zoom_by(factor: float, animate: bool = true) -> void:
	var target := clampf(1.0 + (d - 1.0) * factor, min_dist(), max_dist())
	if animate:
		_animate_to(q, target, 0.25)
	else:
		_stop_motion()
		d = target
		_apply()


func zoom_to_point(screen_pos: Vector2) -> void:
	var hit := sphere_hit(screen_pos)
	var target_q := q
	if hit != Vector3.ZERO:
		var ll := GlobeMath.to_latlon(q.inverse() * hit)
		target_q = GlobeMath.facing(ll.x, ll.y)
	var target_d := clampf(1.0 + (d - 1.0) * Settings.f("camera", "doubleTapZoom"), min_dist(), max_dist())
	_animate_to(target_q, target_d, 0.35)


## Turns (lat, lon) to face the camera, north up, at distance `dist`.
func focus_on(lat: float, lon: float, dist: float, time: float) -> void:
	_animate_to(GlobeMath.facing(lat, lon), dist, time)


func _animate_to(target_q: Quaternion, target_d: float, time: float) -> void:
	_stop_motion()
	var from_center := _view_center(q)
	var target_center := _view_center(target_q)
	var from_d := d
	target_d = clampf(target_d, min_dist(), max_dist())
	if time <= 0.0:
		q = GlobeMath.facing(target_center.x, target_center.y)
		d = target_d
		_apply()
		return
	_tween = create_tween()
	_tween.tween_method(_anim_step.bind(from_center, target_center, from_d, target_d), 0.0, 1.0, time)


func _anim_step(t: float, from_center: Vector2, target_center: Vector2, from_d: float, target_d: float) -> void:
	var e := ease(t, -2.0)
	var lon_delta := wrapf(target_center.y - from_center.y, -180.0, 180.0)
	q = GlobeMath.facing(lerpf(from_center.x, target_center.x, e), from_center.y + lon_delta * e)
	d = lerpf(from_d, target_d, e)
	_apply()


func is_animating() -> bool:
	return _tween != null and _tween.is_valid() and _tween.is_running()


## Camera state for SaveData.camera.
func state() -> Dictionary:
	return {"q": [q.x, q.y, q.z, q.w], "dist": d}
