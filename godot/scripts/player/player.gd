class_name CourtPlayer
extends CharacterBody3D
## An athlete with a smart paddle.
##
## PUBLIC API (do not break):
##   var side: int               (+1 near / -1 far) — set before add_child
##   var player_index: int       (0 = P1, 1 = P2)
##   var drone: Drone            — set before add_child
##   var opponent: CourtPlayer   — set by main after both exist
##   var can_move: bool          — MatchManager toggles
##   var can_swing: bool         — MatchManager toggles (false between points)
##   var is_serving: bool        — MatchManager sets for the server during SERVE
##   func set_brain(brain: PlayerBrain) -> void
##   func reset_to(pos: Vector3) -> void      — teleport, zero velocity, face the net, cancel swing
##   func get_sweet_spot() -> Vector3         — world point where contact is perfect
##   func can_reach_drone() -> bool
##
## Hitting rules the player enforces itself:
##   drone.is_hittable(), drone.last_hitter_side != side,
##   and Court.side_of(drone pos) == side (no reaching over the net),
##   unless serving (drone in SERVE_HOVER on own side, is_serving).
##   On contact: shot := ShotCalc.compute({...}); drone.strike(shot, side);
##               Events.drone_hit.emit(side, player_index, shot)
##   Every swing: Events.player_swung.emit(side, player_index, made_contact)
##
## Extra read-only state (for camera/UI/AI): swing_state, charge, last_shot,
##   last_contact_quality, can_hit_drone() (reach + rules), get_facing() (unit ground vector).
##
## Pressure: the contact quality handed to ShotCalc is the raw timing quality reduced by
## _contact_pressure() (incoming pace, rally speed, running/dashing, stretching), so fast
## rallies and scrambles produce errors. Feedback on contact: brain.on_contact(shot) (rumble),
## a short visual hit-stop of the swing pose and a paddle flare (never Engine.time_scale).
##
## Swing model: hold = wind-up (charge 0→1 over CHARGE_TIME). Release = swing with a
## SWING_WINDOW contact window. Inside the window the smart paddle makes contact at the
## best moment it can see: as soon as the drone is in reach and the timing quality has
## stopped improving (or is already near-perfect, or the window is about to close).

const MAX_SPEED := 5.0
const ACCEL := 25.0
const DECEL := 38.0
const DASH_BURST := 4.0
const DASH_TIME := 0.2
const DASH_COOLDOWN := 1.2
const GRAVITY := 20.0
const CHARGE_TIME := 0.6
const SWING_WINDOW := 0.22
const RECOVERY_TIME := 0.2
const SWING_ANIM_TIME := 0.42
const WINDUP_SLOWDOWN := 0.6     ## speed factor at full charge
const SWING_MOVE_FACTOR := 0.8   ## speed factor during the contact window
const TURN_RATE := 11.0
const SWEET_SPOT_DIST := 0.8
const OVERHEAD_HEIGHT := 1.95
const OVERHEAD_SWEET_HEIGHT := 2.3   ## sweet spot of the overhead (smash) swing
const ASSIST_SPEED := 1.1        ## max auto-step speed toward the ideal contact spot
const ASSIST_RANGE := 2.1
## Pressure: timing tolerance shrinks with incoming pace, rally speed, running/lunging at
## contact and stretching for the drone. quality = raw_quality * (1 - PRESSURE_Q_LOSS * pressure).
const PRESSURE_Q_LOSS := 0.6
const PRESSURE_MAX := 1.2
const HITSTOP_TIME := 0.06       ## visual only: the swing pose freezes this long on contact

enum SwingState { IDLE, WINDUP, SWING, RECOVER }

var side: int = 1
var player_index: int = 0
var drone: Drone
var opponent: CourtPlayer
var can_move: bool = true
var can_swing: bool = true
var is_serving: bool = false
var brain: PlayerBrain

var swing_state: SwingState = SwingState.IDLE
var charge: float = 0.0
var last_shot: Dictionary = {}
var last_contact_quality: float = 0.0
var last_contact_pressure: float = 0.0   ## 0..PRESSURE_MAX, see _contact_pressure()

var _swing_button := "hit"
var _swing_t := 0.0
var _swing_charge := 0.0
var _swing_aim := Vector2.ZERO
var _swing_margin := ShotCalc.IN_MARGIN
var _contacted := false
var _prev_q := -1.0
var _was_reach := false
var _recover_t := 0.0
var _anim_t := -1.0
var _overhead := false
var _dash_t := 0.0
var _dash_cd := 0.0
var _yaw := 0.0
var _since_dash := 10.0
var _hitstop := 0.0
var _model: PlayerModel
var _whoosh: AudioStreamPlayer3D


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	floor_snap_length = 0.1
	if get_node_or_null("CollisionShape3D") == null:
		var cs := CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		var cap := CapsuleShape3D.new()
		cap.radius = 0.3
		cap.height = 1.8
		cs.shape = cap
		cs.position = Vector3(0, 0.9, 0)
		add_child(cs)
	_model = PlayerModel.new()
	_model.name = "Model"
	add_child(_model)
	_model.build(Court.side_color(side), side)
	_whoosh = AudioStreamPlayer3D.new()
	_whoosh.name = "Whoosh"
	_whoosh.stream = PlayerSfx.whoosh()
	_whoosh.unit_size = 6.0
	_whoosh.volume_db = -4.0
	_whoosh.position = Vector3(0, 1.2, 0)
	add_child(_whoosh)
	_yaw = _yaw_of(Court.forward_of(side))
	_model.rotation.y = _yaw


func set_brain(p_brain: PlayerBrain) -> void:
	brain = p_brain
	if brain:
		brain.setup(self, drone)


func reset_to(pos: Vector3) -> void:
	if is_inside_tree():
		global_position = pos
	else:
		position = pos
	velocity = Vector3.ZERO
	_cancel_swing()
	_recover_t = 0.0
	_dash_t = 0.0
	_yaw = _yaw_of(Court.forward_of(side))
	if _model:
		_model.rotation.y = _yaw
	if brain and brain.has_method("on_reset"):
		brain.call("on_reset")


## (Overhead swings — wound up with the drone above OVERHEAD_HEIGHT — meet it higher.)
func get_sweet_spot() -> Vector3:
	var gp := global_position
	var h := Court.SWEET_SPOT_HEIGHT
	if _overhead and (swing_state == SwingState.WINDUP or swing_state == SwingState.SWING):
		h = OVERHEAD_SWEET_HEIGHT
	return Vector3(gp.x, 0.0, gp.z) + get_facing() * SWEET_SPOT_DIST + Vector3.UP * h


func get_facing() -> Vector3:
	return Vector3(-sin(_yaw), 0.0, -cos(_yaw))


func can_reach_drone() -> bool:
	if not _drone_ok():
		return false
	var dp := drone.global_position
	var gp := global_position
	var h := Vector2(dp.x - gp.x, dp.z - gp.z).length()
	return h <= Court.REACH_RADIUS and dp.y >= Court.REACH_MIN_Y and dp.y <= Court.REACH_MAX_Y


## Reach + rules: true when a swing right now would make contact.
func can_hit_drone() -> bool:
	return _rules_allow() and can_reach_drone()


func _drone_ok() -> bool:
	return drone != null and is_instance_valid(drone) and drone.is_inside_tree()


func _rules_allow() -> bool:
	if not can_swing or not _drone_ok():
		return false
	if not drone.is_hittable():
		return false
	if drone.last_hitter_side == side:
		return false
	var dp := drone.global_position
	if Court.side_of(dp) != side:
		return false
	if drone.state == Drone.State.SERVE_HOVER:
		return is_serving
	return true


# --- frame update -----------------------------------------------------------

func _physics_process(delta: float) -> void:
	if brain:
		brain.update(delta)
	_update_swing(delta)
	_update_movement(delta)
	_update_facing(delta)
	_update_model(delta)


func _update_swing(dt: float) -> void:
	_hitstop = maxf(_hitstop - dt, 0.0)
	if _anim_t >= 0.0 and _hitstop <= 0.0:
		_anim_t += dt
		if _anim_t > SWING_ANIM_TIME:
			_anim_t = -1.0
	match swing_state:
		SwingState.IDLE:
			charge = move_toward(charge, 0.0, dt * 5.0)
			if can_swing and brain != null and brain.is_swing_held():
				swing_state = SwingState.WINDUP
				_swing_button = brain.get_swing_button()
				charge = 0.0
		SwingState.WINDUP:
			if not can_swing:
				_cancel_swing()
				return
			charge = minf(1.0, charge + dt / CHARGE_TIME)
			_overhead = _drone_ok() and drone.global_position.y > OVERHEAD_HEIGHT \
					and Court.side_of(drone.global_position) == side
			if brain == null or not brain.is_swing_held():
				_release()
		SwingState.SWING:
			_swing_t += dt
			if not _contacted:
				_try_contact(dt)
			if not _contacted and _swing_t >= SWING_WINDOW:
				Events.player_swung.emit(side, player_index, false)
				swing_state = SwingState.RECOVER
				_recover_t = RECOVERY_TIME
		SwingState.RECOVER:
			charge = move_toward(charge, 0.0, dt * 5.0)
			_recover_t -= dt
			if _recover_t <= 0.0:
				swing_state = SwingState.IDLE


func _release() -> void:
	swing_state = SwingState.SWING
	_swing_t = 0.0
	_contacted = false
	_prev_q = -1.0
	_was_reach = false
	_swing_charge = charge
	_swing_aim = brain.get_aim() if brain != null else Vector2.ZERO
	_swing_aim = _swing_aim.limit_length(1.0)
	_swing_margin = brain.get_aim_margin() if brain != null else ShotCalc.IN_MARGIN
	_anim_t = 0.0
	if _whoosh and _whoosh.is_inside_tree():
		_whoosh.pitch_scale = 0.85 + 0.45 * _swing_charge
		_whoosh.volume_db = -10.0 + 8.0 * _swing_charge
		_whoosh.play()


func _cancel_swing() -> void:
	swing_state = SwingState.IDLE
	charge = 0.0
	_swing_t = 0.0
	_contacted = false
	_anim_t = -1.0


func _try_contact(dt: float) -> void:
	var allowed := _rules_allow()
	var reach := allowed and can_reach_drone()
	if reach:
		var q := ShotCalc.timing_quality(drone.global_position, get_sweet_spot())
		var closing := _swing_t + dt >= SWING_WINDOW
		if q >= 0.9 or closing or (_prev_q >= 0.0 and q - _prev_q < 0.004):
			_make_contact(q)
			return
		_prev_q = q
	elif _was_reach and allowed:
		# Drone slipped out of reach between two frames: the paddle still clips it.
		_make_contact(maxf(_prev_q, 0.0))
		return
	_was_reach = reach


## How hard this contact is (0 = relaxed, ~1 = flat out). Incoming pace and rally speed
## matter most; running at full speed, lunging out of a dash or stretching to the edge of
## the reach add to it. A hovering serve is pressure free.
func _contact_pressure() -> float:
	if drone.state == Drone.State.SERVE_HOVER:
		return 0.0
	var dp := drone.global_position
	var gp := global_position
	var v_in := drone.velocity.length()
	var pace := clampf((v_in - 4.5) / 9.0, 0.0, 1.0)
	var rally := clampf((drone.speed_multiplier - 1.0) / (Court.RALLY_SPEED_CAP - 1.0), 0.0, 1.0)
	var run := pow(clampf(Vector2(velocity.x, velocity.z).length() / MAX_SPEED, 0.0, 1.0), 1.5)
	var lunge := clampf(1.0 - _since_dash / 0.45, 0.0, 1.0)
	var reach := Vector2(dp.x - gp.x, dp.z - gp.z).length()
	var stretch := clampf((reach - 1.05) / (Court.REACH_RADIUS - 1.05), 0.0, 1.0)
	var p := 0.45 * pace + 0.3 * rally + 0.35 * run + 0.3 * lunge + 0.3 * stretch
	return clampf(p, 0.0, PRESSURE_MAX)


func _make_contact(q_raw: float) -> void:
	var dp := drone.global_position
	var pressure := _contact_pressure()
	var q := clampf(q_raw * (1.0 - PRESSURE_Q_LOSS * pressure), 0.0, 1.0)
	last_contact_pressure = pressure
	var is_serve := is_serving and drone.state == Drone.State.SERVE_HOVER
	var shot_in := {
		"hitter_side": side,
		"hitter_pos": global_position,
		"drone_pos": dp,
		"aim": _swing_aim,
		"charge": _swing_charge,
		"button": _swing_button,
		"quality": q,
		"speed_multiplier": drone.speed_multiplier,
		"is_serve": is_serve,
		"margin": _swing_margin,
	}
	var shot: Dictionary = ShotCalc.compute(shot_in)
	_contacted = true
	last_shot = shot
	last_contact_quality = q
	shot["pressure"] = pressure
	drone.strike(shot, side)
	_hitstop = HITSTOP_TIME * (1.4 if shot.get("kind", "") == "smash" else 1.0)
	if _model:
		_model.contact_flash(clampf(0.5 + _swing_charge * 0.5, 0.0, 1.0))
	if brain:
		brain.on_contact(shot)
	Events.drone_hit.emit(side, player_index, shot)
	Events.player_swung.emit(side, player_index, true)
	swing_state = SwingState.RECOVER
	_recover_t = RECOVERY_TIME + maxf(0.0, SWING_WINDOW - _swing_t) * 0.5


func _update_movement(dt: float) -> void:
	var move := Vector2.ZERO
	if can_move and brain != null:
		move = brain.get_move().limit_length(1.0)
	var cap := MAX_SPEED
	if swing_state == SwingState.WINDUP:
		cap *= lerpf(1.0, WINDUP_SLOWDOWN, charge)
	elif swing_state == SwingState.SWING:
		cap *= SWING_MOVE_FACTOR
	var target := Vector3(move.x, 0.0, move.y) * cap
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	_dash_cd = maxf(0.0, _dash_cd - dt)

	if can_move and brain != null and brain.wants_dash() and _dash_cd <= 0.0:
		var dir := get_facing()
		if target.length() > 0.2:
			dir = target.normalized()
		elif hv.length() > 0.5:
			dir = hv.normalized()
		hv = (hv + dir * DASH_BURST).limit_length(MAX_SPEED + DASH_BURST)
		_dash_t = DASH_TIME
		_dash_cd = DASH_COOLDOWN
		_since_dash = 0.0
	_since_dash += dt

	if _dash_t > 0.0:
		_dash_t -= dt
		hv = hv.move_toward(hv.limit_length(cap), DECEL * 0.25 * dt)
	else:
		var rate := DECEL
		if target.length() > 0.05 and target.dot(hv) >= 0.0 and target.length() >= hv.length() - 0.01:
			rate = ACCEL
		elif target.length() > 0.05 and target.dot(hv) >= 0.0:
			rate = (ACCEL + DECEL) * 0.5
		hv = hv.move_toward(target, rate * dt)

	var vy := velocity.y
	if is_on_floor() or global_position.y <= 0.001:
		vy = 0.0
	else:
		vy -= GRAVITY * dt
	velocity = Vector3(hv.x, vy, hv.z)
	move_and_slide()

	# Optional assist: a tiny auto-step toward the ideal contact spot while swinging.
	if (swing_state == SwingState.SWING or (swing_state == SwingState.WINDUP and charge > 0.25)) \
			and _rules_allow():
		var dp := drone.global_position
		var gp := global_position
		var to := Vector3(dp.x - gp.x, 0.0, dp.z - gp.z)
		var dist := to.length()
		if dist < ASSIST_RANGE and dist > 0.05:
			var err := dist - SWEET_SPOT_DIST
			var step := clampf(err * 6.0, -ASSIST_SPEED, ASSIST_SPEED) * dt
			global_position += to / dist * step

	var p := global_position
	if p.y < 0.0:
		p.y = 0.0
		velocity.y = 0.0
	var zmin := Court.PLAYER_NET_GAP
	var zmax := Court.PLAYER_BOUNDS_Z
	var sz := float(side) * p.z
	if sz < zmin or sz > zmax:
		p.z = float(side) * clampf(sz, zmin, zmax)
		velocity.z = 0.0
	if absf(p.x) > Court.PLAYER_BOUNDS_X:
		p.x = clampf(p.x, -Court.PLAYER_BOUNDS_X, Court.PLAYER_BOUNDS_X)
		velocity.x = 0.0
	global_position = p


func _update_facing(dt: float) -> void:
	var want := Court.forward_of(side)
	if _drone_ok() and (drone.state == Drone.State.FLIGHT or drone.state == Drone.State.SERVE_HOVER):
		var dp := drone.global_position
		if Court.side_of(dp) == side:
			var d := Vector3(dp.x - global_position.x, 0.0, dp.z - global_position.z)
			if d.length() > 0.25:
				want = d.normalized()
	var rate := TURN_RATE * (1.6 if swing_state == SwingState.SWING else 1.0)
	_yaw = lerp_angle(_yaw, _yaw_of(want), 1.0 - exp(-rate * dt))


func _update_model(dt: float) -> void:
	if _model == null:
		return
	_model.rotation.y = _yaw
	var local_vel := _model.global_transform.basis.inverse() * Vector3(velocity.x, 0.0, velocity.z)
	var u := _anim_t / SWING_ANIM_TIME if _anim_t >= 0.0 else -1.0
	var shown_charge := charge if swing_state == SwingState.WINDUP else 0.0
	_model.animate(dt, local_vel, shown_charge, u, _overhead, _dash_t > 0.0, can_hit_drone())


static func _yaw_of(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)
