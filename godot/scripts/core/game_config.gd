extends Node
## Match settings chosen in the menu (autoload "GameConfig").

enum Mode { ATTRACT, VS_AI, LOCAL_VERSUS }
enum Difficulty { EASY, MEDIUM, HARD }

var mode: Mode = Mode.ATTRACT
var difficulty: Difficulty = Difficulty.MEDIUM
var points_to_win: int = 11
var win_by: int = 2
var points_cap: int = 15
var games_to_win: int = 1   ## 1 = single game, 2 = best of 3

var master_volume_db: float = 0.0
var camera_shake_enabled: bool = true


func is_side_human(side: int) -> bool:
	match mode:
		Mode.VS_AI:
			return side > 0
		Mode.LOCAL_VERSUS:
			return true
		_:
			return false


func difficulty_name() -> String:
	return ["Easy", "Medium", "Hard"][difficulty]
