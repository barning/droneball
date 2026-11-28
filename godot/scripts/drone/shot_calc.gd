class_name ShotCalc
## Turns a swing into a drone trajectory.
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
##     margin: float             optional: how far inside the lines the intended target stays
##                               (default IN_MARGIN; aggressive players aim closer to the lines)
##   output:
##     kind: String              "drive" | "smash" | "lob" | "drop" | "serve"
##     target: Vector3           planned touchdown point (y = 0). May be out of bounds / short of net on bad timing.
##     apex: float               max height of the arc (m). May be below NET_HEIGHT at the net on bad timing.
##     duration: float           seconds start → touchdown (already divided by speed_multiplier)
##     quality: float, power: float, speed: float (peak m/s, for UI/audio)
##   extra output keys (used by Drone.strike when present, safe to ignore):
##     vy0: float                initial vertical speed of the arc (lets smashes start downward)
##     start: Vector3            drone_pos the shot was computed from
##     net_clearance: float      planned height above the net tape when crossing z = 0 (m)
##
## static func timing_quality(drone_pos: Vector3, sweet_spot: Vector3) -> float
## static func set_seed(seed: int) -> void   — make scatter deterministic (tests)
##
## Plan model (shared with Drone): horizontal motion is linear from start to target over
## `duration`; vertical is y(t) = y0 + vy0·t − ½·g·t², with y(duration) = 0.

const IN_MARGIN := 0.35            ## intended targets stay this far inside the lines
const PERFECT_RADIUS := 0.18       ## timing_quality() = 1 within this distance of the sweet spot
const ZERO_RADIUS := 1.45          ## ... and 0 beyond this
const SMASH_MIN_CHARGE := 0.55     ## a quick kill at the net needs a little less wind-up than 70 %
const SMASH_MAX_DEPTH := 4.6       ## hitter |z| for a smash: from the net to mid-court

static var _rng: RandomNumberGenerator = _make_rng()


static func _make_rng() -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.randomize()
	return r


static func set_seed(seed_value: int) -> void:
	_rng.seed = seed_value


static func compute(p: Dictionary) -> Dictionary:
	var side: int = 1 if int(p.get("hitter_side", 1)) >= 0 else -1
	var hitter_pos: Vector3 = p.get("hitter_pos", Vector3(0, 0, Court.HALF_LENGTH * 0.7 * side))
	var start: Vector3 = p.get("drone_pos", hitter_pos + Vector3(0, Court.SWEET_SPOT_HEIGHT, 0))
	var aim: Vector2 = p.get("aim", Vector2.ZERO)
	aim = Vector2(clampf(aim.x, -1.0, 1.0), clampf(aim.y, -1.0, 1.0))
	var charge: float = clampf(float(p.get("charge", 0.5)), 0.0, 1.0)
	var button: String = str(p.get("button", "hit"))
	var q: float = clampf(float(p.get("quality", 1.0)), 0.0, 1.0)
	var mult: float = maxf(float(p.get("speed_multiplier", 1.0)), 0.1)
	var is_serve: bool = bool(p.get("is_serve", false))
	var margin: float = clampf(float(p.get("margin", IN_MARGIN)), 0.05, 1.5)
	var fwd := float(-side)   # z sign of the opponent's half

	# ---- classification -------------------------------------------------------------
	var near_net := absf(hitter_pos.z) < SMASH_MAX_DEPTH
	var kind := "drive"
	if is_serve:
		kind = "serve"
	elif button == "lob":
		kind = "lob"
	elif start.y > Court.SMASH_MIN_HEIGHT and near_net and charge >= SMASH_MIN_CHARGE:
		kind = "smash"
	elif charge < 0.2 and absf(hitter_pos.z) < 5.0:
		kind = "drop"

	# ---- intended placement & pace per kind ----------------------------------------
	var depth := 4.5          # metres beyond the net
	var x := 0.0
	var clearance := 0.7      # metres above the net tape
	var hspeed := 8.0         # horizontal m/s
	var t_min := 0.9
	var t_max := 2.4
	var apex_wish := -1.0     # lob: explicit apex
	var risk := 1.0           # scatter scale
	match kind:
		"serve":
			# two serves: low & short (aim short: skims the tape, drops fast — hard to attack)
			# or high & deep (aim deep: a tall arc to the back of the court)
			x = aim.x * 1.7
			if aim.y < 0.0:
				depth = 2.5 + (aim.y + 1.0) * 0.9 + charge * 0.3
				clearance = 0.32
				t_min = 1.3
				t_max = 1.6
			else:
				depth = 5.0 + aim.y * 1.0 + charge * 0.3
				clearance = 2.0 + 0.5 * aim.y
				t_min = 1.6
				t_max = 2.0
			hspeed = lerpf(5.5, 7.5, charge)
			risk = 0.35
		"drive":
			depth = 4.5 + aim.y * 1.7 + (charge - 0.5) * 0.6
			x = aim.x * 2.9
			clearance = lerpf(1.1, 0.4, charge)
			hspeed = lerpf(6.5, 12.5, charge)
			t_min = 0.9
			t_max = 1.9
			risk = lerpf(0.8, 1.4, charge)
		"smash":
			depth = 3.4 + aim.y * 1.4
			x = aim.x * 2.7
			clearance = 0.3
			# from mid-court a smash is a little slower (and riskier) than a kill at the net
			var far := clampf((absf(hitter_pos.z) - 3.0) / (SMASH_MAX_DEPTH - 3.0), 0.0, 1.0)
			hspeed = lerpf(12.0, 17.0, (charge - SMASH_MIN_CHARGE) / (1.0 - SMASH_MIN_CHARGE)) * lerpf(1.0, 0.8, far)
			t_min = lerpf(0.5, 0.65, far)
			t_max = 0.85
			risk = lerpf(1.3, 1.55, far)
		"drop":
			depth = 1.4 + aim.y * 0.35
			x = aim.x * 2.0
			clearance = 0.32
			hspeed = 4.0
			t_min = 1.15
			t_max = 1.4
			risk = 1.1   # touch shot: mistimed drops find the net
		"lob":
			depth = 5.3 + aim.y * 0.8
			x = aim.x * 2.2
			apex_wish = 4.5 + 1.5 * charge
			t_min = 2.0
			t_max = 2.4
			hspeed = 1.0  # unused: lob time comes from apex
			risk = 0.5

	if kind == "lob":
		# a mistimed lob comes up short: an invitation to smash
		depth -= pow(1.0 - q, 1.2) * 2.6
	depth = clampf(depth, 0.9, Court.HALF_LENGTH - margin)
	x = clampf(x, -(Court.HALF_WIDTH - margin), Court.HALF_WIDTH - margin)

	# ---- timing scatter: rewards clean contact, punishes mistimed swings ------------
	var e := pow(1.0 - q, 1.5) * risk
	if e > 0.0001:
		depth += clampf(_rng.randfn(0.0, 1.0), -2.2, 2.2) * e * 1.7
		x += clampf(_rng.randfn(0.0, 1.0), -2.2, 2.2) * e * 1.6
		# mistimed contact mostly flattens the shot (→ net risk), sometimes pops it up
		var flat := _rng.randf_range(0.25, 1.25) * e * 1.3
		if _rng.randf() < 0.25:
			flat = -flat * 0.6
		clearance -= flat
		if apex_wish > 0.0:
			apex_wish -= flat * 1.2
	if kind == "serve":
		# serves are always a moderate, safe-ish arc into the opponent's half
		depth = clampf(depth, 2.2, Court.HALF_LENGTH - 0.4)
		x = clampf(x, -(Court.HALF_WIDTH - 0.4), Court.HALF_WIDTH - 0.4)
		clearance = maxf(clearance, 0.22)

	var target := Vector3(x, 0.0, fwd * depth)

	# ---- duration -------------------------------------------------------------------
	var hdist := Vector2(target.x - start.x, target.z - start.z).length()
	var duration: float
	if kind == "lob":
		duration = lerpf(t_min, t_max, clampf((apex_wish - 4.5) / 1.5, 0.0, 1.0))
	else:
		var hs := hspeed * lerpf(0.82, 1.0, q)          # weak contact = less pace
		if q > 0.85:
			hs *= 1.06                                    # crisp contact bonus
		duration = clampf(hdist / maxf(hs, 0.1), t_min, t_max)
	duration = maxf(duration / mult, 0.3)

	# ---- vertical profile -----------------------------------------------------------
	var y0 := maxf(start.y, 0.05)
	var vy0: float
	if kind == "lob":
		vy0 = _vy0_from_apex(y0, maxf(apex_wish, y0 + 0.5), duration)
	else:
		var z0 := start.z
		var u := -1.0
		if z0 * fwd < -0.02 and absf(z0 - target.z) > 0.05:
			u = z0 / (z0 - target.z)       # fraction of the flight at which z = 0
		if u > 0.0 and u < 1.0:
			u = clampf(u, 0.04, 0.96)
			var y_net := Court.NET_HEIGHT + clearance
			vy0 = (y_net - y0 * (1.0 - u * u)) / (duration * u * (1.0 - u))
		else:
			vy0 = _vy0_from_apex(y0, maxf(y0, Court.NET_HEIGHT + 0.6), duration)
	# keep the arc physical: positive effective gravity, not absurdly strong
	vy0 = maxf(vy0, -0.7 * y0 / duration)
	var g := 2.0 * (y0 + vy0 * duration) / (duration * duration)
	var apex := y0 + (vy0 * vy0 / (2.0 * g) if vy0 > 0.0 else 0.0)

	var vh := hdist / duration
	var v_end := vy0 - g * duration
	var speed := sqrt(vh * vh + maxf(vy0 * vy0, v_end * v_end))

	var net_clear := -INF
	var zc := start.z
	if zc * fwd < 0.0 and absf(zc - target.z) > 0.001:
		var uc := zc / (zc - target.z)
		var tc := uc * duration
		net_clear = y0 + vy0 * tc - 0.5 * g * tc * tc - Court.NET_HEIGHT

	return {
		"kind": kind,
		"target": target,
		"apex": apex,
		"duration": duration,
		"quality": q,
		"power": charge,
		"speed": speed,
		"vy0": vy0,
		"start": start,
		"net_clearance": net_clear,
	}


## Initial vertical speed so that a parabola from y0 peaks at apex and lands (y = 0) at t = duration.
static func _vy0_from_apex(y0: float, apex: float, duration: float) -> float:
	var h := maxf(apex - y0, 0.0)
	var g := 2.0 * pow(sqrt(h) + sqrt(maxf(apex, 0.01)), 2.0) / (duration * duration)
	return sqrt(2.0 * g * h)


static func timing_quality(drone_pos: Vector3, sweet_spot: Vector3) -> float:
	var d := drone_pos - sweet_spot
	# being too high/low hurts a little more than being a bit to the side
	var dist := Vector3(d.x, d.y * 1.2, d.z).length()
	return clampf(1.0 - smoothstep(PERFECT_RADIUS, ZERO_RADIUS, dist), 0.0, 1.0)
