extends Node
## Headless smoke test: godot --headless --path . res://tools/BuildCheck.tscn
## Prints PASS/FAIL per check and quits with exit code 0 (all passed) or 1.
## Each M1 stage adds its checks in its own file under tools/checks/ (listed in CHECKS).

const CHECKS := [
	"res://tools/checks/check_autoloads.gd",
	"res://tools/checks/check_globe.gd",
	"res://tools/checks/check_routes.gd",
	"res://tools/checks/check_clock.gd",
	"res://tools/checks/check_foreground.gd",
	"res://tools/checks/check_voyage.gd",
	"res://tools/checks/check_basic_save.gd",
	"res://tools/checks/check_basic_economy.gd",
	"res://tools/checks/check_sell_limit.gd",
	"res://tools/checks/check_basic_port_panel.gd",
	"res://tools/checks/check_price_bubbles.gd",
	"res://tools/checks/check_trade_loop.gd",
	"res://tools/checks/check_trade_loop_multi.gd",
	"res://tools/checks/check_cargo_popups.gd",
	"res://tools/checks/check_basic_guide.gd",
	"res://tools/checks/check_goods.gd",
]

# Features and balance checks deferred by design.md §0.1.
const DEFERRED_CHECKS := [
	"res://tools/checks/check_port_ui.gd",
	"res://tools/checks/check_market.gd",
	"res://tools/checks/check_auto_routes.gd",
	"res://tools/checks/check_progression.gd",
	"res://tools/checks/check_econ.gd",
	"res://tools/checks/check_shipyard.gd",
	"res://tools/checks/check_upgrades.gd",
	"res://tools/checks/check_departure.gd",
	"res://tools/checks/check_contracts.gd",
	"res://tools/checks/check_tutorial.gd",
	"res://tools/checks/check_release.gd",
	"res://tools/checks/check_seas.gd",
]


# Deferred cases in otherwise active check files.
const DEFERRED_CASES := {
	"check_clock.gd": ["_check_stock_recovery"],
	"check_voyage.gd": ["_check_access", "_check_order", "_check_closure"],
}

var _fail := 0
var _pass := 0
var _errors := ScriptErrors.new()


## Counts script runtime errors: one aborts the rest of that check file silently, so it must fail the build.
class ScriptErrors extends Logger:
	var _count := 0
	var _lock := Mutex.new()   # the engine may log from any thread

	var count: int:
		get:
			_lock.lock()
			var n := _count
			_lock.unlock()
			return n

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool,
			error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			_lock.lock()
			_count += 1
			_lock.unlock()


func _ready() -> void:
	SaveData.use_test_profile()   # never touch the player's save
	OS.add_logger(_errors)
	for path in CHECKS:
		var script: GDScript = load(path)
		if script == null or not script.can_instantiate():
			_report(false, "load " + path)
			continue
		var c: Object = script.new()
		var before := _errors.count
		await c.run(self)
		if _errors.count != before:
			_report(false, "%s ran without script errors (%d)" % [path.get_file(), _errors.count - before])
	print("BuildCheck: %d passed, %d failed" % [_pass, _fail])
	get_tree().quit(1 if _fail > 0 else 0)


func check(ok: bool, what: String) -> void:
	_report(ok, what)


func _report(ok: bool, what: String) -> void:
	if ok:
		_pass += 1
		print("  PASS ", what)
	else:
		_fail += 1
		printerr("  FAIL ", what)
