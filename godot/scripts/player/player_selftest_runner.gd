extends Node
## Typed body of the player self-test. Loaded at runtime by player_selftest.gd so that the
## autoload identifiers (Events, ...) are registered before this script compiles.

signal finished(failures: int)

const FakeDrone := preload("res://scripts/player/player_test_drone.gd")
const PlayerScene := preload("res://scenes/player.tscn")

var _drone: Drone
var _fake: Node
var _a: CourtPlayer   ## side +1
var _b: CourtPlayer   ## side -1
var _hits: Array[Dictionary] = []
var _swings := 0
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var events := get_node("/root/Events")
	events.connect("drone_hit", _on_hit)
	events.connect("player_swung", _on_swung)

	var world := Node3D.new()
	world.name = "World"
	add_child(world)
	_fake = FakeDrone.new()
	_drone = _fake as Drone
	_drone.name = "FakeDrone"
	world.add_child(_drone)
	_a = _make_player(world, 1, 0)
	_b = _make_player(world, -1, 1)
	_a.opponent = _b
	_b.opponent = _a
	await get_tree().process_frame

	await _test_intercept()
	await _test_serve()
	await _test_rally()
	await _test_leave_out()
	_test_human_brain()

	print("")
	if _failures == 0:
		print("PLAYER SELFTEST: PASS")
	else:
		print("PLAYER SELFTEST: FAIL (%d)" % _failures)
	finished.emit(_failures)


func _make_player(world: Node3D, s: int, idx: int) -> CourtPlayer:
	var p: CourtPlayer = PlayerScene.instantiate()
	p.side = s
	p.player_index = idx
	p.drone = _drone
	p.name = "P%d" % (idx + 1)
	world.add_child(p)
	return p


func _brain(difficulty: int, seed_value: int) -> AIBrain:
	var b := AIBrain.new(difficulty)
	b.rng.seed = seed_value
	return b


func _on_hit(s: int, idx: int, shot: Dictionary) -> void:
	_hits.append({"side": s, "idx": idx, "shot": shot})


func _on_swung(_s: int, _idx: int, _contact: bool) -> void:
	_swings += 1


func _check(ok: bool, label: String, detail: String = "") -> void:
	if ok:
		print("PASS  ", label, ("  (" + detail + ")") if detail != "" else "")
	else:
		_failures += 1
		print("FAIL  ", label, ("  (" + detail + ")") if detail != "" else "")


func _wait(sec: float, stop: Callable = Callable()) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(sec * 1000.0):
		await get_tree().physics_frame
		if stop.is_valid() and stop.call():
			return


func _reset_hits() -> void:
	_hits.clear()
	_swings = 0


# --- tests --------------------------------------------------------------------

func _test_intercept() -> void:
	for diff in [0, 1, 2]:
		_reset_hits()
		_a.set_brain(null)
		_a.can_swing = false
		_a.reset_to(Vector3(0, 0, 4.5))
		_b.set_brain(_brain(diff, 100 + diff))
		_b.can_swing = true
		_b.reset_to(Vector3(-1.5, 0, -4.5))
		await get_tree().physics_frame
		var start := _b.global_position
		_fake.launch(Vector3(0.0, 1.6, 3.5), Vector3(1.4, 0, -4.2), 3.4, 1.7, 1)
		await _wait(3.0, func() -> bool: return _hits.size() > 0 or _drone.state != Drone.State.FLIGHT)
		var moved := _b.global_position.distance_to(start)
		var hit_ok: bool = _hits.size() == 1 and _hits[0]["side"] == -1
		var q: float = _b.last_contact_quality if hit_ok else -1.0
		var contact_pos: Vector3 = _fake.strikes[-1]["pos"] if _fake.strikes.size() > 0 else Vector3.ZERO
		_check(moved > 0.8, "AI[%d] moves to intercept" % diff, "moved %.2f m" % moved)
		_check(hit_ok, "AI[%d] makes contact on an incoming drive" % diff,
				"hits=%d swings=%d contact y=%.2f timing quality=%.2f" % [_hits.size(), _swings, contact_pos.y, q])
		_fake.state = Drone.State.DEAD
		await get_tree().physics_frame


func _test_serve() -> void:
	_reset_hits()
	_b.set_brain(null)
	_a.can_swing = true
	_a.set_brain(_brain(1, 7))
	_a.reset_to(Court.home_position(1, true))
	_a.is_serving = true
	_fake.hover_at(_drone.serve_point(1))
	await _wait(5.0, func() -> bool: return _hits.size() > 0)
	_a.is_serving = false
	var ok: bool = _hits.size() == 1 and _hits[0]["side"] == 1 and _drone.last_hitter_side == 1
	_check(ok, "AI serves from the hover", "hits=%d swings=%d" % [_hits.size(), _swings])
	# Receiver must never hit a serve hover that isn't theirs.
	_reset_hits()
	_a.set_brain(null)
	_b.set_brain(_brain(2, 9))
	_b.can_swing = true
	_b.is_serving = false
	_b.reset_to(Court.home_position(-1, true))
	_fake.hover_at(_drone.serve_point(-1))
	await _wait(2.0)
	_check(_hits.is_empty(), "non-server cannot hit the serve hover")
	_fake.state = Drone.State.DEAD


func _test_rally() -> void:
	_reset_hits()
	_a.can_swing = true
	_b.can_swing = true
	_a.set_brain(_brain(2, 11))
	_b.set_brain(_brain(2, 12))
	var serve_side := 1
	var double_touch := false
	var rallies := 0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 20000:
		# (re)serve
		var server := _a if serve_side == 1 else _b
		var recv := _b if serve_side == 1 else _a
		server.reset_to(Court.home_position(serve_side, true))
		recv.reset_to(Court.home_position(-serve_side, false))
		server.is_serving = true
		recv.is_serving = false
		_fake.hover_at(_drone.serve_point(serve_side))
		rallies += 1
		var n0 := _hits.size()
		await _wait(8.0, func() -> bool: return _drone.state == Drone.State.DEAD)
		server.is_serving = false
		for i in range(maxi(n0, 1), _hits.size()):
			if _hits[i]["side"] == _hits[i - 1]["side"] and i > n0:
				double_touch = true
		serve_side = -serve_side
		await _wait(0.3)
	var by_pos := 0
	var by_neg := 0
	for h in _hits:
		if h["side"] == 1:
			by_pos += 1
		else:
			by_neg += 1
	_check(by_pos >= 3 and by_neg >= 3, "AI vs AI rally (both sides hit)",
			"%d rallies, hits +1:%d -1:%d" % [rallies, by_pos, by_neg])
	_check(_hits.size() >= rallies * 2, "rallies last more than a serve and a return",
			"%.1f hits per rally" % (float(_hits.size()) / maxf(rallies, 1)))
	_check(not double_touch, "no side touches twice in a row")
	_fake.state = Drone.State.DEAD


func _test_leave_out() -> void:
	var left := 0
	for trial in 3:
		_reset_hits()
		_a.set_brain(null)
		_a.can_swing = false
		_b.set_brain(_brain(2, 300 + trial))
		_b.can_swing = true
		_b.reset_to(Vector3(0, 0, -4.5))
		await get_tree().physics_frame
		# Long and high: lands ~2.3 m behind the far baseline.
		_fake.launch(Vector3(0.0, 1.5, 3.0), Vector3(0.6, 0, -8.8), 4.2, 1.9, 1)
		await _wait(3.0, func() -> bool: return _drone.state != Drone.State.FLIGHT)
		if _hits.is_empty():
			left += 1
	_check(left >= 2, "Hard AI leaves shots that are going out", "%d/3 left" % left)
	_a.can_swing = true


func _test_human_brain() -> void:
	var hb1 := HumanBrain.new("p1_")
	hb1.setup(_a, _drone)
	Input.action_press("p1_up")
	Input.action_press("p1_right")
	hb1.update(0.016)
	var m := hb1.get_move()
	var aim := hb1.get_aim()
	Input.action_release("p1_up")
	Input.action_release("p1_right")
	_check(m.x > 0.5 and m.y < -0.5, "HumanBrain p1: up/right = world -z/+x", str(m))
	_check(aim.y > 0.5 and aim.x > 0.5, "HumanBrain p1 (side +1): up aims deep", str(aim))

	var hb2 := HumanBrain.new("p2_")
	hb2.setup(_b, _drone)
	Input.action_press("p2_down")
	hb2.update(0.016)
	var m2 := hb2.get_move()
	var aim2 := hb2.get_aim()
	Input.action_release("p2_down")
	_check(m2.y > 0.5, "HumanBrain p2: down = world +z", str(m2))
	_check(aim2.y > 0.5, "HumanBrain p2 (side -1): down aims deep", str(aim2))

	Input.action_press("p2_lob")
	hb2.update(0.016)
	var held := hb2.is_swing_held() and hb2.get_swing_button() == "lob"
	Input.action_press("p2_hit")
	hb2.update(0.016)
	var still_lob := hb2.get_swing_button() == "lob"
	Input.action_release("p2_lob")
	Input.action_release("p2_hit")
	hb2.update(0.016)
	_check(held and still_lob and not hb2.is_swing_held(), "HumanBrain hold/button tracking")

	Input.action_press("p1_dash")
	hb1.update(0.016)
	var d1 := hb1.wants_dash()
	hb1.update(0.016)
	var d2 := hb1.wants_dash()
	Input.action_release("p1_dash")
	_check(d1 and not d2, "HumanBrain dash is edge-triggered")
	_check(hb1.device_index() == 0 and hb2.device_index() == 1, "HumanBrain rumbles its own pad (p1 = 0, p2 = 1)")
	hb2.on_contact({"kind": "smash", "power": 1.0})   # no pad connected: must be a harmless no-op
