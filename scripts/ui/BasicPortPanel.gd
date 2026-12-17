class_name BasicPortPanel
extends PortPanel
## Basic-game commerce panel. Trade refreshes values in place so a hold can span several saved transactions.

const REPEAT_DELAY := 0.42
const REPEAT_INTERVAL := 0.14
const ACTION_SIZE := Vector2(88, 88)
const GOOD_ART := Hud.GOOD_ART

var _layout_key: Array = []
var _cards: Dictionary = {}
var _repeat := Timer.new()
var _repeat_button: Button
var _repeat_trade := Callable()
var _did_repeat := false
var _profit := Label.new()
var _profit_timer := Timer.new()
var _limit_timer := Timer.new()   # sale room refills with game time (§0.1.7)


func _ready() -> void:
	_repeat.one_shot = true
	_repeat.timeout.connect(_repeat_step)
	add_child(_repeat)
	_profit_timer.one_shot = true
	_profit_timer.timeout.connect(func() -> void: _profit.text = "")
	add_child(_profit_timer)
	_limit_timer.wait_time = 0.5
	_limit_timer.timeout.connect(func() -> void:
		if not _cards.is_empty():
			_refresh_cards())
	add_child(_limit_timer)
	_limit_timer.start()
	_profit.add_theme_font_size_override("font_size", 30)
	_profit.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_profit)
	_profit.hide()
	super._ready()


func open(id: String) -> void:
	_layout_key.clear()
	super.open(id)


func close() -> void:
	_gen += 1
	_stop_repeat()
	super.close()


func _rebuild() -> void:
	var port := GameData.port(port_id)
	if port.is_empty():
		return
	var f := GameState.main_fleet()
	var unlocked := GameState.world().port_unlocked(port_id)
	var trading := TradeLoop.running(f)
	var key := [SaveData.world_epoch, port_id, unlocked, f.get("id"), f.get("state"), f.get("port"), trading]
	if key == _layout_key:
		if unlocked:
			_refresh_cards()
		else:
			_refresh_unlock()
		return
	_layout_key = key
	_stop_repeat()
	_gen += 1
	_eta_label = null
	_cards.clear()
	_profit.text = ""
	_profit.hide()
	if _profit.get_parent() == _vb:
		_profit.reparent(self)
	_clear_unlock()
	for child in _vb.get_children():
		_vb.remove_child(child)
		child.queue_free()
	_build_title(port)
	_message = _label("", 26)
	_message.add_theme_color_override("font_color", Color("#943935"))
	if not unlocked:
		_build_locked_port()
	elif f.get("state") == "sailing":
		_eta_label = _label(_eta_text(f), 30)
		if trading:
			_vb.add_child(_label(tr("Trade in progress"), 28))
		_vb.add_child(_eta_label)
	elif trading:
		_vb.add_child(_label(tr("Trade in progress"), 28))
		_build_cards(port["trades"], false)
	else:
		var here: bool = f.get("port") == port_id and f.get("state") == "docked"
		if here:
			_vb.add_child(_label(tr("Your ship is docked here"), 28))
		elif f.get("port", "") != "":
			_vb.add_child(_label(tr("Your ship is in %s") % GameData.port_name(str(f["port"])), 28))
		_build_cards(port["trades"], here)
		if not here:
			_build_sail(f)
	_vb.add_child(_message)


func _build_title(port: Dictionary) -> void:
	var row := HBoxContainer.new()
	_vb.add_child(row)
	var title := VBoxContainer.new()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	title.add_child(_label(GameData.port_name(port_id), 48))
	title.add_child(_label(tr("Port size %d") % int(port["size"]), 28))
	var close_button := _button("×", Color.WHITE, ACTION_SIZE)
	row.add_child(close_button)
	close_button.pressed.connect(close)


var _unlock_button: Button
var _shortfall: Label


func _clear_unlock() -> void:
	_unlock_button = null
	_shortfall = null


func _build_locked_port() -> void:
	var spacer := CenterContainer.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_vb.add_child(spacer)
	var lock := Control.new()
	lock.custom_minimum_size = Vector2(144, 144)
	lock.draw.connect(func() -> void:
		lock.draw_arc(Vector2(72, 55), 29, PI, TAU, 24, Hud.C_TEAL, 14, true)
		lock.draw_rect(Rect2(26, 53, 92, 70), Hud.C_TEAL)
		lock.draw_circle(Vector2(72, 82), 8, Hud.C_CREAM)
		lock.draw_rect(Rect2(68, 82, 8, 17), Hud.C_CREAM))
	spacer.add_child(lock)
	var cost := World.port_unlock_cost(port_id)
	var price := gold_text(cost)
	_unlock_button = _button(tr("Unlock %s") % price, Hud.C_SELECTED if BasicGuide.step() == BasicGuide.UNLOCK and port_id == BasicGuide.target_port() else Hud.C_PLUS)
	_style_disabled(_unlock_button)
	_vb.add_child(_unlock_button)
	_shortfall = _label("", 28)
	_shortfall.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_vb.add_child(_shortfall)
	_refresh_unlock()
	var id := port_id
	_unlock_button.pressed.connect(func() -> void: _confirm_unlock(id, price))


func _refresh_unlock() -> void:
	var cost := World.port_unlock_cost(port_id)
	var shortage := maxi(0, cost - SaveData.gold)
	_unlock_button.disabled = cost == 0 or shortage > 0
	_shortfall.text = tr("%s short") % gold_text_exact(shortage) if shortage > 0 else ""


func _confirm_unlock(id: String, price: String) -> void:
	var gen := _gen
	var dialog := ConfirmationDialog.new()
	dialog.dialog_text = tr("Spend %s to unlock this port?") % price
	dialog.get_ok_button().custom_minimum_size = ACTION_SIZE
	dialog.get_cancel_button().custom_minimum_size = ACTION_SIZE
	dialog.confirmed.connect(func() -> void:
		if gen == _gen:
			var result := GameState.unlock_port(id)
			if not result["ok"]:
				_message.text = reason_text(str(result["reason"])))
	dialog.visibility_changed.connect(func() -> void:
		if not dialog.visible:
			dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()


## Two sections (design.md v0.19 §0.1.2 ②): goods the port sells (buy here) above, goods it buys (sell here) below.
func _build_cards(goods: Array, here: bool) -> void:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_deadzone = 12
	scroll.scroll_started.connect(_cancel_repeat_for_scroll)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_vb.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	for sells in [true, false]:
		var part: Array = goods.filter(func(g: String) -> bool: return GameData.port_sells(port_id, g) == sells)
		if part.is_empty():
			continue
		var heading := _label(tr("Sold here") if sells else tr("Bought here"), 28)
		heading.add_theme_color_override("font_color", Color("#266446") if sells else Color("#984805"))
		list.add_child(heading)
		for good in part:
			_build_card(list, str(good), here, Market.BUY if sells else Market.SELL)
	if here:
		_profit.reparent(_vb)
		_profit.show()
	_refresh_cards()


func _build_card(list: VBoxContainer, good: String, here: bool, side: int) -> void:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _card_style(false))
	list.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)
	row.add_child(_good_picture(good))
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	row.add_child(info)
	var price_row := HBoxContainer.new()
	price_row.add_theme_constant_override("separation", 10)
	info.add_child(price_row)
	var name := _label(GameData.good_name(good), 28)
	name.autowrap_mode = TextServer.AUTOWRAP_OFF
	name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	price_row.add_child(name)
	var price_label := _label(gold_text(Market.fixed_price(port_id, good)), 36)
	price_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	price_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	price_row.add_child(price_label)
	var band := price_band(port_id, good)
	if band != 0:
		var badge := _label(tr("Cheap") if band < 0 else tr("Expensive"), 22)
		badge.add_theme_color_override("font_color", Color("#266446") if band < 0 else Color("#984805"))
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		badge.autowrap_mode = TextServer.AUTOWRAP_OFF
		price_row.add_child(badge)
	var gauge := HBoxContainer.new()
	gauge.add_theme_constant_override("separation", 10)
	info.add_child(gauge)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(170, 18)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("background", Hud.box(Color("#E6DCC8"), 9))
	gauge.add_child(bar)
	var room := _label("", 22)
	room.autowrap_mode = TextServer.AUTOWRAP_OFF
	gauge.add_child(room)
	var hint := _label("", 21)
	hint.add_theme_color_override("font_color", Color("#7A6650"))
	info.add_child(hint)
	var entry := {"node": card, "highlighted": false, "side": side, "bar": bar, "room": room, "hint": hint}
	_cards[good] = entry
	if not here:
		return
	entry["act"] = _trade_button(row, good, side, false)
	entry["max"] = _trade_button(row, good, side, true)
	entry["max"].custom_minimum_size.x = 128


func _good_picture(good: String) -> Control:
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(96, 96)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = Hud.good_art(good)
	if icon.texture != null:
		return icon
	var fallback := _label(GameData.good_name(good), 20)
	fallback.custom_minimum_size = icon.custom_minimum_size
	fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	fallback.add_theme_stylebox_override("normal", Hud.box(Hud.C_CREAM, 10, 4))
	icon.free()
	return fallback


## Equal-priced ports share a label. A price that falls in both tails is unclassified.
static func price_band(id: String, good: String) -> int:
	var values: Array[int] = []
	for port in GameData.ports:
		var other := str(port["port_id"])
		if not GameData.market(other, good).is_empty():
			values.append(Market.fixed_price(other, good))
	if values.size() < 2:
		return 0
	values.sort()
	var tail := ceili(values.size() * 0.2)
	var price := Market.fixed_price(id, good)
	var cheap := price <= values[tail - 1]
	var expensive := price >= values[values.size() - tail]
	return int(expensive) - int(cheap)


func _trade_button(row: HBoxContainer, good: String, side: int, maximum: bool) -> Button:
	var verb := tr("Buy one") if side == Market.BUY else tr("Sell one")
	var button := _button(tr("Max") if maximum else verb, Hud.C_PLUS if side == Market.BUY else Color.WHITE, ACTION_SIZE)
	button.tooltip_text = (tr("Buy max") if side == Market.BUY else tr("Sell max")) if maximum else verb
	button.add_theme_font_size_override("font_size", 25)
	_style_disabled(button)
	row.add_child(button)
	var gen := _gen
	var action := func() -> void:
		if gen == _gen:
			_trade(good, side, maximum)
	if maximum:
		button.pressed.connect(action)
	else:
		button.pressed.connect(func() -> void:
			if not _did_repeat:
				action.call())
		button.button_down.connect(func() -> void: _start_repeat(button, action))
		button.button_up.connect(_stop_repeat)
	return button


func _style_disabled(button: Button) -> void:
	button.add_theme_stylebox_override("disabled", Hud.box(Color("#E2DDCF"), 26, 6))
	button.add_theme_color_override("font_disabled_color", Color("#69655A"))


func _start_repeat(button: Button, action: Callable) -> void:
	_did_repeat = false
	_repeat_button = button
	_repeat_trade = action
	_repeat.start(REPEAT_DELAY)


func _stop_repeat() -> void:
	_repeat.stop()
	_repeat_button = null
	_repeat_trade = Callable()


func _cancel_repeat_for_scroll() -> void:
	if _repeat_button != null:
		_did_repeat = true
		_stop_repeat()


func _repeat_step() -> void:
	if not SaveData.in_foreground() or not is_instance_valid(_repeat_button) or _repeat_button.disabled or not _repeat_button.is_pressed():
		_stop_repeat()
		return
	_did_repeat = true
	_repeat_trade.call()
	if is_instance_valid(_repeat_button) and not _repeat_button.disabled:
		_repeat.start(REPEAT_INTERVAL)


func _max_trade(f: Dictionary, good: String, side: int) -> int:
	var room := SellLimit.room(GameState.world(), port_id, good)
	if side == Market.SELL:
		return mini(Trade.held(f, good), room)
	var free := Voyage.capacity(f["ships"], f.get("upgrades", [])) - GameState.world().cargo_units(f)
	var price := Market.fixed_price(port_id, good)
	return maxi(0, mini(mini(free, room), SaveData.gold / price if price > 0 else free))


func _card_style(focused: bool) -> StyleBoxFlat:
	var style := Hud.box(Color("#FFF1C6") if focused else Color("#FFF9EB"), 16, 6)
	if focused:
		style.border_color = Hud.C_SELECTED
		style.set_border_width_all(4)
	return style


func _refresh_cards() -> void:
	var f := GameState.main_fleet()
	var target := BasicGuide.target_good(port_id) if not _cards.is_empty() else ""
	for good in _cards:
		var card: Dictionary = _cards[good]
		var focused: bool = good == target
		if card["highlighted"] != focused:
			card["highlighted"] = focused
			card["node"].add_theme_stylebox_override("panel", _card_style(focused))
			if card.has("act"):
				var color := Hud.C_SELECTED if focused and BasicGuide.step() == BasicGuide.SELL else (
					Hud.C_PLUS if card["side"] == Market.BUY else Color.WHITE)
				Hud.style_button(card["act"], color, Hud.C_TEXT)
				_style_disabled(card["act"])
		var refill := _refresh_gauge(card, good)
		var held := Trade.held(f, good)
		var lines := PackedStringArray([tr("Held %d") % held])
		if refill != "":
			lines.append(refill)
		var room := SellLimit.room(GameState.world(), port_id, good)
		if card["side"] == Market.SELL and held > room:
			lines.append(tr("Only %d can be sold now") % room)
		card["hint"].text = " · ".join(lines)
		card["hint"].add_theme_color_override("font_color", Color("#984805") if held > room and card["side"] == Market.SELL
			else Color("#7A6650"))
		if card.has("act"):
			var most := _max_trade(f, good, card["side"])
			card["act"].disabled = most == 0
			card["max"].disabled = most == 0
			card["max"].text = tr("Max %d") % most


## Room gauge: green from 70 %, orange from 30 %, red below. Returns the time to refill ("" when full).
func _refresh_gauge(card: Dictionary, good: String) -> String:
	var full := SellLimit.max_units(port_id, good)
	var room := SellLimit.room(GameState.world(), port_id, good)
	var share := float(room) / float(maxi(1, full))
	var bar: ProgressBar = card["bar"]
	bar.max_value = full
	bar.value = room
	var color := Color("#4CC35A") if share >= 0.7 else (Color("#F2A33A") if share >= 0.3 else Color("#E8605A"))
	bar.add_theme_stylebox_override("fill", Hud.box(color, 9))
	var caption := tr("Can buy %d/%d") if card["side"] == Market.BUY else tr("Can sell %d/%d")
	card["room"].text = caption % [room, full]
	if room >= full:
		return ""
	var used := SellLimit.used(GameState.world().sell_used, port_id, good, GameState.world().game_seconds)
	return tr("full in %s") % TradePanel._duration(ceili(used / maxf(0.0001, SellLimit.refill_rate(port_id, good))))


func _trade(good: String, side: int, maximum: bool) -> void:
	var qty := _max_trade(GameState.main_fleet(), good, side)
	if qty == 0:
		return
	qty = qty if maximum else 1
	var result := GameState.buy(good, qty) if side == Market.BUY else GameState.sell(good, qty)
	if not result["ok"]:
		_stop_repeat()
		_message.text = reason_text(str(result["reason"]))
		return
	_message.text = ""
	if side == Market.SELL:
		var profit := int(result["profit"])
		_profit.text = ("+" if profit > 0 else "") + (gold_text(profit) if profit % 100 == 0 else gold_text_exact(profit))
		_profit.add_theme_color_override("font_color", Color("#266446") if profit >= 0 else Color("#943935"))
		_profit_timer.start(1.6)


func _build_sail(f: Dictionary) -> void:
	var plan := GameState.world().plan_departure(int(f.get("id", 0)), port_id, SaveData.faction, SaveData.gold)
	if not plan["ok"]:
		_vb.add_child(_label(reason_text(str(plan["reason"])), 28))
		return
	var guided := BasicGuide.step() == BasicGuide.SAIL and port_id == BasicGuide.target_port()
	var sail := _button(tr("Sail here · %d s") % ceili(float(plan["seconds"])), Hud.C_SELECTED if guided else Hud.C_PLUS)
	_vb.add_child(sail)
	var id := port_id
	var gen := _gen
	sail.pressed.connect(func() -> void:
		if gen != _gen:
			return
		var result := GameState.depart(id)
		if not result["ok"]:
			_message.text = reason_text(str(result["reason"])))
