extends Node
## Developer command-line hooks (pass after `--`):
##   --shot=/abs/path.png    save a screenshot, then quit
##   --shot-delay=6          seconds (real time) before the screenshot (default 6)
##   --mode=attract|vs_ai|versus|watch   (watch = AI vs AI, broadcast camera, no menu)   start directly in that mode
##   --log-events            print gameplay events (integration debugging)
##   --quit-after-sec=20     quit after N real seconds (smoke tests)
## Example: godot --path godot -- --mode=vs_ai --shot=/tmp/a.png --shot-delay=8

var _shot_path := ""
var _shot_delay := 6.0
var _quit_after := -1.0
var _t := 0.0
var _pending_mode: GameConfig.Mode = GameConfig.Mode.VS_AI


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		var key := kv[0]
		var val := kv[1] if kv.size() > 1 else ""
		match key:
			"shot": _shot_path = val
			"shot-delay": _shot_delay = val.to_float()
			"quit-after-sec": _quit_after = val.to_float()
			"log-events": _connect_logging()
			"mode":
				match val:
					"vs_ai":
						_pending_mode = GameConfig.Mode.VS_AI
						_start_match.call_deferred()
					"watch":
						_watch.call_deferred()
					"versus":
						_pending_mode = GameConfig.Mode.LOCAL_VERSUS
						_start_match.call_deferred()


func _start_match() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	GameConfig.mode = _pending_mode
	Events.request_start_match.emit()


func _process(delta: float) -> void:
	_t += delta / maxf(Engine.time_scale, 0.01)
	if _shot_path != "" and _t >= _shot_delay:
		var img := get_viewport().get_texture().get_image()
		img.save_png(_shot_path)
		print("[dev] screenshot saved: ", _shot_path)
		_shot_path = ""
		get_tree().quit()
	if _quit_after > 0.0 and _t >= _quit_after:
		print("[dev] quit-after-sec reached")
		get_tree().quit()


func _connect_logging() -> void:
	Events.drone_hit.connect(func(side: int, _i: int, shot: Dictionary) -> void:
		print("[ev %.1f] HIT side=%d kind=%s q=%.2f dur=%.2f target=%s" % [_t, side, shot.get("kind"), shot.get("quality", 0.0), shot.get("duration", 0.0), shot.get("target")]))
	Events.player_swung.connect(func(side: int, _i: int, contact: bool) -> void:
		if not contact: print("[ev %.1f] WHIFF side=%d" % [_t, side]))
	Events.point_scored.connect(func(w: int, reason: String, pos: Vector3) -> void:
		print("[ev %.1f] POINT winner=%d reason=%s at %s" % [_t, w, reason, pos]))
	Events.score_changed.connect(func(a: int, b: int, ga: int, gb: int) -> void:
		print("[ev %.1f] SCORE %d-%d games %d-%d" % [_t, a, b, ga, gb]))
	Events.serve_started.connect(func(s: int) -> void: print("[ev %.1f] SERVE side=%d" % [_t, s]))
	Events.pit_stop.connect(func(a: bool) -> void: print("[ev %.1f] PIT STOP %s" % [_t, a]))
	Events.line_call.connect(func(_p: Vector3, m: float, is_in: bool) -> void: print("[ev %.1f] LINE CALL in=%s margin=%.2f" % [_t, is_in, m]))
	Events.match_ended.connect(func(w: int) -> void: print("[ev %.1f] MATCH END winner=%d" % [_t, w]))


func _watch() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var main := get_tree().current_scene
	if main.get("menu"):
		main.menu.hide_menu()
	if main.get("camera_rig"):
		main.camera_rig.set_attract(false)
