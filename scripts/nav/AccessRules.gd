class_name AccessRules
extends RefCounted
## Who may enter and trade where (design.md §7.3, §9.1), decided at run time, never baked into routes.
## access values (ports.json): allow = enter and trade; contract = enter for transport contracts only (M3), no free
## trade; permit = needs a licence the player does not have yet (M2: no entry); deny = no entry.
## Physical docking is separate: a deep-draft ship cannot enter a shallow port.

const DRAFT_RANK := {"shallow": 0, "medium": 1, "deep": 2}


## "" when a fleet of `ship_ids` of faction `faction_id` may enter `port_id`, otherwise the reason
## (inactive / denied / permit_needed / too_deep). Closures are checked separately (World.is_closed).
static func entry_block(faction_id: String, port_id: String, ship_ids: Array) -> String:
	var p := GameData.port(port_id)
	if p.is_empty() or str(p.get("type")) == "inactive":
		return "inactive"
	match str(p.get("access", {}).get(faction_id, "deny")):
		"allow", "contract":
			pass
		"permit":
			return "permit_needed"
		_:
			return "denied"
	var depth := int(DRAFT_RANK.get(str(p.get("depth", "deep")), 2))
	for s in ship_ids:
		if int(DRAFT_RANK.get(str(GameData.ship(str(s)).get("draft", "deep")), 2)) > depth:
			return "too_deep"
	return ""


## Free trade at a port: a market whose access for the faction is "allow".
static func can_trade(faction_id: String, port_id: String) -> bool:
	var p := GameData.port(port_id)
	return str(p.get("type")) == "market" and str(p.get("access", {}).get(faction_id, "")) == "allow"
