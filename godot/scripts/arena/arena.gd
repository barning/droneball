class_name Arena
extends Node3D
## Floodlit night park court: ground, lines, net, floodlights, trees, benches, fence,
## WorldEnvironment (sky, fog, glow, tonemapping) and ambience audio. (STUB — arena agent owns this)
## Must build everything procedurally in _ready(). The net needs no collision (net logic is rule-based).
## Ground at y = 0.

func _ready() -> void:
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(20, 30)
	ground.mesh = pm
	add_child(ground)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	add_child(sun)
