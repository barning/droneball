class_name HumanBrain
extends PlayerBrain
## Reads the "p1_*" / "p2_*" input actions.
## Movement is screen-relative and identical for both players: the camera looks from +z
## toward -z, so "up" = world -z and "right" = world +x.
## Aim is "push where you want it to go": x = world x, depth = how much the stick points
## toward the opponent's baseline (side +1: up is deep; side -1: down is deep).

var prefix: String

var _holding := false
var _button := "hit"
var _dash_prev := false
var _dash_now := false
var _stick := Vector2.ZERO
var _ok := false


func _init(p_prefix: String = "p1_") -> void:
	prefix = p_prefix


func update(_delta: float) -> void:
	if not _ok:
		_ok = InputMap.has_action(prefix + "hit") and InputMap.has_action(prefix + "left")
		if not _ok:
			return
	_stick = Input.get_vector(prefix + "left", prefix + "right", prefix + "up", prefix + "down")
	var hit := Input.is_action_pressed(prefix + "hit")
	var lob := Input.is_action_pressed(prefix + "lob")
	if not _holding and (hit or lob):
		_holding = true
		_button = "hit" if hit else "lob"
	elif _holding and not (hit or lob):
		_holding = false
	var d := Input.is_action_pressed(prefix + "dash")
	_dash_now = d and not _dash_prev
	_dash_prev = d


func _side() -> int:
	var cp := player as CourtPlayer
	return cp.side if cp != null else 1


func get_move() -> Vector2:
	return _stick.limit_length(1.0)


func get_aim() -> Vector2:
	var v := _stick.limit_length(1.0)
	return Vector2(v.x, -float(_side()) * v.y)


func is_swing_held() -> bool:
	return _holding


func get_swing_button() -> String:
	return _button


func wants_dash() -> bool:
	return _dash_now
