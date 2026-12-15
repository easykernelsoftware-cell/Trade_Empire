extends RefCounted
## M2-6: the economy pass criteria of design.md §11.4, on a small budget (tools/EconSim.tscn writes the full report).
## - two different routes each with a reason to be chosen, for every start faction (EconSim.two_routes)
## - a same-port buy-and-sell-back loses money for every premium combination, after rounding

var t: Node


func run(tester: Node) -> void:
	t = tester
	for fd in GameData.factions:
		var fid := str(fd["id"])
		var v := EconSim.two_routes(EconSim.route_table(fid, ["sloop"], EconSim.REPEATS))   # the same run as the report
		t.check(v["ok"], "%s: two routes with their own reason. %s" % [fid, v["why"]])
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
	fresh.start("nagasaki", ["sloop"], 1)
	t.check(fresh.market.stock("nagasaki", "silver") == float(GameData.market("nagasaki", "silver")["target"]),
		"a new simulation starts from untouched markets (no state shared between runs)")
	var n := EconSim.new("japan").trips_until("nagasaki", "hirado", 2500, 60)
	t.check(int(n["trips"]) > 0 and float(n["seconds"]) > 0.0, "trips to the next ship counted until the gold buys it")
