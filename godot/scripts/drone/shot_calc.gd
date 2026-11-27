class_name ShotCalc
## Turns a swing into a drone trajectory. (STUB — drone agent owns this)
##
## static func compute(p: Dictionary) -> Dictionary
##   input p:
##     hitter_side: int          (+1 / -1)
##     hitter_pos: Vector3
##     drone_pos: Vector3
##     aim: Vector2              x = world-x offset wish [-1..1], y = depth wish [-1 short .. +1 deep]
##     charge: float             0..1 wind-up
##     button: String            "hit" or "lob"
##     quality: float            0..1 timing quality (1 = sweet spot)
##     speed_multiplier: float   rally escalation
##     is_serve: bool
##   output:
##     kind: String              "drive" | "smash" | "lob" | "drop" | "serve"
##     target: Vector3           planned touchdown point (y = 0). May be out of bounds / short of net on bad timing.
##     apex: float               max height of the arc (m). May be below NET_HEIGHT at the net on bad timing.
##     duration: float           seconds start → touchdown (already divided by speed_multiplier)
##     quality: float, power: float, speed: float (peak m/s, for UI/audio)
##
## static func timing_quality(drone_pos: Vector3, sweet_spot: Vector3) -> float

static func compute(p: Dictionary) -> Dictionary:
	var side: int = p.get("hitter_side", 1)
	var target := Vector3(0, 0, -side * Court.HALF_LENGTH * 0.6)
	return {"kind": "drive", "target": target, "apex": 3.0, "duration": 1.5, "quality": 1.0, "power": 0.5, "speed": 10.0}


static func timing_quality(drone_pos: Vector3, sweet_spot: Vector3) -> float:
	return clampf(1.0 - drone_pos.distance_to(sweet_spot) / Court.REACH_RADIUS, 0.0, 1.0)
