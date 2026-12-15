extends RefCounted
## M2-3: game clock, offline time and stock recovery (design.md §4.2-4.4, §5.3).

var t: Node


func run(tester: Node) -> void:
	t = tester
	var T := float(GameData.market("busan", "rice")["target"])
	var H := float(GameData.port("busan")["half_life_days"])
	t.check(is_equal_approx(StockRecovery.recovered(T - 40.0, T, H, H), T - 20.0), "gap halves after H days")
	t.check(StockRecovery.recovered(T - 40.0, T, 0.0, H) == T - 40.0, "no day boundary, no recovery")
	_check_day_boundaries()
	_check_online_equals_offline(T, H)
	_check_offline_cap(T, H)
	_check_wall_clock()


func _check_day_boundaries() -> void:
	var w := World.new()
	var ds := World.day_seconds()
	t.check(w.advance(ds * 0.5, false) == 0 and w.day() == 0, "half a day: no boundary")
	t.check(w.advance(ds * 0.5, false) == 1 and w.day() == 1, "boundary reached exactly at daySeconds")
	t.check(w.advance(ds * 3.0, false) == 3 and w.day() == 4, "three boundaries in one step")
	t.check(w.advance(-5.0, false) == 0 and w.advance(NAN, false) == 0 and w.day() == 4, "time never runs backwards")


func _check_online_equals_offline(T: float, H: float) -> void:
	var on := World.new()
	var off := World.new()
	on.market.stocks["busan"]["rice"] = T - 40.0
	off.market.stocks["busan"]["rice"] = T - 40.0
	var ds := World.day_seconds()
	var days := int(H) - 1
	for i in days * 8:
		on.advance(ds / 8.0, false)
	off.advance(ds * days, true)
	t.check(on.day() == off.day() and absf(on.market.stock("busan", "rice") - off.market.stock("busan", "rice")) < 1e-9,
		"online day-by-day recovery = offline recovery at once (%d days)" % days)


func _check_offline_cap(T: float, H: float) -> void:
	var w := World.new()
	w.market.stocks["busan"]["rice"] = T - 40.0
	w.advance(World.day_seconds() * H * 5.0, true)
	t.check(is_equal_approx(w.market.stock("busan", "rice"), T - 20.0), "offline recovery capped at H days (gap -50 % at most)")
	var w2 := World.new()
	w2.market.stocks["busan"]["rice"] = T - 40.0
	w2.advance(World.day_seconds() * H * 5.0, false)
	t.check(w2.market.stock("busan", "rice") > T - 2.0, "online recovery is not capped")


func _check_wall_clock() -> void:
	var w := World.new()
	var t0 := 1_800_000_000
	t.check(w.resume(t0) == 0.0 and w.clock_unix == t0, "first resume starts counting, no offline time")
	t.check(is_equal_approx(w.resume(t0 + 100), 100.0) and w.clock_unix == t0 + 100, "offline 100 s counted once")
	t.check(w.resume(t0 + 100) == 0.0, "the same span is never counted twice")
	var g := w.game_seconds
	t.check(w.resume(t0 - 5000) == 0.0 and w.clock_unix == t0 + 100 and w.game_seconds == g, "clock set back: 0 s, base not moved back")
	t.check(w.resume(t0 + 50) == 0.0, "still behind the base: 0 s")
	var cap := Settings.f("clock", "offlineMaxHours") * 3600.0
	t.check(w.resume(t0 + 100 + 86400 * 3) == cap and w.clock_unix == t0 + 100 + 86400 * 3, "clock forward 3 days: capped at 12 h, excess dropped")
	w.tick(1.0, t0 + 100 + 86400 * 3 + 500)
	t.check(w.resume(t0 + 100 + 86400 * 3 + 500) == 0.0, "foreground time is not counted again as offline")
	var back := World.new()
	back.from_dict(JSON.parse_string(JSON.stringify(w.to_dict())))
	t.check(back.game_seconds == w.game_seconds and back.clock_unix == w.clock_unix and back.market.stocks == w.market.stocks, "world save round-trip")
	back.from_dict({"game_seconds": -3, "clock_unix": "x", "market": 5})
	t.check(back.game_seconds == 0.0 and back.clock_unix == 0 and back.market.trades("busan", "rice"), "damaged world values fall back")
