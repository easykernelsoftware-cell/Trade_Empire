extends RefCounted
## Exercises the panel wired to Main, including saved actions and in-place card updates.

func run(t: Node) -> void:
	SaveData.start_faction("japan", "nagasaki")
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	t.add_child(main)
	main.open_port("nagasaki")
	var panel := main.port_panel as BasicPortPanel
	t.check(panel != null, "Main uses the basic port panel")
	if panel == null:
		main.free()
		return
	_check_art(t)
	await _market(t, panel)
	_locked(t, panel)
	_departure(t, panel)
	main.free()
	SaveData.apply_dict({})


func _check_art(t: Node) -> void:
	var bad := []
	for good in GameData.goods:
		var asset: Texture2D = load(BasicPortPanel.GOOD_ART % str(good["id"]))
		if asset == null or asset.get_size() != Vector2(256, 256):
			bad.append(good["id"])
	t.check(bad.is_empty(), "all goods have imported 256 px icons %s" % [bad])


func _market(t: Node, p: BasicPortPanel) -> void:
	var f := GameState.main_fleet()
	var good := "silver"
	var card: Dictionary = p._cards[good]
	var buy: Button = card["buy"]
	var sell: Button = card["sell"]
	var initial := SaveData.gold
	var price := Market.fixed_price("nagasaki", good)
	t.check(p._cards.size() == GameData.port("nagasaki")["trades"].size()
		and sell.disabled and buy.custom_minimum_size == Vector2(88, 88),
		"docked port shows one card per good with accessible controls")
	buy.pressed.emit()
	t.check(SaveData.gold == initial - price and Trade.held(f, good) == 1
		and card["held"].text == p.tr("Held %d") % 1 and p._cards[good]["buy"] == buy,
		"Buy saves one unit and refreshes the existing card")
	buy.toggle_mode = true
	buy.set_pressed_no_signal(true)
	buy.button_down.emit()
	await p.get_tree().create_timer(BasicPortPanel.REPEAT_DELAY + 0.04).timeout
	var held := Trade.held(f, good)
	buy.button_up.emit()
	buy.set_pressed_no_signal(false)
	buy.pressed.emit()  # release after auto-repeat adds no extra unit
	await p.get_tree().create_timer(BasicPortPanel.REPEAT_INTERVAL + 0.04).timeout
	t.check(held >= 2 and Trade.held(f, good) == held, "holding buys more than once and releasing stops")
	sell.button_down.emit()
	sell.button_up.emit()
	sell.pressed.emit()
	t.check(Trade.held(f, good) == held - 1 and p._profit.text == "0G", "Sell saves one unit and displays realized profit")
	card["buy_max"].pressed.emit()
	t.check(Trade.held(f, good) == mini(40, initial / price), "Buy Max fills the affordable hold")
	card["sell_max"].pressed.emit()
	t.check(Trade.held(f, good) == 0 and SaveData.gold == initial and sell.disabled,
		"Sell Max clears held units and restores the original gold at the same port")
	SaveData.fail_next_saves = 1
	buy.button_down.emit()
	buy.button_up.emit()
	buy.pressed.emit()
	f = GameState.main_fleet()
	t.check(Trade.held(f, good) == 0 and SaveData.gold == initial
		and p._message.text == PortPanel.reason_text("save_failed"), "a failed trade does not update gold or held quantity")


func _locked(t: Node, p: BasicPortPanel) -> void:
	var cost := World.port_unlock_cost("sakai")
	SaveData.gold = cost - 100
	p.open("sakai")
	t.check(p._unlock_button.disabled and not p._shortfall.text.is_empty() and p._cards.is_empty(),
		"locked panel shows the gold shortfall without trade actions")
	SaveData.gold = cost
	p._rebuild()
	p._unlock_button.pressed.emit()
	var dialog: ConfirmationDialog
	for child in p.get_children():
		if child is ConfirmationDialog:
			dialog = child
	t.check(dialog != null and not GameState.world().port_unlocked("sakai"), "unlock requires one confirmation")
	if dialog != null:
		dialog.confirmed.emit()
	t.check(GameState.world().port_unlocked("sakai") and SaveData.gold == 0 and p._unlock_button == null,
		"confirmed unlock replaces the locked panel")


func _departure(t: Node, p: BasicPortPanel) -> void:
	var plan := GameState.world().plan_departure(1, "hirado", SaveData.faction, SaveData.gold)
	p.open("hirado")
	var caption := p.tr("Sail here · %d s") % ceili(float(plan["seconds"]))
	var sail: Button
	for node in p.find_children("*", "Button", true, false):
		if node.text == caption:
			sail = node
	t.check(sail != null and p._cards.is_empty(), "remote port offers the timed departure without trade actions")
	if sail != null:
		sail.pressed.emit()
	t.check(GameState.main_fleet().get("state") == "sailing" and p._eta_label != null,
		"departure replaces port actions with remaining sailing time")
	var cheap := 0
	var expensive := 0
	for port in GameData.ports:
		var id := str(port["port_id"])
		if "silver" in port["trades"]:
			var band := BasicPortPanel.price_band(id, "silver")
			cheap += int(band == -1)
			expensive += int(band == 1)
	t.check(cheap > 0 and expensive > 0, "the full-port price distribution yields both labels")
