class_name TradePanel
extends PanelContainer

signal closed
signal port_pick_requested

const WIDTH := 660
const TOUCH := Vector2(88, 88)

var _box: VBoxContainer
var _controls: Dictionary = {}
var _map_buttons: Dictionary = {}
var _fleet: OptionButton
var _capacity: Label
var _profit: Label
var _estimate: Label
var _status: Label
var _warning: Label
var _action: Button
var _pick := ""
var _key: Array = []
var _spec := TradeLoop.draft()


func _ready() -> void:
	add_theme_stylebox_override("panel", Hud.box(Hud.C_CREAM, 32, 24, Hud.C_SHADOW, 8))
	anchor_top = 0.0
	anchor_bottom = 1.0
	offset_left = Hud.SAFE + Hud.MENU_SIZE + 24
	offset_right = offset_left + WIDTH
	offset_top = 104
	offset_bottom = -196
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 8)
	add_child(stack)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_deadzone = 12
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(scroll)
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_box)
	_build_header()
	_build_fields()
	_profit = _label("", 42)
	_estimate = _label("", 26)
	_status = _label("", 25)
	_box.add_child(_profit)
	_box.add_child(_estimate)
	_box.add_child(_status)
	_warning = _label("", 25)
	_warning.add_theme_color_override("font_color", Color("#8F4509"))
	_warning.hide()
	stack.add_child(_warning)
	_action = _button("", Hud.C_PLUS)
	stack.add_child(_action)
	_action.pressed.connect(_on_action)
	GameState.changed.connect(refresh)
	refresh()


func _build_header() -> void:
	var header := HBoxContainer.new()
	_box.add_child(header)
	var title := _label(tr("Trade"), 46)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := _button("×")
	close.pressed.connect(func() -> void:
		hide()
		closed.emit()
		queue_free())
	header.add_child(close)


func _build_fields() -> void:
	var row := _field_row(tr("Ship"))
	_fleet = _option(row)
	_capacity = _label("", 24)
	_capacity.autowrap_mode = TextServer.AUTOWRAP_OFF
	_capacity.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_capacity)
	var ports := HBoxContainer.new()
	ports.add_theme_constant_override("separation", 12)
	_box.add_child(ports)
	_add_port(ports, "a", tr("Port A"))
	_add_port(ports, "b", tr("Port B"))
	_add_goods("outbound", tr("Outbound"))
	_add_goods("inbound", tr("Inbound"))


func _field_row(text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_box.add_child(row)
	var caption := _label(text, 29)
	caption.custom_minimum_size.x = 94
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(caption)
	return row


func _add_port(parent: HBoxContainer, key: String, caption: String) -> void:
	var cell := VBoxContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(cell)
	cell.add_child(_label(caption, 27))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	cell.add_child(row)
	_controls[key] = _option(row)
	_controls[key].item_selected.connect(_option_picked.bind(key))
	var map := _button(tr("Map"))
	row.add_child(map)
	map.pressed.connect(func() -> void:
		_pick = "" if _pick == key else key
		port_pick_requested.emit()
		refresh())
	_map_buttons[key] = map


func _add_goods(key: String, title: String) -> void:
	_controls[key] = _option(_field_row(title))
	_controls[key].item_selected.connect(_option_picked.bind(key))


func _option(row: HBoxContainer) -> OptionButton:
	var select := OptionButton.new()
	select.custom_minimum_size = TOUCH
	select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	select.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	select.add_theme_font_size_override("font_size", 28)
	select.add_theme_constant_override("icon_max_width", 52)
	select.get_popup().add_theme_font_size_override("font_size", 28)
	select.get_popup().add_theme_constant_override("v_separation", 56)
	select.get_popup().add_theme_constant_override("icon_max_width", 48)
	Hud.style_button(select, Color.WHITE, Hud.C_TEXT, 18)
	select.add_theme_color_override("font_disabled_color", Color("#655E52"))
	row.add_child(select)
	return select


func _button(text: String, background: Color = Color.WHITE) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = TOUCH
	button.add_theme_font_size_override("font_size", 28)
	Hud.style_button(button, background, Hud.C_TEXT)
	button.add_theme_stylebox_override("disabled", Hud.box(Color("#E0DCD0"), 22, 7))
	button.add_theme_color_override("font_disabled_color", Color("#686257"))
	return button


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Hud.C_TEXT)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func refresh() -> void:
	var fleet := GameState.main_fleet()
	if fleet.is_empty():
		return
	_spec = fleet.get("trade_loop", {}).get("spec", TradeLoop.draft())
	var run := TradeLoop.run_state(fleet)
	var running := not run.is_empty()
	if running:
		_pick = ""
	var key := [SaveData.world_epoch, GameState.world().unlocked_ports.duplicate(), _spec.duplicate(), running]
	if key != _key:
		_key = key
		_fill_choices(fleet, running)
	for port in _map_buttons:
		var button: Button = _map_buttons[port]
		Hud.style_button(button, Hud.C_SELECTED if _pick == port else Color.WHITE, Hud.C_TEXT)
		button.add_theme_stylebox_override("disabled", Hud.box(Color("#E0DCD0"), 22, 7))
	if running:
		_show_run(run)
	else:
		_show_estimate(fleet)


func _fill_choices(fleet: Dictionary, running: bool) -> void:
	_fleet.clear()
	var names := PackedStringArray()
	for ship in fleet["ships"]:
		names.append(GameData.ship_name(ship))
	_fleet.add_item(" / ".join(names))
	_fleet.select(0)
	_fleet.disabled = running
	_capacity.text = tr("Capacity %d") % Voyage.capacity(fleet["ships"], fleet.get("upgrades", []))
	for key in ["a", "b"]:
		var select: OptionButton = _controls[key]
		select.clear()
		_add_choice(select, "", tr("Choose a port"))
		var other: String = _spec["b" if key == "a" else "a"]
		for id in GameState.world().unlocked_ports:
			if id != other:
				_add_choice(select, id, GameData.port_name(id))
		select.disabled = running
		_map_buttons[key].disabled = running
		_select_id(select, _spec[key])
	_fill_goods("outbound", _spec["a"], _spec["b"], running)
	_fill_goods("inbound", _spec["b"], _spec["a"], running)


func _fill_goods(key: String, from: String, to: String, running: bool) -> void:
	var select: OptionButton = _controls[key]
	select.clear()
	_add_choice(select, "", tr("Empty hold") if key == "inbound" else tr("Choose a good"))
	for id in GameData.port(from).get("trades", []):
		var reason := TradeLoop.good_error(from, to, id) if to != "" else ""
		var text := GameData.good_name(id)
		if reason != "":
			text += " · " + reason_text(reason)
		_add_choice(select, id, text, Hud.good_art(id))
		select.set_item_disabled(select.item_count - 1, reason != "")
	select.disabled = running or from == "" or to == ""
	_select_id(select, _spec[key])


func _add_choice(select: OptionButton, id: String, text: String, icon: Texture2D = null) -> void:
	if icon == null:
		select.add_item(text)
	else:
		select.add_icon_item(icon, text)
	select.set_item_metadata(select.item_count - 1, id)


func _select_id(select: OptionButton, id: String) -> void:
	for i in select.item_count:
		if select.get_item_metadata(i) == id:
			select.select(i)
			return
	select.select(0)


func _option_picked(index: int, key: String) -> void:
	_change(key, str(_controls[key].get_item_metadata(index)))


func _change(key: String, id: String) -> void:
	var draft := _spec.duplicate()
	draft[key] = id
	for field in ["outbound", "inbound"]:
		if draft[field] != "" and GameData.market(draft["a" if field == "outbound" else "b"], draft[field]).is_empty():
			draft[field] = ""
	var result := GameState.save_trade_draft(draft)
	if not result["ok"]:
		_key.clear()
		refresh()
		_status.text = reason_text(result["reason"])
		_status.show()


## Consumes a normal globe port selection only while a map pick is pending.
func pick_port(id: String) -> bool:
	if _pick == "":
		return false
	var other: String = _spec["b" if _pick == "a" else "a"]
	if not GameState.world().port_unlocked(id) or id == other:
		return false
	var key := _pick
	_pick = ""
	_change(key, id)
	return true


func _show_estimate(fleet: Dictionary) -> void:
	var plan := TradeLoop.forecast(fleet, _spec, SaveData.gold)
	var error := GameState.trade_start_error(_spec)
	_action.disabled = error != ""
	_action.text = tr("Start trade")
	_profit.text = ""
	_estimate.text = ""
	_profit.visible = not plan.is_empty()
	_estimate.visible = not plan.is_empty()
	_warning.hide()
	_status.text = reason_text(error) if error != "" else ""
	if _pick != "":
		_status.text = tr("Choose an unlocked port on the globe")
	_status.visible = not _status.text.is_empty()
	if plan.is_empty():
		return
	_profit.text = tr("One round trip %s") % signed_gold(plan["profit"])
	var per_minute := roundi(float(plan["profit"]) * 60.0 / maxf(1.0, float(plan["seconds"])))
	var lines := PackedStringArray([
		tr("%d s round trip · %s per minute") % [ceili(plan["seconds"]), signed_gold(per_minute)],
		tr("Outbound %s · inbound %s") % [signed_gold(plan["a"]["profit"]), signed_gold(plan["b"]["profit"])],
	])
	if plan["cargo_profit"] != 0:
		lines.append(tr("Existing cargo profit %s") % signed_gold(plan["cargo_profit"]))
	if plan["discarded"] > 0:
		_warning.text = tr("%d units not traded on this route will be discarded") % int(plan["discarded"])
		_warning.show()
	for leg in [plan["a"], plan["b"]]:
		if leg["good"] != "" and int(leg["quantity"]) < int(plan["capacity"]):
			lines.append(tr("Only %d units affordable at %s") % [int(leg["quantity"]), GameData.port_name(leg["from"])] if leg["limited_gold"]
				else tr("%s · can buy %d units") % [GameData.port_name(leg["from"]), int(leg["quantity"])])
	if fleet["port"] not in [_spec["a"], _spec["b"]]:
		lines.append(tr("First sails to %s") % GameData.port_name(plan["start"]))
	_estimate.text = "\n".join(lines)


func _show_run(run: Dictionary) -> void:
	_warning.hide()
	_action.disabled = false
	_action.text = tr("Continue trade") if run["finishing"] else tr("Stop trade")
	_profit.text = run_summary(run)
	_profit.show()
	_estimate.hide()
	_status.show()
	_status.text = tr("Finishing trade") if run["finishing"] else (
		tr("Waiting for gold") if run["waiting_gold"] else tr("Trade in progress"))


func _on_action() -> void:
	var fleet := GameState.main_fleet()
	var run := TradeLoop.run_state(fleet)
	var result := GameState.start_trade(_spec) if run.is_empty() else GameState.set_trade_finishing(not run["finishing"])
	if not result["ok"]:
		_status.text = reason_text(result["reason"])
		_status.show()


static func signed_gold(cents: int) -> String:
	var text := PortPanel.gold_text(cents) if cents % 100 == 0 else PortPanel.gold_text_exact(cents)
	return ("+" if cents > 0 else "") + text


static func run_summary(run: Dictionary) -> String:
	return TranslationServer.translate("%s net · %d round trips") % [signed_gold(int(run["profit"])), int(run["laps"])]


static func reason_text(reason: String) -> String:
	match reason:
		"trade_pick_ports": return TranslationServer.translate("Choose two unlocked ports")
		"trade_pick_good": return TranslationServer.translate("Choose an outbound good")
		"trade_no_profit": return TranslationServer.translate("No profit")
		"trade_no_market": return TranslationServer.translate("Not traded at destination")
		_: return PortPanel.reason_text(reason)
