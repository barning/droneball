extends Node3D
## Composition root: builds the world, assigns brains, switches between attract mode
## (AI vs AI behind the menu) and real matches, owns pause and slow motion.

const ArenaScene := preload("res://scenes/arena.tscn")
const DroneScene := preload("res://scenes/drone.tscn")
const PlayerScene := preload("res://scenes/player.tscn")
const CameraScene := preload("res://scenes/camera_rig.tscn")
const HudScene := preload("res://scenes/ui/hud.tscn")
const MenuScene := preload("res://scenes/ui/main_menu.tscn")

var arena: Node3D
var drone: Drone
var players: Array[CourtPlayer] = []
var camera_rig: CameraRig
var match_manager: MatchManager
var hud: CanvasLayer
var menu: CanvasLayer

var _slowmo_left := 0.0
var _in_match := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	arena = ArenaScene.instantiate()
	add_child(arena)

	drone = DroneScene.instantiate()
	add_child(drone)
	drone.global_position = Court.pad_position()

	for i in 2:
		var p: CourtPlayer = PlayerScene.instantiate()
		p.side = 1 if i == 0 else -1
		p.player_index = i
		p.drone = drone
		p.name = "Player%d" % (i + 1)
		add_child(p)
		players.append(p)
	players[0].opponent = players[1]
	players[1].opponent = players[0]

	camera_rig = CameraScene.instantiate()
	add_child(camera_rig)
	camera_rig.setup(drone, players)

	match_manager = MatchManager.new()
	match_manager.name = "MatchManager"
	add_child(match_manager)
	match_manager.setup(drone, players)

	hud = HudScene.instantiate()
	add_child(hud)
	menu = MenuScene.instantiate()
	add_child(menu)

	for n in [arena, drone, camera_rig, match_manager, hud] + players:
		n.process_mode = Node.PROCESS_MODE_PAUSABLE
	menu.process_mode = Node.PROCESS_MODE_ALWAYS

	Events.request_start_match.connect(_on_request_start_match)
	Events.request_main_menu.connect(_enter_attract)
	Events.slow_motion.connect(_on_slow_motion)

	_enter_attract.call_deferred()


func _enter_attract() -> void:
	_set_paused(false)
	_in_match = false
	GameConfig.mode = GameConfig.Mode.ATTRACT
	match_manager.stop_match()
	_assign_brains()
	camera_rig.set_attract(true)
	if menu.has_method("show_menu"):
		menu.show_menu()
	match_manager.start_match()


func _on_request_start_match() -> void:
	_set_paused(false)
	_in_match = true
	match_manager.stop_match()
	_assign_brains()
	camera_rig.set_attract(false)
	if menu.has_method("hide_menu"):
		menu.hide_menu()
	match_manager.start_match()


func _assign_brains() -> void:
	for p in players:
		var brain: PlayerBrain
		if GameConfig.is_side_human(p.side):
			brain = HumanBrain.new("p%d_" % (p.player_index + 1))
		else:
			var diff: int = GameConfig.difficulty
			if GameConfig.mode == GameConfig.Mode.ATTRACT:
				diff = GameConfig.Difficulty.HARD
			brain = AIBrain.new(diff)
		p.set_brain(brain)


func _unhandled_input(event: InputEvent) -> void:
	if _in_match and event.is_action_pressed("pause"):
		_set_paused(not get_tree().paused)
		get_viewport().set_input_as_handled()


func _set_paused(paused: bool) -> void:
	if get_tree().paused == paused:
		return
	get_tree().paused = paused
	Engine.time_scale = 1.0
	_slowmo_left = 0.0
	Events.pause_changed.emit(paused)


func _on_slow_motion(time_scale: float, duration: float) -> void:
	Engine.time_scale = clampf(time_scale, 0.05, 1.0)
	_slowmo_left = duration


func _process(delta: float) -> void:
	if _slowmo_left > 0.0:
		# delta is scaled; measure real time instead
		_slowmo_left -= delta / maxf(Engine.time_scale, 0.01)
		if _slowmo_left <= 0.0:
			Engine.time_scale = 1.0
