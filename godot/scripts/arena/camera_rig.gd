class_name CameraRig
extends Node3D
## Broadcast camera. (STUB — arena agent owns this)
##
## PUBLIC API:
##   func setup(drone: Drone, players: Array) -> void
##   func set_attract(enabled: bool) -> void   — slow cinematic orbit/drift behind the menu
## Listens to Events.camera_shake(strength), Events.camera_focus(position, duration).
## Owns the current Camera3D.

var drone: Node3D
var players: Array = []
var camera: Camera3D


func _ready() -> void:
	camera = Camera3D.new()
	add_child(camera)
	camera.position = Vector3(0, 6, 15)
	camera.current = true
	camera.look_at_from_position(camera.position, Vector3(0, 1, 0))


func setup(p_drone: Node3D, p_players: Array) -> void:
	drone = p_drone
	players = p_players


func set_attract(_enabled: bool) -> void:
	pass
