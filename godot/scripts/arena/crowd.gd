class_name Crowd
extends Node3D
## A small park crowd (~36 spectators) plus its procedural sound.
##
## Spectators are Quaternius mannequins (MannequinKit) sitting on the benches and standing
## along the outside of the fence, all sharing one mesh and one material; clothes, skin and
## hair colours are per-instance shader parameters, team fans wear a scarf in their side's
## colour. Each person has an AnimationPlayer driven by hand (manual process mode): people
## near the camera animate every frame, the rest every 2nd or 3rd frame, staggered, so the
## crowd costs little CPU. No shadows. Heads follow the drone (LookAtModifier3D on DEF-head).
##
## Behaviour: idle / chatting loops, cheer (jump, dance; seated fans stand up for big
## points), "clap" (animated chatting), groan (Hit_Chest slump) on a NET, gasp at close line
## calls; team fans react for their side, long rallies get bigger reactions.
## Audio: murmur bed + cheer / applause / groan / ooh one-shots on the "Crowd" bus
## (created at runtime, volume from the Settings menu).
##
## Listens: Events.point_scored, line_call, rally_changed, match_started, match_ended.

const BUS_NAME := "Crowd"
const SND_MURMUR := "res://audio/crowd_murmur.wav"
const SND_CHEER := "res://audio/crowd_cheer.wav"
const SND_APPLAUSE := "res://audio/crowd_applause.wav"
const SND_GROAN := "res://audio/crowd_groan.wav"
const SND_OOH := "res://audio/crowd_ooh.wav"

## Seated mannequin: the feet (root) sit this far in front of the bench's seat centre.
const SEAT_FORWARD := 0.3
const STAND_UP_FORWARD := 0.25   ## extra step forward when a seated fan jumps up
const BLEND := 0.35
const NEAR_DIST := 11.0          ## closer than this to the camera: animate every frame
const MID_DIST := 17.0           ## closer than this: every 2nd frame, else every 3rd

enum Act { IDLE, CHEER, CLAP, GROAN, GASP }


class Fan:
	var base: Transform3D
	var seated := false
	var team := 0                ## 0 neutral, +1 near-side fan, -1 far-side fan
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
	var idle_anim := "Idle"
	var anim := ""
	var hop := 0.0               ## jump height (m) while cheering with "Jump"
	var stand := 0.0             ## 0 seated .. 1 stood up in front of the bench
	var stand_target := 0.0
	var stride := 1
	var acc := 0.0
	var node: Node3D
	var ap: AnimationPlayer
	var look: LookAtModifier3D


var drone: Node3D

var _fans: Array[Fan] = []
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _frame := 0
var _lod_t := 0.0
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
	_place_fans()
	_build_people()
	_build_audio()
	Events.point_scored.connect(_on_point_scored)
	Events.line_call.connect(_on_line_call)
	Events.rally_changed.connect(_on_rally_changed)
	Events.match_started.connect(_on_match_started)
	Events.match_ended.connect(_on_match_ended)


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
			f.base = bxf * Transform3D(Basis.IDENTITY, Vector3(off, 0, SEAT_FORWARD))
	# The referee at the console (bench behind the table, facing the court).
	var ref := _new_fan(true, 0)
	ref.referee = true
	ref.base = Transform3D(Basis(Vector3.UP, deg_to_rad(-90.0)), Vector3(hx - 0.7 + 0.6, 0, 1.6)) \
		* Transform3D(Basis.IDENTITY, Vector3(0.0, 0, SEAT_FORWARD))

	# Standing along the outside of the fence, in little groups.
	var y := -0.02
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
	if seated:
		f.idle_anim = "Sitting_Talking" if _rng.randf() < 0.35 else "Sitting_Idle"
	else:
		f.idle_anim = "Idle_Talking" if _rng.randf() < 0.3 else "Idle"
	_fans.append(f)
	return f


# ======================================================================== people

func _build_people() -> void:
	var shirts: Array[Color] = [
		Color(0.85, 0.2, 0.22), Color(0.95, 0.95, 0.93), Color(0.15, 0.4, 0.75), Color(0.2, 0.55, 0.3),
		Color(0.95, 0.75, 0.2), Color(0.45, 0.25, 0.55), Color(0.25, 0.25, 0.28), Color(0.9, 0.5, 0.6),
		Color(0.55, 0.6, 0.65), Color(0.1, 0.55, 0.6), Color(0.75, 0.4, 0.15), Color(0.35, 0.3, 0.22),
	]
	var pants: Array[Color] = [Color(0.16, 0.22, 0.36), Color(0.08, 0.08, 0.09), Color(0.52, 0.47, 0.34),
		Color(0.32, 0.33, 0.35), Color(0.2, 0.26, 0.42)]
	var hair: Array[Color] = [Color(0.1, 0.07, 0.05), Color(0.04, 0.035, 0.03), Color(0.55, 0.42, 0.24),
		Color(0.55, 0.55, 0.55), Color(0.35, 0.2, 0.1)]
	var skin_a := Color(0.96, 0.8, 0.67)
	var skin_b := Color(0.8, 0.58, 0.42)
	var skin_c := Color(0.4, 0.26, 0.17)
	for i in _fans.size():
		var f := _fans[i]
		var n := MannequinKit.instantiate()
		n.name = "Fan%d" % i
		add_child(n)
		f.node = n
		n.transform = f.base
		var sc := _rng.randf_range(0.9, 1.05)
		n.scale = Vector3(sc * _rng.randf_range(0.96, 1.06), sc, sc * _rng.randf_range(0.96, 1.06))
		f.base = n.transform
		var mi := MannequinKit.mesh_instance(n)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var st := _rng.randf()
		var skin := skin_a.lerp(skin_b, st * 2.0) if st < 0.5 else skin_b.lerp(skin_c, st * 2.0 - 1.0)
		var top := shirts[_rng.randi() % shirts.size()]
		if f.referee:
			top = Color(0.12, 0.12, 0.13)
		var accent := Court.side_color(f.team)
		MannequinKit.dress(mi, {
			"top": top, "bottom": pants[_rng.randi() % pants.size()], "skin": skin,
			"hair": hair[_rng.randi() % hair.size()], "accent": accent,
			"shoe": Color(0.85, 0.85, 0.85) if _rng.randf() < 0.5 else Color(0.08, 0.08, 0.09),
			"long": 1.0 if _rng.randf() < 0.75 else 0.0, "scarf": 1.0 if f.team != 0 else 0.0,
			"visor": 0.0, "glow": 0.25 if f.team != 0 else 0.0,
		})
		f.ap = MannequinKit.anim_player(n)
		f.ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		var sk := MannequinKit.skeleton(n)
		f.look = LookAtModifier3D.new()
		f.look.name = "LookAtDrone"
		f.look.bone_name = "DEF-head"
		f.look.influence = 0.0
		f.look.use_angle_limitation = true
		f.look.set("symmetry_limitation", true)
		f.look.set("primary_limit_angle", deg_to_rad(140.0))
		f.look.set("secondary_limit_angle", deg_to_rad(70.0))
		sk.add_child(f.look)
		_set_anim(f, f.idle_anim, 1.0, 0.0)
		f.ap.seek(_rng.randf() * f.ap.current_animation_length, true)
		f.stride = 1 + (i % 3)
		f.acc = 0.0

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
	_frame += 1
	if drone == null or not is_instance_valid(drone):
		drone = null
		_drone_search -= delta
		if _drone_search <= 0.0:
			_drone_search = 1.0
			_find_drone()
	_tension = lerpf(_tension, _tension_target, clampf(delta * 1.5, 0.0, 1.0))
	if _murmur and _murmur.playing:
		_murmur.volume_db = _murmur_db + 4.0 * _tension
	_lod_t -= delta
	if _lod_t <= 0.0:
		_lod_t = 0.5
		_update_lod()
	for i in _fans.size():
		var f := _fans[i]
		_step_act(f, delta)
		_pose(f, delta)
		f.acc += delta
		if (_frame + i) % f.stride == 0:
			f.ap.advance(f.acc)
			f.acc = 0.0


func _find_drone() -> void:
	var main := get_parent().get_parent() if get_parent() else null
	if main == null:
		return
	for c in main.get_children():
		if c is Drone:
			drone = c as Node3D
			for f in _fans:
				f.look.target_node = f.look.get_path_to(drone)
			return


## Animation rate by distance to the camera (near: every frame, far: every 3rd).
func _update_lod() -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	for f in _fans:
		var d := 0.0
		if cam:
			d = cam.global_position.distance_to(f.node.global_position)
		f.stride = 1 if d < NEAR_DIST else (2 if d < MID_DIST else 3)


func _set_anim(f: Fan, anim: String, speed: float, blend: float = BLEND) -> void:
	if f.anim == anim and is_equal_approx(f.ap.speed_scale, speed):
		return
	if f.anim != anim:
		f.ap.play(anim, blend)
	f.anim = anim
	f.ap.speed_scale = speed


## Picks the clip for the current act and places the body (hops, standing up from a bench).
func _pose(f: Fan, delta: float) -> void:
	var a := f.act_strength
	var anim := f.idle_anim
	var speed := 1.0
	var hop_on := false
	f.stand_target = 0.0
	if f.act != Act.IDLE and a > 0.15:
		match f.act:
			Act.CHEER:
				if f.seated and a < 0.55:
					anim = "Sitting_Talking"
					speed = 1.8
				else:
					f.stand_target = 1.0 if f.seated else 0.0
					hop_on = f.energy > 0.72
					anim = "Jump" if hop_on else "Dance"
			Act.CLAP:
				anim = "Sitting_Talking" if f.seated else "Idle_Talking"
				speed = 1.7
			Act.GROAN:
				if not f.seated:
					anim = "Hit_Chest"
					speed = 0.35
			Act.GASP:
				if not f.seated:
					anim = "Hit_Chest"
					speed = 0.7
	if f.referee:
		anim = f.idle_anim
		speed = 1.0
		hop_on = false
		f.stand_target = 0.0
	_set_anim(f, anim, speed)

	var k := clampf(delta * 6.0, 0.0, 1.0)
	f.stand = lerpf(f.stand, f.stand_target, k)
	var hop := absf(sin((_time + f.phase) * 5.4)) * 0.28 * a if hop_on else 0.0
	f.hop = lerpf(f.hop, hop, clampf(delta * 14.0, 0.0, 1.0))
	f.node.transform = f.base.translated_local(Vector3(0, f.hop, STAND_UP_FORWARD * f.stand))

	# Heads follow the drone, less while acting it out and not at all when slumped.
	var look_w := 0.0
	if drone:
		look_w = 0.85 * (1.0 - a) if f.act != Act.IDLE else 0.85
		if f.act == Act.GROAN:
			look_w = 0.0
	f.look.influence = lerpf(f.look.influence, look_w, clampf(delta * 3.0, 0.0, 1.0))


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
