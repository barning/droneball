class_name CameraRig
extends Node3D
## Broadcast camera.
##
## PUBLIC API:
##   func setup(drone: Drone, players: Array) -> void
##   func set_attract(enabled: bool) -> void   — slow cinematic orbit/drift behind the menu
## Listens to Events.camera_shake(strength), Events.camera_focus(position, duration).
## Owns the current Camera3D.
##
## Gameplay: behind/above the near baseline, partially tracking the drone's x (and a little z),
## framing both players, with subtle handheld noise. All smoothing is exponential and uses
## real (unscaled) time, so it is framerate independent and keeps working in slow motion.

const BASE_DISTANCE := 8.0          ## behind the near baseline
const BASE_HEIGHT := 6.0
const BASE_FOV := 50.0
const LOOK_Y := 1.0
const LOOK_Z := -1.0
const TRACK_X := 0.35               ## fraction of the drone's x the camera follows
const LOOK_TRACK_X := 0.5
const TRACK_Z := 0.08
const MAX_TRACK_X := 2.4
const POS_SHARPNESS := 2.2          ## 1/s, exponential smoothing rates
const LOOK_SHARPNESS := 3.0
const ATTRACT_SHARPNESS := 0.9
const TRANSITION_TIME := 1.6        ## blend time when switching attract <-> gameplay

const SHAKE_DECAY := 1.6            ## trauma per second
const SHAKE_MAX_ANGLE := 2.6        ## degrees at trauma 1
const SHAKE_MAX_OFFSET := 0.18      ## metres at trauma 1
const HANDHELD_ANGLE := 0.12        ## degrees
const FRAME_TOP_MARGIN := 9.0       ## degrees the drone stays below the top edge (HUD + breathing room)
const FRAME_TILT_SHARE := 0.6       ## share of a framing correction done by tilting up (rest: wider FOV)
const FRAME_MAX_FOV := 64.0

var drone: Node3D
var players: Array = []
var camera: Camera3D

var _attract := false
var _transition := 0.0               ## > 0 while blending between modes (slower smoothing)
var _pos := Vector3(0, BASE_HEIGHT, Court.HALF_LENGTH + BASE_DISTANCE)
var _look := Vector3(0, LOOK_Y, LOOK_Z)
var _fov := BASE_FOV
var _trauma := 0.0
var _time := 0.0
var _noise := FastNoiseLite.new()

var _focus_point := Vector3.ZERO
var _focus_left := 0.0
var _focus_weight := 0.0

var _orbit_angle := 0.6


func _ready() -> void:
	camera = Camera3D.new()
	camera.name = "Camera3D"
	camera.fov = BASE_FOV
	camera.near = 0.08
	camera.far = 450.0
	add_child(camera)
	camera.current = true
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	_noise.seed = 7
	Events.camera_shake.connect(_on_camera_shake)
	Events.camera_focus.connect(_on_camera_focus)
	_apply(0.0)


func setup(p_drone: Node3D, p_players: Array) -> void:
	drone = p_drone
	players = p_players


func set_attract(enabled: bool) -> void:
	if enabled == _attract:
		return
	_attract = enabled
	_transition = TRANSITION_TIME
	if enabled:
		# Start the orbit roughly where the camera is now, for a smooth swoop.
		_orbit_angle = atan2(_pos.x, _pos.z)
	if _time < 0.5:
		# Very first mode choice at startup: cut straight to it instead of blending.
		_transition = 0.0
		_apply(0.0)


## Adds trauma (0..1). Also reachable via Events.camera_shake.
func shake(strength: float) -> void:
	if not GameConfig.camera_shake_enabled:
		return
	_trauma = clampf(_trauma + strength, 0.0, 1.0)


func _on_camera_shake(strength: float) -> void:
	shake(strength)


func _on_camera_focus(point: Vector3, duration: float) -> void:
	_focus_point = point
	_focus_left = maxf(duration, 0.05)


func _process(delta: float) -> void:
	# Real time: unaffected by Engine.time_scale (slow motion).
	var dt := minf(delta / maxf(Engine.time_scale, 0.01), 0.1)
	_apply(dt)


func _drone_pos() -> Vector3:
	if is_instance_valid(drone):
		return drone.global_position
	return Vector3(0, 1.2, 0)


func _players_center() -> Vector3:
	var sum := Vector3.ZERO
	var n := 0
	for p: Variant in players:
		if p is Node3D and is_instance_valid(p):
			sum += (p as Node3D).global_position
			n += 1
	return sum / float(n) if n > 0 else Vector3.ZERO


static func _damp(sharpness: float, dt: float) -> float:
	return 1.0 - exp(-sharpness * dt)


func _apply(dt: float) -> void:
	_time += dt
	_transition = maxf(0.0, _transition - dt)
	var trans_slow := 1.0 - 0.75 * (_transition / TRANSITION_TIME)

	var want_pos: Vector3
	var want_look: Vector3
	var want_fov: float
	if _attract:
		var r := _attract_target(dt)
		want_pos = r[0]
		want_look = r[1]
		want_fov = r[2]
	else:
		var g := _gameplay_target()
		want_pos = g[0]
		want_look = g[1]
		want_fov = g[2]

	# Focus: lean and zoom toward a point of interest, then ease back.
	if _focus_left > 0.0:
		_focus_left -= dt
	var focus_target := 1.0 if _focus_left > 0.0 else 0.0
	_focus_weight = lerpf(_focus_weight, focus_target, _damp(4.0 if focus_target > 0.0 else 2.0, dt))
	if _focus_weight > 0.001:
		var w := _focus_weight
		want_look = want_look.lerp(_focus_point + Vector3(0, 0.4, 0), 0.55 * w)
		var toward := (_focus_point - want_pos)
		want_pos += toward.normalized() * minf(1.8, toward.length() * 0.15) * w
		want_fov -= 7.0 * w

	var ps := (ATTRACT_SHARPNESS if _attract else POS_SHARPNESS) * trans_slow
	var ls := (ATTRACT_SHARPNESS * 1.5 if _attract else LOOK_SHARPNESS) * trans_slow
	if dt <= 0.0:
		_pos = want_pos
		_look = want_look
		_fov = want_fov
	else:
		_pos = _pos.lerp(want_pos, _damp(ps, dt))
		_look = _look.lerp(want_look, _damp(ls, dt))
		_fov = lerpf(_fov, want_fov, _damp(2.5, dt))

	# Shake (trauma^2) + handheld drift.
	_trauma = maxf(0.0, _trauma - SHAKE_DECAY * dt)
	var shake_amt := _trauma * _trauma
	var t := _time
	var hand := HANDHELD_ANGLE * (0.4 if _attract else 1.0)
	var rot := Vector3(
		_noise.get_noise_2d(t * 0.35, 0.0) * hand + _noise.get_noise_2d(t * 18.0, 10.0) * SHAKE_MAX_ANGLE * shake_amt,
		_noise.get_noise_2d(t * 0.3, 20.0) * hand + _noise.get_noise_2d(t * 18.0, 30.0) * SHAKE_MAX_ANGLE * shake_amt,
		_noise.get_noise_2d(t * 18.0, 40.0) * SHAKE_MAX_ANGLE * 0.6 * shake_amt)
	var off := Vector3(
		_noise.get_noise_2d(t * 20.0, 50.0),
		_noise.get_noise_2d(t * 20.0, 60.0),
		_noise.get_noise_2d(t * 20.0, 70.0)) * SHAKE_MAX_OFFSET * shake_amt

	var xform := Transform3D(Basis.IDENTITY, _pos + off)
	if not _pos.is_equal_approx(_look):
		xform = xform.looking_at(_look, Vector3.UP)
	xform.basis = xform.basis * Basis.from_euler(Vector3(deg_to_rad(rot.x), deg_to_rad(rot.y), deg_to_rad(rot.z)))
	camera.global_transform = xform
	camera.fov = _fov



## Returns [position, look_at, fov].
func _gameplay_target() -> Array:
	var d := _drone_pos()
	var pc := _players_center()
	var has_players := not players.is_empty()
	# Mostly the drone, a bit of the players' centre so both stay framed.
	var focus_x := d.x * 0.8 + (pc.x * 0.2 if has_players else 0.0)
	var cam_x := clampf(focus_x * TRACK_X, -MAX_TRACK_X, MAX_TRACK_X)
	var look_x := clampf(focus_x * LOOK_TRACK_X, -MAX_TRACK_X * 1.3, MAX_TRACK_X * 1.3)
	var dz := clampf(d.z, -Court.HALF_LENGTH - 2.0, Court.HALF_LENGTH + 2.0)
	var cam_z := Court.HALF_LENGTH + BASE_DISTANCE + dz * TRACK_Z
	# Lean slightly toward the drone's half; rise a touch when it is high (keeps lobs in frame).
	var look_z := LOOK_Z + dz * 0.12
	var high := clampf((d.y - 3.0) / 3.0, 0.0, 1.0)
	var pos := Vector3(cam_x, BASE_HEIGHT + high * 0.6, cam_z + high * 0.4)
	var look := Vector3(look_x, LOOK_Y + high * 0.5, look_z)
	var fov := BASE_FOV + high * 2.0
	# Keep high drones (lobs, celebrations) in frame: anticipate a little, then tilt up and
	# widen just enough that the drone stays FRAME_TOP_MARGIN below the top edge.
	var top := d
	var dr := drone as Drone
	if dr != null and dr.state == Drone.State.FLIGHT:
		for ta: float in [0.25, 0.5]:
			var pp := dr.predict_position(ta)
			if pp.y > top.y:
				top = pp
	top.y += 0.6
	var elev_top := _elevation(pos, top)
	var elev_look := _elevation(pos, look)
	var excess := elev_top - elev_look - (fov * 0.5 - FRAME_TOP_MARGIN)
	if excess > 0.0:
		var tilt := excess * FRAME_TILT_SHARE
		var widen := minf((excess - tilt) * 2.0, FRAME_MAX_FOV - fov)
		tilt = excess - widen * 0.5
		fov += widen
		var hd := Vector2(look.x - pos.x, look.z - pos.z).length()
		look.y = pos.y + hd * tan(deg_to_rad(elev_look + tilt))
	return [pos, look, fov]


## Vertical angle (degrees) of [param p] seen from [param from].
static func _elevation(from: Vector3, p: Vector3) -> float:
	return rad_to_deg(atan2(p.y - from.y, Vector2(p.x - from.x, p.z - from.z).length()))


## Slow cinematic orbit at varying radius and height, looking at the action.
func _attract_target(dt: float) -> Array:
	_orbit_angle += dt * 0.075
	var a := _orbit_angle
	var t := _time
	var rx := 14.0 + 1.5 * sin(t * 0.11)
	var rz := 18.5 + 2.0 * sin(t * 0.07 + 1.3)
	var h := 6.0 + 2.6 * sin(t * 0.093 + 0.4) + 0.8 * sin(t * 0.21)
	var pos := Vector3(sin(a) * rx, h, cos(a) * rz)
	var d := _drone_pos()
	var center := Vector3(0, 1.0, 0)
	var look := center.lerp(Vector3(d.x, clampf(d.y, 0.5, 3.0), d.z), 0.45)
	var fov := 46.0 + 4.0 * sin(t * 0.13)
	return [pos, look, fov]
