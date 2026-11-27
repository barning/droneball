extends Node3D
## Dev preview of the athlete model: one player running laps, one doing forehand
## wind-up/swings, one doing overhead swings, one with a hittable drone (lit strike zone).
## Orbit camera. Run: godot --path godot res://scenes/player_preview.tscn
## (add `-- --shot=/abs/out.png --shot-delay=3` for a screenshot via DevHooks).

const FakeDrone := preload("res://scripts/player/player_test_drone.gd")
const PlayerScene := preload("res://scenes/player.tscn")


class PreviewBrain extends PlayerBrain:
	var mode := "run"
	var t := 0.0
	var center := Vector3.ZERO

	func _init(p_mode: String, p_center: Vector3) -> void:
		mode = p_mode
		center = p_center

	func update(delta: float) -> void:
		t += delta

	func get_move() -> Vector2:
		if mode != "run":
			return Vector2.ZERO
		var cp := player as CourtPlayer
		var a := t * 1.8
		var target := center + Vector3(cos(a), 0, sin(a)) * 1.6
		var d := target - cp.global_position
		return Vector2(d.x, d.z).limit_length(1.0) if d.length() > 0.05 else Vector2.ZERO

	func is_swing_held() -> bool:
		if mode == "run":
			return false
		return fmod(t, 1.6) < 0.7

	func wants_dash() -> bool:
		return mode == "run" and fmod(t, 3.0) < 0.02


var _cam: Camera3D
var _t := 0.0


func _ready() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.08, 0.1, 0.14)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.45, 0.5, 0.6)
	e.ambient_light_energy = 0.6
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.glow_enabled = true
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	add_child(sun)

	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(30, 30)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.16, 0.3, 0.22)
	gm.roughness = 0.95
	ground.material_override = gm
	add_child(ground)

	_spawn("run", Vector3(-2.5, 0, 3.0), null, false)
	var d1: Drone = FakeDrone.new()
	add_child(d1)
	d1.global_position = Vector3(3.5, 1.3, 0.5)
	_spawn("swing", Vector3(0.0, 0, 3.0), d1, false)
	var d2: Drone = FakeDrone.new()
	add_child(d2)
	d2.global_position = Vector3(2.5, 2.4, 4.5)
	d2.state = Drone.State.PARKED
	_spawn("overhead", Vector3(2.5, 0, 5.5), d2, false)
	var d3: Drone = FakeDrone.new()
	add_child(d3)
	d3.global_position = Vector3(-2.2, 1.35, 6.2)
	d3.state = Drone.State.SERVE_HOVER
	var marker := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.2
	sm.height = 0.4
	marker.mesh = sm
	d3.add_child(marker)
	_spawn("idle", Vector3(-2.2, 0, 7.0), d3, true)

	_cam = Camera3D.new()
	add_child(_cam)
	_cam.current = true
	_place_camera()


func _spawn(mode: String, pos: Vector3, d: Drone, serving: bool) -> void:
	var p: CourtPlayer = PlayerScene.instantiate()
	p.side = 1
	p.drone = d
	p.is_serving = serving
	add_child(p)
	p.reset_to(pos)
	if mode != "idle":
		p.set_brain(PreviewBrain.new(mode, pos))


func _process(delta: float) -> void:
	_t += delta
	_place_camera()


func _place_camera() -> void:
	var a := 0.6 + _t * 0.25
	var c := Vector3(0, 1.0, 4.2)
	_cam.global_position = c + Vector3(sin(a) * 7.0, 2.6, cos(a) * 7.0)
	_cam.look_at(c, Vector3.UP)
