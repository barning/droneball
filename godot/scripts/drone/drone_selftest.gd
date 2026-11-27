extends SceneTree
## Headless self-test for Drone + ShotCalc. Prints DRONE SELFTEST: PASS/FAIL, exit code 0/1.
##   godot --headless --path godot --audio-driver Dummy --script res://scripts/drone/drone_selftest.gd
## The body lives in drone_selftest_body.gd and is loaded at runtime (autoloads must exist first).

var _done := false


func _process(_delta: float) -> bool:
	if _done:
		return false
	_done = true
	var body_script := load("res://scripts/drone/drone_selftest_body.gd") as GDScript
	if body_script == null:
		print("DRONE SELFTEST: FAIL (could not load test body)")
		quit(1)
		return true
	var body: Object = body_script.new()
	var failures: int = body.call("run", root)
	quit(0 if failures == 0 else 1)
	return true
