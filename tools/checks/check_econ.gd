extends RefCounted
## M2-6: the economy pass criteria of design.md §11.4, on a small budget (tools/EconSim.tscn writes the full report).
## - two different routes each with a reason to be chosen, for every start faction (EconSim.two_routes)
## - a same-port buy-and-sell-back loses money for every premium combination, after rounding
## M3-0 balance (§5.4): tutorial first round trip 25-40 %, 6-10 round trips to each next ship, a second fleet pays off.
## M4 slice balance (§11.4 M4): every faction 6-10 round trips to the junk too (the M3 Japan exception is gone), and the
## top 3 distinct East Asian routes within 20 % (1 - third / first <= 0.20, three routes with a positive G/min).
## M4 goods (§11.4 M4): with every sea open, every good of the 24 has a free-trade pair where one unit bought at target
## stock (premium included) sells for at least 15 % more after the sloop's voyage.

const SLICE_SEA := "east_asia"
const MAX_SPREAD := 0.20

var t: Node


func run(tester: Node) -> void:
	t = tester
	for fd in GameData.playable_factions():
		var fid := str(fd["id"])
		var all := EconSim.route_table(fid, ["sloop"], EconSim.REPEATS, -1, true)   # the same run as the report
		var rows := EconSim.first_profitable(all)
		var v := EconSim.two_routes(rows)
		t.check(v["ok"], "%s: two routes with their own reason. %s" % [fid, v["why"]])
		var t3 := EconSim.top3(all, SLICE_SEA)   # §11.4 ranks repeat G/min, first-trip losses included
		var names: Array = t3["routes"].map(func(r: Dictionary) -> String: return "%s>%s %.0f" % [r["a"], r["b"], r["rep_pm"]])
		t.check(int(t3["n"]) == 3 and float(t3["spread"]) <= MAX_SPREAD,
			"%s: top 3 East Asian routes within 20 %% (spread %.0f %%: %s)" % [fid, float(t3["spread"]) * 100.0, ", ".join(names)])
		_check_next_ships(fid, rows)
	_check_first_trips()
	_check_tutorial_validation()
	var r := EconSim.same_port_worst(7, [1, 5, "all"])   # the report covers 28 days
	t.check(int(r["worst"]) < 0 and int(r["cases"]) > 10000,
		"same-port round trip loses in all %d cases (premiums %s, worst %.2fG at %s)" % [r["cases"], EconSim._premium_combos(), int(r["worst"]) / 100.0, r["where"]])
	t.check(200 in EconSim._premium_combos() and Settings.i("economy", "premiumBp") in EconSim._premium_combos(),
		"premium combinations include the base and the 2 % floor")
	var first := EconSim.new("japan").measure_route("nagasaki", "hirado", 1)
	var again := EconSim.new("japan").measure_route("nagasaki", "hirado", 1)
	t.check(first["ok"] and first["first_profit"] == again["first_profit"] and first["rep_profit"] == again["rep_profit"],
		"the simulator is deterministic (same run, same gold)")
	_check_measures()
	_check_good_margins()
	_check_v1_spreads()


## The measurements on a hand-checkable case: profit = gold change, working capital = deepest drop below the start.
func _check_measures() -> void:
	var sim := EconSim.new("japan")
	sim.reset("nagasaki")
	var g0 := sim.gold
	var r := sim.round_trip("hirado")
	t.check(r["ok"] and int(r["profit"]) == sim.gold - g0 and int(r["spent"]) > 0 and int(r["spent"]) <= g0,
		"round trip: profit = gold change, working capital within the start gold")
	t.check(sim.w.market.stock("nagasaki", "silver") < float(GameData.market("nagasaki", "silver")["target"]),
		"the simulated trades changed the simulated market")
	var fresh := World.new()
	fresh.start("nagasaki", ["sloop"])
	t.check(fresh.market.stock("nagasaki", "silver") == float(GameData.market("nagasaki", "silver")["target"]),
		"a new simulation starts from untouched markets (no state shared between runs)")
	var n := EconSim.new("japan").trips_until("nagasaki", "hirado", 2500, 60)
	t.check(int(n["trips"]) > 0 and float(n["seconds"]) > 0.0, "trips to the next ship counted until the gold buys it")


## §5.4 next ship, from the same runs as the report (EconSim.next_ships).
func _check_next_ships(fid: String, rows: Array) -> void:
	var n := EconSim.next_ships(fid, rows, EconSim.route_table(fid, ["caravel"], EconSim.REPEATS, 5000 * EconSim.CENT))
	var c := int(n["caravel"]["trips"])
	var j := int(n["junk"]["trips"])
	var alone := int(n["alone"]["trips"]) - c
	t.check(c >= 6 and c <= 10, "%s: the caravel after %d round trips (6-10)" % [fid, c])
	t.check(j >= 6 and j <= 10, "%s: the junk after %d more round trips with the caravel as a second fleet on %s (6-10)"
		% [fid, j, " > ".join(n["route2"])])
	t.check(j > 0 and (int(n["alone"]["trips"]) < 0 or j < alone), "%s: buying the caravel pays off (%d trips to the junk vs %d with the sloop alone)" % [fid, j, alone])


## §5.4 / §7.2: the tutorial cargo's first round trip makes 25-40 % of the start money (contract routes: check_contracts).
func _check_first_trips() -> void:
	var start := Settings.i("economy", "startGold") * EconSim.CENT
	for fd in GameData.playable_factions():
		var fid := str(fd["id"])
		var fr: Array = fd["first_route"]
		if EconSim.contract_route(fid, fr):
			continue   # paid by transport contracts: check_contracts measures it
		t.check(AccessRules.can_trade(fid, fr[0]) and AccessRules.can_trade(fid, fr[1]) and fd.has("tutorial_cargo"),
			"%s: the first route is a free-trade route with tutorial cargo" % fid)
		var tc: Dictionary = fd.get("tutorial_cargo", {})
		var g := EconSim.new(fid).guided_round_trip(fr[0], fr[1], tc.get("out", {}), tc.get("back", {}))
		t.check(g["ok"] and int(g["profit"]) * 100 >= 25 * start and int(g["profit"]) * 100 <= 40 * start and int(g["outlay"]) <= start,
			"%s: tutorial first round trip %s > %s makes %.1f %% of the start money (25-40 %%), purchases + voyages %.2fG <= %dG %s"
			% [fid, fr[0], fr[1], 100.0 * float(g["profit"]) / start, g["outlay"] / 100.0, start / 100, g["reason"]])
	var sim := EconSim.new("ming")
	sim.reset("guangzhou")
	var g0 := sim.gold
	var two := sim.trips_until_two_fleets(["guangzhou", "xiamen"], ["caravel"], ["ningbo", "busan"], 0, 1000000, 4)
	var f2 := sim.w.fleet(2)
	t.check(str(two["reason"]) == "limit" and int(two["bought_after"]) == 0 and not f2.is_empty() and str(f2["ships"][0]) == "caravel"
		and int(f2["voyage"].get("id", 0)) > 0 and int(sim.w.fleet(1)["voyage"].get("id", 0)) > 0 and sim.gold != g0
		and World.validate(sim.w.to_dict()) == "",
		"two-fleet simulation: the caravel joins as fleet 2, both fleets keep sailing on one purse for 4 round trips (%s)" % two["reason"])


## GameData rejects tutorial cargo that the tutorial could not run (typo keys, goods a port does not trade,
## more than the target stock or the sloop's hold).
func _check_tutorial_validation() -> void:
	var bad := [{"ot": {"ginger": 20}}, {"out": {"copper": 5}}, {"out": {"ginger": 0}}, {"out": {"ginger": 2.5}},
		{"out": {"ginger": 41}}, {"back": {"tea": 71}}, {"out": {"ginger": 30, "porcelain": 11}}, {"out": []}]
	for tc in bad:
		var before := GameData.errors.size()
		GameData._validate_tutorial_cargo({"id": "ming", "first_route": ["guangzhou", "xiamen"], "tutorial_cargo": tc})
		var caught := GameData.errors.size() > before
		GameData.errors.resize(before)
		t.check(caught, "tutorial cargo %s is rejected" % [tc])
	var before := GameData.errors.size()
	GameData._validate_tutorial_cargo(GameData.faction("ming"))
	t.check(GameData.errors.size() == before, "the shipped tutorial cargo validates")
	GameData.errors.resize(before)


func _check_good_margins() -> void:
	var gm := EconSim.good_margins()
	var low: Array = []
	for gid in gm:
		if float(gm[gid]["margin"]) < 0.15:
			low.append("%s %.0f %%" % [gid, float(gm[gid]["margin"]) * 100.0])
	t.check(gm.size() == GameData.goods.size() and gm.size() == 24 and low.is_empty(),
		"every one of the 24 goods has a reason to buy: a one-unit margin of 15 %% or more with every sea open %s" % [low])
	t.check(not AccessRules.all_seas_open, "good_margins puts the sea lock back")
	AccessRules.all_seas_open = true   # the helpers restore the flag they found, also when it was on
	EconSim.good_margins()
	var on_after := AccessRules.all_seas_open
	EconSim.region_table("ming", "indian_ocean", 0)
	on_after = on_after and AccessRules.all_seas_open
	AccessRules.all_seas_open = false
	t.check(on_after, "good_margins / region_table leave all_seas_open on when it was on")
	# §11.4 M4 v1.0: normal-stock price gap over every market (EconSim.price_gaps covers all ports)
	var over: Array = []
	for pair in [[Settings.i("economy", "premiumBp"), 2.4], [PriceCalc.MIN_PREMIUM_BP, 2.6]]:
		var gaps := EconSim.price_gaps(int(pair[0]))
		for gid in gaps:
			if float(gaps[gid]) > float(pair[1]):
				over.append("%s %.2f > %.1f" % [gid, float(gaps[gid]), float(pair[1])])
	t.check(over.is_empty(), "normal-stock price gap <= 2.4 (base premium) and <= 2.6 (largest discount) over all 37 ports %s" % [over])
	# region_table ranks like route_table: the same sea's rows of the full table, in the same order
	AccessRules.all_seas_open = true
	var full := EconSim.route_table("ming", ["sloop"], 1, -1, true).filter(func(r: Dictionary) -> bool:
		return str(GameData.port(r["a"])["region"]) == "southeast_asia" and str(GameData.port(r["b"])["region"]) == "southeast_asia")
	AccessRules.all_seas_open = false
	var part := EconSim.region_table("ming", "southeast_asia", 1)
	t.check(full.map(func(r: Dictionary) -> String: return "%s>%s" % [r["a"], r["b"]]) == part.map(func(r: Dictionary) -> String: return "%s>%s" % [r["a"], r["b"]]),
		"region_table ranks the routes of one sea as route_table does (%d routes)" % part.size())


func _check_v1_spreads() -> void:
	for fd in GameData.factions:
		var fid := str(fd["id"])
		for sea in AccessRules.SEA_ORDER:
			# candidates are counted before region_table drops unprofitable routes (an all-loss sea is the §11.4 exception, not a failure)
			AccessRules.all_seas_open = true
			var cands := EconSim.route_pairs(fid).filter(func(pr: Array) -> bool:
				return str(GameData.port(pr[0])["region"]) == sea and str(GameData.port(pr[1])["region"]) == sea).size()
			AccessRules.all_seas_open = false
			t.check(cands > 0, "v1.0 %s %s: route candidates enumerated (%d)" % [fid, sea, cands])
			var table := EconSim.region_table(fid, sea, EconSim.REPEATS)
			var t3 := EconSim.top3(table, sea)
			var names: Array = t3["routes"].map(func(r: Dictionary) -> String: return "%s>%s %.0f" % [r["a"], r["b"], r["rep_pm"]])
			if int(t3["n"]) < 3:
				print("    v1.0 %s %s: only %d positive routes (reported, not failed)" % [fid, sea, int(t3["n"])])
				continue
			t.check(float(t3["spread"]) <= MAX_SPREAD, "v1.0 %s %s: top 3 routes within 20 %% (spread %.0f %%: %s; shared port %s)"
				% [fid, sea, float(t3["spread"]) * 100.0, ", ".join(names), _shared_port(t3["routes"])])
	t.check(not AccessRules.all_seas_open, "v1.0 spreads put the sea lock back")


## The port all of the top routes call at, or "-" (reported: a hub-only top 3 is a remaining design decision).
func _shared_port(routes: Array) -> String:
	for p in [routes[0]["a"], routes[0]["b"]]:
		if routes.all(func(r: Dictionary) -> bool: return r["a"] == p or r["b"] == p):
			return str(p)
	return "-"
