extends Node
## Global signal bus (autoload "Events"). Keep payloads simple.

## A player made contact. shot keys: kind (String), target (Vector3), duration (float),
## apex (float), quality (float 0..1), power (float 0..1), speed (float m/s, peak)
signal drone_hit(side: int, player_index: int, shot: Dictionary)
## A swing happened (hit or whiff) — for audio/feedback.
signal player_swung(side: int, player_index: int, made_contact: bool)
## Drone went below DEAD_HEIGHT. side = half it went down in (0 = outside court).
signal drone_down(position: Vector3, side: int, in_bounds: bool)
## Drone flew into the net.
signal drone_net(position: Vector3)

## Rules / flow (emitted by MatchManager)
signal match_started()
signal serve_started(server_side: int)
signal point_scored(winner_side: int, reason: String, position: Vector3)
signal score_changed(score_pos: int, score_neg: int, games_pos: int, games_neg: int)
signal game_ended(winner_side: int)
signal match_ended(winner_side: int)
signal rally_changed(hits: int, speed_multiplier: float)

## Drone systems (emitted by Drone)
signal battery_changed(level: float)          ## 0..1, emitted when it changes by >= 1 %
signal pit_stop(active: bool)                 ## battery swap started / finished
## Officiating (emitted by MatchManager): a close call at a line
signal line_call(position: Vector3, margin_m: float, is_in: bool)

## Presentation hints
signal camera_shake(strength: float)
signal slow_motion(time_scale: float, duration: float)
signal camera_focus(position: Vector3, duration: float)

## UI → game
signal request_start_match()   ## uses GameConfig
signal request_main_menu()
signal pause_changed(paused: bool)
