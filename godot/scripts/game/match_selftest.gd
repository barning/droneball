extends SceneTree
## Headless rules self-test for MatchManager.
## Run: godot --headless --path godot --script res://scripts/game/match_selftest.gd
## Prints PASS/FAIL and exits with code 0/1.
##
## Autoload names (Events, GameConfig) are not compile-time globals while a --script
## SceneTree is being compiled, so the real test body lives in match_selftest_runner.gd
## and is loaded once the tree (and its autoloads) is up.

const RUNNER_PATH := "res://scripts/game/match_selftest_runner.gd"
const TIMEOUT_SEC := 20.0


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	var script := load(RUNNER_PATH) as GDScript
	if script == null or not script.can_instantiate():
		print("MATCH SELFTEST: FAIL (runner script failed to compile)")
		quit(1)
		return
	var runner: Node = script.new()
	runner.name = "MatchSelftest"
	root.add_child(runner)
	runner.connect("finished", _on_finished.bind(runner))
	create_timer(TIMEOUT_SEC, true, false, true).timeout.connect(func() -> void:
		print("MATCH SELFTEST: FAIL (timeout)")
		quit(1))
	runner.call("run")


func _on_finished(ok: bool, runner: Node) -> void:
	# Let pending match timers expire (they are generation-guarded no-ops) before exiting.
	await create_timer(0.2, true, false, true).timeout
	runner.queue_free()
	await process_frame
	quit(0 if ok else 1)
