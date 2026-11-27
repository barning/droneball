class_name AIBrain
extends PlayerBrain
## Computer opponent. Reads Drone.predict_position()/predicted_down_point(). (STUB — player agent owns this)

var difficulty: int


func _init(p_difficulty: int = 1) -> void:
	difficulty = p_difficulty
