extends RefCounted
## M4-1: sea locking (design.md §7.4, §11.4 M4 "해역 잠금") and the M3 save (v3) on the M4 data.
## - start sea = region of the start port; the next sea opens with "adjacent_seas", the one after with "ocean_crossing"
## - in the slice a port outside the start sea can be looked at but not entered, traded at, built at or sent a contract
## - v1.0 table: levels 5 -> 6 open the adjacent sea, 10 -> 11 the next one, for every start sea
## - an M3 save (tools/checks/fixtures/save_v3_m3.json: stocks, cargo, an active contract, a sailing fleet) loads,
##   settles its arrival once and saves again
## While the slice data has only East Asian ports, the locked port is Naha relabelled for the check and put back.

const FIXTURE := "res://tools/checks/fixtures/save_v3_m3.json"
const PROBE := "naha"
const SAVE_PATHS := ["user://_check_seas.json", "user://_check_seas.json.tmp", "user://_check_seas.json.bak"]
## design.md §7.4, written out here (not read from AccessRules) so a wrong order in the code fails.
const WANT_ORDER := {
	"east_asia": ["east_asia", "southeast_asia", "indian_ocean"],
	"southeast_asia": ["southeast_asia", "east_asia", "indian_ocean"],
	"indian_ocean": ["indian_ocean", "southeast_asia", "east_asia"],
}

var t: Node


func run(tester: Node) -> void:
	t = tester
	_check_order()
	_check_v1_table()
	_check_slice_lock()
	_check_contract_lock()
	_check_waiting_fleet()
	_check_port_of_call()
	_check_m3_save()
	_check_real_seas()
	AccessRules.all_seas_open = false
	SaveData.fail_next_saves = 0
	SaveData.apply_dict({})


func _check_order() -> void:
	t.check(AccessRules.SEA_ORDER == WANT_ORDER, "sea order per start sea as in design.md §7.4 %s" % [AccessRules.SEA_ORDER])
	t.check(AccessRules.sea_rank("ming", "east_asia") == 0 and AccessRules.sea_rank("ming", "southeast_asia") == 1
		and AccessRules.sea_rank("ming", "indian_ocean") == 2 and AccessRules.sea_rank("ming", "europe") == -1,
		"Ming (Guangzhou): East Asia, then Southeast Asia, then the Indian Ocean (design.md §7.4), other seas never")
	var regions := {}
	for p in GameData.ports:
		regions[str(p["region"])] = true
	var known := true
	for r in regions:
		known = known and AccessRules.SEA_ORDER.has(r)
	t.check(known, "every port lies in a sea of the order %s" % [regions.keys()])


## v1.0 stage table (Release.STAGES["v1"]): rank 0 from level 1, rank 1 from 6, rank 2 from 11.
func _check_v1_table() -> void:
	var bad: Array = []
	var want := {1: [true, false, false], 5: [true, false, false], 6: [true, true, false], 10: [true, true, false],
		11: [true, true, true], 20: [true, true, true]}
	for lv in want:
		for rank in 3:
			if Release.unlocked(AccessRules.SEA_FEATURES[rank], lv, "v1") != want[lv][rank]:
				bad.append("rank %d at level %d" % [rank, lv])
	t.check(bad.is_empty(), "v1.0: the adjacent sea opens at level 6, the next at 11 %s" % [bad])
	var p := GameData.port(PROBE)
	var keep := str(p["region"])
	for start in WANT_ORDER:   # every start sea: relabel the probe port into each rank and ask sea_open
		var st := GameData.port(str(GameData.faction("ming")["start_port"]))
		var keep_start := str(st["region"])
		st["region"] = start
		var order: Array = WANT_ORDER[start]
		var ok := true
		for rank in 3:
			p["region"] = order[rank]
			ok = ok and AccessRules.sea_open("ming", PROBE, 5, "v1") == (rank == 0) \
				and AccessRules.sea_open("ming", PROBE, 6, "v1") == (rank <= 1) \
				and AccessRules.sea_open("ming", PROBE, 10, "v1") == (rank <= 1) \
				and AccessRules.sea_open("ming", PROBE, 11, "v1") == true
		st["region"] = keep_start
		p["region"] = keep
		t.check(ok, "v1.0 from a start in %s: levels 5/6/10/11 open the seas in order" % start)


func _check_slice_lock() -> void:
	var p := GameData.port(PROBE)
	var keep := str(p["region"])
	p["region"] = "southeast_asia"
	for lv in [1, 5, 6, 10, 11, 99]:
		t.check(not AccessRules.sea_open("ming", PROBE, lv), "slice: the adjacent sea stays closed at level %d" % lv)
	t.check(AccessRules.entry_block("ming", PROBE, ["sloop"]) == "sea_locked" and not AccessRules.can_trade("ming", PROBE),
		"slice: a port in a closed sea refuses entry and free trade")
	t.check(AccessRules.entry_block("ming", "guangzhou", ["sloop"]) == "" and AccessRules.can_trade("ming", "guangzhou"),
		"the start sea stays open")
	SaveData.apply_dict({})
	SaveData.start_faction("ming", "guangzhou")
	var w := SaveData.world
	t.check(w.plan_departure(1, PROBE, "ming", SaveData.gold)["reason"] == "sea_locked", "no departure to a closed sea")
	w.contracts.append({"id": 900, "from": "guangzhou", "to": PROBE, "good": "ginger", "qty": 5, "fee": 100, "state": "open", "fleet": 0})
	t.check(Contracts.plan_accept(w, 1, 900, "ming")["reason"] == "sea_locked" and not Contracts.accept(w, 1, 900, "ming")["ok"],
		"an offer made before the sea closed cannot be accepted")
	t.check(Contracts.plan_accept(w, 1, 900)["ok"], "without a faction the contract check stays as in M3 (preview only)")
	var w2 := World.new()
	w2.start(PROBE, ["sloop"], 1)   # a fleet that somehow lies there (edited save)
	t.check(Shipyard.plan(w2, "ming", 1000000, PROBE, "caravel")["reason"] == "sea_locked", "no shipyard in a closed sea")
	t.check(Trade.buy(w2, 1, "silver", 1, "ming", 1000000)["reason"] == "no_free_trade", "no trading in a closed sea")
	t.check(PortPanel.REASONS.has("sea_locked") and Loc.T.has(PortPanel.REASONS["sea_locked"]),
		"the port card names the reason, in Korean too")
	AccessRules.all_seas_open = true
	t.check(AccessRules.entry_block("ming", PROBE, ["sloop"]) == "" and AccessRules.can_trade("ming", PROBE),
		"the balance analysis switch opens every sea")
	AccessRules.all_seas_open = false
	p["region"] = keep
	t.check(AccessRules.entry_block("ming", PROBE, ["sloop"]) == "", "probe port restored")
	SaveData.apply_dict({})


## Joseon's Busan -> Izuhara (78 nm, inside the contract range): offered while open, gone once Izuhara's sea closes;
## an open offer from a port whose sea closed cannot be accepted and is dropped on refresh.
func _check_contract_lock() -> void:
	SaveData.apply_dict({})
	SaveData.start_faction("joseon", "busan")
	var w := SaveData.world
	t.check("izuhara" in Contracts.destinations("joseon", "busan"), "open: Izuhara is a contract destination from Busan")
	var iz := GameData.port("izuhara")
	var keep := str(iz["region"])
	iz["region"] = "southeast_asia"
	t.check(not "izuhara" in Contracts.destinations("joseon", "busan"), "closed: no contract offers to Izuhara")
	Contracts.refresh(w, "joseon")
	t.check(Contracts.open_at(w, "busan").filter(func(c: Dictionary) -> bool: return str(c["to"]) == "izuhara").is_empty(),
		"refresh drops open offers to the closed sea")
	var w2 := World.new()
	w2.start("izuhara", ["sloop"], 1)
	t.check(Contracts.destinations("joseon", "izuhara").is_empty(), "a fleet lying in a closed sea is offered nothing")
	w2.contracts.append({"id": 901, "from": "izuhara", "to": "busan", "good": "copper", "qty": 5, "fee": 100, "state": "open", "fleet": 0})
	t.check(Contracts.plan_accept(w2, 1, 901, "joseon")["reason"] == "sea_locked", "an offer from a closed sea cannot be accepted")
	Contracts.refresh(w2, "joseon")
	t.check(Contracts.get_contract(w2, 901).is_empty(), "refresh drops open offers from the closed sea")
	iz["region"] = keep
	SaveData.apply_dict({})


## A fleet waiting outside a closed port whose sea is closed when the port reopens does not dock or deliver there.
func _check_waiting_fleet() -> void:
	var p := GameData.port(PROBE)
	var keep := str(p["region"])
	p["region"] = "southeast_asia"
	var w := World.new()
	w.start("guangzhou", ["sloop"], 1)
	var f := w.fleet(1)
	f["port"] = PROBE
	f["state"] = "waiting"
	w.closures = [{"port": PROBE, "start": 0.0, "end": 5.0}]
	w.contracts = [{"id": 902, "from": "guangzhou", "to": PROBE, "good": "ginger", "qty": 5, "fee": 1000, "state": "active", "fleet": 1}]
	f["cargo"] = [{"good": "ginger", "port": "guangzhou", "day": 0, "qty": 5, "cost": 0, "sea_days": 0.0, "contract": 902}]
	w.advance(10.0, false, "ming")
	t.check(str(f["port"]) != PROBE and w.take_gold_due() == 0, "the reopened port in a closed sea is not entered (went to %s %s, no fee)" % [f["port"], f["state"]])
	p["region"] = keep


## design.md §6.2: the card and contract lines name the 1602 port of call where it differs (Hakata, Yuegang for Xiamen).
func _check_port_of_call() -> void:
	var ok := true
	for pid in GameData.ports.map(func(q: Dictionary) -> String: return str(q["port_id"])):
		var has := GameData.port(pid).get("nearby_city") != null
		ok = ok and (GameData.nearby_city(pid) != "") == has and (GameData.port_label(pid) != GameData.port_name(pid)) == has
	t.check(ok, "every port with a different 1602 port of call shows it on the card and in contract lines")
	var keep := TranslationServer.get_locale()
	var labels := []
	for loc in ["en", "ko"]:
		TranslationServer.set_locale(loc)
		labels.append(GameData.port_label("hakata"))
		labels.append(GameData.port_label("xiamen"))
	TranslationServer.set_locale(keep)
	t.check(labels[0].contains("Hakata") and labels[1].contains("Yuegang") and labels[2].contains("하카타") and labels[3].contains("월항"),
		"contract lines name Hakata for Fukuoka and Yuegang for Xiamen in both languages %s" % [labels])


## The M3 save on the current data: it loads, the voyage under way settles once (contract fee, fleet in port), the
## stocks and the docked fleet's cargo survive, it saves again and loading that copy settles nothing twice.
func _check_m3_save() -> void:
	var f := FileAccess.open(FIXTURE, FileAccess.READ)
	var d: Variant = JSON.parse_string(f.get_as_text()) if f != null else null
	t.check(typeof(d) == TYPE_DICTIONARY and int(d.get("version", 0)) == 3 and SaveData.is_valid_save(d),
		"the M3 save (v3) is valid on the M4 data")
	if typeof(d) != TYPE_DICTIONARY:
		return
	SaveData.apply_dict(d)
	var w := SaveData.world
	var rice_stock := float(d["world"]["market"]["busan"]["rice"])
	t.check(w.fleets.size() == 2 and str(w.fleet(1)["state"]) == "sailing" and w.market.stock("busan", "rice") == rice_stock
		and w.cargo_units(w.fleet(2)) == 30, "stocks, the sailing fleet and the second fleet's cargo load as saved")
	var eta := float(w.fleet(1)["voyage"]["eta"])
	var gold0 := SaveData.gold
	w.advance(eta - w.game_seconds + 1.0, false, SaveData.faction)
	var paid := w.take_gold_due()
	var fee := int(d["world"]["contracts"][1]["fee"])
	t.check(str(w.fleet(1)["state"]) == "docked" and str(w.fleet(1)["port"]) == "izuhara" and paid == fee
		and Contracts.active_for(w, 1).is_empty(), "the voyage settles at Izuhara with the contract fee (%d cents)" % paid)
	SaveData.gold = gold0 + paid
	for sp in SAVE_PATHS:
		DirAccess.remove_absolute(sp)
	t.check(SaveData._save_to(SAVE_PATHS), "it is written to disk again (test file)")
	var again: Variant = SaveData._read_save(SAVE_PATHS)
	t.check(typeof(again) == TYPE_DICTIONARY and SaveData.is_valid_save(again) and int(again["version"]) == SaveData.SAVE_VERSION,
		"read back from disk it is a valid current-version save")
	for sp in SAVE_PATHS:
		DirAccess.remove_absolute(sp)
	if typeof(again) != TYPE_DICTIONARY:
		return
	SaveData.apply_dict(again)
	SaveData.world.advance(60.0, false, SaveData.faction)
	t.check(SaveData.world.take_gold_due() == 0 and SaveData.gold == gold0 + paid, "loading the new copy pays nothing twice")


## M4-4: the real Southeast Asian ports (design.md §6.2 list) stay shut in the slice at its level cap 10 for every
## faction and open in v1.0 from level 6 for the East Asian starts.
func _check_real_seas() -> void:
	var want := ["malacca", "banda_aceh", "jakarta", "banten", "ambon", "banda", "manila", "bangkok", "hoi_an"]
	var missing: Array = []
	var leaks: Array = []
	for pid in want:
		var p := GameData.port(pid)
		if p.is_empty() or str(p["region"]) != "southeast_asia":
			missing.append(pid)
			continue
		for f in ["ming", "joseon", "japan"]:
			if AccessRules.sea_open(f, pid, 10, "slice") or AccessRules.sea_open(f, pid, 5, "v1") \
					or not AccessRules.sea_open(f, pid, 6, "v1"):
				leaks.append("%s/%s" % [f, pid])
	t.check(missing.is_empty(), "the nine Southeast Asian ports of design.md §6.2 are in the data %s" % [missing])
	t.check(leaks.is_empty(), "Southeast Asian ports: shut in the slice at level 10, open in v1.0 from level 6 %s" % [leaks])
	# M4-5: the Indian Ocean ports, the third sea of the East Asian starts: shut in the slice, open in v1.0 from 11
	var ocean := ["suez", "jeddah", "mocha", "aden", "muscat", "hormuz", "bandar_abbas", "manama", "surat", "mumbai",
		"goa", "kochi", "colombo", "chennai", "kolkata"]
	var miss_o: Array = []
	var leak_o: Array = []
	for pid in ocean:
		var p := GameData.port(pid)
		if p.is_empty() or str(p["region"]) != "indian_ocean":
			miss_o.append(pid)
			continue
		for f in ["ming", "joseon", "japan"]:
			if AccessRules.sea_open(f, pid, 10, "slice") or AccessRules.sea_open(f, pid, 10, "v1") \
					or not AccessRules.sea_open(f, pid, 11, "v1"):
				leak_o.append("%s/%s" % [f, pid])
	t.check(miss_o.is_empty(), "the fifteen Indian Ocean ports of design.md §6.2 are in the data %s" % [miss_o])
	t.check(leak_o.is_empty(), "Indian Ocean ports: shut in the slice and in v1.0 to level 10, open from level 11 %s" % [leak_o])
	want = want + ocean
	# the shipped paths at the slice cap (level 10): departure, contracts, the economy's route list, the tutorial
	var keep_level := SaveData.level
	SaveData.level = 10
	var paths: Array = []
	for f in ["ming", "joseon", "japan"]:
		var start := str(GameData.faction(f)["start_port"])
		for pid in want:
			if AccessRules.entry_block(f, pid, ["sloop"]) != "sea_locked" or AccessRules.can_trade(f, pid):
				paths.append("%s enters/trades %s" % [f, pid])
		# contract range lifted for the check (the nearest Southeast Asian port lies past maxNm from every start):
		# shut seas offer nothing, the same seas opened offer Southeast Asian destinations
		var keep_nm: Variant = Settings.data["contract"]["maxNm"]
		Settings.data["contract"]["maxNm"] = 100000.0
		for pid in Contracts.destinations(f, start):
			if str(pid) in want:
				paths.append("%s contract %s -> %s" % [f, start, pid])
		AccessRules.all_seas_open = true
		if Contracts.destinations(f, start).filter(func(q: Variant) -> bool: return str(q) in want).is_empty():
			paths.append("%s: opened seas offer no contract outside East Asia (the check would pass vacuously)" % f)
		AccessRules.all_seas_open = false
		Settings.data["contract"]["maxNm"] = keep_nm
		for pair in EconSim.route_pairs(f):
			if str(pair[0]) in want or str(pair[1]) in want:
				paths.append("%s econ route %s" % [f, pair])
		for pid in GameData.faction(f).get("first_route", []):
			if not AccessRules.sea_open(f, str(pid)):
				paths.append("%s tutorial port %s shut" % [f, pid])
	# positive control inside the Indian Ocean at the normal contract range: Hormuz -> Gombroon (about 14 nm) is shut
	# in the slice and offered once the seas are open (the v1.0 level-11 state), in contracts and in the econ routes
	var ctrl: Array = []
	if "bandar_abbas" in Contracts.destinations("ming", "hormuz") or [["hormuz", "bandar_abbas"]].any(
			func(x: Array) -> bool: return x in EconSim.route_pairs("ming")):
		ctrl.append("Hormuz -> Gombroon open in the slice")
	AccessRules.all_seas_open = true
	if not "bandar_abbas" in Contracts.destinations("ming", "hormuz"):
		ctrl.append("no Hormuz -> Gombroon contract with the seas open")
	if not ["hormuz", "bandar_abbas"] in EconSim.route_pairs("ming"):
		ctrl.append("no Hormuz -> Gombroon econ route with the seas open")
	AccessRules.all_seas_open = false
	SaveData.level = keep_level
	t.check(ctrl.is_empty(), "Indian Ocean control: Hormuz -> Gombroon shut in the slice, offered with the seas open %s" % [ctrl])
	t.check(paths.is_empty(), "slice at level 10: no departure, trade, contract or econ route reaches Southeast Asia or the Indian Ocean; tutorial ports open %s" % [paths])
