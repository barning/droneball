class_name MatchManager
extends Node
## Rules, scoring and point flow.
##
## PUBLIC API:
##   func setup(drone: Drone, players: Array) -> void   — players[0] = side +1, players[1] = side -1
##   func start_match() -> void    — reads GameConfig; emits Events.match_started, then serves
##   func stop_match() -> void     — halts flow, parks the drone (cancels every pending timer/await)
##   var score: Dictionary         — {1: int, -1: int}
##   var games: Dictionary         — {1: int, -1: int}
##   var server_side: int
##   var phase: Phase              — IDLE, SERVE, RALLY, POINT, ENDED
##   var rally_hits: int           — strikes this point (serve included)
##   var points_to_win / win_by / points_cap / games_to_win — the rules in force for this match
## Listens: drone.went_down, drone.hit_net, Events.drone_hit
## Emits: Events.match_started, serve_started, point_scored, score_changed, game_ended,
##        match_ended, rally_changed, slow_motion, camera_focus, camera_shake
## Sets: drone.speed_multiplier, player.can_move / can_swing / is_serving, player.reset_to()
##
## Rules (docs/GAME_DESIGN.md §2):
##   in-bounds down on side S          → point to -S          ("DOWN")
##   down outside the court            → point against drone.last_hitter_side ("OUT")
##   net                               → point against drone.last_hitter_side ("NET")
##   anything before the serve was hit → point against the server ("FAULT")
##   Winner of a point serves next. Game to points_to_win, win by win_by, hard cap points_cap.

enum Phase { IDLE, SERVE, RALLY, POINT, ENDED }

const POINT_SOUND_PATH := "res://audio/point.wav"
const ATTRACT_POINTS := 7
const ATTRACT_RESTART_DELAY := 5.0

## Delays (game seconds). The self-test sets [member instant] to run every wait synchronously.
var first_serve_delay := 1.0
var point_pause := 2.5
var game_pause := 3.6
var instant := false

var drone: Drone
var players: Array = []
var score := {1: 0, -1: 0}
var games := {1: 0, -1: 0}
var server_side := 1
var phase: Phase = Phase.IDLE
var rally_hits := 0
var game_number := 1
var is_attract := false

var points_to_win := 11
var win_by := 2
var points_cap := 15
var games_to_win := 1

var _gen := 0
var _point_sound: AudioStreamPlayer


func _ready() -> void:
	_point_sound = AudioStreamPlayer.new()
	_point_sound.name = "PointSound"
	if ResourceLoader.exists(POINT_SOUND_PATH):
		_point_sound.stream = load(POINT_SOUND_PATH) as AudioStream
	_point_sound.volume_db = -3.0
	add_child(_point_sound)
	if not Events.drone_hit.is_connected(_on_drone_hit):
		Events.drone_hit.connect(_on_drone_hit)


func setup(p_drone: Drone, p_players: Array) -> void:
	if drone:
		if drone.went_down.is_connected(_on_drone_went_down):
			drone.went_down.disconnect(_on_drone_went_down)
		if drone.hit_net.is_connected(_on_drone_hit_net):
			drone.hit_net.disconnect(_on_drone_hit_net)
	drone = p_drone
	players = p_players
	if drone:
		drone.went_down.connect(_on_drone_went_down)
		drone.hit_net.connect(_on_drone_hit_net)


# --------------------------------------------------------------------------- flow

func start_match() -> void:
	stop_match()
	var gen := _gen
	is_attract = GameConfig.mode == GameConfig.Mode.ATTRACT
	if is_attract:
		points_to_win = ATTRACT_POINTS
		win_by = 2
		points_cap = ATTRACT_POINTS + 3
		games_to_win = 1
		server_side = 1 if randf() < 0.5 else -1
	else:
		points_to_win = maxi(GameConfig.points_to_win, 1)
		win_by = maxi(GameConfig.win_by, 1)
		points_cap = maxi(GameConfig.points_cap, points_to_win)
		games_to_win = maxi(GameConfig.games_to_win, 1)
		server_side = 1
	score = {1: 0, -1: 0}
	games = {1: 0, -1: 0}
	game_number = 1
	_set_rally(0)
	Events.match_started.emit()
	_emit_score()
	_set_players_swing(false)
	for p: CourtPlayer in players:
		p.is_serving = false
		p.reset_to(Court.home_position(p.side, p.side == server_side))
	await _wait(first_serve_delay)
	if gen != _gen:
		return
	_start_serve()


func stop_match() -> void:
	_gen += 1
	phase = Phase.IDLE
	rally_hits = 0
	if drone:
		drone.speed_multiplier = 1.0
		drone.park()
	for p: CourtPlayer in players:
		p.is_serving = false
		p.can_swing = false
		p.can_move = true


func _start_serve() -> void:
	phase = Phase.SERVE
	_set_rally(0)
	for p: CourtPlayer in players:
		var serving := p.side == server_side
		p.reset_to(Court.home_position(p.side, serving))
		p.is_serving = serving
		p.can_move = true
		p.can_swing = true
	if drone:
		drone.speed_multiplier = 1.0
		drone.go_to_serve(server_side)
	Events.serve_started.emit(server_side)


func _on_drone_hit(side: int, _player_index: int, shot: Dictionary) -> void:
	match phase:
		Phase.SERVE:
			phase = Phase.RALLY
			for p: CourtPlayer in players:
				p.is_serving = false
			_set_rally(1)
		Phase.RALLY:
			_set_rally(rally_hits + 1)
		_:
			return
	if side != 0 and drone:
		drone.speed_multiplier = speed_for_hits(rally_hits)
	if String(shot.get("kind", "")) == "smash" and GameConfig.camera_shake_enabled:
		Events.camera_shake.emit(0.45)


## Speed multiplier after [param hits] strikes (the serve does not speed the drone up).
static func speed_for_hits(hits: int) -> float:
	return minf(pow(1.0 + Court.RALLY_SPEEDUP, maxi(hits - 1, 0)), Court.RALLY_SPEED_CAP)


func _set_rally(hits: int) -> void:
	rally_hits = hits
	var mult := speed_for_hits(hits)
	Events.rally_changed.emit(hits, mult)


# --------------------------------------------------------------------------- point resolution

func _on_drone_went_down(pos: Vector3, side: int, in_bounds: bool) -> void:
	if phase != Phase.SERVE and phase != Phase.RALLY:
		return
	var hitter := drone.last_hitter_side if drone else 0
	if phase == Phase.SERVE or hitter == 0:
		_award_point(-server_side, "FAULT", pos)
	elif in_bounds and side != 0:
		_award_point(-side, "DOWN", pos)
	else:
		_award_point(-hitter, "OUT", pos)


func _on_drone_hit_net(pos: Vector3) -> void:
	if phase != Phase.SERVE and phase != Phase.RALLY:
		return
	var hitter := drone.last_hitter_side if drone else 0
	if phase == Phase.SERVE or hitter == 0:
		_award_point(-server_side, "FAULT", pos)
	else:
		_award_point(-hitter, "NET", pos)


func _award_point(winner: int, reason: String, pos: Vector3) -> void:
	var gen := _gen
	phase = Phase.POINT
	var long_rally := rally_hits >= 8
	_set_players_swing(false)
	for p: CourtPlayer in players:
		p.is_serving = false

	score[winner] += 1
	server_side = winner
	var game_over: bool = _is_game_won(winner)
	var match_over: bool = game_over and games[winner] + 1 >= games_to_win

	Events.point_scored.emit(winner, reason, pos)
	Events.slow_motion.emit(0.35, 0.6)
	Events.camera_focus.emit(pos, 1.2)
	if GameConfig.camera_shake_enabled and (game_over or long_rally):
		Events.camera_shake.emit(0.6 if match_over else 0.35)
	if _point_sound and _point_sound.stream and _point_sound.is_inside_tree():
		_point_sound.play()

	if game_over:
		games[winner] += 1
		Events.game_ended.emit(winner)
		_emit_score()
		if match_over:
			phase = Phase.ENDED
			Events.match_ended.emit(winner)
			if drone:
				drone.speed_multiplier = 1.0
			if is_attract:
				await _wait(ATTRACT_RESTART_DELAY)
				if gen != _gen:
					return
				start_match()
			return
		await _wait(game_pause)
		if gen != _gen:
			return
		score = {1: 0, -1: 0}
		game_number += 1
		_emit_score()
	else:
		_emit_score()
		await _wait(point_pause)
		if gen != _gen:
			return
	_start_serve()


func _is_game_won(side: int) -> bool:
	var s: int = score[side]
	var o: int = score[-side]
	if s >= points_cap:
		return true
	return s >= points_to_win and s - o >= win_by


## True if [param side] wins the game with its next point.
func is_game_point(side: int) -> bool:
	var s: int = score[side] + 1
	var o: int = score[-side]
	return s >= points_cap or (s >= points_to_win and s - o >= win_by)


func is_match_point(side: int) -> bool:
	return is_game_point(side) and games[side] + 1 >= games_to_win


func _emit_score() -> void:
	Events.score_changed.emit(score[1], score[-1], games[1], games[-1])


# --------------------------------------------------------------------------- helpers

func _set_players_swing(enabled: bool) -> void:
	for p: CourtPlayer in players:
		p.can_swing = enabled


## Pause-respecting wait (the SceneTreeTimer stops while the tree is paused).
func _wait(seconds: float) -> void:
	if instant or seconds <= 0.0 or not is_inside_tree():
		return
	await get_tree().create_timer(seconds, false).timeout
