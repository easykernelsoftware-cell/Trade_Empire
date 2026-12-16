class_name AutoRoutePanel
extends Control
## A fleet's saved route is edited in a draft. Save and Start are explicit actions.

signal closed

const WIDTH := 820.0
const ERRORS := {
	"stop_count": "Choose 2–5 ports", "bad_stop": "Choose different ports",
	"bad_order": "Check the quantities and goods", "bad_terms": "Check the route conditions",
	"no_goods": "Choose at least one good to buy", "no_sale_stop": "Every purchase needs a sale port",
	"no_buy_stop": "Every sale needs a purchase port", "locked_route": "Complete the first round trip",
	"route_start": "Dock at the first port to start", "route_margin": "Below the minimum margin",
	"route_price": "Above the maximum purchase price", "route_reserve": "Not enough working capital",
	"port_closed": "Port closed", "off_course": "Off course. Stop the route and sail to the first port.",
}

var _fleet_id := 0
var _stop_index := 0
var _draft: Dictionary = {}
var _body: VBoxContainer
var _status: Label
var _epoch := -1


func _ready() -> void:
	_epoch = SaveData.world_epoch
	_fleet_id = int(GameState.main_fleet().get("id", 0))
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Hud.box(Hud.C_CREAM, 36, 24, Hud.C_SHADOW, 8))
	add_child(panel)
	panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -WIDTH - Hud.SAFE - 140.0
	panel.offset_right = -Hud.SAFE - 140.0
	panel.offset_top = 120
	panel.offset_bottom = -24
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := _label(tr("Auto routes"), 38)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_button(header, "×", _close)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 10)
	scroll.add_child(_body)
	_status = _label("", 25)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	column.add_child(actions)
	_button(actions, tr("Save route"), _save.bind(false))
	_button(actions, tr("Start route"), _save.bind(true))
	_button(actions, tr("Stop route"), _stop_route)
	GameState.changed.connect(_on_world_change)
	_pick_fleet(_fleet_id)


func _pick_fleet(id: int) -> void:
	_fleet_id = id
	_stop_index = 0
	var spec: Dictionary = GameState.world().fleet(id).get("auto_route", {}).get("spec", {})
	_draft = spec.duplicate(true) if not spec.is_empty() else _suggestions()
	_rebuild()
	_refresh_status()


func _suggestions() -> Dictionary:
	var route := Tutorial.route(SaveData.faction)
	var stops: Array = []
	for port in route:
		if AccessRules.can_trade(SaveData.faction, port):
			stops.append(_stop(port))
	if stops.size() == 2:
		for i in 2:
			for good in Tutorial.cargo(SaveData.faction, "out" if i == 0 else "back"):
				stops[i]["buys"].append({"good": good, "qty": 0, "max_price": 0})
				stops[1 - i]["sells"].append({"good": good, "qty": 0})
	return {"stops": stops, "margin": AutoRoutes.DEFAULT_MARGIN, "reserve": 0, "policy": "fight"}


func _stop(port: String) -> Dictionary:
	return {"port": port, "buys": [], "sells": []}


func _rebuild() -> void:
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	_fleet_controls()
	_stop_controls()
	var stops: Array = _draft["stops"]
	if not stops.is_empty():
		_edit_stop(stops[_stop_index])
	_conditions()


func _fleet_controls() -> void:
	var row := HBoxContainer.new()
	_body.add_child(row)
	var fleet_choice := _option(row)
	var copy_choice := _option(row)
	copy_choice.add_item(tr("Copy route from…"))
	for f in GameState.world().fleets:
		var id := int(f["id"])
		var name := tr("Fleet %d") % id
		fleet_choice.add_item(name, id)
		if id == _fleet_id:
			fleet_choice.select(fleet_choice.item_count - 1)
		elif f.has("auto_route"):
			copy_choice.add_item(name, id)
	fleet_choice.item_selected.connect(func(i: int) -> void: _pick_fleet(fleet_choice.get_item_id(i)))
	copy_choice.disabled = copy_choice.item_count == 1
	copy_choice.item_selected.connect(func(i: int) -> void: _copy(copy_choice.get_item_id(i)))


func _copy(id: int) -> void:
	var fleet := GameState.world().fleet(id)
	if not fleet.has("auto_route"):
		return
	_draft = fleet["auto_route"]["spec"].duplicate(true)
	_stop_index = 0
	_rebuild()


func _stop_controls() -> void:
	var stops: Array = _draft["stops"]
	var row := HBoxContainer.new()
	_body.add_child(row)
	var select := _option(row)
	for i in stops.size():
		select.add_item("%d. %s" % [i + 1, GameData.port_name(stops[i]["port"])])
	if not stops.is_empty():
		select.select(_stop_index)
	select.item_selected.connect(func(i: int) -> void:
		_stop_index = i
		_rebuild())
	var add := _button(row, tr("Add port"), _add_stop)
	add.disabled = stops.size() >= AutoRoutes.MAX_STOPS
	if not stops.is_empty():
		_button(row, tr("Remove port"), _remove_stop)


func _add_stop() -> void:
	var stops: Array = _draft["stops"]
	if stops.size() >= AutoRoutes.MAX_STOPS:
		return
	var ports := _available_ports()
	for p in ports:
		if stops.any(func(s: Dictionary) -> bool: return s["port"] == p):
			continue
		stops.append(_stop(p))
		_stop_index = stops.size() - 1
		_rebuild()
		return


func _remove_stop() -> void:
	var stops: Array = _draft["stops"]
	stops.remove_at(_stop_index)
	_stop_index = maxi(0, mini(_stop_index, stops.size() - 1))
	_rebuild()


func _edit_stop(stop: Dictionary) -> void:
	var row := HBoxContainer.new()
	_body.add_child(row)
	var port_choice := _option(row)
	var ports := _available_ports()
	if not stop["port"] in ports:
		ports.append(stop["port"])
	for port in ports:
		port_choice.add_item(GameData.port_name(port))
		port_choice.set_item_metadata(port_choice.item_count - 1, port)
		if stop["port"] == port:
			port_choice.select(port_choice.item_count - 1)
	port_choice.item_selected.connect(func(i: int) -> void:
		_draft["stops"][_stop_index] = _stop(port_choice.get_item_metadata(i))
		_rebuild())
	var left := _button(row, "↑", _move_stop.bind(-1))
	left.disabled = _stop_index == 0
	var right := _button(row, "↓", _move_stop.bind(1))
	right.disabled = _stop_index == _draft["stops"].size() - 1
	_orders(stop, "sells", tr("Sell"), false)
	_orders(stop, "buys", tr("Buy"), true)


func _move_stop(direction: int) -> void:
	var next := _stop_index + direction
	var stops: Array = _draft["stops"]
	if next < 0 or next >= stops.size():
		return
	var stop: Dictionary = stops.pop_at(_stop_index)
	stops.insert(next, stop)
	_stop_index = next
	_rebuild()


func _orders(stop: Dictionary, key: String, title: String, buying: bool) -> void:
	var orders: Array = stop[key]
	_body.add_child(_label(title, 30))
	if not orders.is_empty():
		_body.add_child(_label(tr("Quantity 0 = all") + (" · " + tr("Max price 0 = no limit") if buying else ""), 24))
	for i in orders.size():
		_order_row(orders, i, buying)
	if buying and orders.size() >= AutoRoutes.MAX_BUYS:
		return
	var available: Array = GameData.port(stop["port"]).get("trades", []).filter(
		func(g: String) -> bool: return not orders.any(func(o: Dictionary) -> bool: return o["good"] == g))
	if available.is_empty():
		return
	var choose := _option(_body)
	choose.add_item(tr("Add good"))
	for good in available:
		choose.add_item(GameData.good_name(good))
	choose.item_selected.connect(func(i: int) -> void:
		if i > 0:
			orders.append({"good": available[i - 1], "qty": 0, "max_price": 0})
			_rebuild())


func _order_row(orders: Array, i: int, buying: bool) -> void:
	var order: Dictionary = orders[i]
	var row := HBoxContainer.new()
	_body.add_child(row)
	var label := _label(GameData.good_name(order["good"]), 26)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	_number(row, int(order["qty"]), Market.MAX_ORDER, func(value: int) -> void: order["qty"] = value)
	if buying:
		_number(row, int(order.get("max_price", 0)) / 100, 1000000,
			func(value: int) -> void: order["max_price"] = value * 100)
	_button(row, "×", func() -> void:
		orders.remove_at(i)
		_rebuild())


func _conditions() -> void:
	var terms := HBoxContainer.new()
	_body.add_child(terms)
	terms.add_child(_label(tr("Margin %"), 24))
	_number(terms, int(_draft["margin"]) / 100, 100, func(value: int) -> void: _draft["margin"] = value * 100)
	terms.add_child(_label(tr("Cash floor G"), 24))
	_number(terms, int(_draft["reserve"]) / 100, 1000000, func(value: int) -> void: _draft["reserve"] = value * 100)
	var policy := _option(_body)
	for i in Combat.POLICIES.size():
		var key: String = Combat.POLICIES[i]
		policy.add_item(tr({"fight": "Fight", "flee": "Flee", "toll": "Pay toll"}[key]))
		if key == _draft["policy"]:
			policy.select(i)
	policy.item_selected.connect(func(i: int) -> void: _draft["policy"] = Combat.POLICIES[i])


func _available_ports() -> Array[String]:
	var result: Array[String] = []
	var ships: Array = GameState.world().fleet(_fleet_id).get("ships", [])
	for p in GameData.ports:
		var port: String = p["port_id"]
		if AccessRules.can_trade(SaveData.faction, port) and AccessRules.entry_block(SaveData.faction, port, ships) == "":
			result.append(port)
	return result


func _save(start: bool) -> void:
	var result := GameState.configure_auto_route(_fleet_id, _draft, start)
	if not result["ok"]:
		_status.text = reason(result["reason"])


func _stop_route() -> void:
	var result := GameState.stop_auto_route(_fleet_id)
	if not result["ok"]:
		_status.text = reason(result["reason"])


func _on_world_change() -> void:
	if _epoch != SaveData.world_epoch:
		_close()
	else:
		_refresh_status()


func _refresh_status() -> void:
	var f := GameState.world().fleet(_fleet_id)
	var run: Dictionary = f.get("auto_route", {}).get("run", {})
	if run.is_empty():
		_status.text = tr("Route stopped") if f.has("auto_route") else ""
		return
	var port := GameData.port_name(f["auto_route"]["spec"]["stops"][int(run["stop"])]["port"])
	_status.text = tr("Next stop: %s") % port
	if f["state"] == "waiting":
		_status.text += " · " + reason("port_closed")
	elif run["reason"] != "":
		_status.text += " · " + reason(run["reason"])
	var last: Dictionary = run["last"]
	if not last.is_empty():
		var pm := roundi(60.0 * int(last["profit"]) / float(last["seconds"]))
		_status.text += "\n" + tr("Last lap %s · %s/min") % [PortPanel.gold_text_exact(int(last["profit"])), PortPanel.gold_text_exact(pm)]


static func reason(key: String) -> String:
	return TranslationServer.translate(ERRORS.get(key, PortPanel.REASONS.get(key, key)))


func _close() -> void:
	hide()
	closed.emit()
	queue_free()


func _label(value: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Hud.C_TEXT)
	return label


func _button(parent: Control, value: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = value
	button.custom_minimum_size = Vector2(88, 88)
	button.add_theme_font_size_override("font_size", 26)
	Hud.style_button(button, Color.WHITE, Hud.C_TEXT)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _option(parent: Control) -> OptionButton:
	var option := OptionButton.new()
	option.custom_minimum_size = Vector2(88, 88)
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.add_theme_font_size_override("font_size", 26)
	Hud.style_button(option, Color.WHITE, Hud.C_TEXT)
	parent.add_child(option)
	return option


func _number(parent: Control, value: int, maximum: int, change: Callable) -> void:
	var field := SpinBox.new()
	field.custom_minimum_size = Vector2(118, 88)
	field.max_value = maximum
	field.value = value
	var input := field.get_line_edit()
	input.add_theme_font_size_override("font_size", 26)
	input.add_theme_color_override("font_color", Hud.C_TEXT)
	input.add_theme_stylebox_override("normal", Hud.box(Color.WHITE, 16, 8))
	input.add_theme_stylebox_override("focus", Hud.box(Hud.C_SELECTED, 16, 8))
	field.value_changed.connect(func(number: float) -> void: change.call(int(number)))
	parent.add_child(field)
