extends RefCounted
## B-4: drive the visible HUD buttons and the ordinary globe tap handler.

func run(t: Node) -> void:
	SaveData.start_faction("japan", "nagasaki")
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	t.add_child(main)
	main.cam_ctl.focus_on(33.0, 128.0, 1.8, 0.0)
	await t.get_tree().process_frame
	_check_bubbles(t, main)
	_check_pages(t, main)
	main.free()
	SaveData.apply_dict({})


func _check_bubbles(t: Node, main: Node) -> void:
	var hud: Hud = main.hud
	var layer: PortPriceBubbles = main.price_bubbles
	var silver := hud._goods_ids.find("silver")
	t.check(silver >= 0 and silver < Hud.GOODS_SLOTS, "silver is offered on the first page")
	if silver < 0 or silver >= Hud.GOODS_SLOTS:
		return
	hud.goods_slots[silver].pressed.emit()
	t.check(hud.selected_good == "silver" and layer.selected_good == "silver" and not layer.bubbles.is_empty(),
		"pressing a slot projects prices for its selected good")
	t.check(main.markers._price_label_ids.size() == layer.bubbles.size(),
		"visible price cards replace duplicate map names")
	var locked := {}
	var prices_match := true
	for item in layer.bubbles:
		var id: String = item["id"]
		prices_match = prices_match and item["price"] == Market.fixed_price(id, "silver")
		if item["locked"] and locked.is_empty():
			locked = item
	t.check(prices_match and not locked.is_empty(), "projected prices include locked markets")
	t.check(PortPriceBubbles._price_label(6800) == "68" and PortPriceBubbles._price_label(123456) == "1,235",
		"price bubbles show rounded, grouped amounts without a currency suffix")
	if not locked.is_empty():
		var rect: Rect2 = locked["rect"]
		main.cam_ctl.tapped.emit(rect.get_center())
		t.check(main.port_panel != null and main.port_panel.port_id == locked["id"], "tapping a locked bubble opens its port panel")
		main.port_panel.close()
	hud.goods_slots[silver].pressed.emit()
	t.check(layer.selected_good == "" and layer.bubbles.is_empty(), "pressing the same slot clears the price overlay")
	t.check(main.markers._price_label_ids.is_empty(), "closing the price overlay restores map names")
	hud.toggle_good("copper")
	t.check(layer.selected_good == "copper" and layer._prices.has("nagasaki"), "selecting another item replaces the prices")
	hud.toggle_good("silver")
	_check_projection(t, layer, main.cam_ctl)


func _check_projection(t: Node, layer: PortPriceBubbles, cam: GlobeCamera) -> void:
	var low := Market.fixed_price("nagasaki", "silver")
	var high := Market.fixed_price("guangzhou", "silver")
	t.check(layer._price_edge(low) == -1 and layer._price_edge(high) == 1,
		"extrema use every market, including locked and off-screen ports")
	var pos := Vector2(110, 150)
	var points := [
		{"id": "hirado", "pos": pos, "size": 3, "locked": false},
		{"id": "nagasaki", "pos": pos, "size": 4, "locked": false},
	]
	var compact := layer._place_bubbles(points, true, Rect2(0, 0, 240, 156), [])
	t.check(compact.size() == 1 and compact[0]["id"] == "nagasaki" and compact[0]["rect"].size.y == PortPriceBubbles.COMPACT_HEIGHT,
		"the compact layout gives the overlapping slot to the lowest price")
	cam.focus_on(28.0, 123.0, 3.0, 0.0)
	var inside := true
	for item in layer.bubbles:
		inside = inside and item["compact"]
	t.check(inside and not layer.bubbles.is_empty(), "zoom level zero recomputes visible bubbles in the compact mode")
	cam.focus_on(-33.0, -52.0, 1.8, 0.0)
	t.check(layer.bubbles.is_empty(), "prices on the far side of the globe are neither drawn nor tappable")


func _check_pages(t: Node, main: Node) -> void:
	var hud: Hud = main.hud
	var initial := hud._goods_ids.duplicate()
	var expected := {}
	for port in GameState.world().unlocked_ports:
		for good in GameData.port(port)["trades"]:
			expected[good] = true
	t.check(initial.size() == expected.size() and initial.all(func(id: String) -> bool: return expected.has(id)),
		"bar lists the deduplicated union of unlocked port goods")
	SaveData.gold = 10000000
	for id in ["xiamen", "goa"]:
		GameState.unlock_port(id)
	t.check(hud._goods_ids.size() > initial.size() and hud._page_count() > 1 and not hud._goods_next.disabled,
		"unlocking new markets immediately adds their goods and another page")
	var selection := hud.selected_good
	hud._goods_next.pressed.emit()
	t.check(hud.goods_page == 1 and hud.selected_good == selection
		and hud.goods_slots[0].text == GameData.good_name(hud._goods_ids[Hud.GOODS_SLOTS]),
		"next page updates cards while retaining the selected good")
	hud._goods_prev.pressed.emit()
	t.check(hud.goods_page == 0 and hud._goods_prev.disabled and hud._goods_dots.text.begins_with("●"),
		"previous page restores the first page and its selected dot")
