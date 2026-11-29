extends Node
## Ambient wind (autoload "Wind"). Smooth, gusty, deterministic per session seed.
## Gameplay rule: the drone's autopilot compensates wind on its planned path, so wind is
## mostly visible (drone leans into it, slight hover drift, flags, trees) — never unfair.
##
## API:
##   var velocity: Vector3      current wind at court height (m/s), horizontal
##   var gust: float            0..1 how gusty right now
##   func strength() -> float   |velocity|
##   func set_enabled(on: bool) — off = calm
##   var base_speed: float      mean wind (m/s), randomised per match via reroll()
##   func reroll() -> void      new direction/strength (call at match start)

var velocity := Vector3.ZERO
var gust := 0.0
var base_speed := 2.0
var enabled := true

var _dir_angle := 0.0
var _t := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_rng.randomize()
	reroll()


func reroll() -> void:
	_dir_angle = _rng.randf_range(0.0, TAU)
	base_speed = _rng.randf_range(0.5, 4.0)


func set_enabled(on: bool) -> void:
	enabled = on


func strength() -> float:
	return velocity.length()


func _process(delta: float) -> void:
	_t += delta
	if not enabled:
		velocity = velocity.lerp(Vector3.ZERO, clampf(delta * 2.0, 0.0, 1.0))
		gust = 0.0
		return
	# Layered sines = cheap smooth noise. Gusts are ~6-12 s apart and last a few seconds.
	var g := 0.5 + 0.5 * sin(_t * 0.61) * sin(_t * 0.23 + 1.3)
	gust = clampf(pow(g, 3.0) * 1.6, 0.0, 1.0)
	var ang := _dir_angle + 0.35 * sin(_t * 0.11) + 0.15 * sin(_t * 0.47)
	var spd := base_speed * (0.7 + 0.15 * sin(_t * 0.9)) + base_speed * 1.2 * gust
	velocity = Vector3(cos(ang), 0.0, sin(ang)) * spd
