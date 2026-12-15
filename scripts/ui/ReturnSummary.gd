class_name ReturnSummary
extends Control
## What happened while the player was away or looking elsewhere (design.md §4.3): arrivals, waiting at a closed
## port, docking after a closure. Built from World.inbox, which is saved before this panel exists. "OK" clears the
## inbox (saved) and is the interstitial point (AdService decides whether one is due).

signal closed

var items: Array = []   # the inbox entries this panel shows and confirms (fixed when it opens)
var _error: Label
var _done := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.25)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Hud.box(Hud.C_CREAM, 40, 36, Hud.C_SHADOW, 8))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(760, 0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	panel.add_child(vb)
	vb.add_child(_label(tr("While you were away"), 40))
	items = GameState.world().inbox.duplicate(true)
	for e in items.slice(-8):
		vb.add_child(_label(line(e), 28))
	if items.size() > 8:
		vb.add_child(_label(tr("... and %d earlier") % (items.size() - 8), 24))
	_error = _label("", 24)
	_error.add_theme_color_override("font_color", Color("#B0413E"))
	vb.add_child(_error)
	var ok := Button.new()
	ok.text = tr("OK")
	ok.custom_minimum_size = Vector2(0, 96)
	ok.add_theme_font_size_override("font_size", 32)
	Hud.style_button(ok, Hud.C_PLUS, Hud.C_TEXT)
	ok.pressed.connect(_ok)
	vb.add_child(ok)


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
			return TranslationServer.translate("Arrived at %s") % port + fight + _contract_line(e)
		"docked":
			return TranslationServer.translate("%s reopened: docked") % port + _contract_line(e)
	return str(e)


static func _contract_line(e: Dictionary) -> String:
	var paid := int(e.get("contract_paid", 0))
	return "\n" + TranslationServer.translate("Contract delivered: +%s") % PortPanel.gold_text_exact(paid) if paid > 0 else ""


## Pirates on the way (Combat.gd), after the arrival line; "" when none were met.
static func _combat_text(e: Dictionary) -> String:
	var taken := int(e.get("taken", 0))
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


func _ok() -> void:
	if _done:
		return   # a second press in the same frame must not clear entries this panel never showed
	if not GameState.ack_inbox(items.size()):
		_error.text = tr("Could not save. Check free storage and try again.")
		return
	_done = true
	closed.emit()
	queue_free()
	AdService.show_if_due()   # the one interstitial point after a return (design.md §4.3), after everything is saved


func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Hud.C_TEXT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l
