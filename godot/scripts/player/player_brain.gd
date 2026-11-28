class_name PlayerBrain
extends RefCounted
## Base class for whatever drives a CourtPlayer (human input or AI). (player agent owns subclasses)
## CourtPlayer calls update(delta) once per physics frame, then reads the getters.
##
## Conventions:
##   get_move(): world-space desired direction on the ground, Vector2(x, z), length <= 1.
##   get_aim():  Vector2(x = world-x target wish [-1..1], y = depth wish [-1 short .. +1 deep])
##   is_swing_held(): true while the hit or lob button is held (wind-up). The swing fires on release.
##   get_swing_button(): "hit" or "lob" — which button started the current hold.
##   wants_dash(): true on the frame a dash is requested.
##   get_aim_margin(): how far inside the lines the intended target stays (ShotCalc "margin").
##   on_contact(shot): called by the player right after its paddle struck the drone (feedback hook).

var player: Node3D   ## CourtPlayer
var drone: Node3D    ## Drone


func setup(p_player: Node3D, p_drone: Node3D) -> void:
	player = p_player
	drone = p_drone


func update(_delta: float) -> void:
	pass


func get_move() -> Vector2:
	return Vector2.ZERO


func get_aim() -> Vector2:
	return Vector2.ZERO


func is_swing_held() -> bool:
	return false


func get_swing_button() -> String:
	return "hit"


func wants_dash() -> bool:
	return false


func get_aim_margin() -> float:
	return ShotCalc.IN_MARGIN


func on_contact(_shot: Dictionary) -> void:
	pass
