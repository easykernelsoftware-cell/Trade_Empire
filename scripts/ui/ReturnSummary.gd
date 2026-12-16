class_name ReturnSummary
extends Control
## In-game notification for the oldest saved event. Only the card captures input.

signal closed

var _item: Dictionary
var _epoch := -1
var _error: Label
var _done := false


func _ready() -> void:
	_epoch = SaveData.world_epoch
	_item = GameState.world().inbox[0].duplicate(true)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Hud.box(Hud.C_CREAM, 28, 16, Hud.C_SHADOW, 6))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)
	Hud.place(panel, Vector2(0.0, 1.0), Vector2(190, -190), Vector2(710, 0))
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	panel.add_child(row)
	var messages := VBoxContainer.new()
	messages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(messages)
	messages.add_child(_label(line(_item), 28))
	_error = _label("", 24)
	_error.add_theme_color_override("font_color", Color("#B0413E"))
	_error.hide()
	messages.add_child(_error)
	var ok := Button.new()
	ok.text = tr("OK")
	ok.custom_minimum_size = Vector2(96, 88)
	ok.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ok.add_theme_font_size_override("font_size", 28)
	Hud.style_button(ok, Hud.C_PLUS, Hud.C_TEXT)
	ok.pressed.connect(_ok)
	row.add_child(ok)


static func line(e: Dictionary) -> String:
	var text := _event_text(e)
	if GameState.world().fleets.size() > 1 and e.has("fleet"):
		return TranslationServer.translate("Fleet %d: %s") % [int(e["fleet"]), text]
	return text


static func _event_text(e: Dictionary) -> String:
	var port := GameData.port_name(str(e.get("port", "")))
	match str(e.get("kind", "")):
		"arrival":
			var fight := _combat_text(e)
			if bool(e.get("waiting", false)):
				return TranslationServer.translate("Arrived off %s: the port is closed, waiting at sea") % port + fight
			if bool(e.get("lost", false)):
				return TranslationServer.translate("Driven off course: put in at %s") % port + fight + _contract_line(e)
			if e.get("prize", "") != "":
				fight += "\n" + TranslationServer.translate("Captured ship: %s") % GameData.ship_name(str(e["prize"]))
			return TranslationServer.translate("Arrived at %s") % port + fight + _contract_line(e)
		"docked":
			return TranslationServer.translate("%s reopened: docked") % port + _contract_line(e)
		"fleet_lost":
			return TranslationServer.translate("The fleet was lost in battle")
	return str(e)


static func _contract_line(e: Dictionary) -> String:
	var paid := int(e.get("contract_paid", 0))
	return "\n" + TranslationServer.translate("Contract delivered: +%s") % PortPanel.gold_text_exact(paid) if paid > 0 else ""


## Pirates on the way (Combat.gd), after the arrival line; "" when none were met.
static func _combat_text(e: Dictionary) -> String:
	var taken := int(e.get("taken", 0))
	if e.get("opponent") == "patrol" and e.get("combat", "none") != "none":
		var label: String = {"won": "Beat off the Portuguese patrol", "lost": "Lost to the Portuguese patrol",
			"fled": "Outran the Portuguese patrol", "paid": "Paid the Portuguese patrol"}.get(e["combat"], "Portuguese patrol")
		return "\n" + TranslationServer.translate(label) + TranslationServer.translate(" (cargo −%d, bounty %s)") % [
			taken, PortPanel.gold_text_exact(int(e.get("bounty", 0)))]
	match str(e.get("combat", "none")):
		"won":
			return "\n" + TranslationServer.translate("Beat off pirates: +%s") % PortPanel.gold_text_exact(int(e.get("bounty", 0)))
		"lost":
			return "\n" + TranslationServer.translate("Lost a fight with pirates: %d units of cargo taken") % taken
		"fled":
			return "\n" + TranslationServer.translate("Outran pirates")
		"paid":
			return "\n" + TranslationServer.translate("Paid pirates a toll: %d units of cargo") % taken
	return ""


func is_current() -> bool:
	return _epoch == SaveData.world_epoch


func _ok() -> void:
	if _done:
		return
	var current := is_current()
	if current and not GameState.ack_inbox(1):
		_error.text = tr("Could not save. Check free storage and try again.")
		_error.show()
		return
	_done = true
	closed.emit()
	queue_free()
	if current and _item.get("kind") == "arrival" and not bool(_item.get("auto_route", false)):
		AdService.show_if_due()


func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Hud.C_TEXT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l
