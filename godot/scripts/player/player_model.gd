class_name PlayerModel
extends Node3D
## The athlete: the Quaternius mannequin (MannequinKit) in a team kit, driven by an
## AnimationTree, with the padded smart paddle in the right hand and the strike-zone ring on
## the ground. Faces local -Z. CourtPlayer calls animate() every physics frame; the model
## owns no gameplay logic.
##
## Animation graph (built in code):
##   loco   BlendSpace1D Idle / Walk / Jog_Fwd / Sprint by ground speed, time-scaled so the
##          stride matches the speed (negative = backpedal)
##   ready  Sword_Idle athletic stance, blended in when standing (fully when hittable)
##   swing  Sword_Attack scrubbed by hand: wind-up holds the back-swing frame in proportion
##          to the charge, the swing plays the strike + follow-through in SWING_ANIM_TIME.
##          Full weight on the upper body, partial on the legs (the lunge).
##   emote  one-shot after a point: Jump / Dance for the winner, Hit_Chest slump for the loser
## A SkeletonModifier3D (BodyTwist) turns the hips toward the run direction while the chest
## keeps facing the drone, and leans the body into dashes and smashes.

const RING_EXTENT := 1.75
const PADDLE_HEAD := Vector3(0, -0.36, 0)   ## paddle-local centre of the face

## Natural ground speeds (m/s) of the locomotion clips (measured from the foot travel).
const WALK_SPEED := 1.0
const JOG_SPEED := 3.2
const SPRINT_SPEED := 4.8
## Sword_Attack key times (s): guard, back-swing peak, contact, end of follow-through.
const SW_GUARD := 0.06
const SW_BACK := 0.22
const SW_CONTACT := 0.42
const SW_FOLLOW := 0.62
const SW_OVERHEAD_BACK := 0.36
const STEP_PERIOD := 0.9          ## walking.ogg holds two steps
const WALKING_SND := preload("res://assets/third_party/kenney/walking.ogg")

const UPPER_BONES := ["DEF-spine.001", "DEF-spine.002", "DEF-spine.003", "DEF-neck", "DEF-head",
	"DEF-shoulder.L", "DEF-upper_arm.L", "DEF-forearm.L", "DEF-hand.L",
	"DEF-shoulder.R", "DEF-upper_arm.R", "DEF-forearm.R", "DEF-hand.R"]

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


## Turns the lower body toward the run direction under a chest that keeps facing forward,
## and pitches the whole body (dash lean / smash arch). Angles in radians, set every frame.
class BodyTwist extends SkeletonModifier3D:
	var leg_yaw := 0.0
	var lean := 0.0
	var chest_pitch := 0.0
	var _hips := -1
	var _sp1 := -1
	var _sp3 := -1
	var _neck := -1

	func _process_modification_with_delta(_delta: float) -> void:
		var sk := get_skeleton()
		if sk == null:
			return
		if _hips < 0:
			_hips = sk.find_bone("DEF-hips")
			_sp1 = sk.find_bone("DEF-spine.001")
			_sp3 = sk.find_bone("DEF-spine.003")
			_neck = sk.find_bone("DEF-neck")
		_turn(sk, _hips, Vector3.UP, leg_yaw)
		_turn(sk, _hips, Vector3.RIGHT, lean)
		_turn(sk, _sp1, Vector3.UP, -leg_yaw * 0.55)
		_turn(sk, _sp3, Vector3.UP, -leg_yaw * 0.3)
		_turn(sk, _sp3, Vector3.RIGHT, chest_pitch)
		_turn(sk, _neck, Vector3.UP, -leg_yaw * 0.15)

	## Rotates [param bone] by [param angle] about a skeleton-space axis.
	static func _turn(sk: Skeleton3D, bone: int, axis: Vector3, angle: float) -> void:
		if bone < 0 or absf(angle) < 0.0005:
			return
		var parent := sk.get_bone_parent(bone)
		var pb := sk.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis()
		var local_axis := (pb.inverse() * axis).normalized()
		sk.set_bone_pose_rotation(bone, Quaternion(local_axis, angle) * sk.get_bone_pose_rotation(bone))


var team_color: Color = Court.COLOR_NEUTRAL
var side := 0

var _rig: Node3D
var _tree: AnimationTree
var _twist: BodyTwist
var _paddle: Node3D
var _edge_mat: StandardMaterial3D
var _ring_mat: ShaderMaterial
var _body: MeshInstance3D
var _steps: AudioStreamPlayer3D

var _speed := 0.0
var _leg_yaw := 0.0
var _ready_w := 0.0
var _swing_w := 0.0
var _swing_t := SW_GUARD
var _lean := 0.0
var _chest := 0.0
var _emote_w := 0.0
var _emote_left := 0.0
var _emote_hop := false
var _emote_clock := 0.0
var _ring_strength := 0.0
var _time := 0.0
var _flash := 0.0
var _glow := 0.4


## [param p_side] (+1 / -1) lets the athlete react to points won and lost (0 = never).
func build(color: Color, p_side: int = 0) -> void:
	team_color = color
	side = p_side
	_rig = MannequinKit.instantiate()
	_rig.name = "Mannequin"
	_rig.rotation.y = PI   # the mannequin faces +Z
	add_child(_rig)
	_body = MannequinKit.mesh_instance(_rig)
	MannequinKit.dress(_body, {
		"top": color.darkened(0.12), "bottom": Color(0.06, 0.07, 0.1), "accent": color,
		"skin": Color(0.78, 0.58, 0.45) if p_side >= 0 else Color(0.55, 0.38, 0.27),
		"hair": Color(0.07, 0.05, 0.04), "shoe": Color(0.93, 0.94, 0.96),
		"visor": 1.0, "glow": _glow, "long": 0.0, "scarf": 0.0,
	})
	var skel := MannequinKit.skeleton(_rig)
	_build_tree(MannequinKit.anim_player(_rig))
	_twist = BodyTwist.new()
	_twist.name = "BodyTwist"
	skel.add_child(_twist)
	_build_paddle(skel, color)
	_build_ring(color)
	_steps = AudioStreamPlayer3D.new()
	_steps.name = "Footsteps"
	_steps.stream = WALKING_SND
	_steps.unit_size = 4.0
	_steps.max_db = -6.0
	_steps.volume_db = -14.0
	add_child(_steps)
	if side != 0 and not Events.point_scored.is_connected(_on_point_scored):
		Events.point_scored.connect(_on_point_scored)


func _build_tree(ap: AnimationPlayer) -> void:
	for nm: String in ["Sword_Idle"]:
		ap.get_animation(nm).loop_mode = Animation.LOOP_PINGPONG
	var bt := AnimationNodeBlendTree.new()
	var loco := AnimationNodeBlendSpace1D.new()
	loco.min_space = 0.0
	loco.max_space = 10.0
	loco.add_blend_point(_clip("Idle"), 0.0)
	loco.add_blend_point(_clip("Walk"), WALK_SPEED)
	loco.add_blend_point(_clip("Jog_Fwd"), JOG_SPEED)
	loco.add_blend_point(_clip("Sprint"), SPRINT_SPEED)
	bt.add_node("loco", loco, Vector2(0, 0))
	bt.add_node("loco_rate", AnimationNodeTimeScale.new(), Vector2(200, 0))
	bt.connect_node("loco_rate", 0, "loco")
	bt.add_node("ready_clip", _clip("Sword_Idle"), Vector2(200, 150))
	bt.add_node("ready", AnimationNodeBlend2.new(), Vector2(400, 0))
	bt.connect_node("ready", 0, "loco_rate")
	bt.connect_node("ready", 1, "ready_clip")
	# Sword_Attack, frozen (time scale 0) and positioned every frame through a seek. A node
	# output feeds one input only, so the upper-body and the leg blend get a chain each.
	for sfx: String in ["", "_b"]:
		bt.add_node("swing_clip" + sfx, _clip("Sword_Attack"), Vector2(0, 300))
		bt.add_node("swing_seek" + sfx, AnimationNodeTimeSeek.new(), Vector2(200, 300))
		bt.connect_node("swing_seek" + sfx, 0, "swing_clip" + sfx)
		bt.add_node("swing_hold" + sfx, AnimationNodeTimeScale.new(), Vector2(400, 300))
		bt.connect_node("swing_hold" + sfx, 0, "swing_seek" + sfx)
	var upper := AnimationNodeBlend2.new()
	upper.filter_enabled = true
	for b: String in UPPER_BONES:
		upper.set_filter_path(NodePath("Rig/Skeleton3D:" + b), true)
	bt.add_node("swing_upper", upper, Vector2(600, 0))
	bt.connect_node("swing_upper", 0, "ready")
	bt.connect_node("swing_upper", 1, "swing_hold")
	bt.add_node("swing_legs", AnimationNodeBlend2.new(), Vector2(800, 0))
	bt.connect_node("swing_legs", 0, "swing_upper")
	bt.connect_node("swing_legs", 1, "swing_hold_b")
	bt.add_node("emote_clip", _clip("Dance"), Vector2(800, 300))
	bt.add_node("emote_seek", AnimationNodeTimeSeek.new(), Vector2(1000, 300))
	bt.connect_node("emote_seek", 0, "emote_clip")
	bt.add_node("emote_rate", AnimationNodeTimeScale.new(), Vector2(1200, 300))
	bt.connect_node("emote_rate", 0, "emote_seek")
	bt.add_node("emote", AnimationNodeBlend2.new(), Vector2(1200, 0))
	bt.connect_node("emote", 0, "swing_legs")
	bt.connect_node("emote", 1, "emote_rate")
	bt.connect_node("output", 0, "emote")

	_tree = AnimationTree.new()
	_tree.name = "AnimationTree"
	_rig.add_child(_tree)
	_tree.tree_root = bt
	_tree.root_node = NodePath("..")
	_tree.anim_player = _tree.get_path_to(ap)
	_tree.set("parameters/swing_hold/scale", 0.0)
	_tree.set("parameters/swing_hold_b/scale", 0.0)
	_tree.set("parameters/emote_rate/scale", 1.0)
	_tree.set("parameters/swing_seek/seek_request", SW_GUARD)
	_tree.active = true


func _clip(nm: String) -> AnimationNodeAnimation:
	var a := AnimationNodeAnimation.new()
	a.animation = nm
	return a


## The padded smart paddle, gripped in the right fist like a racket.
func _build_paddle(skel: Skeleton3D, color: Color) -> void:
	var grip := BoneAttachment3D.new()
	grip.name = "Grip"
	grip.bone_name = "DEF-hand.R"
	skel.add_child(grip)
	_paddle = Node3D.new()
	_paddle.name = "Paddle"
	# Hand bone: +Y runs along the fingers, +Z out of the thumb side. The shaft (paddle -Y)
	# leaves the fist on the thumb side, the face normal (paddle X) matches the palm's.
	_paddle.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.RIGHT, 0.35),
		Vector3(0.0, 0.085, -0.03))
	grip.add_child(_paddle)
	var dark := _mat(Color(0.12, 0.12, 0.14), 0.5)
	_mesh(_paddle, _cyl(0.018, 0.02, 0.2), dark, Vector3(0, -0.06, 0))
	_mesh(_paddle, _cyl(0.026, 0.026, 0.04), _mat(Color(0.3, 0.3, 0.34), 0.4), Vector3(0, -0.17, 0))
	var pad := _mat(Color(0.16, 0.17, 0.2), 0.85)
	var face := _mat(color.darkened(0.55), 0.7)
	var disc := Vector3(0, 0, PI * 0.5)
	var oval := Vector3(1.25, 1.0, 1.0)
	_mesh(_paddle, _cyl(0.165, 0.165, 0.045), pad, PADDLE_HEAD, disc, oval)
	_mesh(_paddle, _cyl(0.13, 0.13, 0.05), face, PADDLE_HEAD, disc, oval)
	_edge_mat = _mat(color, 0.3)
	_edge_mat.emission_enabled = true
	_edge_mat.emission = color
	_edge_mat.emission_energy_multiplier = 0.8
	var torus := TorusMesh.new()
	torus.inner_radius = 0.158
	torus.outer_radius = 0.182
	torus.rings = 24
	torus.ring_segments = 8
	_mesh(_paddle, torus, _edge_mat, PADDLE_HEAD, disc, oval)


func _build_ring(color: Color) -> void:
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
	_speed = lerpf(_speed, speed, 1.0 - exp(-12.0 * dt))

	# Legs follow the run direction; running backwards plays the stride in reverse.
	var leg_yaw := 0.0
	var dir_sign := 1.0
	if speed > 0.6:
		var mv_yaw := atan2(-local_vel.x, -local_vel.z)
		if absf(mv_yaw) > PI * 0.5 + 0.2:
			mv_yaw = wrapf(mv_yaw + PI, -PI, PI)
			dir_sign = -1.0
		leg_yaw = clampf(mv_yaw, -1.3, 1.3)
	_leg_yaw = lerp_angle(_leg_yaw, leg_yaw, 1.0 - exp(-12.0 * dt))

	var s := _speed
	_tree.set("parameters/loco/blend_position", s)
	var natural := WALK_SPEED
	if s > JOG_SPEED:
		natural = lerpf(JOG_SPEED, SPRINT_SPEED, clampf((s - JOG_SPEED) / (SPRINT_SPEED - JOG_SPEED), 0.0, 1.0))
	elif s > WALK_SPEED:
		natural = lerpf(WALK_SPEED, JOG_SPEED, (s - WALK_SPEED) / (JOG_SPEED - WALK_SPEED))
	var rate := clampf(s / natural, 0.6, 1.5) if s > 0.3 else 1.0
	if s > SPRINT_SPEED:
		rate = clampf(s / SPRINT_SPEED, 1.0, 1.6)
	_tree.set("parameters/loco_rate/scale", rate * dir_sign)

	# Ready stance when standing (fully when the drone is on the strings).
	var gait := clampf(s / JOG_SPEED, 0.0, 1.0)
	var ready_target := (1.0 if hittable or charge > 0.0 else 0.6) * (1.0 - gait)
	_ready_w = move_toward(_ready_w, ready_target, dt * 4.0)
	_tree.set("parameters/ready/blend_amount", _ready_w)

	# Wind-up / swing: scrub Sword_Attack.
	var swing_target := 0.0
	var leg_amount := 0.0
	if swing_u >= 0.0:
		var x := clampf(swing_u / 0.6, 0.0, 1.0)
		var e := 1.0 - (1.0 - x) * (1.0 - x)
		var back := SW_OVERHEAD_BACK if overhead else SW_BACK
		_swing_t = lerpf(back, SW_FOLLOW, e)
		swing_target = 1.0 - smoothstep(0.7, 1.0, swing_u)
		leg_amount = 0.45 * swing_target
		_swing_w = swing_target   # snap: the strike must read immediately
	elif charge > 0.0:
		var back := SW_OVERHEAD_BACK if overhead else SW_BACK
		_swing_t = lerpf(SW_GUARD + 0.08, back, sqrt(charge))
		swing_target = 1.0
		leg_amount = 0.25
		_swing_w = move_toward(_swing_w, swing_target, dt * 9.0)
	else:
		_swing_w = move_toward(_swing_w, 0.0, dt * 5.0)
	_tree.set("parameters/swing_seek/seek_request", _swing_t)
	_tree.set("parameters/swing_seek_b/seek_request", _swing_t)
	_tree.set("parameters/swing_upper/blend_amount", _swing_w)
	_tree.set("parameters/swing_legs/blend_amount", maxf(leg_amount, _swing_w * 0.2) * (1.0 - gait * 0.7))

	# Body lean: into dashes, arched back on a smash wind-up, over the ball on the strike.
	var lean_t := 0.0
	var chest_t := 0.0
	if dashing:
		lean_t = 0.3
	elif s > JOG_SPEED:
		lean_t = 0.1 * dir_sign
	if overhead:
		if swing_u >= 0.0:
			chest_t = lerpf(-0.35, 0.3, clampf(swing_u / 0.4, 0.0, 1.0)) * (1.0 - smoothstep(0.6, 1.0, swing_u))
		elif charge > 0.0:
			chest_t = -0.4 * charge
	_lean = lerpf(_lean, lean_t, 1.0 - exp(-10.0 * dt))
	_chest = lerpf(_chest, chest_t, 1.0 - exp(-16.0 * dt))

	# Emote after a point: cancelled as soon as the athlete has to play.
	if _emote_left > 0.0:
		_emote_left -= dt
		if speed > 1.5 or charge > 0.0 or swing_u >= 0.0:
			_emote_left = 0.0
	_emote_w = move_toward(_emote_w, 1.0 if _emote_left > 0.0 else 0.0, dt * (5.0 if _emote_left > 0.0 else 3.0))
	_tree.set("parameters/emote/blend_amount", _emote_w)
	_emote_clock += dt
	var hop := 0.0
	if _emote_hop and _emote_w > 0.0:
		hop = absf(sin(_emote_clock * 5.2)) * 0.22 * _emote_w
	_rig.position.y = hop

	_twist.leg_yaw = _leg_yaw * (1.0 - _emote_w)
	_twist.lean = _lean
	_twist.chest_pitch = _chest

	_update_steps(s, hop)

	# Paddle glow + strike-zone ring ---------------------------------------
	if swing_u >= 0.0 and swing_u < 0.05:
		_flash = 1.0
	_flash = move_toward(_flash, 0.0, dt * 4.0)
	_edge_mat.emission_energy_multiplier = 0.7 + charge * 4.5 + _flash * 3.0
	_ring_strength = move_toward(_ring_strength, 1.0 if hittable else 0.0, dt * 6.0)
	var pulse := 0.85 + 0.15 * sin(_time * 14.0)
	_ring_mat.set_shader_parameter("strength", _ring_strength * pulse)
	_ring_mat.set_shader_parameter("charge", charge)
	var glow := 0.4 + _ring_strength * 1.2 + charge * 0.8
	if absf(glow - _glow) > 0.02:
		_glow = glow
		_body.set_instance_shader_parameter("f_glow", _glow)


func _update_steps(speed: float, hop: float) -> void:
	if _steps == null or not _steps.is_inside_tree():
		return
	var moving := speed > 1.2 and hop <= 0.0
	if moving:
		# walking.ogg = two steps per STEP_PERIOD; one jog/sprint cycle is two steps too.
		var cycle := 0.917 * JOG_SPEED / clampf(speed, JOG_SPEED * 0.8, SPRINT_SPEED * 1.3)
		_steps.pitch_scale = clampf(STEP_PERIOD / cycle, 0.8, 1.6) * (0.97 + 0.06 * sin(_time * 1.7))
		_steps.volume_db = lerpf(-20.0, -10.0, clampf(speed / SPRINT_SPEED, 0.0, 1.0))
		if not _steps.playing:
			_steps.play(randf() * STEP_PERIOD)
	elif _steps.playing:
		_steps.stop()


func _on_point_scored(winner: int, _reason: String, _pos: Vector3) -> void:
	if not is_inside_tree():
		return
	var clip := _tree.tree_root.get_node("emote_clip") as AnimationNodeAnimation
	if winner == side:
		var dance := randf() < 0.35
		clip.animation = "Dance" if dance else "Jump"
		_emote_hop = not dance
		_tree.set("parameters/emote_rate/scale", 1.0)
		_emote_left = 1.3
	else:
		clip.animation = "Hit_Chest"
		_emote_hop = false
		# Hit_Chest is 0.33 s: play it slowly and hold the slumped end pose.
		_tree.set("parameters/emote_rate/scale", 0.35)
		_emote_left = 1.1
	_emote_clock = 0.0
	_tree.set("parameters/emote_seek/seek_request", 0.0)


## Contact feedback: the paddle edge flares (strength 0..1).
func contact_flash(strength: float) -> void:
	_flash = maxf(_flash, 1.0 + strength)


## World position of the paddle head (for effects).
func paddle_head_position() -> Vector3:
	return _paddle.global_transform * PADDLE_HEAD


# --- builders ---------------------------------------------------------------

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


func _cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = 12
	m.rings = 1
	return m
