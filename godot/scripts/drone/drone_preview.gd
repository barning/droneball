extends Node3D
## Dev preview for the Drone (not used by the game). Builds a minimal night court, then plays
## an endless "rally" where two invisible paddles strike the drone with ShotCalc shots.
##   godot --path godot res://scenes/drone_preview.tscn
##   user args (after --): --cam=orbit|close|broadcast   --shot=/abs.png --shot-delay=4 (DevHooks)

var drone: Drone
var cam: Camera3D
var _cam_mode := "orbit"
var _t := 0.0
var _wait := 0.0
var _rally := 0
var _next_hitter := 1
var _pending_serve := false
var _server := 1
var _hit_this_flight := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--cam="):
			_cam_mode = arg.trim_prefix("--cam=")
	_build_world()
	drone = (load("res://scenes/drone.tscn") as PackedScene).instantiate() as Drone
	add_child(drone)
	drone.global_position = Court.pad_position()
	drone.went_down.connect(_on_down)
	drone.hit_net.connect(_on_net)
	drone.arrived_for_serve.connect(_on_arrived)
	cam = Camera3D.new()
	cam.fov = 50.0
	add_child(cam)
	cam.current = true
	_serve_next.call_deferred()


func _serve_next() -> void:
	_rally = 0
	drone.speed_multiplier = 1.0
	drone.go_to_serve(_server)


func _on_arrived() -> void:
	_pending_serve = true
	_wait = 0.7


func _on_down(_p: Vector3, side: int, inb: bool) -> void:
	print("[preview] down side=%d in=%s rally=%d" % [side, str(inb), _rally])
	_server = -_server
	get_tree().create_timer(1.6).timeout.connect(_serve_next)


func _on_net(_p: Vector3) -> void:
	print("[preview] NET")
	_server = -_server
	get_tree().create_timer(1.6).timeout.connect(_serve_next)


func _strike(side: int, serve: bool) -> void:
	var dp := drone.global_position
	var kinds := ["hit", "hit", "hit", "lob"]
	var button: String = kinds[randi() % kinds.size()]
	var s := ShotCalc.compute({
		"hitter_side": side,
		"hitter_pos": Vector3(dp.x, 0, dp.z + 0.8 * side),
		"drone_pos": dp,
		"aim": Vector2(randf_range(-1, 1), randf_range(-0.6, 1)),
		"charge": randf(),
		"button": button,
		"quality": randf_range(0.75, 1.0),
		"speed_multiplier": drone.speed_multiplier,
		"is_serve": serve,
	})
	drone.strike(s, side)
	_hit_this_flight = false
	_next_hitter = -side
	_rally += 1
	drone.speed_multiplier = minf(1.0 + Court.RALLY_SPEEDUP * _rally, Court.RALLY_SPEED_CAP)
	print("[preview] %s by %+d dur %.2f apex %.2f" % [s["kind"], side, s["duration"], s["apex"]])


func _physics_process(delta: float) -> void:
	_t += delta
	if _pending_serve:
		_wait -= delta
		if _wait <= 0.0:
			_pending_serve = false
			_strike(_server, true)
		return
	if drone.state == Drone.State.FLIGHT and not _hit_this_flight:
		var p := drone.global_position
		# receiver intercepts on its own side, on the way down, inside reach height
		if Court.side_of(p) == _next_hitter and drone.velocity.y < 0.0 and p.y < 1.6 and p.y > 0.7 \
				and Court.in_bounds(drone.predicted_down_point(), 0.5) and randf() < 0.9:
			_hit_this_flight = true
			_strike(_next_hitter, false)


func _process(delta: float) -> void:
	var target := drone.global_position
	match _cam_mode:
		"close":
			var a := _t * 0.35
			cam.global_position = target + Vector3(cos(a) * 1.3, 0.45 + 0.2 * sin(_t * 0.5), sin(a) * 1.3)
			if drone.state == Drone.State.FLIGHT:
				cam.global_position = target + Vector3(cos(a) * 1.0, 0.8, sin(a) * 1.0)
			cam.look_at(target, Vector3.UP)
		"broadcast":
			cam.global_position = Vector3(target.x * 0.2, 6.0, 14.5)
			cam.look_at(Vector3(target.x * 0.3, 0.8, 0.0), Vector3.UP)
		_:
			var a2 := _t * 0.15
			var look := target.lerp(Vector3(0, 1.2, 0), 0.4)
			var want := look + Vector3(cos(a2) * 6.0, 2.6, sin(a2) * 6.0)
			cam.global_position = cam.global_position.lerp(want, 1.0 - exp(-delta * 2.0)) if _t > 0.1 else want
			cam.look_at(look, Vector3.UP)


func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.04, 0.05, 0.09)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.25, 0.3, 0.42)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.1
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 0.7
	sun.light_color = Color(0.85, 0.9, 1.0)
	sun.shadow_enabled = true
	add_child(sun)

	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(24, 30)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.13, 0.27, 0.2)
	gm.roughness = 0.9
	ground.material_override = gm
	add_child(ground)

	var line_mat := StandardMaterial3D.new()
	line_mat.albedo_color = Color(0.9, 0.92, 0.95)
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var hw := Court.HALF_WIDTH
	var hl := Court.HALF_LENGTH
	_line(Vector3(0, 0.005, hl), Vector3(hw * 2, 0.01, 0.05), line_mat)
	_line(Vector3(0, 0.005, -hl), Vector3(hw * 2, 0.01, 0.05), line_mat)
	_line(Vector3(hw, 0.005, 0), Vector3(0.05, 0.01, hl * 2), line_mat)
	_line(Vector3(-hw, 0.005, 0), Vector3(0.05, 0.01, hl * 2), line_mat)

	var net_mat := StandardMaterial3D.new()
	net_mat.albedo_color = Color(0.9, 0.95, 1.0, 0.18)
	net_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	net_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_line(Vector3(0, Court.NET_HEIGHT * 0.5 + 0.3, 0), Vector3(Court.NET_HALF_WIDTH * 2, Court.NET_HEIGHT - 0.6, 0.01), net_mat)
	_line(Vector3(0, Court.NET_HEIGHT, 0), Vector3(Court.NET_HALF_WIDTH * 2, 0.05, 0.03), line_mat)
	_line(Court.pad_position() + Vector3(0, 0.0, 0), Vector3(0.7, 0.01, 0.7), line_mat)


func _line(pos: Vector3, size: Vector3, mat: Material) -> void:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	m.mesh = bm
	m.material_override = mat
	m.position = pos
	add_child(m)
