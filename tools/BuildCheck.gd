extends Node
## Headless smoke test: godot --headless --path . res://tools/BuildCheck.tscn
## Prints PASS/FAIL per check and quits with exit code 0 (all passed) or 1.
## Each M1 stage adds its checks in its own file under tools/checks/ (listed in CHECKS).

const CHECKS := [
	"res://tools/checks/check_autoloads.gd",
	"res://tools/checks/check_globe.gd",
	"res://tools/checks/check_routes.gd",
	"res://tools/checks/check_market.gd",
	"res://tools/checks/check_clock.gd",
	"res://tools/checks/check_voyage.gd",
]

var _fail := 0
var _pass := 0


func _ready() -> void:
	SaveData.use_test_profile()   # never touch the player's save
	for path in CHECKS:
		var script: GDScript = load(path)
		if script == null or not script.can_instantiate():
			_report(false, "load " + path)
			continue
		var c: Object = script.new()
		await c.run(self)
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
