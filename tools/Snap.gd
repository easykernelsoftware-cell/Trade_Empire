extends Node
## Renders the game screen to a PNG (needs a real renderer, not --headless). Never touches the player's save.
##   godot --path . --resolution 1920x1080 res://tools/Snap.tscn -- out=C:/tmp/a.png view=35,129,1.6 faction=joseon panel=1
## view = lat,lon,dist; faction = choose that faction first; panel=1 keeps the faction panel open.
## gold=N sets the gold; buyship=<ship id> buys that ship where the fleet lies; port=<id> tab=shipyard opens that tab.
## M2: buy=good:qty (buy at the start port), sail=port_id, t=seconds (game time after sailing), port=port_id (open the
## port screen), good=good_id (select it there), side=buy/sell, summary=1 (show the saved game notification).

## B-4: unlock=port_id[,port_id...] buys unlocks; goods_page=N selects a 1-based page; price_good=good_id toggles bubbles.

## B-5: trade=a,b,outbound[,inbound], trade_run=1 starts it, trade_finish=1 requests stop.

## B-9: with trade=..., loop=port:buy:qty:sell+sell/port:... replaces it by a 2-5 port loop.

## B-6: info=cargo/fleet opens that panel, guide=skip hides the onboarding for a panel capture.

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
	if args.has("factions_v1"):
		main.faction_panel.free()
		main._show_faction_panel("v1")
		await get_tree().process_frame
		main.faction_panel.find_children("*", "ScrollContainer", true, false)[0].scroll_horizontal = 900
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
	if args.has("gold"):
		SaveData.gold = int(args["gold"]) * 100
	if args.has("unlock"):
		for id in str(args["unlock"]).split(",", false):
			GameState.unlock_port(id)
	if args.has("goods_page"):
		main.hud.change_goods_page(int(args["goods_page"]) - 1)
	if args.has("price_good"):
		main.hud.toggle_good(str(args["price_good"]))
	if args.has("buyship"):
		GameState.buy_ship(str(args["buyship"]), str(GameState.main_fleet()["port"]))
	if args.has("buy"):
		var bq: PackedStringArray = str(args["buy"]).split(":")
		GameState.buy(bq[0], int(bq[1]))
	if args.has("sail"):
		GameState.depart(str(args["sail"]))
	if args.has("t"):
		SaveData.world.advance(float(args["t"]), SaveData.faction)
		main._refresh_basic_guide()
	if args.has("port"):
		main.open_port(str(args["port"]))
		if args.has("good"):
			main.port_panel._good = str(args["good"])
			if args.has("side"):
				main.port_panel._side = Market.SELL if str(args["side"]) == "sell" else Market.BUY
			main.port_panel._rebuild()
		if args.has("tab"):
			main.port_panel._tab = str(args["tab"])
			main.port_panel._rebuild()
	if args.has("trade"):
		var items := str(args["trade"]).split(",")
		var spec: Dictionary = {"a": items[0], "b": items[1], "outbound": items[2], "inbound": items[3] if items.size() > 3 else ""}
		if args.has("loop"):
			spec = _loop_spec(str(args["loop"]))
		GameState.save_trade_draft(spec)
		if args.has("trade_run"):
			GameState.start_trade(spec)
		if args.has("trade_finish"):
			GameState.set_trade_finishing(true)
		main.hud.menu_buttons["trade"].pressed.emit()
	if args.get("guide") == "seen" and not SaveData.basic_guide.is_empty():
		SaveData.basic_guide["tip_seen"] = true
	if args.get("guide") == "skip":
		GameState.guide_skip()
	if args.get("info") in ["cargo", "fleet"]:
		main.hud.menu_buttons[str(args["info"])].pressed.emit()
	if args.has("summary"):
		main.show_summary()
	if args.has("autoroute"):
		SaveData.world.first_round_trip = true
		main.hud.update_routes()
		main.open_auto_routes()
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var out := str(args.get("out", "user://snap.png"))
	img.save_png(out)
	print("Snap saved ", out, " ", img.get_size())
	get_tree().quit()


func _loop_spec(text: String) -> Dictionary:
	var stops := []
	for part in text.split("/"):
		var f := part.split(":")
		var sells: Array = Array(f[3].split("+", false)) if f.size() > 3 else []
		stops.append(TradeLoop.make_stop(f[0], f[1] if f.size() > 1 else "", int(f[2]) if f.size() > 2 else 0, sells))
	return {"stops": stops}
