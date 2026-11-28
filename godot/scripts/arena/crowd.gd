class_name Crowd
extends Node3D
## A small park crowd (~36 low-poly spectators) plus its procedural sound.
##
## Spectators sit on the benches and stand along the outside of the fence. They are drawn with
## five MultiMeshes (seated bodies, standing bodies, heads, arms, foam fingers) sharing one
## material, so the whole crowd costs a handful of draw calls; poses are recomputed on the CPU
## each frame (cheap: ~200 transforms).
##
## Behaviour: idle sway/breathing, heads (and standing bodies, a little) follow the drone,
## lean in as a rally gets long, cheer/jump/clap on points (more for long rallies; team fans
## react for their side), groan with hands on heads on a NET, gasp at close line calls.
## Audio: murmur bed + cheer / applause / groan / ooh one-shots on the "Crowd" bus
## (created at runtime, volume from the Settings menu).
##
## Listens: Events.point_scored, line_call, rally_changed, match_started, match_ended.

const CrowdShader := preload("res://shaders/crowd.gdshader")
const BUS_NAME := "Crowd"
const SND_MURMUR := "res://audio/crowd_murmur.wav"
const SND_CHEER := "res://audio/crowd_cheer.wav"
const SND_APPLAUSE := "res://audio/crowd_applause.wav"
const SND_GROAN := "res://audio/crowd_groan.wav"
const SND_OOH := "res://audio/crowd_ooh.wav"

const SEAT_HIP_Y := 0.5
const STAND_NECK_Y := 1.5
const SEAT_NECK_Y := 1.07
const STAND_SHOULDER := Vector3(0.21, 1.4, 0.0)
const SEAT_SHOULDER := Vector3(0.21, 0.97, 0.02)

enum Act { IDLE, CHEER, CLAP, GROAN, GASP }


class Fan:
	var base: Transform3D
	var seated := false
	var team := 0                ## 0 neutral, +1 near-side fan, -1 far-side fan
	var finger := false
	var referee := false
	var phase := 0.0
	var energy := 1.0            ## how demonstrative this person is
	var act: Act = Act.IDLE
	var act_left := 0.0
	var act_delay := 0.0
	var act_strength := 0.0
	var pending: Act = Act.IDLE
	var pending_left := 0.0
	var pending_strength := 0.0
	var head_yaw := 0.0
	var head_pitch := 0.0
	var body_yaw := 0.0
	var arm_l := 0.0             ## smoothed arm raise (rad)
	var arm_r := 0.0
	var spread := 0.0
	var hop := 0.0
	var lag := 4.0
	var body_index := -1
	var finger_index := -1



var drone: Node3D

var _fans: Array[Fan] = []
var _mat: ShaderMaterial
var _mm_seated: MultiMesh
var _mm_standing: MultiMesh
var _mm_heads: MultiMesh
var _mm_arms: MultiMesh
var _mm_fingers: MultiMesh
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _tension := 0.0
var _tension_target := 0.0
var _drone_search := 0.0
var _last_hits := 0

var _murmur: AudioStreamPlayer
var _cheer: AudioStreamPlayer
var _applause: AudioStreamPlayer
var _groan: AudioStreamPlayer
var _ooh: AudioStreamPlayer
var _murmur_db := -20.0


## Index of the "Crowd" audio bus (created on first use, routed to Master).
static func ensure_bus() -> int:
	var idx := AudioServer.get_bus_index(BUS_NAME)
	if idx >= 0:
		return idx
	AudioServer.add_bus()
	idx = AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, BUS_NAME)
	AudioServer.set_bus_send(idx, "Master")
	return idx


func _ready() -> void:
	_rng.seed = 7311
	_mat = ShaderMaterial.new()
	_mat.shader = CrowdShader
	_mat.set_shader_parameter("team_pos", Court.COLOR_SIDE_POS)
	_mat.set_shader_parameter("team_neg", Court.COLOR_SIDE_NEG)
	_place_fans()
	_build_multimeshes()
	_build_audio()
	Events.point_scored.connect(_on_point_scored)
	Events.line_call.connect(_on_line_call)
	Events.rally_changed.connect(_on_rally_changed)
	Events.match_started.connect(_on_match_started)
	Events.match_ended.connect(_on_match_ended)
	_update_poses(0.0)


# ======================================================================== placement

func _place_fans() -> void:
	var hx := Arena.FENCE_HX
	var hz := Arena.FENCE_HZ
	# Benches: [position, yaw, seat offsets along the bench, team bias]
	var benches: Array = [
		[Vector3(-(hx + 2.4), 0, -1.0), 90.0, [-0.55, 0.05, 0.6], 0],
		[Vector3(hx + 2.4, 0, -1.0), -90.0, [-0.3, 0.45], 0],
		[Vector3(-3.0, 0, -(hz + 2.4)), 0.0, [-0.5, 0.25], -1],
		[Vector3(3.0, 0, -(hz + 2.4)), 0.0, [-0.6, 0.0, 0.6], 0],
		[Vector3(-(hx - 0.6), 0, 5.5), 90.0, [-0.45, 0.35], 1],
		[Vector3(-(hx - 0.6), 0, -5.5), 90.0, [0.2], -1],
		[Vector3(hx - 0.6, 0, -5.5), -90.0, [-0.4, 0.3], -1],
	]
	for b: Array in benches:
		var yaw: float = b[1]
		var bxf := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), b[0])
		for off: float in b[2]:
			var f := _new_fan(true, b[3])
			f.base = bxf * Transform3D(Basis.IDENTITY, Vector3(off, 0, -0.07))
	# The referee at the console (bench behind the table, facing the court).
	var ref := _new_fan(true, 0)
	ref.referee = true
	ref.base = Transform3D(Basis(Vector3.UP, deg_to_rad(-90.0)), Vector3(hx - 0.7 + 0.6, 0, 1.6)) \
		* Transform3D(Basis.IDENTITY, Vector3(0.0, 0, -0.07))

	# Standing along the outside of the fence, in little groups.
	var y := -0.05
	var left: Array[float] = [-9.3, -8.55, -3.6, -2.85, -2.1, 2.3, 3.05, 4.2]
	var right: Array[float] = [-9.1, -8.3, -7.6, 3.4, 4.2]
	var far: Array[float] = [-6.2, -5.5, -1.4, -0.7, 0.1, 4.7, 5.5]
	for z in left:
		var f := _new_fan(false, 1 if z > 0.0 else 0)
		f.base = Transform3D(Basis(Vector3.UP, deg_to_rad(90.0 + _rng.randf_range(-12, 12))),
			Vector3(-(hx + _rng.randf_range(0.4, 0.75)), y, z + _rng.randf_range(-0.12, 0.12)))
	for z in right:
		var f := _new_fan(false, 0 if z < 0.0 else 1)
		f.base = Transform3D(Basis(Vector3.UP, deg_to_rad(-90.0 + _rng.randf_range(-12, 12))),
			Vector3(hx + _rng.randf_range(0.4, 0.75), y, z + _rng.randf_range(-0.12, 0.12)))
	for x in far:
		var f := _new_fan(false, -1 if x < 2.0 and x > -2.0 else 0)
		f.base = Transform3D(Basis(Vector3.UP, deg_to_rad(_rng.randf_range(-12, 12))),
			Vector3(x + _rng.randf_range(-0.1, 0.1), y, -(hz + _rng.randf_range(0.4, 0.7))))

	# A few foam fingers among the team fans.
	var fingers := 0
	for f in _fans:
		if f.team != 0 and not f.seated and fingers < 4 and _rng.randf() < 0.6:
			f.finger = true
			fingers += 1


func _new_fan(seated: bool, team_bias: int) -> Fan:
	var f := Fan.new()
	f.seated = seated
	# Team fans wear scarves; a bias makes groups lean to one side.
	var r := _rng.randf()
	if team_bias != 0:
		f.team = team_bias if r < 0.7 else 0
	else:
		f.team = 0 if r < 0.55 else (1 if r < 0.78 else -1)
	f.phase = _rng.randf() * TAU
	f.energy = _rng.randf_range(0.55, 1.0)
	f.lag = _rng.randf_range(2.5, 6.0)
	_fans.append(f)
	return f


# ======================================================================== meshes

func _build_multimeshes() -> void:
	var seated_count := 0
	var standing_count := 0
	var finger_count := 0
	for f in _fans:
		if f.seated:
			f.body_index = seated_count
			seated_count += 1
		else:
			f.body_index = standing_count
			standing_count += 1
		if f.finger:
			f.finger_index = finger_count
			finger_count += 1
	_mm_seated = _make_mm("SeatedBodies", _body_mesh(true), seated_count)
	_mm_standing = _make_mm("StandingBodies", _body_mesh(false), standing_count)
	_mm_heads = _make_mm("Heads", _head_mesh(), _fans.size())
	_mm_arms = _make_mm("Arms", _arm_mesh(), _fans.size() * 2)
	_mm_fingers = _make_mm("FoamFingers", _finger_mesh(), finger_count)

	for i in _fans.size():
		var f := _fans[i]
		var cd := _custom_for(f)
		(_mm_seated if f.seated else _mm_standing).set_instance_custom_data(f.body_index, cd)
		_mm_heads.set_instance_custom_data(i, cd)
		_mm_arms.set_instance_custom_data(i * 2, cd)
		_mm_arms.set_instance_custom_data(i * 2 + 1, cd)
		if f.finger:
			_mm_fingers.set_instance_custom_data(f.finger_index, cd)


func _custom_for(f: Fan) -> Color:
	var shirts: Array[Color] = [
		Color(0.85, 0.2, 0.22), Color(0.95, 0.95, 0.93), Color(0.15, 0.4, 0.75), Color(0.2, 0.55, 0.3),
		Color(0.95, 0.75, 0.2), Color(0.45, 0.25, 0.55), Color(0.25, 0.25, 0.28), Color(0.9, 0.5, 0.6),
		Color(0.55, 0.6, 0.65), Color(0.1, 0.55, 0.6), Color(0.75, 0.4, 0.15), Color(0.35, 0.3, 0.22),
	]
	var c := shirts[_rng.randi() % shirts.size()]
	if f.referee:
		c = Color(0.12, 0.12, 0.13)
	# Tiny jitter keeps people with the same shirt apart (trousers/hair derive from it).
	c = Color(clampf(c.r + _rng.randf_range(-0.04, 0.04), 0, 1), clampf(c.g + _rng.randf_range(-0.04, 0.04), 0, 1),
		clampf(c.b + _rng.randf_range(-0.04, 0.04), 0, 1))
	var team_code := 0.0
	if f.team > 0:
		team_code = 1.0
	elif f.team < 0:
		team_code = 2.0
	var skin := _rng.randf() * 0.98
	return Color(c.r, c.g, c.b, team_code + skin)


func _make_mm(node_name: String, mesh: Mesh, count: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = _mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	# Spectators stay near the fence; a generous fixed AABB avoids per-frame recomputation.
	mm.custom_aabb = AABB(Vector3(-14, -1, -18), Vector3(28, 6, 36))
	return mm


## Appends a primitive mesh, transformed, with the part id in the vertex colour.
static func _add(st: SurfaceTool, mesh: PrimitiveMesh, xf: Transform3D, part: int) -> void:
	var arrays := mesh.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var col := Color(float(part) / 8.0, 0, 0)
	var nb := xf.basis.inverse().transposed()
	for i in idx:
		st.set_color(col)
		st.set_normal((nb * normals[i]).normalized())
		st.add_vertex(xf * verts[i])


static func _box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


static func _cyl(rt: float, rb: float, h: float, seg: int = 7) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = rt
	m.bottom_radius = rb
	m.height = h
	m.radial_segments = seg
	m.rings = 1
	return m


static func _sph(r: float, h: float, seg: int = 8, rings: int = 5) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = seg
	m.rings = rings
	return m


static func _x(pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> Transform3D:
	return ArenaMeshKit.xf(pos, rot_deg, scl)


## Body without head and arms, origin on the ground (standing) or below the hips (seated),
## facing +z.
func _body_mesh(seated: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if seated:
		var hip := SEAT_HIP_Y
		for sx: float in [-0.1, 0.1]:
			_add(st, _cyl(0.075, 0.07, 0.44), _x(Vector3(sx, hip + 0.02, 0.2), Vector3(90, 0, 0)), 2)
			_add(st, _cyl(0.06, 0.055, 0.46), _x(Vector3(sx, hip - 0.24, 0.42)), 2)
			_add(st, _box(Vector3(0.1, 0.07, 0.25)), _x(Vector3(sx, 0.035, 0.47)), 5)
		_add(st, _box(Vector3(0.34, 0.16, 0.24)), _x(Vector3(0, hip + 0.06, 0.0)), 2)
		_add(st, _cyl(0.19, 0.16, 0.5, 8), _x(Vector3(0, hip + 0.36, -0.02), Vector3(-4, 0, 0), Vector3(1, 1, 0.68)), 0)
		_add(st, _cyl(0.13, 0.15, 0.08, 8), _x(Vector3(0, hip + 0.6, -0.02)), 4)
		_add(st, _box(Vector3(0.08, 0.26, 0.03)), _x(Vector3(0.07, hip + 0.47, 0.115), Vector3(0, 0, 4)), 4)
	else:
		for sx: float in [-0.1, 0.1]:
			_add(st, _box(Vector3(0.1, 0.07, 0.26)), _x(Vector3(sx, 0.035, 0.03)), 5)
			_add(st, _cyl(0.07, 0.06, 0.84), _x(Vector3(sx, 0.48, 0)), 2)
		_add(st, _box(Vector3(0.34, 0.18, 0.21)), _x(Vector3(0, 0.92, 0)), 2)
		_add(st, _cyl(0.19, 0.16, 0.52, 8), _x(Vector3(0, 1.2, 0), Vector3.ZERO, Vector3(1, 1, 0.66)), 0)
		_add(st, _cyl(0.13, 0.15, 0.08, 8), _x(Vector3(0, 1.45, 0)), 4)
		_add(st, _box(Vector3(0.08, 0.28, 0.03)), _x(Vector3(0.07, 1.31, 0.115), Vector3(0, 0, 4)), 4)
	return st.commit()


## Neck + head + hair + nose, origin at the base of the neck, facing +z.
func _head_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add(st, _cyl(0.05, 0.055, 0.1, 6), _x(Vector3(0, 0.03, 0)), 1)
	_add(st, _sph(0.105, 0.24), _x(Vector3(0, 0.17, 0.0)), 1)
	_add(st, _sph(0.112, 0.17, 8, 4), _x(Vector3(0, 0.235, -0.02)), 3)
	_add(st, _box(Vector3(0.03, 0.05, 0.04)), _x(Vector3(0, 0.15, 0.105)), 1)
	return st.commit()


## Arm hanging along -y from the shoulder: sleeve, forearm, hand.
func _arm_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add(st, _cyl(0.055, 0.05, 0.3, 6), _x(Vector3(0, -0.14, 0)), 0)
	_add(st, _cyl(0.042, 0.038, 0.28, 6), _x(Vector3(0, -0.42, 0)), 1)
	_add(st, _sph(0.048, 0.1, 6, 3), _x(Vector3(0, -0.59, 0)), 1)
	return st.commit()


## Foam finger held in the hand, pointing along the arm (-y).
func _finger_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add(st, _box(Vector3(0.17, 0.24, 0.06)), _x(Vector3(0, -0.7, 0.02)), 4)
	_add(st, _box(Vector3(0.055, 0.2, 0.05)), _x(Vector3(0.03, -0.9, 0.02)), 4)
	_add(st, _box(Vector3(0.05, 0.08, 0.05)), _x(Vector3(-0.07, -0.63, 0.04), Vector3(0, 0, 30)), 4)
	return st.commit()


# ======================================================================== audio

func _build_audio() -> void:
	ensure_bus()
	_murmur = _player("Murmur", SND_MURMUR, _murmur_db)
	var wav := _murmur.stream as AudioStreamWAV
	if wav:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(wav.get_length() * float(wav.mix_rate))
	_cheer = _player("Cheer", SND_CHEER, -8.0)
	_applause = _player("Applause", SND_APPLAUSE, -12.0)
	_groan = _player("Groan", SND_GROAN, -10.0)
	_ooh = _player("Ooh", SND_OOH, -12.0)
	if _murmur.stream:
		_murmur.play()


func _player(node_name: String, path: String, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = node_name
	p.bus = BUS_NAME
	p.volume_db = db
	if ResourceLoader.exists(path):
		p.stream = load(path) as AudioStream
	add_child(p)
	return p


func _play(p: AudioStreamPlayer, db: float, pitch: float = 1.0) -> void:
	if p.stream == null or not p.is_inside_tree():
		return
	p.volume_db = db
	p.pitch_scale = pitch
	p.play()


func _exit_tree() -> void:
	for p: AudioStreamPlayer in [_murmur, _cheer, _applause, _groan, _ooh]:
		if p:
			p.stop()
			p.stream = null


# ======================================================================== reactions

## Start [param act] for fans, weighted per team: [param weights] maps team (-1, 0, 1) → 0..1.
func _react(weights: Dictionary, act: Act, strength: float, duration: float) -> void:
	for f in _fans:
		if f.referee:
			continue
		var s: float = weights.get(f.team, 0.0)
		if s <= 0.0:
			continue
		f.pending = act
		f.pending_strength = clampf(s * strength * f.energy, 0.0, 1.0)
		f.pending_left = duration * _rng.randf_range(0.8, 1.2)
		f.act_delay = _rng.randf_range(0.05, 0.4)


func _on_point_scored(winner: int, reason: String, _pos: Vector3) -> void:
	var rally := clampf(float(_last_hits) / 12.0, 0.0, 1.0)
	var big := 0.45 + 0.55 * rally
	if reason == "NET" or reason == "FAULT":
		_react({0: 1.0, -winner: 1.0}, Act.GROAN, 0.9, 1.6)
		_react({winner: 1.0}, Act.CLAP, 0.8, 1.8)
		_play(_groan, -11.0 + 4.0 * rally, _rng.randf_range(0.95, 1.05))
		_play(_applause, -20.0)
	else:
		_react({0: 1.0}, Act.CHEER if rally > 0.6 else Act.CLAP, big, 1.8 + rally)
		_react({winner: 1.0}, Act.CHEER, big + 0.3, 1.4 + rally)
		if rally > 0.6:
			_react({-winner: 0.6}, Act.CLAP, big, 1.8)
		_play(_cheer, lerpf(-16.0, -6.0, rally), _rng.randf_range(0.96, 1.06))
		_play(_applause, lerpf(-16.0, -9.0, rally))
	_tension_target = 0.0


func _on_line_call(_pos: Vector3, margin: float, _is_in: bool) -> void:
	var s := clampf(1.0 - margin / 0.25, 0.3, 1.0)
	_react({-1: 1.0, 0: 1.0, 1: 1.0}, Act.GASP, s, 0.5)
	_play(_ooh, lerpf(-18.0, -10.0, s), _rng.randf_range(0.95, 1.05))


func _on_rally_changed(hits: int, _mult: float) -> void:
	# Read by point_scored, which comes before the reset to 0 at the next serve.
	_last_hits = hits
	_tension_target = clampf(float(hits - 3) / 10.0, 0.0, 1.0)


func _on_match_started() -> void:
	_tension_target = 0.0
	_react({-1: 1.0, 0: 1.0, 1: 1.0}, Act.CLAP, 0.7, 2.0)
	_play(_applause, -14.0)


func _on_match_ended(winner: int) -> void:
	_react({winner: 1.0, 0: 1.0}, Act.CHEER, 1.0, 3.5)
	_react({-winner: 0.5}, Act.CLAP, 1.0, 3.0)
	_play(_cheer, -5.0, 0.98)
	_play(_applause, -8.0)


# ======================================================================== animation

func _process(delta: float) -> void:
	_time += delta
	if drone == null or not is_instance_valid(drone):
		drone = null
		_drone_search -= delta
		if _drone_search <= 0.0:
			_drone_search = 1.0
			_find_drone()
	_tension = lerpf(_tension, _tension_target, clampf(delta * 1.5, 0.0, 1.0))
	if _murmur and _murmur.playing:
		_murmur.volume_db = _murmur_db + 4.0 * _tension
	_update_poses(delta)


func _find_drone() -> void:
	var main := get_parent().get_parent() if get_parent() else null
	if main == null:
		return
	for c in main.get_children():
		if c is Drone:
			drone = c as Node3D
			return


func _update_poses(delta: float) -> void:
	var target := Vector3(0, 1.2, 0)
	if drone:
		target = drone.global_position
	var k := clampf(delta * 6.0, 0.0, 1.0)
	for i in _fans.size():
		var f := _fans[i]
		_step_act(f, delta)
		var t := _time + f.phase

		# --- desired limb state from the current act
		var want_l := 0.08 + 0.04 * sin(t * 0.6)
		var want_r := 0.08 + 0.04 * sin(t * 0.6 + 1.0)
		var want_spread := 0.06
		var want_hop := 0.0
		var lean := 0.07 * _tension
		var look_down := 0.0
		var a := f.act_strength
		match f.act:
			Act.CHEER:
				var pump := 0.5 + 0.5 * sin(t * 9.0)
				want_l = lerpf(want_l, 2.6 + 0.35 * pump, a)
				want_r = lerpf(want_r, 2.75 + 0.35 * (1.0 - pump), a)
				want_spread = lerpf(want_spread, 0.4, a)
				want_hop = absf(sin(t * 7.5)) * (0.16 if not f.seated else 0.05) * a
				lean -= 0.05 * a
			Act.CLAP:
				var clap := sin(t * 24.0)
				want_l = lerpf(want_l, 1.25, a)
				want_r = lerpf(want_r, 1.25, a)
				want_spread = lerpf(want_spread, -0.26 + 0.12 * clap, a)
			Act.GROAN:
				want_l = lerpf(want_l, 2.6, a)
				want_r = lerpf(want_r, 2.6, a)
				want_spread = lerpf(want_spread, -0.36, a)
				lean += 0.1 * a
				look_down = 0.35 * a
			Act.GASP:
				want_l = lerpf(want_l, 1.5, a)
				want_r = lerpf(want_r, 1.7, a)
				want_spread = lerpf(want_spread, -0.2, a)
				lean += 0.08 * a
		if f.finger and f.act == Act.IDLE:
			want_r = 1.9 + 0.25 * sin(t * 1.3)  # foam finger held up
		f.arm_l = lerpf(f.arm_l, want_l, k)
		f.arm_r = lerpf(f.arm_r, want_r, k)
		f.spread = lerpf(f.spread, want_spread, k)
		f.hop = lerpf(f.hop, want_hop, clampf(delta * 14.0, 0.0, 1.0))

		# --- where to look (drone), in the body's local frame
		var local_target := f.base.affine_inverse() * target
		var neck_y := SEAT_NECK_Y if f.seated else STAND_NECK_Y
		var to_t := local_target - Vector3(0, neck_y, 0)
		var yaw_t := clampf(atan2(to_t.x, to_t.z), -1.6, 1.6)
		var pitch_t := clampf(atan2(to_t.y, Vector2(to_t.x, to_t.z).length()), -0.5, 0.6)
		var kl := clampf(delta * f.lag, 0.0, 1.0)
		f.body_yaw = lerpf(f.body_yaw, 0.0 if f.seated else yaw_t * 0.3, kl * 0.4)
		f.head_yaw = lerpf(f.head_yaw, clampf(yaw_t - f.body_yaw, -1.2, 1.2), kl)
		f.head_pitch = lerpf(f.head_pitch, pitch_t - look_down, kl)

		# --- compose transforms
		var sway := 0.025 * sin(t * 0.8) * (1.0 - a * 0.5)
		var breathe := 1.0 + 0.012 * sin(t * 1.9)
		var body_basis := Basis(Vector3.UP, f.body_yaw) * Basis(Vector3.RIGHT, lean) * Basis(Vector3.BACK, sway)
		var body := f.base * Transform3D(body_basis.scaled(Vector3(1, breathe, 1)), Vector3(0, f.hop, 0))
		if f.seated:
			_mm_seated.set_instance_transform(f.body_index, body)
		else:
			_mm_standing.set_instance_transform(f.body_index, body)
		var head_basis := Basis(Vector3.UP, f.head_yaw) * Basis(Vector3.RIGHT, -f.head_pitch)
		_mm_heads.set_instance_transform(i, body * Transform3D(head_basis, Vector3(0, neck_y * breathe, 0)))
		var sh := SEAT_SHOULDER if f.seated else STAND_SHOULDER
		var arm_r_xf := body * Transform3D(Basis(Vector3.RIGHT, -f.arm_r) * Basis(Vector3.BACK, f.spread),
			Vector3(sh.x, sh.y, sh.z))
		var arm_l_xf := body * Transform3D(Basis(Vector3.RIGHT, -f.arm_l) * Basis(Vector3.BACK, -f.spread),
			Vector3(-sh.x, sh.y, sh.z))
		_mm_arms.set_instance_transform(i * 2, arm_r_xf)
		_mm_arms.set_instance_transform(i * 2 + 1, arm_l_xf)
		if f.finger:
			_mm_fingers.set_instance_transform(f.finger_index, arm_r_xf)


func _step_act(f: Fan, delta: float) -> void:
	if f.pending != Act.IDLE:
		f.act_delay -= delta
		if f.act_delay <= 0.0:
			f.act = f.pending
			f.act_left = f.pending_left
			f.pending = Act.IDLE
			f.act_strength = maxf(f.act_strength, 0.0)
	if f.act != Act.IDLE:
		f.act_left -= delta
		var target := f.pending_strength if f.act_left > 0.0 else 0.0
		f.act_strength = lerpf(f.act_strength, target, clampf(delta * 8.0, 0.0, 1.0))
		if f.act_left <= 0.0 and f.act_strength < 0.03:
			f.act = Act.IDLE
			f.act_strength = 0.0
