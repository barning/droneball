class_name MatchManager
extends Node
## Rules, scoring and point flow. (STUB — game/UI agent owns this)
##
## PUBLIC API:
##   func setup(drone: Drone, players: Array) -> void   — players[0] = side +1, players[1] = side -1
##   func start_match() -> void    — reads GameConfig; emits Events.match_started, then serves
##   func stop_match() -> void     — halts flow, parks the drone
##   var score: Dictionary         — {1: int, -1: int}
##   var games: Dictionary         — {1: int, -1: int}
##   var server_side: int
## Listens: drone.went_down, drone.hit_net, Events.drone_hit
## Emits: Events.serve_started, point_scored, score_changed, game_ended, match_ended,
##        rally_changed, slow_motion, camera_focus, camera_shake
## Sets: drone.speed_multiplier, player.can_move / can_swing / is_serving, player.reset_to()

var drone: Node3D
var players: Array = []
var score := {1: 0, -1: 0}
var games := {1: 0, -1: 0}
var server_side := 1


func setup(p_drone: Node3D, p_players: Array) -> void:
	drone = p_drone
	players = p_players


func start_match() -> void:
	Events.match_started.emit()


func stop_match() -> void:
	pass
