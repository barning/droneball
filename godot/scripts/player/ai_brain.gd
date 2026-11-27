class_name AIBrain
extends PlayerBrain
## Computer opponent (difficulty 0 Easy / 1 Medium / 2 Hard). Works for either side.
##
## Reads only the Drone's public plan: state, last_hitter_side, predict_position(t),
## time_to_down(), predicted_down_point(). When a new flight heads to its side it waits a
## human-like reaction delay, scans the planned path for a comfortable contact point inside
## reach, runs there (with a position error), winds up early enough and releases so contact
## lands near the sweet spot (with timing jitter). Between shots it recovers to a base
## position; on its own serve it walks up to the hovering drone and serves after a beat.

const REACTION: Array[float] = [0.45, 0.28, 0.15]
const POS_ERROR: Array[float] = [0.3, 0.16, 0.06]
const TIMING_JITTER: Array[float] = [0.075, 0.045, 0.02]
const SPEED_FACTOR: Array[float] = [0.8, 0.92, 1.0]
const LEAVE_OUT_PROB: Array[float] = [0.0, 0.7, 0.92]
const AGGRESSION: Array[float] = [0.15, 0.5, 0.85]
const BASE_CHARGE: Array[Vector2] = [Vector2(0.35, 0.7), Vector2(0.5, 0.9), Vector2(0.65, 1.0)]

const PLAN_STEP := 1.0 / 60.0
const PLAN_HORIZON := 4.0
const MIN_CONTACT_Y := 0.75
const MAX_CONTACT_Y := 2.55
const PREF_CONTACT_Y := 1.25
const RELEASE_LEAD := 0.06   ## release this long before the planned contact

var difficulty: int
var rng := RandomNumberGenerator.new()

var _me: CourtPlayer
var _dr: Drone
var _now := 0.0

# outputs
var _move := Vector2.ZERO
var _hold := false
var _button := "hit"
var _aim := Vector2.ZERO
var _dash := false
var _move_target := Vector3.ZERO
var _move_scale := 1.0

# flight tracking / receive plan
var _seen_state := -1
var _seen_hitter := 0
var _react_at := INF
var _plan_valid := false
var _leaving := false
var _leave_spot := Vector3.ZERO
var _contact_at := 0.0
var _release_at := 0.0
var _hold_from := 0.0
var _plan_charge := 0.6
var _plan_err := Vector3.ZERO
var _next_check := 0.0
var _replans := 0
var _next_plan_at := 0.0

# serve
var _serve_ready_at := -1.0
var _serve_release_at := -1.0
var _serve_charge := 0.7


func _init(p_difficulty: int = 1) -> void:
	difficulty = clampi(p_difficulty, 0, 2)
	rng.randomize()


func setup(p_player: Node3D, p_drone: Node3D) -> void:
	super.setup(p_player, p_drone)
	_me = p_player as CourtPlayer
	_dr = p_drone as Drone
	if _me != null:
		_move_target = _me.global_position if _me.is_inside_tree() else _me.position


## Called by CourtPlayer.reset_to(): forget the current plan.
func on_reset() -> void:
	_clear_plan()
	_serve_ready_at = -1.0
	_serve_release_at = -1.0
	_seen_state = -1
	if _me != null and _me.is_inside_tree():
		_move_target = _me.global_position


func update(delta: float) -> void:
	_now += delta
	_dash = false
	if _me == null or _dr == null or not is_instance_valid(_dr):
		_hold = false
		_move = Vector2.ZERO
		return
	_track_flight()
	_move_scale = SPEED_FACTOR[difficulty]
	var st := _dr.state
	if st == Drone.State.SERVE_HOVER and _me.is_serving:
		_do_serve()
	elif st == Drone.State.FLIGHT and _dr.last_hitter_side == -_me.side:
		_serve_ready_at = -1.0
		_do_receive()
	else:
		_serve_ready_at = -1.0
		_hold = false
		_do_recover()
	_steer()


func get_move() -> Vector2:
	return _move


func get_aim() -> Vector2:
	return _aim


func is_swing_held() -> bool:
	return _hold


func get_swing_button() -> String:
	return _button


func wants_dash() -> bool:
	return _dash


# --- flight tracking ----------------------------------------------------------

func _track_flight() -> void:
	var st := int(_dr.state)
	var hitter := _dr.last_hitter_side
	if st == Drone.State.FLIGHT and (_seen_state != Drone.State.FLIGHT or hitter != _seen_hitter):
		_clear_plan()
		if hitter == -_me.side:
			_react_at = _now + REACTION[difficulty] * rng.randf_range(0.9, 1.3)
	_seen_state = st
	_seen_hitter = hitter


func _clear_plan() -> void:
	_plan_valid = false
	_leaving = false
	_hold = false
	_react_at = INF
	_replans = 0
	_next_plan_at = 0.0


# --- receiving ----------------------------------------------------------------

func _do_receive() -> void:
	if _now < _react_at:
		_hold = false   # still reading the shot: keep drifting to the previous target
		return
	if not _plan_valid and not _leaving and _now >= _next_plan_at:
		_next_plan_at = _now + 0.15
		_make_plan()
	if _leaving:
		_hold = false
		_move_target = _leave_spot
		_move_scale *= 0.6
		return
	if not _plan_valid:
		_hold = false
		_move_target = _base_position()
		return

	var t_rem := _contact_at - _now
	if t_rem > 0.0:
		var cp := _dr.predict_position(t_rem)
		_move_target = _clamp_stand(_stand_point(cp, t_rem) + _plan_err)
		# Still reachable? If not (and not yet winding up), look for a better point.
		if _now >= _next_check and _now < _hold_from:
			_next_check = _now + 0.2
			if _travel_time(_move_target) > t_rem + 0.12 and _replans < 3:
				_replans += 1
				_make_plan()
				return
		var dist := _hdist(_me.global_position, _move_target)
		if difficulty > 0 and dist > 1.3 and dist / maxf(t_rem, 0.05) > CourtPlayer.MAX_SPEED * 0.8:
			_dash = true
	_hold = _now >= _hold_from and _now < _release_at
	# Whiffed or too late, and the drone is still coming down on our side: try again.
	if _now > _contact_at + 0.3 and _me.swing_state != CourtPlayer.SwingState.SWING and _replans < 3:
		_replans += 1
		_make_plan()


func _make_plan() -> void:
	_plan_valid = false
	var side := _me.side
	var ttd := _dr.time_to_down()
	var horizon := PLAN_HORIZON if is_inf(ttd) else minf(ttd, PLAN_HORIZON)
	var down := _dr.predicted_down_point()

	# Deliberately leave balls that are clearly going out (read early, drone still high).
	if _replans == 0 and Court.side_of(down) == side and not Court.in_bounds(down, 0.3) \
			and _dr.global_position.y > 1.3 and rng.randf() < LEAVE_OUT_PROB[difficulty]:
		_leaving = true
		var gp := _me.global_position
		var away := Vector3(gp.x - down.x, 0.0, 0.0)
		_leave_spot = _clamp_stand(gp + (away.normalized() * 0.6 if away.length() > 0.01 else Vector3.ZERO))
		return

	var aggression := AGGRESSION[difficulty]
	var best_score := -INF
	var best_t := -1.0
	var best_pos := Vector3.ZERO
	var best_slack := 0.0
	var fallback_t := -1.0
	var fallback_def := INF
	var fallback_pos := Vector3.ZERO
	var t := 0.0
	while t <= horizon:
		var p := _dr.predict_position(t)
		t += PLAN_STEP
		if Court.side_of(p) != side or absf(p.z) < Court.PLAYER_NET_GAP + 0.35:
			continue
		if p.y < MIN_CONTACT_Y or p.y > MAX_CONTACT_Y:
			continue
		var stand := _clamp_stand(_stand_point(p, t))
		var tt := _travel_time(stand)
		var slack := t - tt - 0.05
		if slack < 0.0:
			if -slack < fallback_def:
				fallback_def = -slack
				fallback_t = t
				fallback_pos = p
			continue
		var score := -absf(p.y - PREF_CONTACT_Y) * 2.2 + minf(slack, 0.7) * 1.5 - tt * 0.3
		if p.y > Court.SMASH_MIN_HEIGHT + 0.05 and absf(stand.z) < 3.3:
			score += aggression * 2.2
		if score > best_score:
			best_score = score
			best_t = t
			best_pos = p
			best_slack = slack
	var desperate := false
	if best_t < 0.0:
		if fallback_t < 0.0:
			return   # nothing reachable on our side (e.g. it will hit the net)
		best_t = fallback_t
		best_pos = fallback_pos
		best_slack = -fallback_def
		desperate = true

	var stand_pos := _clamp_stand(_stand_point(best_pos, best_t))
	_choose_shot(best_pos, stand_pos, best_slack, desperate)

	_contact_at = _now + best_t
	var jitter := clampf(rng.randfn(0.0, TIMING_JITTER[difficulty]), -2.5 * TIMING_JITTER[difficulty],
			2.5 * TIMING_JITTER[difficulty])
	_release_at = maxf(_now + 0.05, _contact_at - RELEASE_LEAD + jitter)
	_hold_from = _release_at - maxf(_plan_charge * CourtPlayer.CHARGE_TIME, 0.04)
	var err := POS_ERROR[difficulty]
	if difficulty == 0 and rng.randf() < 0.12:
		err *= 2.5   # the occasional bad read
	_plan_err = Vector3(rng.randfn(0.0, err), 0.0, rng.randfn(0.0, err))
	_next_check = _now + 0.2
	_plan_valid = true


func _choose_shot(contact: Vector3, stand: Vector3, slack: float, desperate: bool) -> void:
	var side := _me.side
	var aggression := AGGRESSION[difficulty]
	var opp := Vector3(0.0, 0.0, -side * (Court.HALF_LENGTH - 2.0))
	if _me.opponent != null and is_instance_valid(_me.opponent):
		opp = _me.opponent.global_position
	var opp_depth := absf(opp.z)

	# Sideways: away from the opponent (world x). Easy aims more randomly.
	var ax: float
	if difficulty == 0:
		ax = rng.randf_range(-0.6, 0.6)
	elif absf(opp.x) > 0.4:
		ax = -signf(opp.x) * rng.randf_range(0.45, 0.95)
	else:
		ax = (1.0 if rng.randf() < 0.5 else -1.0) * rng.randf_range(0.4, 0.85)
	# Depth: deep if they are up at the net, sometimes short if they hang back.
	var ay := rng.randf_range(0.5, 1.0)
	if opp_depth > Court.HALF_LENGTH - 1.2 and rng.randf() < aggression * 0.6:
		ay = rng.randf_range(-0.6, 0.1)
	elif opp_depth < 3.0:
		ay = rng.randf_range(0.8, 1.0)

	var cr := BASE_CHARGE[difficulty]
	_button = "hit"
	_plan_charge = rng.randf_range(cr.x, cr.y)

	var out_of_position := desperate or slack < 0.12 or contact.y < 0.85 \
			or absf(stand.z) > Court.HALF_LENGTH + 0.6
	var near_net := absf(stand.z) < 3.4
	if contact.y > Court.SMASH_MIN_HEIGHT + 0.05 and near_net and rng.randf() < 0.35 + aggression * 0.6:
		_plan_charge = 1.0                       # smash
		ay = rng.randf_range(0.2, 0.8)
	elif out_of_position and rng.randf() < 0.75:
		_button = "lob"                          # buy time
		_plan_charge = rng.randf_range(0.45, 0.8)
		ay = rng.randf_range(0.7, 1.0)
	elif opp_depth < 2.6 and rng.randf() < 0.25 + aggression * 0.3:
		_button = "lob"                          # over the net-rusher
		_plan_charge = rng.randf_range(0.6, 0.9)
		ay = 1.0
	elif absf(stand.z) < 2.8 and opp_depth > Court.HALF_LENGTH - 1.5 and rng.randf() < aggression * 0.35:
		_plan_charge = rng.randf_range(0.06, 0.15)   # drop shot
		ay = -1.0
	_aim = Vector2(ax, ay).limit_length(1.0)


# --- serving ------------------------------------------------------------------

func _do_serve() -> void:
	var dp := _dr.global_position
	var stand := _clamp_stand(Vector3(dp.x, 0.0, dp.z) + Vector3(0.0, 0.0, float(_me.side)) * CourtPlayer.SWEET_SPOT_DIST)
	_move_target = stand
	_move_scale *= 0.65
	if _serve_ready_at < 0.0:
		_serve_ready_at = _now + rng.randf_range(0.6, 1.3) + (0.4 if difficulty == 0 else 0.0)
		_serve_release_at = -1.0
		_serve_charge = rng.randf_range(0.55, 0.85)
		_button = "hit"
		_aim = Vector2(rng.randf_range(-0.7, 0.7), rng.randf_range(0.6, 1.0))
	if _hold:
		if _now >= _serve_release_at:
			_hold = false
			_serve_ready_at = _now + 0.9   # retry if that one whiffed
		return
	var close := _hdist(_me.global_position, stand) < 0.18 and _me.velocity.length() < 0.9
	if _now >= _serve_ready_at and close and _me.swing_state == CourtPlayer.SwingState.IDLE:
		_hold = true
		_serve_release_at = _now + _serve_charge * CourtPlayer.CHARGE_TIME


# --- recovering ---------------------------------------------------------------

func _do_recover() -> void:
	_move_target = _base_position()
	var st := _dr.state
	if st != Drone.State.FLIGHT:
		_move_scale *= 0.45   # dead ball / between points: walk


func _base_position() -> Vector3:
	var side := _me.side
	var st := _dr.state
	if st == Drone.State.SERVE_HOVER or st == Drone.State.TO_SERVE:
		# Receiving: stand in the receive position, shaded toward the serve.
		var sx := clampf(_dr.global_position.x * 0.3, -1.0, 1.0)
		return Vector3(sx, 0.0, side * (Court.HALF_LENGTH - 2.0))
	var bx := 0.0
	var bz := Court.HALF_LENGTH - 2.2
	if st == Drone.State.FLIGHT and _dr.last_hitter_side == side and difficulty > 0:
		var down := _dr.predicted_down_point()
		bx = clampf(down.x * 0.3, -1.2, 1.2)
		if difficulty == 2 and _dr.speed_multiplier > 1.25:
			bz += 0.4   # faster rallies: give yourself time
	return Vector3(bx, 0.0, side * bz)


# --- helpers ------------------------------------------------------------------

## Where to stand so the drone (at p, t seconds from now) is SWEET_SPOT_DIST in front of us.
func _stand_point(p: Vector3, t: float) -> Vector3:
	var v := (_dr.predict_position(t + 0.05) - p) / 0.05
	var vh := Vector3(v.x, 0.0, v.z)
	var away := Vector3(0.0, 0.0, float(_me.side))
	if vh.length() > 0.5:
		away = (vh.normalized() * 0.65 + away * 0.35).normalized()
	return Vector3(p.x, 0.0, p.z) + away * CourtPlayer.SWEET_SPOT_DIST


func _clamp_stand(p: Vector3) -> Vector3:
	var s := float(_me.side)
	var sz := clampf(p.z * s, Court.PLAYER_NET_GAP, Court.PLAYER_BOUNDS_Z)
	return Vector3(clampf(p.x, -Court.PLAYER_BOUNDS_X, Court.PLAYER_BOUNDS_X), 0.0, sz * s)


func _travel_time(target: Vector3) -> float:
	var d := _hdist(_me.global_position, target)
	var vmax := CourtPlayer.MAX_SPEED * SPEED_FACTOR[difficulty]
	# accelerate-from-current-speed approximation + a little human start-up time
	return d / vmax + vmax / (2.0 * CourtPlayer.ACCEL) * clampf(d / 1.5, 0.0, 1.0) + 0.05


func _hdist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _steer() -> void:
	var gp := _me.global_position
	var d := Vector3(_move_target.x - gp.x, 0.0, _move_target.z - gp.z)
	var dist := d.length()
	if dist < 0.05:
		_move = Vector2.ZERO
		return
	var vmax := CourtPlayer.MAX_SPEED
	var want := minf(sqrt(2.0 * 22.0 * dist), dist * 7.0) / vmax
	want = minf(want, _move_scale)
	_move = Vector2(d.x, d.z) / dist * want
