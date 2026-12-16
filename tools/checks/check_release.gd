extends RefCounted
## M3-7: release-stage flags (design.md §11.1, §10.2) and the M3 pass criterion "at the slice level cap 10 no feature
## outside the slice opens": every level 1..cap (and past it, clamped) keeps the out-of-scope features closed, a save
## cannot hold a level past the cap, and the slice data stays inside the §11.1 ranges.

var t: Node


func run(tester: Node) -> void:
	t = tester
	t.check(Release.STAGE == "slice" and Release.level_cap() == 10, "stage is the vertical slice, level cap 10")
	var leaks: Array = []
	var keys: Array = Release.STAGES["slice"]["features"].keys()
	keys.sort()
	var want: Array = Release.SLICE_OPEN.duplicate()
	want.sort()
	t.check(keys == want, "the slice table opens exactly the §11.1 slice features %s" % [keys])
	for lv in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 20, 99]:
		for feat in Release.SLICE_CLOSED:
			if Release.unlocked(feat, lv):
				leaks.append("%s@%d" % [feat, lv])
	t.check(leaks.is_empty(), "no out-of-slice feature opens at any level (levels 6-10 add no seas or AI) %s" % [leaks])
	t.check(Release.unlocked("transport_contracts", 1) and Release.unlocked("auto_combat", 1)
		and Release.unlocked("upgrades", 1) and Release.unlocked("shipyard", 1), "slice features are open from level 1")
	t.check(Release.STAGES["v1"]["features"].has("ai_merchants") and int(Release.STAGES["v1"]["features"]["ai_merchants"]) == 6,
		"the stage table outranks the level table: AI merchants are a level-6 feature only from v1.0")
	t.check(Release.clamp_level(0) == 1 and Release.clamp_level(10) == 10 and Release.clamp_level(25) == 10, "levels clamp to 1..10")
	SaveData.apply_dict({"level": 37})
	t.check(SaveData.level == 10, "a save past the cap loads at the cap (%d)" % SaveData.level)
	SaveData.apply_dict({})
	t.check(Settings.i("fleet", "maxFleets") <= int(Release.stage()["max_fleets"]), "fleets within the slice limit (2)")
	_check_scope()


## design.md §11.1 slice column, on what the slice can reach (M4: the data holds the v1.0 catalogue, the closed seas
## keep the rest out): 12-16 ports in East Asia, 10-12 goods traded there, 3-4 ships, 3 factions, the shipyard sells
## only known ships. The catalogue itself stays within v1.0 (40 ports, 24 goods).
func _check_scope() -> void:
	var reach := {}   # port ids some faction can enter in the slice, at the level cap
	var goods := {}
	for f in GameData.playable_factions():
		for p in GameData.ports:
			if AccessRules.sea_open(str(f["id"]), str(p["port_id"]), Release.level_cap()):
				reach[str(p["port_id"])] = str(p.get("region", ""))
	var seas := {}
	for pid in reach:
		seas[reach[pid]] = true
		for g in GameData.port(pid)["trades"]:
			goods[str(g)] = true
	t.check(reach.size() >= 12 and reach.size() <= 16, "slice reaches 12-16 ports (%d)" % reach.size())
	t.check(seas.size() == 1 and seas.has("east_asia"), "every port the slice reaches is in East Asia %s" % [seas.keys()])
	t.check(goods.size() >= 10 and goods.size() <= 12, "slice ports trade 10-12 goods (%d)" % goods.size())
	t.check(GameData.ports.size() <= 40 and GameData.goods.size() <= 24,
		"the catalogue stays within v1.0: %d ports (40), %d goods (24)" % [GameData.ports.size(), GameData.goods.size()])
	var ns := GameData.ships.size()
	t.check(ns >= 3 and ns <= 4, "slice ships 3-4 (%d)" % ns)
	var fids: Array = []
	for f in GameData.playable_factions():
		fids.append(str(f["id"]))
	fids.sort()
	t.check(fids == ["japan", "joseon", "ming"], "slice factions: Ming, Joseon, Japan %s" % [fids])
	var sold_ok := true
	for sid in Settings.data["fleet"]["shipyard"]:
		sold_ok = sold_ok and not GameData.ship(str(sid)).is_empty()
	t.check(sold_ok, "the shipyard sells only slice ships")
