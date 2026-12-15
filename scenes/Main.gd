extends Node3D
## The only game scene (design.md §8.0): no title screen. Globe + HUD; first launch shows the faction panel,
## later launches continue from the save (faction, camera).

const DEFAULT_VIEW := Vector2(30.0, 125.0)   # lat, lon: East Asia faces the camera on first launch

var globe: GlobeView
var camera: Camera3D
var cam_ctl: GlobeCamera
var markers: PortMarkers
var hud: Hud
var ui: CanvasLayer
var faction_panel: FactionPanel
var settings_panel: SettingsPanel


func _ready() -> void:
	globe = GlobeView.new()
	globe.name = "Globe"
	add_child(globe)
	camera = Camera3D.new()
	camera.name = "Camera"
	add_child(camera)
	cam_ctl = GlobeCamera.new()
	cam_ctl.name = "GlobeCamera"
	add_child(cam_ctl)
	cam_ctl.setup(globe, camera)
	ui = CanvasLayer.new()
	ui.name = "UI"
	add_child(ui)
	markers = PortMarkers.new()
	markers.name = "PortMarkers"
	ui.add_child(markers)
	markers.setup(camera, globe, cam_ctl)
	hud = Hud.new()
	hud.name = "Hud"
	ui.add_child(hud)
	_connect()
	_restore_view()
	if SaveData.faction == "":
		_show_faction_panel()


func _connect() -> void:
	cam_ctl.tapped.connect(_on_tap)
	cam_ctl.view_changed.connect(func() -> void: SaveData.camera = cam_ctl.state())
	hud.zoom_in_pressed.connect(func() -> void: cam_ctl.zoom_by(Settings.f("camera", "zoomStep")))
	hud.zoom_out_pressed.connect(func() -> void: cam_ctl.zoom_by(1.0 / Settings.f("camera", "zoomStep")))
	hud.locate_pressed.connect(locate)
	hud.settings_pressed.connect(_open_settings)
	markers.port_tapped.connect(func(id: String) -> void: print("port tapped: ", id))   # M2: port screen


func _restore_view() -> void:
	var c := SaveData.camera
	if SaveData.faction != "" and not c.is_empty():
		var a: Array = c["q"]
		cam_ctl.set_view(Quaternion(a[0], a[1], a[2], a[3]), float(c["dist"]))
	else:
		cam_ctl.set_view(GlobeMath.facing(DEFAULT_VIEW.x, DEFAULT_VIEW.y), Settings.f("camera", "startDist"))


func _on_tap(pos: Vector2) -> void:
	markers.handle_tap(pos)


func _show_faction_panel() -> void:
	faction_panel = FactionPanel.new()
	faction_panel.name = "FactionPanel"
	ui.add_child(faction_panel)
	faction_panel.chosen.connect(choose_faction)


## First-launch choice: save, close the panel, zoom to the start port (design.md §8.0).
func choose_faction(id: String) -> void:
	var f := GameData.faction(id)
	if f.is_empty():
		return
	if not SaveData.start_faction(id, str(f["start_port"])):
		if faction_panel != null:   # nothing changed: the player can try again
			faction_panel.show_error(tr("Could not save. Check free storage and try again."))
		return
	if faction_panel != null:
		faction_panel.queue_free()
		faction_panel = null
	hud.update_gold()
	markers.highlight_id = SaveData.start_port
	locate(Settings.f("camera", "focusTime"))


## "My position": the start port until fleets exist (M2).
func locate(time: float = 0.6) -> void:
	var p := GameData.port(SaveData.start_port)
	if p.is_empty():
		return
	var a: Dictionary = p["anchorage"]
	cam_ctl.focus_on(float(a["lat"]), float(a["lon"]), Settings.f("camera", "focusDist"), time)


func _open_settings() -> void:
	if settings_panel != null:
		return
	settings_panel = SettingsPanel.new()
	ui.add_child(settings_panel)
	settings_panel.closed.connect(func() -> void: settings_panel = null)
	settings_panel.new_game_requested.connect(func() -> void:
		if SaveData.new_game():
			get_tree().reload_current_scene.call_deferred()
		else:
			push_warning("Main: new game could not be saved; progress kept"))
