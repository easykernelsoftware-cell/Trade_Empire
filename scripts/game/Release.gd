class_name Release
extends RefCounted
## Release-stage feature flags (design.md §11.1, §10.2). The stage table outranks the level table: a feature outside
## the current stage stays closed at any level and is not shown. Every feature that opens by level asks
## `unlocked(feature, level)`; features not built yet are listed so their future code has one gate to ask.

const STAGE := "slice"   # "slice" (M3 internal test) -> "v1" (v1.0) -> "v1x"

## Per stage: level cap, fleets, and the open features with the level each opens at (absent = closed at every level).
const STAGES := {
	"slice": {
		"level_cap": 10,
		"max_fleets": 2,
		"features": {
			"start_sea": 1, "weak_pirates": 1, "shipyard": 1, "upgrades": 1, "auto_combat": 1,
			"transport_contracts": 1, "typhoon": 1, "auto_routes": 1,
		},
	},
	"v1": {
		"level_cap": 20,
		"max_fleets": 3,
		"features": {
			"start_sea": 1, "weak_pirates": 1, "shipyard": 1, "upgrades": 1, "auto_combat": 1,
			"transport_contracts": 1, "typhoon": 1,
			"cartaz": 1, "realtime_combat": 1, "boarding": 1, "capture": 1, "all_contracts": 1, "monsoon": 1, "epidemic": 1, "harvest": 1,
			"adjacent_seas": 6, "ai_merchants": 6, "auto_routes": 1, "ocean_crossing": 11, "trading_posts": 11,
		},
	},
}

## Joseon's level-5 Japan permit (§10.2) joins the table with levels and experience in M5: until then AccessRules keeps
## permit ports closed at every level.

## Exactly the features the slice opens (design.md §11.1 slice column); BuildCheck compares the table with it.
const SLICE_OPEN := ["start_sea", "weak_pirates", "shipyard", "upgrades", "auto_combat", "transport_contracts", "typhoon", "auto_routes"]

## Features the slice must keep closed (design.md §11.1 "없음" rows and §10.2 levels 6-10).
const SLICE_CLOSED := ["realtime_combat", "ai_merchants", "trading_posts", "adjacent_seas",
	"ocean_crossing", "all_contracts", "monsoon", "epidemic", "harvest", "war", "hurricane", "ranking", "boarding",
	"capture", "cartaz"]


static func stage() -> Dictionary:
	return STAGES[STAGE]


static func level_cap() -> int:
	return int(stage()["level_cap"])


## The level a save may hold in this stage (1..cap).
static func clamp_level(level: int) -> int:
	return clampi(level, 1, level_cap())


## `stage_name` other than STAGE: what that stage's table would open (checks of the v1.0 sea order, M4).
static func unlocked(feature: String, level: int, stage_name: String = STAGE) -> bool:
	var st: Dictionary = STAGES[stage_name]
	var at: Variant = st["features"].get(feature)
	return at != null and clampi(level, 1, int(st["level_cap"])) >= int(at)
