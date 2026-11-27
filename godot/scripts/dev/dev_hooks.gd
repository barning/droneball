extends Node
## Developer command-line hooks (pass after `--`):
##   --shot=/abs/path.png    save a screenshot, then quit
##   --shot-delay=6          seconds (real time) before the screenshot (default 6)
##   --mode=attract|vs_ai|versus   start directly in that mode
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
			"mode":
				match val:
					"vs_ai":
						_pending_mode = GameConfig.Mode.VS_AI
						_start_match.call_deferred()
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
