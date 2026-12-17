extends RefCounted
## B-10: loads and unloads become staggered +n / -n popups over the ship (design.md §0.1.8).


func run(t: Node) -> void:
	SaveData.apply_dict({})
	SaveData.start_faction("japan", "nagasaki")
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	t.add_child(main)
	var overlay: FleetOverlay = main.fleet_overlay
	var w := GameState.world()
	w.cargo_events.clear()
	overlay._popups.clear()
	GameState.buy("silver", 5)
	t.check(w.cargo_events.size() == 1 and int(w.cargo_events[0]["qty"]) == 5 and w.cargo_events[0]["good"] == "silver",
		"a purchase queues a +5 load event")
	GameState.main_fleet()["port"] = "hirado"   # Hirado buys silver
	GameState.sell("silver", 2)
	overlay._process(0.0)
	t.check(w.cargo_events.is_empty() and overlay._popups.size() == 2 and int(overlay._popups[0]["qty"]) == 5
		and int(overlay._popups[1]["qty"]) == -2, "the ship overlay turns loads and unloads into +/- popups")
	t.check(is_equal_approx(float(overlay._popups[1]["start"]) - float(overlay._popups[0]["start"]), FleetOverlay.POPUP_GAP),
		"several trades show one after another")
	t.check(int(overlay._popups[1]["slot"]) == 1, "a popup shown while another of the same ship is up sits beside it")
	SaveData.apply_dict(JSON.parse_string(JSON.stringify(SaveData.to_dict())))
	overlay._process(0.0)
	t.check(overlay._popups.is_empty(), "a replaced world drops the old popups")
	w = GameState.world()
	for i in World.CARGO_EVENTS_MAX + 5:
		Trade.note(w, GameState.main_fleet(), "nagasaki", "silver", 1)
	t.check(w.cargo_events.size() == World.CARGO_EVENTS_MAX, "unread events are capped when nothing draws them")
	main.free()
	SaveData.apply_dict({})
