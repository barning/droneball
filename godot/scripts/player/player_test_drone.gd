extends Drone
## Minimal stand-in drone for the player self-test: flies exact ballistic parabolas from
## strike() and answers the planning API from that plan. Overrides every engine callback
## so none of the real Drone's behaviour runs.

var strikes: Array[Dictionary] = []

var _p0 := Vector3.ZERO
var _target := Vector3.ZERO
var _dur := 1.5
var _vy := 0.0
var _g := 9.8
var _t := 0.0


func _ready() -> void:
	pass


func _process(_delta: float) -> void:
	pass


func _physics_process(delta: float) -> void:
	if state != State.FLIGHT:
		velocity = Vector3.ZERO
		return
	_t += delta
	var prev := global_position
	global_position = _plan_at(_t)
	velocity = (global_position - prev) / maxf(delta, 0.0001)
	if global_position.y < Court.DEAD_HEIGHT:
		state = State.DEAD
		var p := global_position
		var inside := Court.in_bounds(p)
		var s := Court.side_of(p) if inside else 0
		went_down.emit(p, s, inside)


func launch(from: Vector3, target: Vector3, apex: float, duration: float, hitter_side: int) -> void:
	global_position = from
	_p0 = from
	_target = Vector3(target.x, 0.0, target.z)
	_dur = maxf(duration, 0.3)
	var h := maxf(apex - from.y, 0.1)
	var root_g := (sqrt(2.0 * h) + sqrt(2.0 * h + 2.0 * maxf(from.y, 0.0))) / _dur
	_g = root_g * root_g
	_vy = sqrt(2.0 * _g * h)
	_t = 0.0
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
	return _plan_at(_t + t_ahead)


func time_to_down() -> float:
	if state != State.FLIGHT:
		return INF
	var c := _p0.y - Court.DEAD_HEIGHT
	var t_down := (_vy + sqrt(maxf(_vy * _vy + 2.0 * _g * c, 0.0))) / _g
	return maxf(t_down - _t, 0.0)


func predicted_down_point() -> Vector3:
	var p := _plan_at(_t + time_to_down()) if state == State.FLIGHT else global_position
	return Vector3(p.x, 0.0, p.z)


func _plan_at(t: float) -> Vector3:
	var u := t / _dur
	var x := lerpf(_p0.x, _target.x, u)
	var z := lerpf(_p0.z, _target.z, u)
	var y := _p0.y + _vy * t - 0.5 * _g * t * t
	return Vector3(x, y, z)
