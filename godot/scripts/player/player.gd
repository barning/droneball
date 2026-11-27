class_name CourtPlayer
extends CharacterBody3D
## An athlete with a smart paddle. (STUB — player agent owns this)
##
## PUBLIC API (do not break):
##   var side: int               (+1 near / -1 far) — set before add_child
##   var player_index: int       (0 = P1, 1 = P2)
##   var drone: Drone            — set before add_child
##   var opponent: CourtPlayer   — set by main after both exist
##   var can_move: bool          — MatchManager toggles
##   var can_swing: bool         — MatchManager toggles (false between points)
##   var is_serving: bool        — MatchManager sets for the server during SERVE
##   func set_brain(brain: PlayerBrain) -> void
##   func reset_to(pos: Vector3) -> void      — teleport, zero velocity, face the net, cancel swing
##   func get_sweet_spot() -> Vector3         — world point where contact is perfect
##   func can_reach_drone() -> bool
##
## Hitting rules the player enforces itself:
##   drone.is_hittable(), drone.last_hitter_side != side,
##   and Court.side_of(drone pos) == side (no reaching over the net),
##   unless serving (drone in SERVE_HOVER on own side, is_serving).
##   On contact: shot := ShotCalc.compute({...}); drone.strike(shot, side);
##               Events.drone_hit.emit(side, player_index, shot)
##   Every swing: Events.player_swung.emit(side, player_index, made_contact)

var side: int = 1
var player_index: int = 0
var drone: Drone
var opponent: CourtPlayer
var can_move: bool = true
var can_swing: bool = true
var is_serving: bool = false
var brain: PlayerBrain


func set_brain(p_brain: PlayerBrain) -> void:
	brain = p_brain
	if brain:
		brain.setup(self, drone)


func reset_to(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	look_at(Vector3(pos.x, pos.y, 0.0) if absf(pos.z) > 0.01 else pos + Vector3.FORWARD, Vector3.UP)


func get_sweet_spot() -> Vector3:
	return global_position + Court.forward_of(side) * 0.8 + Vector3.UP * Court.SWEET_SPOT_HEIGHT


func can_reach_drone() -> bool:
	return false
