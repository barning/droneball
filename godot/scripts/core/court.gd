class_name Court
## Court geometry and rule constants. Net is the plane z = 0.
## Side +1 = near half (z > 0, Player 1). Side -1 = far half (z < 0, Player 2 / AI).

const HALF_WIDTH := 3.0          ## x extent of the court lines
const HALF_LENGTH := 6.5         ## z extent (baseline) of each half
const NET_HEIGHT := 1.9          ## top of the net / light curtain
const NET_HALF_WIDTH := 3.6      ## net posts sit slightly outside the court
const DEAD_HEIGHT := 0.45        ## drone below this = "ball down"
const PLAYER_BOUNDS_X := 5.5     ## players may run outside the side lines
const PLAYER_BOUNDS_Z := 9.0     ## ... and behind the baseline
const PLAYER_NET_GAP := 0.4      ## players can't get closer to the net than this

const REACH_RADIUS := 1.5        ## horizontal reach of a swing
const REACH_MIN_Y := 0.5
const REACH_MAX_Y := 2.7
const SWEET_SPOT_HEIGHT := 1.2
const SMASH_MIN_HEIGHT := 2.0

const SERVE_HOVER_HEIGHT := 1.35
const RALLY_SPEEDUP := 0.04      ## +4 % per successful return
const RALLY_SPEED_CAP := 1.6

const COLOR_SIDE_POS := Color(0.25, 0.88, 1.0)   ## P1 / near — cyan
const COLOR_SIDE_NEG := Color(1.0, 0.6, 0.24)    ## P2 / far  — orange
const COLOR_NEUTRAL := Color(0.95, 0.95, 1.0)


static func side_of(pos: Vector3) -> int:
	return 1 if pos.z >= 0.0 else -1


static func in_bounds(pos: Vector3, margin: float = 0.0) -> bool:
	return absf(pos.x) <= HALF_WIDTH + margin and absf(pos.z) <= HALF_LENGTH + margin


static func side_color(side: int) -> Color:
	if side > 0:
		return COLOR_SIDE_POS
	if side < 0:
		return COLOR_SIDE_NEG
	return COLOR_NEUTRAL


## Where a player of [param side] stands when the point starts.
static func home_position(side: int, serving: bool) -> Vector3:
	var z := (HALF_LENGTH - 1.2) if serving else (HALF_LENGTH - 2.0)
	return Vector3(0.0, 0.0, z * side)


## Launch/landing pad for the drone, just outside the side line at the net.
static func pad_position() -> Vector3:
	return Vector3(HALF_WIDTH + 1.6, 0.0, 0.0)


## Direction "toward the opponent" for a side (unit z).
static func forward_of(side: int) -> Vector3:
	return Vector3(0, 0, -side)
