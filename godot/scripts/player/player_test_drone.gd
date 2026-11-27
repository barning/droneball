extends Drone
## Minimal stand-in drone for the player self-test: flies exact ballistic parabolas from
## strike() and answers the planning API from that plan. Overrides every engine callback
## so none of the real Drone's behaviour runs.

var strikes: Array[Dictionary] = []

var _td_p0 := Vector3.ZERO
var _td_target := Vector3.ZERO
var _td_dur := 1.5
var _td_vy := 0.0
var _td_g := 9.8
var _td_t := 0.0


func _ready() -> void:
	pass


func _process(_delta: float) -> void:
	pass


func _physics_process(delta: float) -> void:
	if state != State.FLIGHT:
		velocity = Vector3.ZERO
		return
	_td_t += delta
	var prev := global_position
	global_position = _td_plan_at(_td_t)
	velocity = (global_position - prev) / maxf(delta, 0.0001)
	if global_position.y < Court.DEAD_HEIGHT:
		state = State.DEAD
		var p := global_position
		var inside := Court.in_bounds(p)
		var s := Court.side_of(p) if inside else 0
		went_down.emit(p, s, inside)


func launch(from: Vector3, target: Vector3, apex: float, duration: float, hitter_side: int) -> void:
	global_position = from
	_td_p0 = from
	_td_target = Vector3(target.x, 0.0, target.z)
	_td_dur = maxf(duration, 0.3)
	var h := maxf(apex - from.y, 0.1)
	var root_g := (sqrt(2.0 * h) + sqrt(2.0 * h + 2.0 * maxf(from.y, 0.0))) / _td_dur
	_td_g = root_g * root_g
	_td_vy = sqrt(2.0 * _td_g * h)
	_td_t = 0.0
	last_hitter_side = hitter_side
	state = State.FLIGHT


func hover_at(pos: Vector3) -> void:
	global_position = pos
	last_hitter_side = 0
	state = State.SERVE_HOVER


func is_hittable() -> bool:
	return state == State.SERVE_HOVER or state == State.FLIGHT


func strike(shot: Dictionary, hitter_side: int) -> void:
	strikes.append({"side": hitter_side, "shot": shot, "pos": global_position, "time": Time.get_ticks_msec()})
	var target: Vector3 = shot.get("target", Vector3(0, 0, -hitter_side * 4.0))
	var apex: float = shot.get("apex", 3.0)
	var dur: float = shot.get("duration", 1.5)
	launch(global_position, target, maxf(apex, global_position.y + 0.2), dur, hitter_side)


func predict_position(t_ahead: float) -> Vector3:
	if state != State.FLIGHT:
		return global_position
	return _td_plan_at(_td_t + t_ahead)


func time_to_down() -> float:
	if state != State.FLIGHT:
		return INF
	var c := _td_p0.y - Court.DEAD_HEIGHT
	var t_down := (_td_vy + sqrt(maxf(_td_vy * _td_vy + 2.0 * _td_g * c, 0.0))) / _td_g
	return maxf(t_down - _td_t, 0.0)


func predicted_down_point() -> Vector3:
	var p := _td_plan_at(_td_t + time_to_down()) if state == State.FLIGHT else global_position
	return Vector3(p.x, 0.0, p.z)


func _td_plan_at(t: float) -> Vector3:
	var u := t / _td_dur
	var x := lerpf(_td_p0.x, _td_target.x, u)
	var z := lerpf(_td_p0.z, _td_target.z, u)
	var y := _td_p0.y + _td_vy * t - 0.5 * _td_g * t * t
	return Vector3(x, y, z)
