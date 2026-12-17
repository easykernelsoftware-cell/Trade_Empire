extends Node3D
## The only game scene (design.md §8.0): no title screen. Globe + HUD; first launch shows the faction panel,
## later launches continue from the save (faction, camera).

const DEFAULT_VIEW := Vector2(30.0, 125.0)   # lat, lon: East Asia faces the camera on first launch

var globe: GlobeView
var camera: Camera3D
var cam_ctl: GlobeCamera
var markers: PortMarkers
var price_bubbles: PortPriceBubbles
var hud: Hud
var ui: CanvasLayer
var faction_panel: FactionPanel
var settings_panel: SettingsPanel
var fleet_overlay: FleetOverlay
var port_panel: PortPanel
var trade_panel: TradePanel
var fleet_info: FleetInfoPanel
var basic_guide_bar: BasicGuideBar
var auto_route_panel: AutoRoutePanel
var summary: ReturnSummary
var tutorial_bar: TutorialBar
var _toast: Label
var _toast_gen := 0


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
	var terrain := TerrainOverlay.new()
	terrain.name = "TerrainOverlay"
	ui.add_child(terrain)
	terrain.setup(camera, globe, cam_ctl)
	markers = PortMarkers.new()
	markers.name = "PortMarkers"
	ui.add_child(markers)
	markers.setup(camera, globe, cam_ctl)
	fleet_overlay = FleetOverlay.new()
	fleet_overlay.name = "FleetOverlay"
	ui.add_child(fleet_overlay)
	fleet_overlay.setup(camera, globe, cam_ctl)
	hud = Hud.new()
	hud.name = "Hud"
	ui.add_child(hud)
	if not Release.BASIC_GAME:
		tutorial_bar = TutorialBar.new()
		tutorial_bar.name = "TutorialBar"
		tutorial_bar.step_shown.connect(func(pid: String) -> void:
			if pid != "":
				markers.highlight_id = pid   # the guide points at this port
			elif markers.highlight_id != "" and port_panel == null:
				markers.highlight_id = ""   # the guide ended: nothing to point at
			markers.queue_redraw())
		ui.add_child(tutorial_bar)
	if Release.BASIC_GAME:
		price_bubbles = PortPriceBubbles.new()
		price_bubbles.name = "PortPriceBubbles"
		ui.add_child(price_bubbles)
		ui.move_child(price_bubbles, hud.get_index())
		price_bubbles.setup(markers, hud)
		hud.goods_selected.connect(price_bubbles.set_good)
		basic_guide_bar = BasicGuideBar.new()
		ui.add_child(basic_guide_bar)
		basic_guide_bar.focus_requested.connect(_focus_guide_port)
		GameState.changed.connect(_refresh_basic_guide)
		_refresh_basic_guide()
		_show_guide_tip.call_deferred()
	_connect()
	_restore_view()
	GameState.tutorial_check.call_deferred()   # a restored save may already be past the shown step
	if SaveData.faction == "":
		_show_faction_panel()
	elif not GameState.world().inbox.is_empty():
		show_summary.call_deferred()


func _connect() -> void:
	cam_ctl.tapped.connect(_on_tap)
	cam_ctl.view_changed.connect(func() -> void: SaveData.camera = cam_ctl.state())
	hud.zoom_in_pressed.connect(func() -> void: cam_ctl.zoom_by(Settings.f("camera", "zoomStep")))
	hud.zoom_out_pressed.connect(func() -> void: cam_ctl.zoom_by(1.0 / Settings.f("camera", "zoomStep")))
	hud.locate_pressed.connect(locate)
	hud.settings_pressed.connect(_open_settings)
	hud.routes_pressed.connect(open_auto_routes)
	hud.menu_pressed.connect(_on_menu)
	markers.port_tapped.connect(open_port)
	GameState.changed.connect(hud.update_gold)
	GameState.changed.connect(hud.update_routes)
	GameState.inbox_ready.connect(show_summary)
	GameState.save_failed.connect(func() -> void: toast(tr("Could not save. Check free storage and try again.")))


func _restore_view() -> void:
	var c := SaveData.camera
	if SaveData.faction != "" and not c.is_empty():
		var a: Array = c["q"]
		cam_ctl.set_view(Quaternion(a[0], a[1], a[2], a[3]), float(c["dist"]))
	else:
		cam_ctl.set_view(GlobeMath.facing(DEFAULT_VIEW.x, DEFAULT_VIEW.y), Settings.f("camera", "startDist"))


func _on_tap(pos: Vector2) -> void:
	if price_bubbles != null:
		var id := price_bubbles.port_at(pos)
		if id != "":
			markers.close_chooser()
			open_port(id)
			return
	markers.handle_tap(pos)


func _show_faction_panel(stage_name: String = Release.STAGE) -> void:
	faction_panel = FactionPanel.new()
	faction_panel.stage_name = stage_name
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
	hud.update_routes()
	hud.update_goods()
	markers.refresh()
	markers.highlight_id = SaveData.start_port
	if tutorial_bar != null:
		tutorial_bar.refresh()
	locate(Settings.f("camera", "focusTime"))
	_refresh_basic_guide()
	_show_guide_tip.call_deferred()


## "My position": the fleet (in port or at sea).
func locate(time: float = 0.6) -> void:
	var f := GameState.main_fleet()
	if f.is_empty():
		return
	var ll := GlobeMath.to_latlon(fleet_overlay.map_position(f, GameState.world().game_seconds))
	cam_ctl.focus_on(ll.x, ll.y, Settings.f("camera", "focusDist"), time)


## Port screen: the market where the fleet is docked, or the departure plan to another port.
func open_port(id: String) -> void:
	if trade_panel != null and trade_panel.pick_port(id):
		return
	if SaveData.faction == "" or auto_route_panel != null:
		return
	if port_panel == null:
		port_panel = BasicPortPanel.new() if Release.BASIC_GAME else PortPanel.new()
		port_panel.name = "PortPanel"
		ui.add_child(port_panel)
		port_panel.closed.connect(func() -> void: port_panel = null)
	port_panel.open(id)
	markers.highlight_id = id
	markers.queue_redraw()
	GameState.tutorial_check(id)
	GameState.guide_opened_port(id)


func toggle_trade_panel() -> void:
	if not GameState.active():
		return
	if trade_panel != null:
		trade_panel.hide()
		trade_panel.queue_free()
		trade_panel = null
		if hud.selected_menu == "trade":
			hud.set_selected_menu("")
		return
	if fleet_info != null:
		fleet_info.close()
	hud.set_selected_menu("trade")
	GameState.guide_opened_trade()
	trade_panel = TradePanel.new()
	trade_panel.name = "TradePanel"
	ui.add_child(trade_panel)
	trade_panel.closed.connect(func() -> void:
		trade_panel = null
		if hud.selected_menu == "trade":
			hud.set_selected_menu(""))
	trade_panel.port_pick_requested.connect(markers.close_chooser)


func _on_menu(id: String) -> void:
	if Release.BASIC_GAME:
		if id == "trade":
			toggle_trade_panel()
		elif id in ["fleet", "cargo"]:
			_toggle_fleet_info(id)
	elif id == "fleet":
		GameState.cycle_fleet()
		locate()


func _toggle_fleet_info(id: String) -> void:
	if not GameState.active():
		return
	if trade_panel != null:
		toggle_trade_panel()
	if fleet_info != null:
		var was_cargo := fleet_info.cargo_mode
		fleet_info.close()
		if was_cargo == (id == "cargo"):
			return
	fleet_info = FleetInfoPanel.new()
	fleet_info.name = "FleetInfoPanel"
	fleet_info.cargo_mode = id == "cargo"
	ui.add_child(fleet_info)
	hud.set_selected_menu(id)
	fleet_info.good_pressed.connect(hud.toggle_good)
	fleet_info.locate_pressed.connect(_locate_fleet)
	fleet_info.closed.connect(func() -> void:
		fleet_info = null
		if hud.selected_menu == id:
			hud.set_selected_menu(""))


func _locate_fleet(id: int) -> void:
	GameState.select_fleet(id)
	locate()


func _refresh_basic_guide() -> void:
	if basic_guide_bar == null:
		return
	basic_guide_bar.refresh()
	var target := BasicGuide.target_port() if basic_guide_bar.visible else ""
	if target != markers.guide_id:
		markers.guide_id = target
		markers.refresh()
	var trade_hint := BasicGuide.step() == BasicGuide.AUTO
	if hud.guide_trade != trade_hint:
		hud.guide_trade = trade_hint
		hud.set_selected_menu(hud.selected_menu)


func _focus_guide_port() -> void:
	var id := BasicGuide.target_port()
	if id == "":
		return
	var ll := GlobeMath.to_latlon(GameData.port_vec(id))
	cam_ctl.focus_on(ll.x, ll.y, Settings.f("camera", "focusDist"), 0.45)


func _show_guide_tip() -> void:
	if not GameState.active() or not GameState.guide_show_tip():
		return
	var tip := Label.new()
	tip.text = tr("Tap a good in the bottom bar to see where it is cheap")
	tip.add_theme_font_size_override("font_size", 28)
	tip.add_theme_color_override("font_color", Hud.C_TEXT)
	tip.add_theme_stylebox_override("normal", Hud.box(Hud.C_CREAM, 18, 12, Hud.C_SHADOW, 4))
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(tip)
	Hud.place(tip, Vector2(0.5, 1), Vector2(-440, -244), Vector2(880, 60))
	get_tree().create_timer(6.0).timeout.connect(tip.queue_free)


func open_auto_routes() -> void:
	if auto_route_panel != null or not GameState.auto_routes_open():
		return
	if port_panel != null:
		port_panel.hide()
		port_panel.queue_free()
		port_panel = null
	auto_route_panel = AutoRoutePanel.new()
	ui.add_child(auto_route_panel)
	auto_route_panel.closed.connect(func() -> void: auto_route_panel = null)


## Game notification (design.md §4.3): show one saved event at a time.
func show_summary() -> void:
	if summary != null and not summary.is_current():
		summary.hide()
		summary.queue_free()
		summary = null
	if summary != null or GameState.world().inbox.is_empty() or SaveData.faction == "":
		return
	summary = ReturnSummary.new()
	summary.name = "ReturnSummary"
	ui.add_child(summary)
	summary.closed.connect(func() -> void:
		summary = null
		show_summary.call_deferred())   # show the next unconfirmed event


func toast(text: String) -> void:
	if _toast == null:
		_toast = Label.new()
		_toast.add_theme_font_size_override("font_size", 28)
		_toast.add_theme_color_override("font_color", Color.WHITE)
		_toast.add_theme_color_override("font_outline_color", Color("#B0413E"))
		_toast.add_theme_constant_override("outline_size", 10)
		ui.add_child(_toast)
		Hud.place(_toast, Vector2(0.5, 0.0), Vector2(-500, 120), Vector2(1000, 60))
		_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.text = text
	_toast.visible = true
	_toast_gen += 1
	var gen := _toast_gen
	get_tree().create_timer(4.0).timeout.connect(func() -> void:
		if is_instance_valid(_toast) and gen == _toast_gen:   # only the latest toast's timer hides it
			_toast.visible = false)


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
