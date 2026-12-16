class_name Tutorial
extends RefCounted
## First session guide (design.md §8.1, §7.2). The step is saved (SaveData.tutorial); DONE = finished or skipped.
## Each step is complete when the game state of the start fleet (fleet 1: the guide's fleet, whichever fleet the
## screen shows) says so, so the guide follows whatever order the player really plays in and never blocks anything.
## It guides; it does not grade: selling part of the recommended cargo counts, and a fleet driven to another port is
## sent back a step (sail again). A free-trade first route uses the faction's tutorial cargo; a contract route (Joseon)
## takes the transport contract to the other end instead of buying.
##
##   LOOK      turn and zoom the globe                      -> "Next", or any port screen opened
##   OPEN_HOME tap the start port                           -> its port screen opened
##   LOAD_OUT  buy the out cargo / accept the contract      -> held >= tutorial qty, or a contract to the other end
##   SAIL_OUT  set sail for the other end                   -> the fleet sails there
##   SELL_OUT  sell it there (a contract delivers itself)   -> docked there, none of the out cargo left
##   LOAD_BACK buy the return cargo / accept the contract and set sail home -> the fleet sails home
##   SELL_BACK sell it at home                              -> docked at home, none of the back cargo left
##   GOAL      next goal: an upgrade or a new ship          -> "OK"

enum { LOOK, OPEN_HOME, LOAD_OUT, SAIL_OUT, SELL_OUT, LOAD_BACK, SELL_BACK, GOAL, DONE = -1 }


static func route(faction_id: String) -> Array:
	return GameData.faction(faction_id).get("first_route", [])


static func by_contract(faction_id: String) -> bool:
	for pid in route(faction_id):
		if not AccessRules.can_trade(faction_id, str(pid)):
			return true
	return false


static func cargo(faction_id: String, leg: String) -> Dictionary:
	return GameData.faction(faction_id).get("tutorial_cargo", {}).get(leg, {})


## The port the player should look at in this step ("" = none).
static func target_port(step: int, faction_id: String) -> String:
	var r := route(faction_id)
	if r.size() < 2:
		return ""
	match step:
		OPEN_HOME, LOAD_OUT, LOAD_BACK, SELL_BACK:   # LOAD_BACK: buy where you are, then tap home to sail
			return str(r[0])
		SAIL_OUT, SELL_OUT:
			return str(r[1])
	return ""


## The step after `step` given the world now; `opened` = the port screen just opened ("" = none). Steps can be
## passed several at a time (a player who already did the next thing).
static func next(step: int, w: World, f: Dictionary, faction_id: String, opened: String = "") -> int:
	var r := route(faction_id)
	if step == DONE or f.is_empty() or r.size() < 2:
		return step
	var home := str(r[0])
	var away := str(r[1])
	var s := step
	for i in 8:
		var before := s
		match s:
			LOOK:
				if opened != "" or _left_home(f, home):
					s = OPEN_HOME
			OPEN_HOME:
				if opened == home or _left_home(f, home):
					s = LOAD_OUT
			LOAD_OUT:
				if _loaded(w, f, faction_id, "out", away) or _left_home(f, home):
					s = SAIL_OUT
			SAIL_OUT:
				if _going_or_at(f, away):
					s = SELL_OUT
			SELL_OUT:
				if _docked(f, away) and _sold(w, f, faction_id, "out", away):
					s = LOAD_BACK
				elif str(f["state"]) == "docked" and str(f["port"]) != away:
					s = SAIL_OUT   # driven off course (pirates): sail on to the destination
			LOAD_BACK:
				if _going_or_at(f, home) and not _docked(f, away):
					s = SELL_BACK
			SELL_BACK:
				if _docked(f, home) and _sold(w, f, faction_id, "back", home):
					s = GOAL
				elif str(f["state"]) == "docked" and str(f["port"]) != home and str(f["port"]) != away:
					s = LOAD_BACK   # driven off course: sail home again
		if s == before:
			break
	return s


static func _left_home(f: Dictionary, home: String) -> bool:
	return str(f["state"]) != "docked" or str(f["port"]) != home


static func _docked(f: Dictionary, port: String) -> bool:
	return str(f["state"]) == "docked" and str(f["port"]) == port


static func _going_or_at(f: Dictionary, port: String) -> bool:
	if str(f["state"]) == "sailing":
		return str(f["voyage"].get("to", "")) == port
	return str(f["port"]) == port


static func _loaded(w: World, f: Dictionary, faction_id: String, leg: String, to: String) -> bool:
	if by_contract(faction_id):
		for c in Contracts.active_for(w, int(f["id"])):
			if str(c["to"]) == to:
				return true
		return false
	var want := cargo(faction_id, leg)
	if want.is_empty():
		return false
	for g in want:
		if Trade.held(f, str(g)) < int(want[g]):
			return false
	return true


static func _sold(w: World, f: Dictionary, faction_id: String, leg: String, port: String) -> bool:
	if by_contract(faction_id):
		for c in Contracts.active_for(w, int(f["id"])):
			if str(c["to"]) == port:
				return false
		return true
	var want := cargo(faction_id, leg)
	for g in want:
		if Trade.held(f, str(g)) >= int(want[g]):
			return false   # less than the recommended amount left: it was (at least partly) sold
	return true


## The guide's line for a step.
static func text(step: int, faction_id: String) -> String:
	var r := route(faction_id)
	if r.size() < 2:
		return ""
	var home := GameData.port_name(str(r[0]))
	var away := GameData.port_name(str(r[1]))
	var contract := by_contract(faction_id)
	match step:
		LOOK:
			return TranslationServer.translate("Drag to turn the globe, pinch or use + / - to zoom.")
		OPEN_HOME:
			return TranslationServer.translate("Tap %s, your home port.") % home
		LOAD_OUT:
			if contract:
				return TranslationServer.translate("Contracts tab: accept the contract to %s.") % away
			return TranslationServer.translate("Buy %s here.") % _goods_text(cargo(faction_id, "out"))
		SAIL_OUT:
			return TranslationServer.translate("Tap %s and set sail.") % away
		SELL_OUT:
			if contract:
				return TranslationServer.translate("Sailing to %s: the contract pays on arrival.") % away
			return TranslationServer.translate("At %s, sell what you brought.") % away
		LOAD_BACK:
			if contract:
				return TranslationServer.translate("Accept the contract back to %s and set sail.") % home
			return TranslationServer.translate("Buy %s and sail back to %s.") % [_goods_text(cargo(faction_id, "back")), home]
		SELL_BACK:
			if contract:
				return TranslationServer.translate("Sailing home: the contract pays on arrival.")
			return TranslationServer.translate("At %s, sell the return cargo.") % home
		GOAL:
			return TranslationServer.translate("Back home: that is the first round trip. Next: upgrade your ship or save for a caravel.")
	return ""


static func _goods_text(goods: Dictionary) -> String:
	var parts: Array = []
	for g in goods:
		parts.append("%s %d" % [GameData.good_name(str(g)), int(goods[g])])
	return ", ".join(parts)
