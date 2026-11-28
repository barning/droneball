class_name DroneAudio
extends Node3D
## Procedural propeller whine (AudioStreamGenerator in a 3D player) + the hit sound.
## Four slightly detuned "props" read a harmonic wavetable, plus low-passed noise for air.
## Pitch and level follow the drone's thrust; a strike spikes the pitch briefly.
## Safe with the Dummy audio driver: if no playback is available it simply does nothing.

const MIX_RATE := 22050.0
const TABLE_SIZE := 1024
const HIT_SOUND := "res://audio/hit.mp3"
const DETUNE: Array[float] = [1.0, 1.012, 0.991, 1.023]

var drone: Drone

var _whine: AudioStreamPlayer3D
var _hit: AudioStreamPlayer3D
var _table := PackedFloat32Array()
var _phase := PackedFloat32Array([0.0, 0.25, 0.5, 0.75])
var _noise := 0.0
var _seed := 22222
var _freq := 0.0
var _amp := 0.0
var _spike := 0.0
var _gain_db := -80.0


func _ready() -> void:
	drone = get_parent() as Drone
	_build_table()

	_whine = AudioStreamPlayer3D.new()
	_whine.name = "Whine"
	_whine.stream = _make_generator()
	_whine.unit_size = 7.0
	_whine.max_db = 3.0
	_whine.volume_db = -80.0
	_whine.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_whine.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	add_child(_whine)

	_hit = AudioStreamPlayer3D.new()
	_hit.name = "Hit"
	_hit.unit_size = 10.0
	_hit.max_polyphony = 3
	if ResourceLoader.exists(HIT_SOUND):
		_hit.stream = load(HIT_SOUND) as AudioStream
	add_child(_hit)

	_whine.play()


func _make_generator() -> AudioStreamGenerator:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = 0.12
	return gen


func on_strike(speed: float) -> void:
	_spike = clampf(0.5 + speed / 25.0, 0.5, 1.2)
	if _hit.stream:
		_hit.pitch_scale = randf_range(0.94, 1.08)
		_hit.volume_db = linear_to_db(clampf(0.55 + speed / 30.0, 0.5, 1.0))
		_hit.play()


func _build_table() -> void:
	_table.resize(TABLE_SIZE)
	var amps: Array[float] = [1.0, 0.55, 0.32, 0.2, 0.12, 0.07]
	var peak := 0.0
	for i in TABLE_SIZE:
		var x := TAU * float(i) / float(TABLE_SIZE)
		var s := 0.0
		for k in amps.size():
			s += amps[k] * sin(x * float(k + 1) + 0.3 * k)
		_table[i] = s
		peak = maxf(peak, absf(s))
	for i in TABLE_SIZE:
		_table[i] /= peak


func _process(delta: float) -> void:
	if drone == null:
		return
	_spike = maxf(_spike - delta * 2.2, 0.0)
	var thrust := 0.0
	var vis := drone.get_node_or_null("Visuals") as DroneVisuals
	if vis:
		thrust = vis.thrust_ratio()
	else:
		thrust = (drone.accel + Vector3(0, Drone.GRAVITY, 0)).length() / Drone.GRAVITY
	var running := drone.state != Drone.State.PARKED
	var throttle := clampf(thrust / 2.5, 0.0, 1.0) if running else 0.0
	throttle = clampf(throttle + _spike * 0.45, 0.0, 1.0)
	# gusts: the props work harder (a touch louder and higher); low battery: slightly lower pitch
	var gust := clampf(Wind.gust * clampf(Wind.strength() / 4.0, 0.3, 1.0), 0.0, 1.0) if running else 0.0
	var sag := 0.965 if drone.battery < Drone.BATTERY_LOW else 1.0
	var target_freq := (165.0 + 360.0 * throttle) * (1.0 + 0.07 * gust) * sag \
			* lerpf(0.55, 1.0, clampf(Engine.time_scale, 0.0, 1.0))
	var target_amp := (0.10 + 0.22 * throttle) * (1.0 + 0.25 * gust) if running else 0.0
	_gain_db = lerpf(_gain_db, (-6.0 + 2.0 * gust) if running else -60.0, 1.0 - exp(-delta * 4.0))
	_whine.volume_db = _gain_db

	# fetched per frame (holding it across frames leaks it at engine shutdown)
	var playback := _whine.get_stream_playback() as AudioStreamGeneratorPlayback if _whine.playing else null
	if playback == null:
		return
	var frames := playback.get_frames_available()
	if frames <= 0:
		return
	if target_amp <= 0.0005 and _amp <= 0.0005:
		return  # silent: let the buffer drain instead of computing zeros
	var buf := PackedVector2Array()
	buf.resize(frames)
	var f0 := _freq
	var a0 := _amp
	var f1 := lerpf(_freq, target_freq, 0.35) if _freq > 1.0 else target_freq
	var a1 := lerpf(_amp, target_amp, 0.35)
	var tsz := float(TABLE_SIZE)
	var p0 := _phase[0]
	var p1 := _phase[1]
	var p2 := _phase[2]
	var p3 := _phase[3]
	var nz := _noise
	var sd := _seed
	var inv := 1.0 / float(frames)
	for i in frames:
		var k := float(i) * inv
		var f := lerpf(f0, f1, k) / MIX_RATE
		var amp := lerpf(a0, a1, k)
		p0 = fmod(p0 + f * DETUNE[0], 1.0)
		p1 = fmod(p1 + f * DETUNE[1], 1.0)
		p2 = fmod(p2 + f * DETUNE[2], 1.0)
		p3 = fmod(p3 + f * DETUNE[3], 1.0)
		var s := _table[int(p0 * tsz)] + _table[int(p1 * tsz)] + _table[int(p2 * tsz)] + _table[int(p3 * tsz)]
		sd = (sd * 1103515245 + 12345) & 0x7fffffff
		var white := float(sd) / 1073741824.0 - 1.0
		nz += (white - nz) * 0.18
		var v := (s * 0.25 + nz * 0.9) * amp
		buf[i] = Vector2(v, v)
	_phase = PackedFloat32Array([p0, p1, p2, p3])
	_noise = nz
	_seed = sd
	_freq = f1
	_amp = a1
	playback.push_buffer(buf)
