class_name PlayerModel
extends Node3D
## Procedural low-poly athlete built from primitives, with a padded smart paddle and the
## strike-zone ring on the ground. Faces local -Z. Animated every frame by CourtPlayer
## through animate(); owns no gameplay logic.

const HIP_HEIGHT := 0.98
const THIGH_LEN := 0.46
const SHIN_LEN := 0.45
const UPPER_ARM_LEN := 0.29
const FOREARM_LEN := 0.27
const RING_EXTENT := 1.75

const RING_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 color : source_color = vec4(1.0);
uniform float strength = 0.0;
uniform float charge = 0.0;
uniform float radius = 1.5;
uniform float extent = 1.75;

void fragment() {
	vec2 p = (UV - 0.5) * 2.0 * extent;
	float r = length(p);
	float ring = 1.0 - smoothstep(0.012, 0.045, abs(r - radius));
	float inner = (1.0 - smoothstep(radius - 0.03, radius, r)) * (0.04 + 0.5 * r / radius);
	float ang01 = fract(atan(p.x, -p.y) / 6.2831853 + 1.0);
	float band = 1.0 - smoothstep(0.018, 0.045, abs(r - (radius - 0.15)));
	float arc = band * step(ang01, charge) * step(0.001, charge);
	float alpha = ring * (0.13 + 0.72 * strength) + inner * 0.22 * strength + arc * 0.7;
	ALBEDO = mix(color.rgb, vec3(1.0), arc * 0.4) * (1.0 + strength * 1.2 + arc);
	ALPHA = clamp(alpha, 0.0, 1.0);
}
"""

var team_color: Color = Court.COLOR_NEUTRAL

var _root: Node3D      ## hips height / bob
var _pelvis: Node3D    ## lower-body yaw (legs turn toward the run direction)
var _spine: Node3D
var _head: Node3D
var _sh_l: Node3D
var _sh_r: Node3D
var _el_l: Node3D
var _el_r: Node3D
var _hip_l: Node3D
var _hip_r: Node3D
var _kn_l: Node3D
var _kn_r: Node3D
var _paddle: Node3D
var _edge_mat: StandardMaterial3D
var _visor_mat: StandardMaterial3D
var _ring_mat: ShaderMaterial

var _phase := 0.0
var _gait := 0.0
var _ring_strength := 0.0
var _time := 0.0
var _flash := 0.0


func build(color: Color) -> void:
	team_color = color
	var jersey := _mat(color.darkened(0.15), 0.65)
	var jersey_trim := _mat(color.lightened(0.35), 0.5)
	var skin := _mat(Color(0.86, 0.66, 0.52), 0.6)
	var shorts := _mat(Color(0.07, 0.08, 0.12), 0.8)
	var shoe := _mat(Color(0.92, 0.93, 0.95), 0.5)
	var sole := _mat(color, 0.4)
	sole.emission_enabled = true
	sole.emission = color
	sole.emission_energy_multiplier = 1.2
	var dark := _mat(Color(0.12, 0.12, 0.14), 0.5)

	_root = _node(self, "Root", Vector3(0, HIP_HEIGHT, 0))
	_pelvis = _node(_root, "Pelvis", Vector3.ZERO)
	_mesh(_pelvis, _cyl(0.165, 0.15, 0.22), shorts, Vector3(0, 0.02, 0), Vector3.ZERO, Vector3(1.0, 1.0, 0.78))

	# Legs
	for i in 2:
		var sx := -1.0 if i == 0 else 1.0
		var hip := _node(_pelvis, "Hip%d" % i, Vector3(0.1 * sx, -0.04, 0))
		_mesh(hip, _cyl(0.085, 0.07, 0.24), shorts, Vector3(0, -0.1, 0))
		_mesh(hip, _capsule(0.068, THIGH_LEN + 0.06), skin, Vector3(0, -THIGH_LEN * 0.5, 0))
		var knee := _node(hip, "Knee", Vector3(0, -THIGH_LEN, 0))
		_mesh(knee, _capsule(0.058, SHIN_LEN + 0.04), skin, Vector3(0, -SHIN_LEN * 0.5, 0))
		_mesh(knee, _cyl(0.062, 0.058, 0.12), shoe, Vector3(0, -SHIN_LEN + 0.07, 0))
		_mesh(knee, _box(Vector3(0.11, 0.08, 0.27)), shoe, Vector3(0, -SHIN_LEN - 0.01, -0.06))
		_mesh(knee, _box(Vector3(0.115, 0.025, 0.28)), sole, Vector3(0, -SHIN_LEN - 0.05, -0.06))
		if i == 0:
			_hip_l = hip
			_kn_l = knee
		else:
			_hip_r = hip
			_kn_r = knee

	# Torso
	_spine = _node(_root, "Spine", Vector3(0, 0.06, 0))
	_mesh(_spine, _capsule(0.17, 0.62), jersey, Vector3(0, 0.27, 0), Vector3.ZERO, Vector3(1.12, 1.0, 0.72))
	_mesh(_spine, _box(Vector3(0.36, 0.05, 0.21)), jersey_trim, Vector3(0, 0.06, 0))
	_mesh(_spine, _cyl(0.06, 0.055, 0.1), skin, Vector3(0, 0.6, 0))

	_head = _node(_spine, "Head", Vector3(0, 0.66, 0))
	_mesh(_head, _sphere(0.115), skin, Vector3(0, 0.05, 0), Vector3.ZERO, Vector3(0.95, 1.08, 1.0))
	_mesh(_head, _sphere(0.122), dark, Vector3(0, 0.1, 0.012), Vector3.ZERO, Vector3(1.0, 0.75, 1.0))
	_visor_mat = _mat(Color(0.03, 0.04, 0.06), 0.08)
	_visor_mat.metallic = 0.7
	_visor_mat.emission_enabled = true
	_visor_mat.emission = color
	_visor_mat.emission_energy_multiplier = 0.35
	_mesh(_head, _sphere(0.1), _visor_mat, Vector3(0, 0.055, -0.045), Vector3.ZERO, Vector3(1.08, 0.45, 0.85))
	_mesh(_head, _box(Vector3(0.24, 0.025, 0.2)), jersey_trim, Vector3(0, 0.125, -0.01))

	# Arms
	for i in 2:
		var sx := -1.0 if i == 0 else 1.0
		var sh := _node(_spine, "Shoulder%d" % i, Vector3(0.235 * sx, 0.5, 0))
		_mesh(sh, _sphere(0.07), jersey, Vector3.ZERO)
		_mesh(sh, _capsule(0.05, UPPER_ARM_LEN + 0.05), skin, Vector3(0, -UPPER_ARM_LEN * 0.5, 0))
		var el := _node(sh, "Elbow", Vector3(0, -UPPER_ARM_LEN, 0))
		_mesh(el, _capsule(0.043, FOREARM_LEN + 0.04), skin, Vector3(0, -FOREARM_LEN * 0.5, 0))
		_mesh(el, _cyl(0.05, 0.05, 0.06), sole, Vector3(0, -FOREARM_LEN + 0.05, 0))
		_mesh(el, _sphere(0.048), skin, Vector3(0, -FOREARM_LEN - 0.02, 0))
		if i == 0:
			_sh_l = sh
			_el_l = el
		else:
			_sh_r = sh
			_el_r = el

	# Paddle in the right hand: points forward/up from the grip at rest.
	_paddle = _node(_el_r, "Paddle", Vector3(0, -FOREARM_LEN - 0.02, 0))
	_paddle.rotation = Vector3(1.75, 0, 0)
	_mesh(_paddle, _cyl(0.018, 0.02, 0.2), dark, Vector3(0, -0.08, 0))
	_mesh(_paddle, _cyl(0.026, 0.026, 0.04), _mat(Color(0.3, 0.3, 0.34), 0.4), Vector3(0, -0.19, 0))
	var pad := _mat(Color(0.16, 0.17, 0.2), 0.85)
	var face := _mat(color.darkened(0.55), 0.7)
	_mesh(_paddle, _cyl(0.165, 0.165, 0.045), pad, Vector3(0, -0.36, 0), Vector3(0, 0, PI * 0.5), Vector3(1.25, 1.0, 1.0))
	_mesh(_paddle, _cyl(0.13, 0.13, 0.05), face, Vector3(0, -0.36, 0), Vector3(0, 0, PI * 0.5), Vector3(1.25, 1.0, 1.0))
	_edge_mat = _mat(color, 0.3)
	_edge_mat.emission_enabled = true
	_edge_mat.emission = color
	_edge_mat.emission_energy_multiplier = 0.8
	var torus := TorusMesh.new()
	torus.inner_radius = 0.158
	torus.outer_radius = 0.182
	torus.rings = 24
	torus.ring_segments = 8
	_mesh(_paddle, torus, _edge_mat, Vector3(0, -0.36, 0), Vector3(0, 0, PI * 0.5), Vector3(1.25, 1.0, 1.0))

	# Strike-zone ring on the ground.
	var ring := MeshInstance3D.new()
	ring.name = "StrikeZone"
	var plane := PlaneMesh.new()
	plane.size = Vector2(RING_EXTENT * 2.0, RING_EXTENT * 2.0)
	ring.mesh = plane
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sh_res := Shader.new()
	sh_res.code = RING_SHADER
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = sh_res
	_ring_mat.set_shader_parameter("color", color)
	_ring_mat.set_shader_parameter("radius", Court.REACH_RADIUS)
	_ring_mat.set_shader_parameter("extent", RING_EXTENT)
	ring.material_override = _ring_mat
	ring.position = Vector3(0, 0.025, 0)
	add_child(ring)


## Called every physics frame.
## local_vel: velocity in the model's frame (-Z forward). charge: 0..1 wind-up.
## swing_u: 0..1 progress of the swing animation, or -1 when not swinging.
## overhead: use the overhead (smash) swing instead of the forehand.
func animate(dt: float, local_vel: Vector3, charge: float, swing_u: float, overhead: bool,
		dashing: bool, hittable: bool) -> void:
	_time += dt
	var speed := Vector2(local_vel.x, local_vel.z).length()
	var sn := clampf(speed / 5.5, 0.0, 1.3)
	_gait = move_toward(_gait, sn, dt * 5.0)
	if _gait > 0.02:
		_phase = wrapf(_phase + dt * TAU * (0.95 + speed * 0.3), 0.0, TAU)

	# Lower body turns toward the run direction (backpedal = reversed gait).
	var leg_yaw := 0.0
	var dir_sign := 1.0
	if speed > 0.5:
		var mv_yaw := atan2(-local_vel.x, -local_vel.z)
		if absf(mv_yaw) > PI * 0.5 + 0.25:
			mv_yaw = wrapf(mv_yaw + PI, -PI, PI)
			dir_sign = -1.0
		leg_yaw = clampf(mv_yaw, -1.25, 1.25)
	var k := 1.0 - exp(-14.0 * dt)
	_pelvis.rotation.y = lerp_angle(_pelvis.rotation.y, leg_yaw, k)

	var wind := charge if swing_u < 0.0 else 0.0
	var crouch := 0.35 + 0.35 * wind
	var s := sin(_phase)
	var c := cos(_phase)
	var amp := 0.7 * _gait
	var g := _gait

	# Base (run / ready) pose -------------------------------------------------
	var hip_l := Vector3(crouch * 0.6 * (1.0 - g) + s * amp * dir_sign, 0, -0.04)
	var hip_r := Vector3(crouch * 0.6 * (1.0 - g) - s * amp * dir_sign, 0, 0.04)
	var kn_l := Vector3(-(crouch * (1.0 - g) + 0.15 * g + maxf(0.0, c * dir_sign) * 1.15 * g), 0, 0)
	var kn_r := Vector3(-(crouch * (1.0 - g) + 0.15 * g + maxf(0.0, -c * dir_sign) * 1.15 * g), 0, 0)
	var sh_l := Vector3(-s * amp * 0.85 * dir_sign + 0.25 * (1.0 - g), 0, -0.14)
	var sh_r := Vector3(s * amp * 0.85 * dir_sign + 0.35 * (1.0 - g), 0, 0.16)
	var el_l := Vector3(0.55 + 0.6 * g, 0, 0)
	var el_r := Vector3(0.75 + 0.5 * g, 0, 0)
	var spine := Vector3(-0.1 - 0.12 * g * dir_sign - crouch * 0.15, s * 0.12 * g, 0)
	var lean_side := clampf(local_vel.x / 5.5, -1.0, 1.0) * 0.12
	spine.z = -lean_side
	if dashing:
		spine.x -= 0.25
		hip_l.x += 0.3
		kn_r.x -= 0.3
	var bob := absf(c) * 0.05 * g
	var root_y := HIP_HEIGHT - crouch * 0.07 * (1.0 - g) - 0.03 * g + bob

	# Wind-up overlay -------------------------------------------------------
	if wind > 0.0:
		var w := wind
		if overhead:
			sh_r = sh_r.lerp(Vector3(-2.7, 0, 0.35), w)
			el_r = el_r.lerp(Vector3(1.5, 0, 0), w)
			sh_l = sh_l.lerp(Vector3(-2.3, 0, -0.2), w)
			el_l = el_l.lerp(Vector3(0.2, 0, 0), w)
			spine = spine.lerp(Vector3(0.2, -0.45, 0), w)
		else:
			sh_r = sh_r.lerp(Vector3(-0.55, 0, 1.15), w)
			el_r = el_r.lerp(Vector3(0.65, 0, 0), w)
			sh_l = sh_l.lerp(Vector3(0.95, 0, -0.35), w)
			el_l = el_l.lerp(Vector3(0.35, 0, 0), w)
			spine = spine.lerp(Vector3(-0.2, -0.75, 0), w)

	# Swing overlay ---------------------------------------------------------
	if swing_u >= 0.0:
		var e := 1.0 - pow(1.0 - clampf(swing_u / 0.55, 0.0, 1.0), 3.0)
		var hold := 1.0 - smoothstep(0.6, 1.0, swing_u)
		var tsh: Vector3
		var tel: Vector3
		var tsp: Vector3
		if overhead:
			tsh = Vector3(lerpf(-2.7, 1.0, e), 0, lerpf(0.35, -0.1, e))
			tel = Vector3(lerpf(1.5, 0.15, e), 0, 0)
			tsp = Vector3(lerpf(0.2, -0.45, e), lerpf(-0.45, 0.35, e), 0)
			sh_l = sh_l.lerp(Vector3(0.4, 0, -0.3), hold)
		else:
			tsh = Vector3(lerpf(-0.55, 1.35, e), 0, lerpf(1.15, 0.35, e))
			tel = Vector3(lerpf(0.65, 0.25, e), 0, 0)
			tsp = Vector3(-0.2, lerpf(-0.75, 0.7, e), 0)
			sh_l = sh_l.lerp(Vector3(0.3, 0, -0.6), hold)
		sh_r = sh_r.lerp(tsh, hold)
		el_r = el_r.lerp(tel, hold)
		spine = spine.lerp(tsp, hold)

	var ka := 1.0 - exp(-(38.0 if swing_u >= 0.0 else 20.0) * dt)
	var kl := 1.0 - exp(-26.0 * dt)
	_hip_l.rotation = _hip_l.rotation.lerp(hip_l, kl)
	_hip_r.rotation = _hip_r.rotation.lerp(hip_r, kl)
	_kn_l.rotation = _kn_l.rotation.lerp(kn_l, kl)
	_kn_r.rotation = _kn_r.rotation.lerp(kn_r, kl)
	_sh_l.rotation = _sh_l.rotation.lerp(sh_l, ka)
	_sh_r.rotation = _sh_r.rotation.lerp(sh_r, ka)
	_el_l.rotation = _el_l.rotation.lerp(el_l, ka)
	_el_r.rotation = _el_r.rotation.lerp(el_r, ka)
	_spine.rotation = _spine.rotation.lerp(spine, ka)
	_head.rotation = Vector3(-_spine.rotation.x * 0.6, -_spine.rotation.y * 0.5, 0)
	_root.position.y = lerpf(_root.position.y, root_y, kl)

	# Paddle glow + strike-zone ring ---------------------------------------
	if swing_u >= 0.0 and swing_u < 0.05:
		_flash = 1.0
	_flash = move_toward(_flash, 0.0, dt * 4.0)
	_edge_mat.emission_energy_multiplier = 0.7 + charge * 4.5 + _flash * 3.0
	_ring_strength = move_toward(_ring_strength, 1.0 if hittable else 0.0, dt * 6.0)
	var pulse := 0.85 + 0.15 * sin(_time * 14.0)
	_ring_mat.set_shader_parameter("strength", _ring_strength * pulse)
	_ring_mat.set_shader_parameter("charge", charge)
	_visor_mat.emission_energy_multiplier = 0.35 + _ring_strength * 0.8


## Contact feedback: the paddle edge flares (strength 0..1).
func contact_flash(strength: float) -> void:
	_flash = maxf(_flash, 1.0 + strength)


## World position of the paddle head (for effects).
func paddle_head_position() -> Vector3:
	return _paddle.global_transform * Vector3(0, -0.36, 0)


# --- builders ---------------------------------------------------------------

func _node(parent: Node3D, n: String, pos: Vector3) -> Node3D:
	var nd := Node3D.new()
	nd.name = n
	nd.position = pos
	parent.add_child(nd)
	return nd


func _mesh(parent: Node3D, m: Mesh, mat: Material, pos: Vector3, rot: Vector3 = Vector3.ZERO,
		scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	parent.add_child(mi)
	return mi


func _mat(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m


func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = maxf(h, r * 2.0 + 0.01)
	m.radial_segments = 10
	m.rings = 4
	return m


func _cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = 12
	m.rings = 1
	return m


func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 14
	m.rings = 7
	return m


func _box(sz: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = sz
	return m
