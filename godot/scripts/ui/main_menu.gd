extends CanvasLayer
## Title + mode select (VS AI w/ difficulty, Local Versus), match length, controls, quit.
## Sets GameConfig then emits Events.request_start_match. Shown over attract mode.
## Also owns pause menu & match-result screen (or separate scenes). (STUB — game/UI agent owns this)

func show_menu() -> void:
	visible = true


func hide_menu() -> void:
	visible = false
