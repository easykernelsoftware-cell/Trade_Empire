extends RefCounted
## Stages 2-5: SDF texture, camera control, visibility / tap, faction flow, HUD layout.

const MAIN := preload("res://scenes/Main.tscn")

var t: Node
var main: Node


func run(tester: Node) -> void:
	t = tester
	_check_sdf()
	_check_visibility_math()
	main = MAIN.instantiate()
	t.add_child(main)
	await t.get_tree().process_frame
	var cam: GlobeCamera = main.cam_ctl
	_check_clamp(cam)
	_check_north_up_drag(cam)
	_check_pinch(cam)
	_check_taps(cam)
	_check_emulated_mouse(cam)
	_check_stuck_fingers(cam)
	await _check_inertia(cam)
	_check_markers(main)
	for key in GlobeView.SDF_PATHS:
		main.globe.set_sdf(key)
		var tex: Texture2D = main.globe.material.get_shader_parameter("land_sdf")
		t.check(tex != null and tex.get_width() == (4096 if key.begins_with("4k") else 2048), "globe SDF %s loads" % key)
	main.globe.set_sdf("4k")
	_check_shanghai_route()
	main._open_settings()
	t.check(main.settings_panel != null, "settings button opens the settings panel")
	var cs_state := CloudSave.state
	CloudSave.state = CloudSave.State.SIGNED_OUT   # as if Play Games were active
	CloudSave.state_changed.emit()
	t.check(main.settings_panel.cloud_label.text == CloudSave.status_text(), "open settings panel follows cloud state changes")
	CloudSave.state = cs_state
	CloudSave.state_changed.emit()
	main.settings_panel.close()
	t.check(main.settings_panel == null, "settings panel closes")
	for sz in [Vector2i(1920, 1080), Vector2i(2400, 1080), Vector2i(1440, 1080)]:
		t.get_tree().root.size = sz
		await t.get_tree().process_frame
		await t.get_tree().process_frame
		_check_layout(main)
	await _check_faction(main)
	main.queue_free()
	await t.get_tree().process_frame


func _check_shanghai_route() -> void:
	var pts := GameData.routes.points("busan", "shanghai")
	var coast: Image = main.globe.coast_image
	var segments := FleetOverlay._clip_route(pts, coast)
	t.check(not segments.is_empty(), "Shanghai route has a visible approach from Busan")
	if segments.is_empty():
		return
	var anchorage := FleetOverlay._point_vec(pts[-1])
	t.check(not FleetOverlay._is_water(coast, anchorage) and FleetOverlay._is_water(coast, segments[-1])
		and segments[-1].angle_to(anchorage) < deg_to_rad(2.0),
		"Shanghai approach stops at the coast before the inland anchorage")
	var water_only := true
	for i in range(0, segments.size(), 2):
		var a := segments[i]
		var b := segments[i + 1]
		var steps := maxi(2, ceili(a.angle_to(b) * coast.get_width() / PI))
		for j in steps + 1:
			water_only = water_only and FleetOverlay._is_water(coast, a.slerp(b, float(j) / steps))
	t.check(water_only, "Shanghai route line and sailing position use only water segments")


func _check_sdf() -> void:
	for key in ["4k", "2k"]:
		var path: String = GlobeView.SDF_PATHS[key]
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		t.check(img != null and img.get_width() == img.get_height() * 2, "SDF %s loads, 2:1" % key)
		if img == null:
			continue
		t.check(_land(img, 37.5, 127.0), "SDF %s: Seoul is land" % key)
		t.check(not _land(img, 30.0, 140.0), "SDF %s: Pacific is sea" % key)
		t.check(_land(img, 34.4, 129.3), "SDF %s: Tsushima is land" % key)
		t.check(not _land(img, 34.0, 128.6), "SDF %s: Korea Strait is sea" % key)
		# Stylized coast (design.md §2.1 v0.20): islands under 800 km2 without a port are dropped, larger ones stay.
		t.check(_land(img, 33.37, 126.55), "SDF %s: Jeju is kept" % key)
		t.check(not _land(img, 33.79, 129.72) and not _land(img, 32.7, 128.8), "SDF %s: Iki and the Goto islands are dropped" % key)
	_check_reviewed_channels()
	# Port review list: every anchorage should sit on the coast (within 4 px of the 4K coastline). A river port
	# with a reviewed river reason in waypoints.json (Hugli 150 km up the Hooghly) may lie inland, up to 12 px.
	var img4 := Image.load_from_file(ProjectSettings.globalize_path(GlobeView.SDF_PATHS["4k"]))
	var wp: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/waypoints.json"))
	var wports: Dictionary = wp.get("ports", {}) if typeof(wp) == TYPE_DICTIONARY else {}
	for p in GameData.ports:
		var a: Dictionary = p["anchorage"]
		var dpx := _dist_px(img4, float(a["lat"]), float(a["lon"]))
		var river := str(wports.get(p["port_id"], {}).get("river", "")).strip_edges() != ""
		print("    port %-10s coast distance %+.1f px (4K, + = land)%s" % [p["port_id"], dpx, " river" if river else ""])
		if river:
			t.check(dpx >= -4.0 and dpx <= 12.0, "river port %s anchorage on land within 12 px of the coast" % p["port_id"])
		else:
			t.check(absf(dpx) <= 4.0, "port %s anchorage within 4 px of the coast" % p["port_id"])


## Reviewed sea edges (waypoints.json, not river edges) are drawn as water on the 4K map: the baker keeps a channel
## open along them, so no sample along an edge lies more than half a 4K pixel inside the drawn land.
func _check_reviewed_channels() -> void:
	var img4 := Image.load_from_file(ProjectSettings.globalize_path(GlobeView.SDF_PATHS["4k"]))
	var wp: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/waypoints.json"))
	if img4 == null or typeof(wp) != TYPE_DICTIONARY:
		t.check(false, "reviewed channels: SDF and waypoints load")
		return
	var on_land: Array[String] = []
	var count := 0
	for e in wp["edges"]:
		if e.get("river", false):
			continue
		count += 1
		var a: Array = wp["nodes"][e["a"]]
		var b: Array = wp["nodes"][e["b"]]
		# samples at most half a 4K pixel apart, so a one-pixel block is not skipped
		var span := Vector2((b[1] - a[1]) / 360.0 * img4.get_width(), (b[0] - a[0]) / 180.0 * img4.get_height()).length()
		var steps := maxi(8, ceili(span * 2.0))
		for i in steps + 1:
			var f := float(i) / steps
			if _dist_px(img4, lerpf(a[0], b[0], f), lerpf(a[1], b[1], f)) > 0.5:
				on_land.append("%s>%s@%.2f" % [e["a"], e["b"], f])
	t.check(count > 20 and on_land.is_empty(), "%d reviewed sea edges drawn as water (4K) %s" % [count, on_land])


func _pixel(img: Image, lat: float, lon: float) -> Color:
	var x := clampi(int((lon + 180.0) / 360.0 * img.get_width()), 0, img.get_width() - 1)
	var y := clampi(int((90.0 - lat) / 180.0 * img.get_height()), 0, img.get_height() - 1)
	return img.get_pixel(x, y)


func _land(img: Image, lat: float, lon: float) -> bool:
	return _pixel(img, lat, lon).r > 0.5


func _dist_px(img: Image, lat: float, lon: float) -> float:
	var c := _pixel(img, lat, lon)
	if absf(c.r - 0.5) < 0.49:
		return (c.r - 0.5) * 2.0 * 4.0
	return (c.g - 0.5) * 2.0 * 32.0


func _check_visibility_math() -> void:
	var c := Vector3.BACK
	t.check(GlobeMath.visibility(Vector3.BACK, c, 1.0 / 3.0, 0.05) == 1.0, "point facing the camera is visible")
	t.check(GlobeMath.visibility(Vector3.RIGHT, c, 1.0 / 3.0, 0.05) == 0.0, "point on the horizon is hidden")
	t.check(GlobeMath.visibility(Vector3(0, 0.94, 0.34).normalized(), c, 1.0 / 3.0, 0.05) == 0.5, "point just inside the horizon fades")
	t.check(1.0 / Settings.f("camera", "minDist") + Settings.f("markers", "fadeBand") < 1.0, "R/d + fade band < 1 at min distance")
	var v := GlobeMath.to_vec(35.0, 129.0)
	var back := GlobeMath.to_latlon(v)
	t.check(absf(back.x - 35.0) < 1e-4 and absf(back.y - 129.0) < 1e-4, "lat/lon round-trip")
	t.check((GlobeMath.facing(35.0, 129.0) * v).distance_to(Vector3.BACK) < 1e-4, "facing() turns the point to the camera")


func _center(cam: GlobeCamera) -> Vector2:
	return cam.camera.get_viewport().get_visible_rect().size * 0.5


func _touch(cam: GlobeCamera, id: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = id
	e.position = pos
	e.pressed = pressed
	_send(cam, e)


func _drag(cam: GlobeCamera, id: int, pos: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = id
	e.position = pos
	_send(cam, e)


## The engine's order: _input (before the GUI), then _unhandled_input (when no control took the event).
func _send(cam: GlobeCamera, e: InputEvent, gui_took_it: bool = false) -> void:
	cam._input(e)
	if not gui_took_it:
		cam._unhandled_input(e)


func _check_clamp(cam: GlobeCamera) -> void:
	cam.zoom_by(0.0001, false)
	t.check(is_equal_approx(cam.d, cam.min_dist()), "zoom in stops at the configured minimum distance")
	cam.zoom_by(1000.0, false)
	t.check(is_equal_approx(cam.d, cam.max_dist()), "zoom out stops at max distance")
	cam.set_view(Quaternion.IDENTITY, 3.0)


func _check_north_up_drag(cam: GlobeCamera) -> void:
	var start_view := GlobeMath.facing(35.0, -179.0)
	cam.set_view(Quaternion(Vector3.BACK, PI * 0.5) * start_view, 3.0)
	t.check(cam.q.is_equal_approx(start_view), "restoring a tilted view preserves its center and puts north up")
	var start := _center(cam) + Vector2(-60, 20)
	_touch(cam, 0, start, true)
	var end := start + Vector2(140, -50)
	for i in range(1, 11):
		_drag(cam, 0, start.lerp(end, i / 10.0))
	var center := GlobeMath.to_latlon(cam.q.inverse() * Vector3.BACK)
	t.check(center.x < 35.0 and center.y > 0.0 and _north_is_up(cam),
		"off-center diagonal drag pans across the date line with north up")
	var past_pole := end + Vector2(0, -10000)
	_drag(cam, 0, past_pole)
	center = GlobeMath.to_latlon(cam.q.inverse() * Vector3.BACK)
	t.check(is_equal_approx(center.x, -GlobeCamera.MAX_VIEW_LAT) and _north_is_up(cam),
		"a long vertical drag stops before the pole without turning the view upside down")
	_touch(cam, 0, past_pole, false)
	cam.set_view(Quaternion.IDENTITY, 3.0)


func _north_is_up(cam: GlobeCamera) -> bool:
	var north := cam.q * Vector3.UP
	return absf(north.x) < 0.0001 and north.y > 0.0


func _check_pinch(cam: GlobeCamera) -> void:
	cam.set_view(Quaternion.IDENTITY, 3.0)
	var c := _center(cam)
	_touch(cam, 0, c - Vector2(100, 0), true)
	_touch(cam, 1, c + Vector2(100, 0), true)
	t.check(cam.mode == GlobeCamera.Mode.PINCH, "two fingers -> pinch mode")
	_drag(cam, 0, c - Vector2(200, 0))
	_drag(cam, 1, c + Vector2(200, 0))
	t.check(is_equal_approx(cam.d, 2.0), "pinch spread x2 halves the altitude (d %.3f)" % cam.d)
	var q_before := cam.q
	_touch(cam, 1, c + Vector2(200, 0), false)
	t.check(cam.mode == GlobeCamera.Mode.ROTATE and cam.q.is_equal_approx(q_before), "lifting one finger re-anchors without a jump")
	_drag(cam, 0, c - Vector2(150, 0))
	t.check(not cam.q.is_equal_approx(q_before), "remaining finger rotates")
	_touch(cam, 0, c - Vector2(150, 0), false)
	t.check(cam.mode == GlobeCamera.Mode.NONE, "all fingers up -> no gesture")
	cam.set_view(Quaternion.IDENTITY, 3.0)


func _check_taps(cam: GlobeCamera) -> void:
	var taps := []
	var on_tap := func(p: Vector2) -> void: taps.append(p)
	cam.tapped.connect(on_tap)
	var c := _center(cam) + Vector2(300, 0)
	_touch(cam, 0, c, true)
	_drag(cam, 0, c + Vector2(6, 0))
	_touch(cam, 0, c + Vector2(6, 0), false)
	t.check(taps.is_empty(), "single tap waits for the double-tap window")
	cam.flush_tap()
	t.check(taps.size() == 1, "move < 10 units is a tap")
	cam._last_tap_ms = -100000
	_touch(cam, 0, c, true)
	_drag(cam, 0, c + Vector2(15, 0))
	_touch(cam, 0, c + Vector2(15, 0), false)
	cam.flush_tap()
	t.check(taps.size() == 1, "move >= 10 units is a drag, no tap")
	cam.set_view(Quaternion.IDENTITY, 3.0)
	cam._last_tap_ms = -100000
	var d0 := cam.d
	_touch(cam, 0, c, true)
	_touch(cam, 0, c, false)
	_touch(cam, 0, c + Vector2(5, 0), true)
	_touch(cam, 0, c + Vector2(5, 0), false)
	cam.flush_tap()
	t.check(taps.size() == 1, "double tap reports no single tap (no port selected)")
	cam.tapped.disconnect(on_tap)
	t.check(cam.is_animating(), "double tap starts a zoom")
	cam._tween.custom_step(10.0)
	t.check(cam.d < d0, "double tap zooms in (d %.2f -> %.2f)" % [d0, cam.d])
	cam.set_view(Quaternion.IDENTITY, 3.0)


## Codex review fixes: releases the GUI took, lost focus, canceled touches, pinch finger swaps.
func _check_stuck_fingers(cam: GlobeCamera) -> void:
	cam.set_view(Quaternion.IDENTITY, 3.0)
	var c := _center(cam)
	_touch(cam, 0, c, true)
	_drag(cam, 0, c + Vector2(40, 0))
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.position = c + Vector2(40, 0)
	_send(cam, up, true)
	t.check(cam.mode == GlobeCamera.Mode.NONE and cam._fingers.is_empty(), "finger lifted over the HUD ends the drag")
	_touch(cam, 0, c, true)
	_touch(cam, 1, c + Vector2(100, 0), true)
	cam._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	t.check(cam.mode == GlobeCamera.Mode.NONE and cam._fingers.is_empty(), "focus loss clears every finger")
	var taps := []
	var on_tap := func(p: Vector2) -> void: taps.append(p)
	cam.tapped.connect(on_tap)
	cam._last_tap_ms = -100000
	_touch(cam, 3, c, true)
	var cancel := InputEventScreenTouch.new()
	cancel.index = 3
	cancel.position = c
	cancel.canceled = true
	_send(cam, cancel)
	cam.flush_tap()
	t.check(taps.is_empty() and cam._fingers.is_empty(), "canceled touch ends without a tap")
	cam.tapped.disconnect(on_tap)
	# pinch A+B, add C, lift A: the pinch re-bases on B+C without a jump
	cam.set_view(Quaternion.IDENTITY, 3.0)
	_touch(cam, 0, c - Vector2(100, 0), true)
	_touch(cam, 1, c + Vector2(100, 0), true)
	_drag(cam, 1, c + Vector2(200, 0))
	_touch(cam, 2, c + Vector2(200, 300), true)
	var d_before := cam.d
	_drag(cam, 2, c + Vector2(200, 310))
	t.check(is_equal_approx(cam.d, d_before), "a third finger does not change the pinch")
	_touch(cam, 0, c - Vector2(100, 0), false)
	t.check(cam.mode == GlobeCamera.Mode.PINCH and is_equal_approx(cam.d, d_before), "lifting a pinch finger keeps the zoom")
	_drag(cam, 1, c + Vector2(201, 0))
	t.check(absf(cam.d - d_before) < 0.02, "next pinch move continues smoothly (d %.3f -> %.3f)" % [d_before, cam.d])
	_touch(cam, 1, c + Vector2(201, 0), false)
	_touch(cam, 2, c + Vector2(200, 310), false)
	t.check(cam.mode == GlobeCamera.Mode.NONE, "pinch fingers up -> no gesture")
	cam.set_view(Quaternion.IDENTITY, 3.0)


func _check_emulated_mouse(cam: GlobeCamera) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = _center(cam)
	e.device = InputEvent.DEVICE_ID_EMULATION
	_send(cam, e)
	t.check(cam.mode == GlobeCamera.Mode.NONE, "mouse emulated from touch is ignored")
	e.device = 0
	_send(cam, e)
	t.check(cam.mode == GlobeCamera.Mode.ROTATE, "real mouse press starts a drag")
	e.pressed = false
	_send(cam, e, true)   # released over a HUD button
	t.check(cam.mode == GlobeCamera.Mode.NONE, "mouse release over the HUD still ends the drag")
	var w := InputEventMouseButton.new()
	w.button_index = MOUSE_BUTTON_WHEEL_UP
	w.pressed = true
	var d0 := cam.d
	_send(cam, w)
	t.check(cam.d < d0, "mouse wheel zooms in")
	cam.set_view(Quaternion.IDENTITY, 3.0)


func _check_inertia(cam: GlobeCamera) -> void:
	cam.set_view(Quaternion.IDENTITY, 3.0)
	var c := _center(cam)
	_touch(cam, 0, c, true)
	for i in range(1, 6):
		await t.get_tree().process_frame
		_drag(cam, 0, c + Vector2(30 * i, 20 * i))
	_touch(cam, 0, c + Vector2(150, 100), false)
	var q_rel := cam.q
	for i in 5:
		await t.get_tree().process_frame
	t.check(not cam.q.is_equal_approx(q_rel) and _north_is_up(cam), "inertia keeps panning north-up after release")
	cam.set_view(Quaternion.IDENTITY, 3.0)


func _check_markers(m: Node) -> void:
	var cam: GlobeCamera = m.cam_ctl
	var mk: PortMarkers = m.markers
	var a: Dictionary = GameData.port("busan")["anchorage"]
	cam.set_view(GlobeMath.facing(float(a["lat"]), float(a["lon"])), 1.6)
	mk.refresh()
	var c := _center(cam)
	var busan := mk.visible_ports.filter(func(v: Dictionary) -> bool: return v["id"] == "busan")
	t.check(busan.size() == 1 and busan[0]["tappable"], "Busan visible and tappable when facing it")
	t.check(busan.size() == 1 and (busan[0]["pos"] as Vector2).distance_to(c) < 1.0, "Busan projects to the screen center")
	t.check(mk.ports_at(c).has("busan"), "tap on Busan finds it")
	var far := mk.visible_ports.filter(func(v: Dictionary) -> bool: return v["id"] == "guangzhou")
	t.check(far.is_empty() or not far[0]["tappable"] or (far[0]["pos"] as Vector2).distance_to(c) > 44.0, "far port is not hit")
	# Overlap: Nagasaki and Hirado from far away -> choice list.
	cam.set_view(GlobeMath.facing(33.0, 129.7), 2.3)
	mk.refresh()
	var pa := _pos_of(mk, "nagasaki")
	var pb := _pos_of(mk, "hirado")
	t.check(pa != Vector2.INF and pb != Vector2.INF, "Nagasaki and Hirado visible at region zoom")
	if pa != Vector2.INF and pb != Vector2.INF:
		var mid := (pa + pb) * 0.5
		t.check(mk.ports_at(mid).size() >= 2, "overlapping ports within 44 units: %d" % mk.ports_at(mid).size())
		mk.handle_tap(mid)
		t.check(mk.chooser_open(), "overlap opens the choice list")
		mk.close_chooser()
	# Close zoom: ports projected off the screen are dropped; only on-screen ones can be tapped.
	cam.set_view(GlobeMath.facing(float(a["lat"]), float(a["lon"])), cam.min_dist())
	mk.refresh()
	var rect := cam.camera.get_viewport().get_visible_rect()
	var off := mk.visible_ports.filter(func(v: Dictionary) -> bool:
		return not rect.grow(PortMarkers.BADGE_CULL_MARGIN).has_point(v["pos"]) or (v["tappable"] and not rect.has_point(v["pos"])))
	t.check(off.is_empty(), "close zoom: no off-screen port in the list (%d)" % off.size())
	# A viewport size change re-projects the markers without a camera move.
	cam.set_view(GlobeMath.facing(float(a["lat"]), float(a["lon"])), 1.6)
	var vp := cam.camera.get_viewport()
	mk.visible_ports = []
	vp.size_changed.emit()
	t.check(not mk.visible_ports.is_empty(), "viewport size change refreshes the markers")
	# Hidden side: the other side of the globe.
	cam.set_view(GlobeMath.facing(-30.0, -60.0), 3.0)
	mk.refresh()
	t.check(mk.visible_ports.is_empty(), "no East Asian port visible from the far side")
	t.check(mk.ports_at(c).is_empty(), "nothing tappable from the far side")
	cam.set_view(Quaternion.IDENTITY, 3.0)


func _pos_of(mk: PortMarkers, id: String) -> Vector2:
	for v in mk.visible_ports:
		if v["id"] == id and v["tappable"]:
			return v["pos"]
	return Vector2.INF


func _check_layout(m: Node) -> void:
	var hud: Hud = m.hud
	var vp := hud.get_viewport_rect()
	print("    window %s -> viewport %s" % [t.get_tree().root.size, vp.size])
	var safe := Rect2(Vector2(Hud.SAFE - 0.5, 0), vp.size - Vector2(2 * Hud.SAFE - 1, 0))
	for n in ["GoldBar", "Settings", "Menu", "Zoom", "GoodsBar"]:
		var c: Control = hud.get_node(n)
		var r := c.get_global_rect()
		t.check(safe.encloses(r), "HUD %s inside the safe area %s" % [n, r])
	var gold: Control = hud.get_node("GoldBar")
	t.check(absf(gold.get_global_rect().get_center().x - vp.size.x * 0.5) < 2.0, "gold bar centered")
	var menu: Control = hud.get_node("Menu")
	t.check(menu.get_child_count() == (3 if Release.BASIC_GAME else 4) and is_equal_approx(menu.get_global_rect().position.x, Hud.SAFE), "menu buttons at the left margin")
	var zoom: Control = hud.get_node("Zoom")
	t.check(is_equal_approx(zoom.get_global_rect().end.x, vp.size.x - Hud.SAFE), "zoom buttons at the right margin")
	for b in menu.get_children() + zoom.get_children():
		t.check((b as Control).size.x >= 88 and (b as Control).size.y >= 88, "button %s >= 88 touch size" % b.name)


func _check_faction(m: Node) -> void:
	t.check(m.faction_panel != null, "first launch shows the faction panel")
	t.check(m.faction_panel.cards.size() == 3, "3 faction cards (Ming, Joseon, Japan)")
	m.faction_panel.cards["joseon"].pressed.emit()
	t.check(SaveData.faction == "joseon" and SaveData.start_port == "busan", "choosing Joseon saves faction and start port")
	t.check(m.faction_panel == null, "panel closes after the choice")
	var cam: GlobeCamera = m.cam_ctl
	t.check(cam.is_animating(), "camera moves to the start port")
	cam._tween.custom_step(10.0)
	var a: Dictionary = GameData.port("busan")["anchorage"]
	var n: Vector3 = cam.q * GlobeMath.to_vec(float(a["lat"]), float(a["lon"]))
	t.check(n.distance_to(Vector3.BACK) < 0.01 and is_equal_approx(cam.d, Settings.f("camera", "focusDist")), "Busan faces the camera after the zoom")
	# Continue: a second Main built from this save restores the view and shows no panel.
	var saved := SaveData.to_dict()
	var saved_q := cam.q
	var saved_d := cam.d
	m.queue_free()
	await t.get_tree().process_frame
	SaveData.apply_dict(JSON.parse_string(JSON.stringify(saved)))
	var again: Node = MAIN.instantiate()
	t.add_child(again)
	await t.get_tree().process_frame
	t.check(again.faction_panel == null, "next launch: no faction panel")
	t.check(again.cam_ctl.q.is_equal_approx(saved_q) and is_equal_approx(again.cam_ctl.d, saved_d), "next launch restores the camera")
	main = again
	SaveData.apply_dict({})
