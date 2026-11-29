class_name Drone
extends Node3D
## THE BALL. A caged micro-quad flown by an onboard autopilot.
##
## PUBLIC API (do not break):
##   signal went_down(position: Vector3, side: int, in_bounds: bool)
##       Emitted once when the drone, in FLIGHT, drops below Court.DEAD_HEIGHT.
##       side = Court.side_of(position) if inside the court, else 0. Also emit Events.drone_down.
##   signal hit_net(position: Vector3)
##       Emitted when a flight crosses z=0 below Court.NET_HEIGHT within |x| < Court.NET_HALF_WIDTH.
##       The drone then falls to its hitter's side and goes DEAD (no went_down afterwards). Also emit Events.drone_net.
##   signal arrived_for_serve()   — reached its serve hover point.
##   enum State { PARKED, RETURNING, TO_SERVE, SERVE_HOVER, FLIGHT, DEAD }
##   var state: State
##   var last_hitter_side: int     — 0 before the serve; set by strike()
##   var speed_multiplier: float   — set by MatchManager (rally escalation); shortens flight durations
##   var velocity: Vector3         — current world velocity (read-only for others)
##   func park() -> void                       — fly to Court.pad_position() and land. State RETURNING → PARKED.
##   func go_to_serve(server_side: int) -> void — fly to serve_point(server_side) and hover. TO_SERVE → SERVE_HOVER.
##   func serve_point(server_side: int) -> Vector3
##   func is_hittable() -> bool                — true in SERVE_HOVER or FLIGHT
##   func strike(shot: Dictionary, hitter_side: int) -> void
##       shot from ShotCalc.compute(): {kind, target: Vector3 (ground point, y=0), apex: float (m), duration: float (s)}
##       Starts FLIGHT from the current position. Sets last_hitter_side, LED colour.
##   func predict_position(t_ahead: float) -> Vector3  — planned position t seconds from now (FLIGHT), else current
##   func time_to_down() -> float                     — seconds until the plan goes below DEAD_HEIGHT (INF if not in FLIGHT)
##   func predicted_down_point() -> Vector3            — where the plan goes below DEAD_HEIGHT (y = 0)
##   func set_dead_visual() / internal — DEAD: hover at ~0.35 m, LEDs blink red.
##
## Extra helpers (additive, optional):
##   will_hit_net() -> bool        — the current FLIGHT plan crosses z = 0 below the net tape
##   flight_time_left() -> float   — seconds until the planned touchdown (y = 0); INF if not in FLIGHT
##   sim_step(delta) -> void       — advance the simulation manually (tests; normally _physics_process)
##
## Flight model: strike() builds an analytic plan p(t) (linear horizontal, parabolic vertical,
## see ShotCalc). The paddle gives the drone the plan's launch velocity as an impulse; then a
## feed-forward + PD flight controller with an acceleration limit tracks the plan, so the real
## position stays within a few cm of predict_position(). All other moves (to serve, to pad,
## dead hover) use an acceleration/speed-limited "arrive" controller.

signal went_down(position: Vector3, side: int, in_bounds: bool)
signal hit_net(position: Vector3)
signal arrived_for_serve()
## Wave-2 API:
##   var battery: float                  1.0 full → 0.0. Drains with thrust (a game to 11 uses ~60-80 %).
##                                       Emits Events.battery_changed whenever it moved by >= 1 %.
##                                       Low battery is cosmetic only: amber blink segment on the LED ring,
##                                       props a touch lower in pitch.
##   func needs_battery_swap() -> bool  battery < 0.2
##   func swap_battery() -> void         fly to the pad, land, swap the pack (PIT_SWAP_TIME, LED charge
##                                       animation), battery = 1. Emits Events.pit_stop(true) at once and
##                                       battery_swapped + Events.pit_stop(false) when done. Called mid-FLIGHT
##                                       it waits for the flight to end. go_to_serve() during the pit stop is
##                                       queued and runs right after the swap; park() just drops that queue.
##   func is_in_pit_stop() -> bool
##   var pit_progress: float             0..1 progress of the pack swap (visuals)
##   func celebrate(winner_side: int)   after a point: climb ~1.5 m, barrel roll, LED sweep in the winner's
##                                       colour, then hover. Only from DEAD; go_to_serve()/park() cancel it.
##   var celebrating: bool, celebrate_time: float, celebrate_side: int   (visuals)
## Wind (autoload Wind, read-only): the autopilot compensates on planned paths, so predictions stay
## exact to a few cm; visible effects only (hover drift of a few cm, lean into the wind, gust wobble).
signal battery_swapped()

enum State { PARKED, RETURNING, TO_SERVE, SERVE_HOVER, FLIGHT, DEAD }

const GRAVITY := 9.81
const CAGE_RADIUS := 0.25
const LANDED_HEIGHT := CAGE_RADIUS + 0.005   ## centre height above the pad when landed
const DEAD_HOVER_HEIGHT := 0.35
const CRUISE_HEIGHT := 2.8                   ## altitude used to hop over the net between points
const CRUISE_SPEED := 6.0
const CRUISE_ACCEL := 9.0
const FLIGHT_KP := 70.0
const FLIGHT_KD := 16.0
const FLIGHT_CORRECTION_ACCEL := 25.0        ## max controller correction on top of the plan
const TURBULENCE := 0.45                     ## m/s² of gusty disturbance in flight
const WIND_FLIGHT_PUSH := 0.22               ## m/s² of gust push per m/s of wind (controller corrects)
const WIND_HOVER_DRIFT := 0.012              ## hover set-point drift per m/s of wind
const BATTERY_DRAIN := 0.0026                ## per second at hover thrust
const BATTERY_LOW := 0.2
const PIT_SWAP_TIME := 3.0
const CELEBRATE_CLIMB := 1.5

var state: State = State.PARKED
var last_hitter_side: int = 0
var speed_multiplier: float = 1.0
var velocity: Vector3 = Vector3.ZERO

# --- shared with visuals/audio (read-only for others) ---
var accel: Vector3 = Vector3.ZERO           ## last commanded acceleration
var strike_kick: float = 0.0                ## 1 right after a strike, decays
var sim_time: float = 0.0
var tumble_left: float = 0.0                ## > 0 while tumbling off the net

# --- flight plan ---
var _p0 := Vector3.ZERO
var _vh := Vector3.ZERO
var _vy0 := 0.0
var _g := GRAVITY
var _plan_T := 1.0
var _t := 0.0
var _t_down := INF
var _down_emitted := false
var _net_emitted := false
var _shot_kind := ""

# --- other moves ---
var _serve_target := Vector3.ZERO
var _serve_announced := false
var _dead_spot := Vector3.ZERO
var _dead_hold_spot := false
var _landing := false

# --- battery / pit stop / celebrate ---
var pit_progress: float = 0.0
var celebrating: bool = false
var celebrate_time: float = 0.0
var celebrate_side: int = 0
var _battery_emitted := 1.0
var _pit_phase := 0            ## 0 none, 1 heading to the pad, 2 swapping on the pad
var _pit_t := 0.0
var _pit_queued_serve := 0
var _cel_base := Vector3.ZERO

var _visuals: DroneVisuals
var _audio: DroneAudio


func _ready() -> void:
	_visuals = DroneVisuals.new()
	_visuals.name = "Visuals"
	add_child(_visuals)
	_audio = DroneAudio.new()
	_audio.name = "Audio"
	add_child(_audio)


func _physics_process(delta: float) -> void:
	sim_step(delta)


# =====================================================================================
# Public API
# =====================================================================================

var battery: float = 1.0


func needs_battery_swap() -> bool:
	return battery < BATTERY_LOW


func is_in_pit_stop() -> bool:
	return _pit_phase != 0


func swap_battery() -> void:
	if _pit_phase != 0:
		return
	_pit_phase = 1
	_pit_t = 0.0
	pit_progress = 0.0
	_pit_queued_serve = 0
	celebrating = false
	Events.pit_stop.emit(true)
	if state != State.FLIGHT:
		_start_return()


func celebrate(winner_side: int) -> void:
	if state != State.DEAD or _pit_phase != 0:
		return
	celebrating = true
	celebrate_time = 0.0
	celebrate_side = winner_side
	var gp := global_position
	_cel_base = Vector3(gp.x, maxf(gp.y, DEAD_HOVER_HEIGHT), gp.z)
	if _dead_hold_spot:
		_cel_base = _dead_spot


func park() -> void:
	_pit_queued_serve = 0
	celebrating = false
	if _pit_phase != 0:
		return   # already heading to / sitting on the pad for the swap
	_start_return()


func _start_return() -> void:
	tumble_left = 0.0
	_landing = false
	state = State.RETURNING
	if global_position.distance_to(_pad_rest()) < 0.03:
		state = State.PARKED


func serve_point(server_side: int) -> Vector3:
	var s := 1 if server_side >= 0 else -1
	# in front of the server, at hover height, slightly to the paddle (right-hand) side
	return Court.home_position(s, true) + Court.forward_of(s) * 0.8 + Vector3(0.4 * s, Court.SERVE_HOVER_HEIGHT, 0)


func go_to_serve(server_side: int) -> void:
	celebrating = false
	if _pit_phase != 0:
		_pit_queued_serve = 1 if server_side >= 0 else -1
		return
	last_hitter_side = 0
	tumble_left = 0.0
	_landing = false
	_serve_target = serve_point(server_side)
	_serve_announced = false
	state = State.TO_SERVE


func is_hittable() -> bool:
	return state == State.SERVE_HOVER or state == State.FLIGHT


func strike(shot: Dictionary, hitter_side: int) -> void:
	last_hitter_side = hitter_side
	var target: Vector3 = shot.get("target", global_position + Court.forward_of(hitter_side) * 6.0)
	var duration: float = maxf(float(shot.get("duration", 1.5)), 0.15)
	var pos := global_position
	var y0 := maxf(pos.y, 0.05)
	_p0 = Vector3(pos.x, y0, pos.z)
	_plan_T = duration
	_vh = Vector3(target.x - pos.x, 0.0, target.z - pos.z) / duration
	if shot.has("vy0"):
		_vy0 = maxf(float(shot["vy0"]), -0.9 * y0 / duration)
	else:
		var apex := maxf(float(shot.get("apex", 3.0)), y0)
		var h := apex - y0
		var gg := 2.0 * pow(sqrt(h) + sqrt(apex), 2.0) / (duration * duration)
		_vy0 = sqrt(2.0 * gg * h)
	_g = 2.0 * (y0 + _vy0 * duration) / (duration * duration)
	_t = 0.0
	# later root of y(t) = DEAD_HEIGHT
	var disc := _vy0 * _vy0 + 2.0 * _g * (y0 - Court.DEAD_HEIGHT)
	_t_down = (_vy0 + sqrt(maxf(disc, 0.0))) / _g
	_down_emitted = false
	_net_emitted = false
	tumble_left = 0.0
	_landing = false
	_shot_kind = str(shot.get("kind", "drive"))
	# the paddle's impulse: the drone leaves with the plan's launch velocity
	velocity = _plan_vel(0.0)
	strike_kick = 1.0
	state = State.FLIGHT
	if _visuals:
		_visuals.on_strike(hitter_side, _shot_kind)
	if _audio:
		_audio.on_strike(float(shot.get("speed", velocity.length())))


func predict_position(t_ahead: float) -> Vector3:
	if state != State.FLIGHT:
		return global_position
	var ta := maxf(t_ahead, 0.0)
	var p := _plan_pos(_t + ta)
	# the controller pulls any tracking error back onto the plan within ~0.25 s
	p += (global_position - _plan_pos(_t)) * exp(-ta * 8.0)
	p.y = maxf(p.y, 0.0)
	return p


func time_to_down() -> float:
	if state != State.FLIGHT:
		return INF
	return maxf(_t_down - _t, 0.0)


func predicted_down_point() -> Vector3:
	if state != State.FLIGHT:
		return Vector3(global_position.x, 0.0, global_position.z)
	var p := _plan_pos(_t_down)
	return Vector3(p.x, 0.0, p.z)


func will_hit_net() -> bool:
	if state != State.FLIGHT or absf(_vh.z) < 0.0001:
		return false
	var tc := -_p0.z / _vh.z
	if tc <= _t or tc >= _t_down:
		return false
	var c := _plan_pos(tc)
	return c.y < Court.NET_HEIGHT and absf(c.x) < Court.NET_HALF_WIDTH


func flight_time_left() -> float:
	if state != State.FLIGHT:
		return INF
	return maxf(_plan_T - _t, 0.0)


func set_dead_visual() -> void:
	if _visuals:
		_visuals.refresh_now()


# =====================================================================================
# Simulation
# =====================================================================================

func sim_step(delta: float) -> void:
	if delta <= 0.0:
		return
	sim_time += delta
	strike_kick = maxf(strike_kick - delta * 2.5, 0.0)
	_update_battery(delta)
	if _pit_phase == 1 and state != State.FLIGHT and state != State.RETURNING and state != State.PARKED:
		_start_return()   # a swap requested mid-flight starts once the flight is over
	var prev := global_position
	match state:
		State.FLIGHT:
			_sim_flight(delta)
			_check_rules(prev, global_position)
		State.SERVE_HOVER:
			var bob := Vector3(sin(sim_time * 1.3) * 0.012, sin(sim_time * 2.1) * 0.03, cos(sim_time * 1.7) * 0.012)
			_arrive(_serve_target + bob + _wind_drift(), 1.5, 6.0, delta)
		State.TO_SERVE:
			_route_to(_serve_target, delta)
			if not _serve_announced and global_position.distance_to(_serve_target) < 0.07 and velocity.length() < 0.3:
				_serve_announced = true
				state = State.SERVE_HOVER
				arrived_for_serve.emit()
		State.RETURNING:
			_sim_return(delta)
		State.PARKED:
			_sim_parked()
			_sim_pit(delta)
		State.DEAD:
			_sim_dead(delta)


func _plan_pos(t: float) -> Vector3:
	return Vector3(_p0.x + _vh.x * t, _p0.y + _vy0 * t - 0.5 * _g * t * t, _p0.z + _vh.z * t)


func _plan_vel(t: float) -> Vector3:
	return Vector3(_vh.x, _vy0 - _g * t, _vh.z)


func _integrate(a: Vector3, delta: float) -> void:
	accel = a
	# exact for constant acceleration over the tick
	global_position += velocity * delta + a * (0.5 * delta * delta)
	velocity += a * delta


func _turbulence() -> Vector3:
	var t := sim_time
	return Vector3(
		sin(t * 3.1) + 0.6 * sin(t * 7.3 + 1.2),
		0.5 * sin(t * 4.7 + 2.0),
		sin(t * 2.6 + 0.7) + 0.6 * sin(t * 6.1 + 2.9)) * (TURBULENCE / 1.6) * (1.0 + Wind.gust)


## Gust push in flight: unsteady part of the wind (the autopilot's feed-forward already
## cancels the steady part), a small lateral wobble the controller corrects.
func _wind_push() -> Vector3:
	var w := Wind.velocity
	if w.length_squared() < 0.0001:
		return Vector3.ZERO
	var t := sim_time
	var flutter := 0.55 * sin(t * 5.3 + 0.4) + 0.45 * sin(t * 8.9 + 2.2)
	var side := Vector3(-w.z, 0.0, w.x).normalized()
	return (w * (0.6 * Wind.gust + 0.25 * flutter) + side * w.length() * 0.3 * flutter * (0.3 + Wind.gust)) \
			* WIND_FLIGHT_PUSH


## Hover set-point offset: the position hold gives a few cm downwind in gusts.
func _wind_drift() -> Vector3:
	var w := Wind.velocity
	var wob := 0.5 + 0.5 * sin(sim_time * 1.9) * sin(sim_time * 0.7 + 1.0)
	return (w * WIND_HOVER_DRIFT * (0.35 + 0.9 * Wind.gust * wob)).limit_length(0.09)


func _update_battery(delta: float) -> void:
	if state == State.PARKED or _pit_phase == 2:
		return
	var thrust := (accel + Vector3(0.0, GRAVITY, 0.0)).length() / GRAVITY
	var rate := BATTERY_DRAIN * (0.4 + 0.6 * clampf(thrust, 0.0, 3.0))
	battery = maxf(battery - rate * delta, 0.0)
	if absf(battery - _battery_emitted) >= 0.01:
		_battery_emitted = battery
		Events.battery_changed.emit(battery)


func _sim_pit(delta: float) -> void:
	if _pit_phase == 1:
		_pit_phase = 2
		_pit_t = 0.0
	if _pit_phase != 2:
		return
	_pit_t += delta
	pit_progress = clampf(_pit_t / PIT_SWAP_TIME, 0.0, 1.0)
	if _pit_t < PIT_SWAP_TIME:
		return
	_pit_phase = 0
	pit_progress = 0.0
	battery = 1.0
	_battery_emitted = battery
	Events.battery_changed.emit(battery)
	battery_swapped.emit()
	Events.pit_stop.emit(false)
	if _pit_queued_serve != 0:
		var s := _pit_queued_serve
		_pit_queued_serve = 0
		go_to_serve(s)


func _sim_flight(delta: float) -> void:
	# state and plan are both evaluated at the start of the tick
	var pos := global_position
	var ff := Vector3(0.0, -_g, 0.0)
	var corr := (_plan_pos(_t) - pos) * FLIGHT_KP + (_plan_vel(_t) - velocity) * FLIGHT_KD
	corr = corr.limit_length(FLIGHT_CORRECTION_ACCEL)
	_integrate(ff + corr + _turbulence() + _wind_push(), delta)
	_t += delta


func _check_rules(prev: Vector3, cur: Vector3) -> void:
	if not _net_emitted and Court.side_of(prev) != Court.side_of(cur):
		var dz := cur.z - prev.z
		var f := 0.0 if absf(dz) < 0.000001 else clampf(-prev.z / dz, 0.0, 1.0)
		var c := prev.lerp(cur, f)
		if c.y < Court.NET_HEIGHT and absf(c.x) < Court.NET_HALF_WIDTH:
			_net_emitted = true
			_down_emitted = true
			_enter_net_tumble(c, Court.side_of(prev))
			hit_net.emit(c)
			Events.drone_net.emit(c)
			return
	if not _down_emitted and cur.y < Court.DEAD_HEIGHT:
		var dy := prev.y - cur.y
		var f2 := 1.0 if dy < 0.000001 else clampf((prev.y - Court.DEAD_HEIGHT) / dy, 0.0, 1.0)
		var p := prev.lerp(cur, f2)
		_down_emitted = true
		var inb := Court.in_bounds(p)
		var side := Court.side_of(p) if inb else 0
		_enter_dead()
		went_down.emit(p, side, inb)
		Events.drone_down.emit(p, side, inb)


func _enter_dead() -> void:
	state = State.DEAD
	_dead_hold_spot = false
	tumble_left = 0.0
	set_dead_visual()


func _enter_net_tumble(c: Vector3, came_from_side: int) -> void:
	state = State.DEAD
	var back := last_hitter_side if last_hitter_side != 0 else came_from_side
	# bounce off the net back toward the hitter, motors cut briefly
	global_position = Vector3(c.x, c.y, back * 0.03)
	velocity = Vector3(velocity.x * 0.25, minf(velocity.y, 0.0) * 0.3 + 0.6, back * clampf(absf(velocity.z) * 0.18, 0.8, 2.2))
	tumble_left = 0.55
	_dead_hold_spot = true
	_dead_spot = Vector3(clampf(c.x * 0.9, -Court.NET_HALF_WIDTH, Court.NET_HALF_WIDTH), DEAD_HOVER_HEIGHT, back * 0.9)
	if _visuals:
		_visuals.on_net()
	set_dead_visual()


func _sim_dead(delta: float) -> void:
	if tumble_left > 0.0:
		tumble_left -= delta
		_integrate(Vector3(0.0, -GRAVITY * 0.85, 0.0) - velocity * 0.8, delta)
	elif celebrating:
		celebrate_time += delta
		var top := _cel_base + Vector3(0.0, CELEBRATE_CLIMB, 0.0)
		var bob := Vector3(0, sin(sim_time * 2.3) * 0.03, 0)
		_arrive(top + bob + _wind_drift(), 3.2, 12.0, delta)
	elif _dead_hold_spot:
		var bob := Vector3(0, sin(sim_time * 2.3) * 0.02, 0)
		_arrive(_dead_spot + bob, 2.0, 12.0, delta)
	else:
		# safe auto-hover: brake horizontally, climb/settle to DEAD_HOVER_HEIGHT
		var vy := clampf((DEAD_HOVER_HEIGHT + sin(sim_time * 2.3) * 0.02 - global_position.y) * 4.0, -2.0, 2.0)
		var drift := Vector3(Wind.velocity.x, 0.0, Wind.velocity.z) * 0.02 * Wind.gust
		var a := ((Vector3(0.0, vy, 0.0) + drift - velocity) * 5.0).limit_length(20.0)
		_integrate(a, delta)
	_floor_contact()


func _floor_contact() -> void:
	var gp := global_position
	if gp.y < CAGE_RADIUS:
		gp.y = CAGE_RADIUS
		global_position = gp
		if velocity.y < 0.0:
			var impact := -velocity.y
			velocity.y = impact * 0.3
			velocity.x *= 0.75
			velocity.z *= 0.75
			if _visuals and impact > 0.5:
				_visuals.on_bump()


## Speed/acceleration-limited "arrive" toward a point.
func _arrive(target: Vector3, max_speed: float, max_acc: float, delta: float) -> void:
	var to := target - global_position
	var d := to.length()
	var v_des := Vector3.ZERO
	if d > 0.0005:
		var spd := minf(max_speed, minf(sqrt(2.0 * max_acc * 0.6 * d), d * 4.0))
		v_des = to / d * spd
	var a := ((v_des - velocity) * 6.0).limit_length(max_acc)
	_integrate(a, delta)


## Route to dest, hopping over the net at CRUISE_HEIGHT when the straight line would cross it.
func _route_to(dest: Vector3, delta: float, max_speed: float = CRUISE_SPEED) -> void:
	var pos := global_position
	var wp := dest
	var s_pos := Court.side_of(pos)
	if s_pos != Court.side_of(dest) and _segment_crosses_net_area(pos, dest):
		if pos.y < Court.NET_HEIGHT + 0.5:
			# climb first, keeping clear of the net
			wp = Vector3(lerpf(pos.x, dest.x, 0.3), CRUISE_HEIGHT, s_pos * maxf(absf(pos.z), 1.2))
		else:
			wp = Vector3(dest.x, maxf(dest.y, CRUISE_HEIGHT), dest.z)
	_arrive(wp, max_speed, CRUISE_ACCEL, delta)
	_floor_contact()


func _segment_crosses_net_area(a: Vector3, b: Vector3) -> bool:
	var dz := b.z - a.z
	if absf(dz) < 0.0001:
		return absf(a.z) < 0.3 and absf(a.x) < Court.NET_HALF_WIDTH + 0.4
	var f := clampf(-a.z / dz, 0.0, 1.0)
	return absf(lerpf(a.x, b.x, f)) < Court.NET_HALF_WIDTH + 0.4


func _pad_rest() -> Vector3:
	return Court.pad_position() + Vector3(0.0, LANDED_HEIGHT, 0.0)


func _sim_return(delta: float) -> void:
	var rest := _pad_rest()
	var gp := global_position
	var hd := Vector2(gp.x - rest.x, gp.z - rest.z).length()
	if not _landing:
		_route_to(rest + Vector3(0.0, 0.9, 0.0), delta)
		if hd < 0.12 and velocity.length() < 0.5:
			_landing = true
	else:
		_arrive(rest, 0.7, 4.0, delta)
		if global_position.distance_to(rest) < 0.015 and velocity.length() < 0.12:
			global_position = rest
			velocity = Vector3.ZERO
			accel = Vector3.ZERO
			state = State.PARKED
			_landing = false


func _sim_parked() -> void:
	velocity = Vector3.ZERO
	accel = Vector3.ZERO
	var gp := global_position
	var floor_y := Court.pad_position().y + LANDED_HEIGHT
	if gp.y < floor_y:
		gp.y = floor_y
		global_position = gp
