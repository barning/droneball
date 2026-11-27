class_name Drone
extends Node3D
## THE BALL. A caged micro-quad flown by an onboard autopilot.  (STUB — drone agent owns this)
##
## PUBLIC API (do not break):
##   signal went_down(position: Vector3, side: int, in_bounds: bool)
##       Emitted once when the drone, in FLIGHT, drops below Court.DEAD_HEIGHT.
##       side = Court.side_of(position) if inside the court, else 0. Also emit Events.drone_down.
##   signal hit_net(position: Vector3)
##       Emitted when a flight crosses z=0 below Court.NET_HEIGHT within |x| < Court.NET_HALF_WIDTH.
##       The drone then falls to its hitter's side and goes DEAD (no went_down afterwards). Also emit Events.drone_net.
##   signal arrived_for_serve()   — reached its serve hover point.
##   enum State { PARKED, RETURNING, TO_SERVE, SERVE_HOVER, FLIGHT, DEAD }
##   var state: State
##   var last_hitter_side: int     — 0 before the serve; set by strike()
##   var speed_multiplier: float   — set by MatchManager (rally escalation); shortens flight durations
##   var velocity: Vector3         — current world velocity (read-only for others)
##   func park() -> void                       — fly to Court.pad_position() and land. State RETURNING → PARKED.
##   func go_to_serve(server_side: int) -> void — fly to serve_point(server_side) and hover. TO_SERVE → SERVE_HOVER.
##   func serve_point(server_side: int) -> Vector3
##   func is_hittable() -> bool                — true in SERVE_HOVER or FLIGHT
##   func strike(shot: Dictionary, hitter_side: int) -> void
##       shot from ShotCalc.compute(): {kind, target: Vector3 (ground point, y=0), apex: float (m), duration: float (s)}
##       Starts FLIGHT from the current position. Sets last_hitter_side, LED colour.
##   func predict_position(t_ahead: float) -> Vector3  — planned position t seconds from now (FLIGHT), else current
##   func time_to_down() -> float                     — seconds until the plan goes below DEAD_HEIGHT (INF if not in FLIGHT)
##   func predicted_down_point() -> Vector3            — where the plan goes below DEAD_HEIGHT (y = 0)
##   func set_dead_visual() / internal — DEAD: hover at ~0.35 m, LEDs blink red.

signal went_down(position: Vector3, side: int, in_bounds: bool)
signal hit_net(position: Vector3)
signal arrived_for_serve()

enum State { PARKED, RETURNING, TO_SERVE, SERVE_HOVER, FLIGHT, DEAD }

var state: State = State.PARKED
var last_hitter_side: int = 0
var speed_multiplier: float = 1.0
var velocity: Vector3 = Vector3.ZERO


func park() -> void:
	global_position = Court.pad_position()
	state = State.PARKED


func serve_point(server_side: int) -> Vector3:
	return Court.home_position(server_side, true) + Court.forward_of(server_side) * 0.8 + Vector3(0.4, Court.SERVE_HOVER_HEIGHT, 0)


func go_to_serve(server_side: int) -> void:
	last_hitter_side = 0
	global_position = serve_point(server_side)
	state = State.SERVE_HOVER
	arrived_for_serve.emit.call_deferred()


func is_hittable() -> bool:
	return state == State.SERVE_HOVER or state == State.FLIGHT


func strike(shot: Dictionary, hitter_side: int) -> void:
	last_hitter_side = hitter_side
	state = State.FLIGHT


func predict_position(_t_ahead: float) -> Vector3:
	return global_position


func time_to_down() -> float:
	return INF


func predicted_down_point() -> Vector3:
	return Vector3(global_position.x, 0, global_position.z)
