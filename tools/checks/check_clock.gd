extends RefCounted
## Game clock and stock recovery (design.md §4.2-4.4, §5.3).

var t: Node


func run(tester: Node) -> void:
	t = tester
	_check_day_boundaries()


func _check_stock_recovery() -> void:
	var T := float(GameData.market("busan", "rice")["target"])
	var H := float(GameData.port("busan")["half_life_days"])
	t.check(is_equal_approx(StockRecovery.recovered(T - 40.0, T, H, H), T - 20.0), "gap halves after H days")
	t.check(StockRecovery.recovered(T - 40.0, T, 0.0, H) == T - 40.0, "no day boundary, no recovery")
	_check_recovery_batches(T, H)


func _check_day_boundaries() -> void:
	var w := World.new()
	var ds := World.day_seconds()
	t.check(w.advance(ds * 0.5) == 0 and w.day() == 0, "half a day: no boundary")
	t.check(w.advance(ds * 0.5) == 1 and w.day() == 1, "boundary reached exactly at daySeconds")
	t.check(w.advance(ds * 3.0) == 3 and w.day() == 4, "three boundaries in one step")
	t.check(w.advance(-5.0) == 0 and w.advance(NAN) == 0 and w.day() == 4, "time never runs backwards")


func _check_recovery_batches(T: float, H: float) -> void:
	var steps := World.new()
	var batch := World.new()
	steps.market.stocks["busan"]["rice"] = T - 40.0
	batch.market.stocks["busan"]["rice"] = T - 40.0
	var ds := World.day_seconds()
	var days := int(H) * 5
	for i in days * 8:
		steps.advance(ds / 8.0)
	batch.advance(ds * days)
	t.check(steps.day() == batch.day() and absf(steps.market.stock("busan", "rice") - batch.market.stock("busan", "rice")) < 1e-9,
		"day-by-day recovery = batched recovery (%d days)" % days)
