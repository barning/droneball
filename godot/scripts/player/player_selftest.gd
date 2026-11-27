extends SceneTree
## Headless self-test for the player module.
##   godot --headless --path godot --script res://scripts/player/player_selftest.gd
## Uses a fake drone (exact parabolas) to check that the AI intercepts and makes contact,
## serves, rallies against itself on both sides, leaves balls that are going out, and that
## HumanBrain maps the screen-relative controls correctly. Prints PASS/FAIL per check.
## The test body lives in player_selftest_runner.gd and is loaded at runtime, because the
## autoload names (Events, ...) are not yet registered when this main-loop script compiles.


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	var runner_script: GDScript = load("res://scripts/player/player_selftest_runner.gd")
	if runner_script == null:
		print("PLAYER SELFTEST: FAIL (runner did not load)")
		quit(1)
		return
	var runner: Node = runner_script.new()
	runner.name = "PlayerSelftest"
	runner.connect("finished", _on_finished)
	root.add_child(runner)


func _on_finished(failures: int) -> void:
	quit(0 if failures == 0 else 1)
