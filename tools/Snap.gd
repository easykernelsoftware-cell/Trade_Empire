extends Node
## Renders the game screen to a PNG (needs a real renderer, not --headless). Never touches the player's save.
##   godot --path . --resolution 1920x1080 res://tools/Snap.tscn -- out=C:/tmp/a.png view=35,129,1.6 faction=joseon panel=1
## view = lat,lon,dist; faction = choose that faction first; panel=1 keeps the faction panel open.

func _ready() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	SaveData.use_test_profile()
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	if args.has("faction"):
		main.choose_faction(str(args["faction"]))
	elif not args.has("panel") and main.faction_panel != null:
		main.faction_panel.queue_free()
		main.faction_panel = null
	if args.has("view"):
		var v: PackedStringArray = str(args["view"]).split(",")
		main.cam_ctl.focus_on(float(v[0]), float(v[1]), float(v[2]), 0.0)
	elif args.has("faction"):
		main.cam_ctl._tween.custom_step(10.0)
	if args.has("settings"):
		main._open_settings()
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var out := str(args.get("out", "user://snap.png"))
	img.save_png(out)
	print("Snap saved ", out, " ", img.get_size())
	get_tree().quit()
