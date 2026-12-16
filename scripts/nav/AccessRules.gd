class_name AccessRules
extends RefCounted
## Who may enter and trade where (design.md §7.3, §9.1), decided at run time, never baked into routes.
## access values (ports.json): allow = enter and trade; contract = enter for transport contracts only (M3), no free
## trade; permit = needs a licence the player does not have yet (M2: no entry); deny = no entry.
## Physical docking is separate: a deep-draft ship cannot enter a shallow port.
## Seas (design.md §7.4, M4): a faction's start sea is the region of its start port; the next sea in SEA_ORDER opens
## with Release "adjacent_seas", the one after with "ocean_crossing". A port in a closed sea can be looked at, but not
## entered or traded at (no shipyard, no contracts either: both ask entry_block).

const DRAFT_RANK := {"shallow": 0, "medium": 1, "deep": 2}
## Per start sea: the seas in the order they open.
const SEA_ORDER := {
	"east_asia": ["east_asia", "southeast_asia", "indian_ocean"],
	"southeast_asia": ["southeast_asia", "east_asia", "indian_ocean"],
	"indian_ocean": ["indian_ocean", "southeast_asia", "east_asia"],
}
const SEA_FEATURES := ["start_sea", "adjacent_seas", "ocean_crossing"]

## Balance analysis only (tools/econ, design.md §5.4 "v1 scope"): every sea counts as open. Never set by the game.
static var all_seas_open := false


## 0 = start sea, 1 = adjacent, 2 = ocean crossing, -1 = a sea outside the order (never opens).
static func sea_rank(faction_id: String, region: String) -> int:
	var start := str(GameData.port(str(GameData.faction(faction_id).get("start_port", ""))).get("region", ""))
	return (SEA_ORDER.get(start, [start]) as Array).find(region)


## True when the sea of `port_id` is open to `faction_id` at `level` (-1 = the saved player level) in release stage
## `stage_name` (default: the shipped stage).
static func sea_open(faction_id: String, port_id: String, level: int = -1, stage_name: String = Release.STAGE) -> bool:
	if all_seas_open:
		return true
	var rank := sea_rank(faction_id, str(GameData.port(port_id).get("region", "")))
	if rank < 0 or rank >= SEA_FEATURES.size():
		return false
	return Release.unlocked(SEA_FEATURES[rank], SaveData.level if level < 0 else level, stage_name)


## "" when a fleet of `ship_ids` of faction `faction_id` may enter `port_id`, otherwise the reason
## (inactive / sea_locked / denied / permit_needed / too_deep). Closures are checked separately (World.is_closed).
static func entry_block(faction_id: String, port_id: String, ship_ids: Array) -> String:
	var p := GameData.port(port_id)
	if p.is_empty() or str(p.get("type")) == "inactive":
		return "inactive"
	if not sea_open(faction_id, port_id):
		return "sea_locked"
	match str(p.get("access", {}).get(faction_id, "deny")):
		"allow", "contract":
			pass
		"permit":
			if not has_port_permit(faction_id, port_id):
				return "permit_needed"
		_:
			return "denied"
	var depth := int(DRAFT_RANK.get(str(p.get("depth", "deep")), 2))
	for s in ship_ids:
		if int(DRAFT_RANK.get(str(GameData.ship(str(s)).get("draft", "deep")), 2)) > depth:
			return "too_deep"
	return ""


## Free trade at a port: a market in an open sea whose access for the faction is "allow".
static func can_trade(faction_id: String, port_id: String) -> bool:
	var p := GameData.port(port_id)
	var access: String = p.get("access", {}).get(faction_id, "")
	return p.get("type") == "market" and sea_open(faction_id, port_id) \
		and (access == "allow" or (access == "permit" and has_port_permit(faction_id, port_id)))


static func has_port_permit(faction_id: String, port_id: String) -> bool:
	return faction_id == "joseon" and port_id in ["nagasaki", "hirado"] and SaveData.level >= 5
