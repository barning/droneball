extends Node
## Body of the MatchManager rules self-test (loaded at runtime by match_selftest.gd).
## Uses a fake drone and fake players (never added to the tree) and drives the manager
## synchronously (MatchManager.instant = true). Prints PASS/FAIL and exits with code 0/1.


class FakeDrone:
	extends Drone
	var serve_calls: Array[int] = []
	var park_calls := 0
	var swap_calls := 0
	var celebrations: Array[int] = []

	func swap_battery() -> void:
		swap_calls += 1
		battery = 1.0
		battery_swapped.emit()

	func celebrate(winner_side: int) -> void:
		celebrations.append(winner_side)

	func park() -> void:
		park_calls += 1
		state = State.PARKED

	func go_to_serve(p_server_side: int) -> void:
		serve_calls.append(p_server_side)
		last_hitter_side = 0
		state = State.SERVE_HOVER

	func strike(_shot: Dictionary, hitter_side: int) -> void:
		last_hitter_side = hitter_side
		state = State.FLIGHT


class FakePlayer:
	extends CourtPlayer
	var last_reset := Vector3.INF

	func reset_to(pos: Vector3) -> void:
		last_reset = pos


var _fails := 0
var _checks := 0
var _mm: MatchManager
var _drone: FakeDrone
var _players: Array[CourtPlayer] = []
var _events: Array[String] = []


signal finished(ok: bool)


func run() -> void:
	_drone = FakeDrone.new()
	for i in 2:
		var p := FakePlayer.new()
		p.side = 1 if i == 0 else -1
		p.player_index = i
		p.drone = _drone
		_players.append(p)
	_mm = MatchManager.new()
	_mm.instant = true
	add_child(_mm)
	_mm.setup(_drone, _players)

	Events.point_scored.connect(func(w: int, r: String, _p: Vector3) -> void: _events.append("point:%d:%s" % [w, r]))
	Events.game_ended.connect(func(w: int) -> void: _events.append("game:%d" % w))
	Events.match_ended.connect(func(w: int) -> void: _events.append("match:%d" % w))

	_test_basic_rules()
	_test_rally_speed()
	_test_win_by_two_and_cap()
	_test_best_of_three()
	_test_stop_cancels()
	_test_attract_rules()
	_test_line_calls()
	_test_celebrations()
	_test_pit_stops()

	for p in _players:
		p.free()
	_drone.free()
	print("")
	if _fails == 0:
		print("MATCH SELFTEST: PASS (%d checks)" % _checks)
	else:
		print("MATCH SELFTEST: FAIL (%d of %d checks failed)" % [_fails, _checks])
	finished.emit(_fails == 0)


# ----------------------------------------------------------------- helpers

func _check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("  FAIL: ", what)


func _new_match(points := 11, games_to_win := 1, mode: GameConfig.Mode = GameConfig.Mode.VS_AI) -> void:
	GameConfig.mode = mode
	GameConfig.points_to_win = points
	GameConfig.win_by = 2
	GameConfig.points_cap = 15
	GameConfig.games_to_win = games_to_win
	_events.clear()
	_drone.serve_calls.clear()
	_mm.start_match()


## The current server serves (strike + drone_hit), then optionally the receiver returns.
func _serve(returns := 0) -> void:
	var s := _mm.server_side
	_drone.strike({}, s)
	Events.drone_hit.emit(s, 0 if s > 0 else 1, {"speed": 10.0, "kind": "serve"})
	var hitter := -s
	for i in returns:
		_drone.strike({}, hitter)
		Events.drone_hit.emit(hitter, 0 if hitter > 0 else 1, {"speed": 12.0, "kind": "drive"})
		hitter = -hitter


## Give [param side] a point with a clean rally: drone goes down in bounds on the other half.
func _point_to(side: int) -> void:
	_serve(1)
	_drone.went_down.emit(Vector3(0, 0.4, -side * 3.0), -side, true)


func _score() -> String:
	return "%d-%d g%d-%d" % [_mm.score[1], _mm.score[-1], _mm.games[1], _mm.games[-1]]


# ----------------------------------------------------------------- tests

func _test_basic_rules() -> void:
	print("basic rules")
	_new_match()
	_check(_mm.phase == MatchManager.Phase.SERVE, "serve phase after start")
	_check(_mm.server_side == 1, "P1 serves first")
	_check(_drone.serve_calls == [1], "drone.go_to_serve(1) called")
	var p1 := _players[0] as FakePlayer
	_check(p1.is_serving and not _players[1].is_serving, "only server is_serving")
	_check(p1.last_reset == Court.home_position(1, true), "server reset to serving home")
	_check(p1.can_swing and _players[1].can_swing, "swings enabled at serve")

	# serve, return, drone goes down in bounds on side -1 → point to +1 (DOWN)
	_serve(1)
	_check(_mm.phase == MatchManager.Phase.RALLY, "rally after serve")
	_check(not p1.is_serving, "is_serving cleared after serve")
	_drone.went_down.emit(Vector3(1, 0.4, -3), -1, true)
	_check(_score() == "1-0 g0-0", "DOWN on side -1 → +1 scores (got %s)" % _score())
	_check(_events.back() == "point:1:DOWN", "reason DOWN")
	_check(_mm.server_side == 1, "winner serves next")
	_check(_drone.serve_calls.back() == 1, "next serve by +1")

	# +1 serves, -1 returns, +1 hits out → point to -1 (OUT)
	_serve(2)
	_check(_drone.last_hitter_side == 1, "last hitter +1")
	_drone.went_down.emit(Vector3(5, 0.4, -8), 0, false)
	_check(_score() == "1-1 g0-0", "OUT by +1 → -1 scores (got %s)" % _score())
	_check(_events.back() == "point:-1:OUT", "reason OUT")
	_check(_mm.server_side == -1, "server rotates to point winner -1")
	_check(_drone.serve_calls.back() == -1, "drone.go_to_serve(-1)")
	_check(_players[1].is_serving and not p1.is_serving, "-1 is_serving")

	# -1 serves into the net → point to +1 (NET)
	_serve(0)
	_drone.hit_net.emit(Vector3(0, 1.0, 0))
	_check(_score() == "2-1 g0-0", "NET by -1 → +1 scores (got %s)" % _score())
	_check(_events.back() == "point:1:NET", "reason NET")

	# +1 serves, -1 returns into the net → +1
	_serve(1)
	_drone.hit_net.emit(Vector3(0, 1.0, 0))
	_check(_score() == "3-1 g0-0", "NET by -1 on return (got %s)" % _score())

	# drone down in bounds on hitter's own side (a short shot that never crossed) → other side
	_serve(0)
	_drone.went_down.emit(Vector3(0, 0.4, 2), 1, true)
	_check(_score() == "3-2 g0-0", "DOWN on side +1 → -1 scores (got %s)" % _score())

	# last_hitter_side == 0 → fault for the server
	var server := _mm.server_side
	_mm.phase = MatchManager.Phase.RALLY  # e.g. a drop without any strike registered
	_drone.last_hitter_side = 0
	_drone.went_down.emit(Vector3(5, 0.4, 5), 0, false)
	_check(_events.back() == "point:%d:FAULT" % -server, "no hitter → FAULT against server")

	# events between points are ignored
	var before := _score()
	_drone.went_down.emit(Vector3(0, 0.4, 2), 1, true)  # phase is SERVE again → fault
	_mm.phase = MatchManager.Phase.POINT
	_drone.went_down.emit(Vector3(0, 0.4, 2), 1, true)
	_drone.hit_net.emit(Vector3.ZERO)
	_check(_score() != before, "down during serve hover counts as fault")
	var after := _score()
	_drone.went_down.emit(Vector3(0, 0.4, 2), 1, true)
	_check(_score() == after, "events ignored outside SERVE/RALLY")
	_mm.stop_match()


func _test_rally_speed() -> void:
	print("rally speed")
	_new_match()
	var mults: Array[float] = []
	var hits: Array[int] = []
	var cb := func(h: int, m: float) -> void:
		hits.append(h)
		mults.append(m)
	Events.rally_changed.connect(cb)
	_serve(0)
	_check(is_equal_approx(_drone.speed_multiplier, 1.0), "serve does not speed up")
	_serve_more(1)
	_check(is_equal_approx(_drone.speed_multiplier, 1.04), "first return +4%% (%f)" % _drone.speed_multiplier)
	_serve_more(30)
	_check(is_equal_approx(_drone.speed_multiplier, Court.RALLY_SPEED_CAP), "speed capped")
	_check(hits.back() == 32 and is_equal_approx(mults.back(), Court.RALLY_SPEED_CAP), "rally_changed emitted")
	_drone.went_down.emit(Vector3(0, 0.4, 3), 1, true)
	_check(is_equal_approx(_drone.speed_multiplier, 1.0), "speed reset at next serve")
	_check(hits.back() == 0, "rally reset at next serve")
	Events.rally_changed.disconnect(cb)
	_mm.stop_match()


func _serve_more(n: int) -> void:
	var hitter := -_drone.last_hitter_side
	for i in n:
		_drone.strike({}, hitter)
		Events.drone_hit.emit(hitter, 0, {})
		hitter = -hitter


func _test_win_by_two_and_cap() -> void:
	print("win by 2 / cap")
	_new_match(11, 1)
	for i in 10:
		_point_to(1)
		_point_to(-1)
	_check(_score() == "10-10 g0-0", "10-10 (got %s)" % _score())
	_check(_mm.is_game_point(1) == false, "10-10 not game point")
	_point_to(1)
	_check(_score() == "11-10 g0-0", "11-10 no win yet (got %s)" % _score())
	_check(_mm.is_game_point(1) and _mm.is_match_point(1), "11-10 is match point")
	_point_to(-1)
	_point_to(-1)
	_check(_score() == "11-12 g0-0", "11-12 no win yet (got %s)" % _score())
	_point_to(1); _point_to(-1); _point_to(1)
	_check(_score() == "13-13 g0-0", "13-13 (got %s)" % _score())
	_point_to(1)
	_check(_score() == "14-13 g0-0", "14-13 (got %s)" % _score())
	_point_to(-1)
	_check(_score() == "14-14 g0-0", "14-14 (got %s)" % _score())
	_check(_mm.is_game_point(-1), "14-14 next point wins (cap)")
	_point_to(-1)
	_check(_score() == "14-15 g0-1", "cap 15 wins by 1 (got %s)" % _score())
	_check(_events.has("game:-1") and _events.back() == "match:-1", "match ended for -1")
	_check(_mm.phase == MatchManager.Phase.ENDED, "phase ENDED")
	var n := _events.size()
	_drone.went_down.emit(Vector3(0, 0.4, 3), 1, true)
	_check(_events.size() == n, "no scoring after match end")

	_new_match(11, 1)
	for i in 11:
		_point_to(1)
	_check(_score() == "11-0 g1-0" and _events.back() == "match:1", "11-0 wins (got %s)" % _score())


func _test_best_of_three() -> void:
	print("best of 3")
	_new_match(5, 2)
	for i in 5:
		_point_to(1)
	_check(_events.has("game:1") and not _events.has("match:1"), "game 1 to +1, match continues")
	_check(_score() == "0-0 g1-0", "points reset for game 2 (got %s)" % _score())
	_check(_mm.game_number == 2, "game number 2")
	_check(_mm.server_side == 1 and _mm.phase == MatchManager.Phase.SERVE, "game winner serves game 2")
	for i in 5:
		_point_to(-1)
	_check(_score() == "0-0 g1-1", "1-1 in games (got %s)" % _score())
	_check(_mm.server_side == -1, "-1 serves game 3")
	for i in 4:
		_point_to(-1)
	_check(_mm.is_match_point(-1), "4-0 in decider is match point")
	_point_to(1)
	_point_to(-1)
	_check(_events.back() == "match:-1", "match to -1 (2-1)")
	_check(_score() == "1-5 g1-2", "final score kept (got %s)" % _score())


func _test_stop_cancels() -> void:
	print("stop/restart")
	_mm.instant = false
	_mm.point_pause = 0.05
	_mm.first_serve_delay = 0.0
	_new_match()
	_check(_mm.phase == MatchManager.Phase.SERVE, "instant first serve still SERVE")
	_point_to(1)
	_check(_mm.phase == MatchManager.Phase.POINT, "waiting between points")
	_mm.stop_match()
	_check(_mm.phase == MatchManager.Phase.IDLE, "stopped")
	_check(_drone.park_calls > 0, "drone parked on stop")
	_mm.instant = true


func _test_attract_rules() -> void:
	print("attract")
	_new_match(11, 2, GameConfig.Mode.ATTRACT)
	_check(_mm.points_to_win == 7 and _mm.games_to_win == 1, "attract plays short single games")
	_check(GameConfig.points_to_win == 11, "attract does not overwrite GameConfig")
	_mm.stop_match()


func _test_line_calls() -> void:
	print("line calls")
	_check(is_equal_approx(MatchManager.boundary_margin(Vector3(2.9, 0, -3)), 0.1), "margin inside side line")
	_check(is_equal_approx(MatchManager.boundary_margin(Vector3(0, 0, 6.6)), -0.1), "margin behind baseline")
	_check(is_equal_approx(MatchManager.boundary_margin(Vector3(3.3, 0, -6.9)), -0.5), "margin beyond corner")
	var calls: Array = []
	var cb := func(p: Vector3, m: float, is_in: bool) -> void: calls.append([p, m, is_in])
	Events.line_call.connect(cb)
	_new_match()
	_serve(1)  # +1 serves, -1 returns → last hitter -1, aiming at side +1
	_drone.went_down.emit(Vector3(3.07, 0.4, 3.0), 0, false)
	_check(calls.size() == 1, "close OUT → one line call")
	if calls.size() == 1:
		_check(not calls[0][2] and absf(calls[0][1] - 0.07) < 0.001, "OUT · 7 cm (got %s)" % str(calls[0]))
		_check(is_equal_approx(calls[0][0].y, 0.0), "call position on the ground")
	_check(_events.back() == "point:1:OUT", "close OUT still scores OUT")
	_serve(1)
	_drone.went_down.emit(Vector3(-1.0, 0.4, -6.47), -1, true)
	_check(calls.size() == 2 and calls[1][2] and absf(calls[1][1] - 0.03) < 0.001, "IN · 3 cm on the baseline")
	_serve(1)
	_drone.went_down.emit(Vector3(0.5, 0.4, -3.0), -1, true)
	_drone.hit_net.emit(Vector3.ZERO)
	_check(calls.size() == 2, "no line call far from the lines / on the net")
	_serve(0)
	_drone.hit_net.emit(Vector3(0, 1.0, 0))
	_check(calls.size() == 2, "no line call for NET")
	Events.line_call.disconnect(cb)
	_mm.stop_match()


func _test_celebrations() -> void:
	print("celebrations")
	_new_match()
	_drone.celebrations.clear()
	_point_to(1)
	_check(_drone.celebrations.is_empty(), "short rally: no celebration")
	_serve(7)  # 8 hits
	_check(_mm.rally_hits == 8, "rally of 8 (got %d)" % _mm.rally_hits)
	var winner := -_drone.last_hitter_side
	_drone.went_down.emit(Vector3(0, 0.4, 3.0 * _drone.last_hitter_side), _drone.last_hitter_side, true)
	_check(_drone.celebrations == [winner], "long rally celebrates the winner (%s)" % str(_drone.celebrations))
	_check(_mm.longest_rally == 8, "longest rally tracked")
	_drone.celebrations.clear()
	var s := _mm.server_side
	_drone.strike({}, s)
	Events.drone_hit.emit(s, 0, {"kind": "serve"})
	_drone.strike({}, -s)
	Events.drone_hit.emit(-s, 0, {"kind": "smash"})
	_drone.went_down.emit(Vector3(0, 0.4, 2.0 * s), s, true)
	_check(_drone.celebrations == [-s], "smash winner celebrates (%s)" % str(_drone.celebrations))
	_mm.stop_match()


func _test_pit_stops() -> void:
	print("pit stops")
	_new_match()
	_drone.swap_calls = 0
	_drone.battery = 0.6
	_point_to(1)
	_check(_drone.swap_calls == 0, "no swap with a healthy battery")
	_drone.battery = 0.15
	var serves := _drone.serve_calls.size()
	_point_to(1)
	_check(_drone.swap_calls == 1 and _mm.pit_stops == 1, "swap when needs_battery_swap()")
	_check(_drone.serve_calls.size() == serves + 1 and _mm.phase == MatchManager.Phase.SERVE, "serve follows the pit stop")
	_check(is_equal_approx(_drone.battery, 1.0), "battery full after swap")
	# game break: swap below 50 %
	_new_match(3, 2)
	_drone.swap_calls = 0
	_point_to(1)
	_point_to(1)
	_drone.battery = 0.45
	_point_to(1)
	_check(_events.has("game:1"), "game 1 over")
	_check(_drone.swap_calls == 1, "swap at the game break when < 50 %")
	_check(_mm.phase == MatchManager.Phase.SERVE, "game 2 serve after the swap")
	_mm.stop_match()
