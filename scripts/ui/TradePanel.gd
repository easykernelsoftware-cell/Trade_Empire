class_name TradePanel
extends PanelContainer
## Trade setup (design.md §0.1.6): ship, 2-5 ports in visiting order (▲▼ to reorder), per port one good to buy and
## any goods to sell with their sale room (§0.1.7), the simulated first lap, and start / stop.
## Every change is saved at once as the fleet's draft; nothing can change while the fleet trades.

signal closed

const TOUCH := Vector2(88, 88)
const PORT_ART := preload("res://assets/art/map/port_badge_normal.png")
const C_BUY := Color("#E3F3DD")
const C_SELL := Color("#FCE9D6")
const C_WARN := Color("#8F4509")
const C_SOFT := Color("#7A6650")

var _fleet: OptionButton
var _capacity: Label
var _count: Label
var _add: MenuButton
var _rows: VBoxContainer
var _route: Label
var _profit: Label
var _estimate: Label
var _status: Label
var _warning: Label
var _action: Button
var _rooms: Array = []   # [Label, port, good] refreshed every half second
var _key: Array = []
var _spec := TradeLoop.draft()
var _timer := Timer.new()


func _ready() -> void:
	add_theme_stylebox_override("panel", Hud.box(Hud.C_CREAM, 32, 24, Hud.C_SHADOW, 8))
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	offset_left = Hud.SAFE + Hud.MENU_SIZE + 24
	offset_right = -Hud.SAFE - 24
	offset_top = 40
	offset_bottom = -40
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	add_child(stack)
	_build_header(stack)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 16)
	stack.add_child(bar)
	_build_ship_row(bar)
	_build_port_header(bar)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_deadzone = 12
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 8)
	scroll.add_child(_rows)
	_route = _label("", 26, C_SOFT)
	_route.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(_route)
	_build_result(stack)
	_action = _button("", Hud.C_PLUS)
	_action.custom_minimum_size.y = 104
	_action.add_theme_font_size_override("font_size", 38)
	stack.add_child(_action)
	_action.pressed.connect(_on_action)
	_timer.wait_time = 0.5
	_timer.timeout.connect(_tick)
	add_child(_timer)
	_timer.start()
	GameState.changed.connect(refresh)
	GameState.fleet_selected.connect(refresh)
	refresh()


func _build_header(stack: VBoxContainer) -> void:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	stack.add_child(header)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_theme_constant_override("separation", 0)
	header.add_child(titles)
	titles.add_child(_label("⇄ " + tr("Trade setup"), 46))
	titles.add_child(_label(tr("Register ports in order and choose what to load and unload at each"), 24, C_SOFT))
	var close := _button("×")
	close.pressed.connect(func() -> void:
		hide()
		closed.emit()
		queue_free())
	header.add_child(close)


func _build_ship_row(row: HBoxContainer) -> void:
	var caption := _label(tr("Ship"), 30)
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(caption)
	_fleet = _option(row, 420)
	_fleet.item_selected.connect(func(index: int) -> void: GameState.select_fleet(int(_fleet.get_item_metadata(index))))
	_capacity = _label("", 28)
	_capacity.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_capacity)


func _build_port_header(row: HBoxContainer) -> void:
	var caption := _label(tr("Ports (visiting order)"), 30)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(caption)
	_count = _label("", 26, C_SOFT)
	_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_count)
	_add = _menu("+ " + tr("Add port"), Hud.C_PLUS)
	_add.get_popup().id_pressed.connect(func(index: int) -> void:
		var port := str(_add.get_popup().get_item_metadata(_add.get_popup().get_item_index(index)))
		var draft := _spec.duplicate(true)
		draft["stops"].append(TradeLoop.make_stop(port))
		_save(draft))
	row.add_child(_add)


func _build_result(stack: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	stack.add_child(row)
	_profit = _label("", 42)
	_profit.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(_profit)
	_estimate = _label("", 27)
	_estimate.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_estimate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_estimate.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_estimate)
	_warning = _label("", 25, C_WARN)
	_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(_warning)
	_status = _label("", 25)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(_status)


# ---- small widgets ----

func _label(text: String, font_size: int, color: Color = Hud.C_TEXT) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	return label


func _button(text: String, background: Color = Color.WHITE) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = TOUCH
	button.add_theme_font_size_override("font_size", 30)
	Hud.style_button(button, background, Hud.C_TEXT)
	button.add_theme_stylebox_override("disabled", Hud.box(Color("#E0DCD0"), 22, 7))
	button.add_theme_color_override("font_disabled_color", Color("#686257"))
	return button


func _menu(text: String, background: Color = Color.WHITE) -> MenuButton:
	var menu := MenuButton.new()
	menu.text = text
	menu.flat = false
	menu.custom_minimum_size = TOUCH
	menu.add_theme_font_size_override("font_size", 28)
	Hud.style_button(menu, background, Hud.C_TEXT, 18)
	menu.add_theme_stylebox_override("disabled", Hud.box(Color("#E0DCD0"), 18, 7))
	_style_popup(menu.get_popup())
	return menu


func _style_popup(popup: PopupMenu) -> void:
	popup.add_theme_font_size_override("font_size", 28)
	popup.add_theme_constant_override("v_separation", 56)
	popup.add_theme_constant_override("icon_max_width", 48)


func _option(row: Container, width: float) -> OptionButton:
	var select := OptionButton.new()
	select.custom_minimum_size = Vector2(width, TOUCH.y)
	select.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	select.add_theme_font_size_override("font_size", 28)
	select.add_theme_constant_override("icon_max_width", 52)
	_style_popup(select.get_popup())
	Hud.style_button(select, Color.WHITE, Hud.C_TEXT, 18)
	select.add_theme_color_override("font_disabled_color", Color("#655E52"))
	row.add_child(select)
	return select


func _add_choice(select: OptionButton, id: Variant, text: String, icon: Texture2D = null) -> void:
	if icon == null:
		select.add_item(text)
	else:
		select.add_icon_item(icon, text)
	select.set_item_metadata(select.item_count - 1, id)


func _select_id(select: OptionButton, id: Variant) -> void:
	for i in select.item_count:
		if select.get_item_metadata(i) == id:
			select.select(i)
			return
	select.select(0)


func _section(color: Color) -> PanelContainer:
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", Hud.box(color, 16, 8))
	return box


# ---- state ----

func refresh() -> void:
	var fleet := GameState.main_fleet()
	if fleet.is_empty():
		return
	_spec = TradeLoop.normalize(fleet.get("trade_loop", {}).get("spec", TradeLoop.draft()))
	var run := TradeLoop.run_state(fleet)
	var running := not run.is_empty()
	var key := [SaveData.world_epoch, int(fleet["id"]), GameState.world().fleets.size(),
		GameState.world().unlocked_ports.duplicate(), _spec.duplicate(true), running]
	if key != _key:
		_key = key
		_fill_fleets(fleet, running)
		_fill_add(running)
		_build_rows(running)
	_route.text = _route_text()
	if running:
		_show_run(run)
	else:
		_show_estimate(fleet)


func _tick() -> void:
	for entry in _rooms:
		if is_instance_valid(entry[0]):
			entry[0].text = _room_text(entry[1], entry[2])
	var fleet := GameState.main_fleet()
	if not fleet.is_empty() and not TradeLoop.running(fleet):
		_show_estimate(fleet)


func _fill_fleets(fleet: Dictionary, running: bool) -> void:
	_fleet.clear()
	for f in GameState.world().fleets:
		var names := PackedStringArray()
		for ship in f["ships"]:
			names.append(GameData.ship_name(ship))
		var text := "%d. %s" % [int(f["id"]), " / ".join(names)]
		if TradeLoop.running(f):
			text += " · " + tr("Trading")
		_add_choice(_fleet, int(f["id"]), text)
	_select_id(_fleet, int(fleet["id"]))
	_fleet.disabled = GameState.world().fleets.size() < 2
	_capacity.text = tr("Capacity %d") % Voyage.capacity(fleet["ships"], fleet.get("upgrades", []))


func _fill_add(running: bool) -> void:
	var popup := _add.get_popup()
	popup.clear()
	var used := TradeLoop.ports(_spec)
	for id in GameState.world().unlocked_ports:
		if id not in used:
			popup.add_icon_item(PORT_ART, GameData.port_name(id))
			popup.set_item_metadata(popup.item_count - 1, id)
	_count.text = tr("Registered %d/%d") % [used.size(), TradeLoop.MAX_STOPS]
	_add.disabled = running or used.size() >= TradeLoop.MAX_STOPS or popup.item_count == 0


func _save(draft: Dictionary) -> void:
	var result := GameState.save_trade_draft(draft)
	if not result["ok"]:
		_key.clear()
		refresh()
		_status.text = reason_text(result["reason"])


# ---- port rows ----

func _build_rows(running: bool) -> void:
	_rooms.clear()
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	var stops: Array = _spec["stops"]
	if stops.is_empty():
		_rows.add_child(_label(tr("Add at least two unlocked ports"), 28, C_SOFT))
	for i in stops.size():
		_rows.add_child(_stop_row(i, running))


func _stop_row(index: int, running: bool) -> PanelContainer:
	var stop: Dictionary = _spec["stops"][index]
	var card := _section(Color("#FFF9EB"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var up := _button("▲")
	up.disabled = running or index == 0
	up.pressed.connect(_move.bind(index, -1))
	row.add_child(up)
	var down := _button("▼")
	down.disabled = running or index == _spec["stops"].size() - 1
	down.pressed.connect(_move.bind(index, 1))
	row.add_child(down)
	row.add_child(_port_cell(index, stop["port"]))
	row.add_child(_buy_cell(index, stop, running))
	row.add_child(_sell_cell(index, stop, running))
	var remove := _button("🗑")
	remove.disabled = running
	remove.pressed.connect(func() -> void:
		var draft := _spec.duplicate(true)
		draft["stops"].remove_at(index)
		_save(draft))
	row.add_child(remove)
	return card


func _port_cell(index: int, port: String) -> Control:
	var cell := HBoxContainer.new()
	cell.custom_minimum_size.x = 300
	cell.add_theme_constant_override("separation", 8)
	var number := _label(str(index + 1), 30, Color.WHITE)
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	number.custom_minimum_size = Vector2(52, 52)
	number.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var badge := PanelContainer.new()
	badge.add_theme_stylebox_override("panel", Hud.box(Hud.C_TEAL, 26))
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.add_child(number)
	cell.add_child(badge)
	var art := TextureRect.new()
	art.texture = PORT_ART
	art.custom_minimum_size = Vector2(64, 64)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cell.add_child(art)
	var name := _label(GameData.port_name(port), 30)
	name.autowrap_mode = TextServer.AUTOWRAP_OFF
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cell.add_child(name)
	return cell


func _buy_cell(index: int, stop: Dictionary, running: bool) -> Control:
	var box := _section(C_BUY)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	box.add_child(col)
	col.add_child(_label(tr("Buy (load)"), 22, Color("#266446")))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	col.add_child(row)
	var good := _option(row, 300)
	_add_choice(good, "", tr("None"))
	for id in GameData.port(stop["port"]).get("trades", []):
		if id in stop["sell"]:
			continue
		var text := GameData.good_name(id)
		if _sale_price(id, index) <= Market.fixed_price(stop["port"], id):
			text += " · " + tr("Loss")
		_add_choice(good, id, text, Hud.good_art(id))
	_select_id(good, stop["buy"])
	good.disabled = running
	good.item_selected.connect(func(i: int) -> void: _set_stop(index, "buy", str(good.get_item_metadata(i))))
	var qty := _option(row, 170)
	_add_choice(qty, 0, tr("Max"))
	var capacity := Voyage.capacity(GameState.main_fleet()["ships"], GameState.main_fleet().get("upgrades", []))
	for n in range(10, capacity, 10):
		_add_choice(qty, n, tr("%d units") % n)
	_select_id(qty, int(stop["buy_qty"]))
	qty.disabled = running or stop["buy"] == ""
	qty.item_selected.connect(func(i: int) -> void: _set_stop(index, "buy_qty", int(qty.get_item_metadata(i))))
	return box


func _sell_cell(index: int, stop: Dictionary, running: bool) -> Control:
	var box := _section(C_SELL)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	box.add_child(col)
	col.add_child(_label(tr("Sell (unload)"), 22, Color("#984805")))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	col.add_child(row)
	var port: String = stop["port"]
	for good in stop["sell"]:
		var chip := _button("")
		chip.icon = Hud.good_art(good)
		chip.expand_icon = false
		chip.add_theme_constant_override("icon_max_width", 48)
		chip.add_theme_font_size_override("font_size", 24)
		chip.tooltip_text = GameData.good_name(good)
		chip.disabled = running
		chip.pressed.connect(func() -> void:
			var sells: Array = stop["sell"].duplicate()
			sells.erase(good)
			_set_stop(index, "sell", sells))
		row.add_child(chip)
		_rooms.append([chip, port, good])
		chip.text = _room_text(port, good)
	var add := _menu("+")
	add.disabled = running
	for id in GameData.port(port).get("trades", []):
		if id != stop["buy"] and id not in stop["sell"]:
			add.get_popup().add_icon_item(Hud.good_art(id), GameData.good_name(id))
			add.get_popup().set_item_metadata(add.get_popup().item_count - 1, id)
	add.disabled = running or add.get_popup().item_count == 0
	add.get_popup().id_pressed.connect(func(id: int) -> void:
		var sells: Array = stop["sell"].duplicate()
		sells.append(str(add.get_popup().get_item_metadata(add.get_popup().get_item_index(id))))
		_set_stop(index, "sell", sells))
	row.add_child(add)
	return box


func _room_text(port: String, good: String) -> String:
	return "%d/%d" % [SellLimit.room(GameState.world(), port, good), SellLimit.max_units(port, good)]


## Best price among the other stops that sell `good` (0 if none).
func _sale_price(good: String, index: int) -> int:
	var best := 0
	for i in _spec["stops"].size():
		var stop: Dictionary = _spec["stops"][i]
		if i != index and good in stop["sell"]:
			best = maxi(best, Market.fixed_price(stop["port"], good))
	return best


func _set_stop(index: int, field: String, value: Variant) -> void:
	var draft := _spec.duplicate(true)
	var stop: Dictionary = draft["stops"][index]
	stop[field] = value
	if field == "buy":
		stop["sell"].erase(value)
		if value == "":
			stop["buy_qty"] = 0
	_save(draft)


func _move(index: int, offset: int) -> void:
	var draft := _spec.duplicate(true)
	var stops: Array = draft["stops"]
	var other := index + offset
	if other < 0 or other >= stops.size():
		return
	var moved: Dictionary = stops[index]
	stops[index] = stops[other]
	stops[other] = moved
	_save(draft)


func _route_text() -> String:
	var names: Array = TradeLoop.ports(_spec).map(func(port: String) -> String: return GameData.port_name(port))
	if names.size() < 2:
		return ""
	names.append(names[0])
	return tr("%s (visits in registered order)") % " → ".join(PackedStringArray(names))


# ---- result ----

func _show_estimate(fleet: Dictionary) -> void:
	var error := GameState.trade_start_error(_spec)
	_action.disabled = error != ""
	_action.text = "▶ " + tr("Start trade")
	_status.text = reason_text(error, TradeLoop.unsold_good(_spec)) if error != "" else ""
	var plan := TradeLoop.forecast(fleet, _spec, SaveData.gold) if error == "" else {}
	_profit.text = ""
	_estimate.text = ""
	_warning.text = ""
	if plan.is_empty():
		return
	if not plan["complete"]:
		_profit.text = tr("Waiting for gold")
		return
	var per_minute := roundi(float(plan["profit"]) * 60.0 / maxf(1.0, float(plan["seconds"])) / 100.0) * 100
	_profit.text = tr("One lap %s") % signed_gold(plan["profit"])
	_estimate.text = tr("Lap %s · %s per minute") % [_duration(plan["seconds"]), signed_gold(per_minute)]
	_warning.text = "\n".join(_warnings(fleet, plan))


func _warnings(fleet: Dictionary, plan: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	for item in plan["limited"]:
		lines.append(tr("%s takes only %d %s now (sale limit)") % [GameData.port_name(item["port"]), int(item["sold"]),
			GameData.good_name(item["good"])])
	if plan["discarded"] > 0:
		lines.append(tr("%d units not traded on this route will be discarded") % int(plan["discarded"]))
	if plan["cargo_profit"] != 0:
		lines.append(tr("Existing cargo profit %s") % signed_gold(plan["cargo_profit"]))
	if fleet["port"] not in TradeLoop.ports(_spec):
		lines.append(tr("First sails to %s") % GameData.port_name(plan["start"]))
	return lines


static func _duration(seconds: float) -> String:
	var whole := ceili(seconds)
	if whole < 60:
		return TranslationServer.translate("%d s") % whole
	return TranslationServer.translate("%d min %d s") % [whole / 60, whole % 60]


func _show_run(run: Dictionary) -> void:
	_warning.text = ""
	_estimate.text = ""
	_action.disabled = false
	_action.text = ("▶ " + tr("Continue trade")) if run["finishing"] else ("■ " + tr("Stop trade"))
	_profit.text = run_summary(run)
	_status.text = tr("Finishing trade") if run["finishing"] else (
		tr("Waiting for gold") if run["waiting_gold"] else tr("Trade in progress"))


func _on_action() -> void:
	var fleet := GameState.main_fleet()
	var run := TradeLoop.run_state(fleet)
	var result := GameState.start_trade(_spec) if run.is_empty() else GameState.set_trade_finishing(not run["finishing"])
	if not result["ok"]:
		_status.text = reason_text(result["reason"])


static func signed_gold(cents: int) -> String:
	var text := PortPanel.gold_text(cents) if cents % 100 == 0 else PortPanel.gold_text_exact(cents)
	return ("+" if cents > 0 else "") + text


static func run_summary(run: Dictionary) -> String:
	return TranslationServer.translate("%s net · %d laps") % [signed_gold(int(run["profit"])), int(run["laps"])]


static func reason_text(reason: String, good: String = "") -> String:
	match reason:
		"trade_pick_ports": return TranslationServer.translate("Add at least two unlocked ports")
		"trade_pick_good": return TranslationServer.translate("Choose a good to buy at one port")
		"trade_no_seller": return TranslationServer.translate("No port sells %s") % GameData.good_name(good) if good != "" \
			else TranslationServer.translate("A bought good has no port to sell it")
		"trade_no_profit": return TranslationServer.translate("No profit")
		"trade_no_market": return TranslationServer.translate("Not traded at destination")
		_: return PortPanel.reason_text(reason)
