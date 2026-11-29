class_name Arena
extends Node3D
## Floodlit night park court: ground, lines, net, floodlights, trees, benches, fence,
## WorldEnvironment (sky, fog, glow, tonemapping) and ambience audio.
## Everything is built procedurally in _ready(). The net has no collision (net logic is rule-based).
## Ground (court surface) at y = 0.
##
## Reacts to: Events.drone_net (net flash), Events.score_changed (park scoreboard),
## Events.serve_started / drone_hit (launch pad pulse), Events.line_call / battery_changed
## (referee console monitors). Children: Crowd (spectators + crowd audio), ArenaWind (flags,
## windsocks, tree sway, drifting leaves — all driven by the Wind autoload).

const CourtShader := preload("res://shaders/court.gdshader")
const LawnShader := preload("res://shaders/lawn.gdshader")
const PadShader := preload("res://shaders/launch_pad.gdshader")
const SkyShader := preload("res://shaders/dusk_sky.gdshader")
const AMBIENCE_PATH := "res://audio/ambience_evening_forest.ogg"

const FENCE_HX := 7.0
const FENCE_HZ := 12.0
const FENCE_HEIGHT := 3.2
const FENCE_NEAR_HEIGHT := 2.0
const FLOOD_HEIGHT := 9.5
const FLOOD_HEIGHT_FAR := 8.2
const FLOOD_ENERGY := 15.0
const SERVICE_LINE := 2.0

var props: ArenaProps
var net: LightNet
var crowd: Crowd
var wind_fx: ArenaWind
var environment: Environment
var moon: DirectionalLight3D

var _pad_mat: ShaderMaterial
var _pad_pulse := 0.0
var _score_label: Label3D
var _games_label: Label3D
var _ambience: AudioStreamPlayer
var _monitor_call: Label3D
var _monitor_status: Label3D
var _call_hold := 0.0
var _battery := 1.0
var _status_t := 0.0


func _ready() -> void:
	props = ArenaProps.new()
	_build_environment()
	_build_ground()
	_build_net()
	_build_pad_and_console()
	_build_fence_and_lights()
	_build_park()
	_build_scoreboard()
	_build_ambience()
	wind_fx = ArenaWind.new()
	wind_fx.name = "WindFx"
	add_child(wind_fx)
	wind_fx.build(props, FENCE_HX, FENCE_HZ, -11.0, FLOOD_HEIGHT_FAR)
	crowd = Crowd.new()
	crowd.name = "Crowd"
	add_child(crowd)

	Events.drone_net.connect(_on_drone_net)
	Events.score_changed.connect(_on_score_changed)
	Events.serve_started.connect(_on_serve_started)
	Events.match_started.connect(_on_match_started)
	Events.line_call.connect(_on_line_call)
	Events.battery_changed.connect(func(level: float) -> void: _battery = level)


# --------------------------------------------------------------------------- environment

func _build_environment() -> void:
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SkyShader
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY

	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 2.2
	environment.ambient_light_sky_contribution = 1.0
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = 1.1

	environment.glow_enabled = true
	environment.glow_intensity = 0.7
	environment.glow_strength = 1.0
	environment.glow_bloom = 0.03
	environment.glow_hdr_threshold = 1.1
	environment.glow_hdr_scale = 2.0
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	environment.set_glow_level(0, 0.0)
	environment.set_glow_level(1, 1.0)
	environment.set_glow_level(2, 1.0)
	environment.set_glow_level(3, 0.8)
	environment.set_glow_level(4, 0.6)
	environment.set_glow_level(5, 0.3)

	environment.ssao_enabled = true
	environment.ssao_radius = 1.2
	environment.ssao_intensity = 1.6
	environment.ssao_power = 1.4
	environment.ssao_detail = 0.5

	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	environment.fog_light_color = Color(0.11, 0.15, 0.24)
	environment.fog_light_energy = 1.0
	environment.fog_density = 0.0045
	environment.fog_sky_affect = 0.25
	environment.fog_aerial_perspective = 0.15

	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.06
	environment.adjustment_saturation = 1.08

	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = environment
	add_child(we)

	moon = DirectionalLight3D.new()
	moon.name = "Moon"
	# Moon high in the sky over the far-left corner (light travels toward +z, down).
	moon.rotation_degrees = Vector3(-48, 158, 0)
	moon.light_color = Color(0.62, 0.72, 1.0)
	moon.light_energy = 0.22
	moon.light_specular = 0.3
	moon.shadow_enabled = true
	moon.shadow_opacity = 0.7
	moon.shadow_blur = 2.0
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	moon.directional_shadow_max_distance = 45.0
	moon.light_volumetric_fog_energy = 0.0
	add_child(moon)


# --------------------------------------------------------------------------- ground

func _build_ground() -> void:
	var lawn := PlaneMesh.new()
	lawn.size = Vector2(400, 400)
	var lawn_mat := ShaderMaterial.new()
	lawn_mat.shader = LawnShader
	lawn_mat.set_shader_parameter("path_inner", Vector2(FENCE_HX + 0.2, FENCE_HZ + 0.2))
	lawn.material = lawn_mat
	var lawn_mi := MeshInstance3D.new()
	lawn_mi.name = "Lawn"
	lawn_mi.mesh = lawn
	lawn_mi.position.y = -0.06
	lawn_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lawn_mi)

	# Court slab: the acrylic surface covers the whole fenced area.
	var slab := BoxMesh.new()
	slab.size = Vector3(FENCE_HX * 2.0 + 0.4, 0.12, FENCE_HZ * 2.0 + 0.4)
	var court_mat := ShaderMaterial.new()
	court_mat.shader = CourtShader
	court_mat.set_shader_parameter("half_width", Court.HALF_WIDTH)
	court_mat.set_shader_parameter("half_length", Court.HALF_LENGTH)
	court_mat.set_shader_parameter("service_line", SERVICE_LINE)
	court_mat.set_shader_parameter("color_side_pos", Court.COLOR_SIDE_POS)
	court_mat.set_shader_parameter("color_side_neg", Court.COLOR_SIDE_NEG)
	court_mat.set_shader_parameter("accent_z", Court.HALF_LENGTH + 1.1)
	slab.material = court_mat
	var slab_mi := MeshInstance3D.new()
	slab_mi.name = "CourtSurface"
	slab_mi.mesh = slab
	slab_mi.position.y = -0.06
	slab_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(slab_mi)


# --------------------------------------------------------------------------- net

func _build_net() -> void:
	net = LightNet.new()
	net.name = "LightNet"
	add_child(net)


# --------------------------------------------------------------------------- pad + console

func _build_pad_and_console() -> void:
	var pad_root := Node3D.new()
	pad_root.name = "LaunchPad"
	pad_root.position = Court.pad_position()
	add_child(pad_root)

	var base := CylinderMesh.new()
	base.top_radius = 0.62
	base.bottom_radius = 0.7
	base.height = 0.08
	base.radial_segments = 6
	base.rings = 1
	base.material = ArenaProps._std(Color(0.12, 0.13, 0.15), 0.6, 0.4)
	var base_mi := MeshInstance3D.new()
	base_mi.mesh = base
	base_mi.position.y = 0.04
	pad_root.add_child(base_mi)

	var top := CylinderMesh.new()
	top.top_radius = 0.55
	top.bottom_radius = 0.58
	top.height = 0.06
	top.radial_segments = 6
	top.rings = 1
	_pad_mat = ShaderMaterial.new()
	_pad_mat.shader = PadShader
	_pad_mat.set_shader_parameter("radius", 0.55)
	_pad_mat.set_shader_parameter("ring_color", Court.COLOR_NEUTRAL.lerp(Court.COLOR_SIDE_POS, 0.5))
	top.material = _pad_mat
	var top_mi := MeshInstance3D.new()
	top_mi.mesh = top
	top_mi.position.y = 0.11
	pad_root.add_child(top_mi)

	# Referee console / table between the pad and the side fence, facing the court.
	var console := Node3D.new()
	console.name = "RefereeConsole"
	console.position = Vector3(FENCE_HX - 0.7, 0, 1.6)
	add_child(console)
	var kit := ArenaMeshKit.new()
	var panel_mat := ArenaProps._std(Color(0.06, 0.065, 0.075), 0.3, 0.5)
	var screen_mat := StandardMaterial3D.new()
	screen_mat.albedo_color = Color(0.02, 0.05, 0.08)
	screen_mat.emission_enabled = true
	screen_mat.emission = Color(0.2, 0.7, 1.0)
	screen_mat.emission_energy_multiplier = 1.6
	var strip_mat := StandardMaterial3D.new()
	strip_mat.albedo_color = Color(0.1, 0.1, 0.1)
	strip_mat.emission_enabled = true
	strip_mat.emission = Court.COLOR_SIDE_POS
	strip_mat.emission_energy_multiplier = 3.0
	kit.box(Vector3(0.7, 0.05, 1.8), ArenaMeshKit.xf(Vector3(0, 0.86, 0)), panel_mat)
	kit.box(Vector3(0.05, 0.8, 1.8), ArenaMeshKit.xf(Vector3(-0.33, 0.43, 0)), panel_mat)  # front skirt (court side)
	kit.box(Vector3(0.06, 0.82, 0.06), ArenaMeshKit.xf(Vector3(0.3, 0.42, 0.85)), props.mat_dark_metal)
	kit.box(Vector3(0.06, 0.82, 0.06), ArenaMeshKit.xf(Vector3(0.3, 0.42, -0.85)), props.mat_dark_metal)
	kit.box(Vector3(0.02, 0.04, 1.78), ArenaMeshKit.xf(Vector3(-0.36, 0.78, 0)), strip_mat)
	# Monitors.
	for zz: float in [-0.45, 0.45]:
		kit.box(Vector3(0.04, 0.32, 0.5), ArenaMeshKit.xf(Vector3(0.12, 1.1, zz), Vector3(0, 0, 12)), panel_mat)
		kit.box(Vector3(0.01, 0.27, 0.45), ArenaMeshKit.xf(Vector3(0.095, 1.1, zz), Vector3(0, 0, 12)), screen_mat)
		kit.box(Vector3(0.03, 0.2, 0.03), ArenaMeshKit.xf(Vector3(0.16, 0.95, zz)), props.mat_dark_metal)
	# Monitor read-outs: line calls (far screen) and drone status (near screen).
	_monitor_call = _monitor_label(console, -0.45)
	_monitor_status = _monitor_label(console, 0.45)
	_show_call_idle()
	var cmi := MeshInstance3D.new()
	cmi.name = "Table"
	cmi.mesh = kit.build()
	console.add_child(cmi)
	console.add_child(props.bench(Vector3(0.6, 0, 0), -90.0))

	var label := Label3D.new()
	label.text = "DRONEBALL"
	label.font_size = 64
	label.pixel_size = 0.0035
	label.outline_size = 0
	label.modulate = Color(0.55, 0.92, 1.0) * 2.0
	label.shaded = false
	label.position = Vector3(-0.365, 0.5, 0)
	label.rotation_degrees.y = -90.0
	console.add_child(label)
	var sub := Label3D.new()
	sub.text = "REFEREE  ·  LAUNCH CONTROL"
	sub.font_size = 28
	sub.pixel_size = 0.0035
	sub.outline_size = 0
	sub.modulate = Color(0.7, 0.75, 0.8)
	sub.position = Vector3(-0.365, 0.33, 0)
	sub.rotation_degrees.y = -90.0
	console.add_child(sub)


func _monitor_label(console: Node3D, z: float) -> Label3D:
	var l := Label3D.new()
	l.font_size = 40
	l.pixel_size = 0.0011
	l.outline_size = 0
	l.shaded = false
	l.line_spacing = -4.0
	l.width = 380.0
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.basis = Basis(Vector3.BACK, deg_to_rad(12.0)) * Basis(Vector3.UP, deg_to_rad(-90.0))
	l.position = Vector3(0.084, 1.1, z) + l.basis * Vector3(0, 0, 0.002)
	console.add_child(l)
	return l


func _show_call_idle() -> void:
	_monitor_call.text = "HAWK-EYE\nLINE CALLS\n· READY ·"
	_monitor_call.modulate = Color(0.55, 0.85, 1.0) * 1.6


func _on_line_call(_pos: Vector3, margin_m: float, is_in: bool) -> void:
	_monitor_call.text = "%s\n%d cm\nHAWK-EYE" % ["IN" if is_in else "OUT", roundi(margin_m * 100.0)]
	_monitor_call.modulate = (Color(0.45, 1.0, 0.55) if is_in else Color(1.0, 0.35, 0.3)) * 2.2
	_call_hold = 6.0


func _update_status_monitor() -> void:
	var w: Vector3 = Wind.velocity
	_monitor_status.text = "DRONE %d%%\nWIND %.1f m/s\nREF SYS OK" % [roundi(_battery * 100.0), w.length()]
	_monitor_status.modulate = (Color(1.0, 0.75, 0.3) if _battery < 0.25 else Color(0.55, 0.85, 1.0)) * 1.6


# --------------------------------------------------------------------------- fence + floodlights

func _build_fence_and_lights() -> void:
	add_child(props.fence(FENCE_HX, FENCE_HZ, FENCE_HEIGHT, FENCE_NEAR_HEIGHT))

	var corners: Array[Vector2] = [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	for c in corners:
		# The far pair stands a little further back and lower so its lamp heads glow at the
		# top of the broadcast frame; the near pair is behind/above the camera's view.
		var far := c.y < 0.0
		var base := Vector3(c.x * (FENCE_HX + 0.9), 0, c.y * (11.0 if far else 9.0))
		var height := FLOOD_HEIGHT_FAR if far else FLOOD_HEIGHT
		var aim := Vector3(c.x * 0.6, 0, c.y * 2.4)
		# Two diagonal floodlights cast shadows (plus the moon = 3 shadowed lights total).
		var shadows := c.x * c.y > 0.0
		var fl := props.floodlight(base, height, aim, shadows, FLOOD_ENERGY * (1.1 if far else 1.0))
		add_child(fl)


# --------------------------------------------------------------------------- park

func _build_park() -> void:
	var park := Node3D.new()
	park.name = "Park"
	add_child(park)

	# Team benches inside the fence, facing the court.
	for sz: float in [-1.0, 1.0]:
		park.add_child(props.bench(Vector3(-(FENCE_HX - 0.6), 0, sz * 5.5), 90.0))
	park.add_child(props.bench(Vector3(FENCE_HX - 0.6, 0, -5.5), -90.0))
	park.add_child(props.bench(Vector3(FENCE_HX - 0.6, 0, 5.5), -90.0))
	# Park benches along the path outside.
	for sx: float in [-1.0, 1.0]:
		park.add_child(props.bench(Vector3(sx * (FENCE_HX + 2.4), 0, -1.0), -90.0 * sx))
	park.add_child(props.bench(Vector3(-3.0, 0, -(FENCE_HZ + 2.4)), 0.0))
	park.add_child(props.bench(Vector3(3.0, 0, -(FENCE_HZ + 2.4)), 0.0))

	# Lamp posts (only some carry real lights; all glow).
	var lamps: Array[Vector3] = [
		Vector3(-(FENCE_HX + 2.6), 0, -5.0), Vector3(FENCE_HX + 2.6, 0, -5.0),
		Vector3(-5.5, 0, -(FENCE_HZ + 2.5)), Vector3(5.5, 0, -(FENCE_HZ + 2.5)),
		Vector3(-(FENCE_HX + 2.6), 0, 6.0), Vector3(FENCE_HX + 2.6, 0, 6.0),
	]
	for i in lamps.size():
		park.add_child(props.lamp_post(lamps[i], i < 4))

	# Trees: scattered outside the camera orbit ellipse, denser behind the far end.
	var rng := RandomNumberGenerator.new()
	rng.seed = 20141127
	var placed := 0
	var tries := 0
	var tree_spots: Array[Vector3] = []
	while placed < 42 and tries < 600:
		tries += 1
		var p := Vector3(rng.randf_range(-40.0, 40.0), 0, rng.randf_range(-44.0, 34.0))
		var e := pow(p.x / 17.5, 2.0) + pow(p.z / 23.0, 2.0)
		if e < 1.0:
			continue
		var ok := true
		for q in tree_spots:
			if q.distance_to(p) < 4.2:
				ok = false
				break
		if not ok:
			continue
		tree_spots.append(p)
		park.add_child(props.tree(p, rng))
		placed += 1

	park.add_child(props.forest_ring(rng, 150))
	park.add_child(props.skyline(rng))


# --------------------------------------------------------------------------- scoreboard

func _build_scoreboard() -> void:
	var root := Node3D.new()
	root.name = "Scoreboard"
	root.position = Vector3(-4.2, 0, -(FENCE_HZ + 1.0))
	add_child(root)
	var kit := ArenaMeshKit.new()
	var frame := ArenaProps._std(Color(0.05, 0.05, 0.06), 0.5, 0.5)
	var face := StandardMaterial3D.new()
	face.albedo_color = Color(0.01, 0.012, 0.02)
	face.roughness = 0.3
	for sx: float in [-1.25, 1.25]:
		kit.cylinder(0.06, 0.07, 4.2, ArenaMeshKit.xf(Vector3(sx, 2.1, 0)), props.mat_galv, 8)
	kit.box(Vector3(3.0, 1.55, 0.18), ArenaMeshKit.xf(Vector3(0, 4.1, 0)), frame)
	kit.box(Vector3(2.84, 1.4, 0.02), ArenaMeshKit.xf(Vector3(0, 4.1, 0.095)), face)
	var mi := MeshInstance3D.new()
	mi.mesh = kit.build()
	root.add_child(mi)

	var title := Label3D.new()
	title.text = "DRONEBALL"
	title.font_size = 64
	title.pixel_size = 0.005
	title.outline_size = 0
	title.modulate = Color(0.85, 0.9, 1.0) * 1.6
	title.shaded = false
	title.position = Vector3(0, 4.58, 0.11)
	root.add_child(title)

	_score_label = Label3D.new()
	_score_label.text = "0 : 0"
	_score_label.font_size = 128
	_score_label.pixel_size = 0.006
	_score_label.outline_size = 0
	_score_label.modulate = Color(1.0, 0.85, 0.55) * 2.2
	_score_label.shaded = false
	_score_label.position = Vector3(0, 3.95, 0.11)
	root.add_child(_score_label)

	_games_label = Label3D.new()
	_games_label.text = "GAMES 0 - 0"
	_games_label.font_size = 32
	_games_label.pixel_size = 0.005
	_games_label.outline_size = 0
	_games_label.modulate = Color(0.7, 0.75, 0.85)
	_games_label.shaded = false
	_games_label.position = Vector3(0, 3.52, 0.11)
	root.add_child(_games_label)


# --------------------------------------------------------------------------- audio

func _build_ambience() -> void:
	_ambience = AudioStreamPlayer.new()
	_ambience.name = "Ambience"
	_ambience.process_mode = Node.PROCESS_MODE_ALWAYS
	var stream := load(AMBIENCE_PATH) as AudioStream
	if stream == null:
		push_warning("Arena: ambience stream missing: " + AMBIENCE_PATH)
		return
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_ambience.stream = stream
	_ambience.volume_db = -14.0
	add_child(_ambience)
	_ambience.play()


# --------------------------------------------------------------------------- events

func _on_drone_net(position_: Vector3) -> void:
	net.flash(position_)


func _on_score_changed(score_pos: int, score_neg: int, games_pos: int, games_neg: int) -> void:
	_score_label.text = "%d : %d" % [score_pos, score_neg]
	_games_label.text = "GAMES %d - %d" % [games_pos, games_neg]


func _on_match_started() -> void:
	_on_score_changed(0, 0, 0, 0)


func _on_serve_started(server_side: int) -> void:
	_pad_pulse = 1.0
	_pad_mat.set_shader_parameter("ring_color", Court.side_color(server_side))


func _exit_tree() -> void:
	# Stop explicitly so the stream playback is released before the audio server shuts down.
	if _ambience:
		_ambience.stop()
		_ambience.stream = null


func _process(delta: float) -> void:
	if _call_hold > 0.0:
		_call_hold -= delta
		if _call_hold <= 0.0:
			_show_call_idle()
	_status_t -= delta
	if _status_t <= 0.0:
		_status_t = 0.5
		_update_status_monitor()
	if _pad_pulse > 0.0:
		_pad_pulse = maxf(0.0, _pad_pulse - delta * 1.5)
		_pad_mat.set_shader_parameter("pulse", _pad_pulse)
