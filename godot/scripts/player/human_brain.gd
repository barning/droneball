class_name HumanBrain
extends PlayerBrain
## Reads the "p1_*" / "p2_*" input actions. (STUB — player agent owns this)

var prefix: String


func _init(p_prefix: String = "p1_") -> void:
	prefix = p_prefix
