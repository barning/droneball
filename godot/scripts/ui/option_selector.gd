class_name OptionSelector
extends Button
## A focusable "‹ VALUE ›" menu row. Left/right (keys, D-pad, stick) change the value,
## accept / click cycles forward, right-click cycles back.

signal value_changed(index: int)

var options: PackedStringArray = []
var index := 0

var _caption: Label
var _value: Label
var _left: Label
var _right: Label


func _init(p_caption: String = "", p_options: PackedStringArray = PackedStringArray(), p_index: int = 0) -> void:
	options = p_options
	index = clampi(p_index, 0, maxi(options.size() - 1, 0))
	custom_minimum_size = Vector2(0, 58)
	focus_mode = Control.FOCUS_ALL
	alignment = HORIZONTAL_ALIGNMENT_LEFT

	var row := UiTheme.hbox(10)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 24
	row.offset_right = -18
	add_child(row)
	_caption = UiTheme.label(p_caption.to_upper(), 15, UiTheme.TEXT_DIM, 700, 0.0, false, 1)
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_caption)
	_left = UiTheme.label("‹", 26, UiTheme.TEXT_FAINT, 600)
	_left.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(_left)
	_value = UiTheme.label("", 20, UiTheme.TEXT, 700)
	_value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_value.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_value.custom_minimum_size = Vector2(190, 0)
	row.add_child(_value)
	_right = UiTheme.label("›", 26, UiTheme.TEXT_FAINT, 600)
	_right.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(_right)
	_refresh()


func _ready() -> void:
	pressed.connect(func() -> void: step(1))
	focus_entered.connect(_refresh)
	focus_exited.connect(_refresh)
	UiTheme.hover_focus(self)


func _gui_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_left", true):
		step(-1)
		accept_event()
	elif event.is_action_pressed("ui_right", true):
		step(1)
		accept_event()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			step(-1)
			accept_event()


func step(dir: int) -> void:
	if options.is_empty():
		return
	index = posmod(index + dir, options.size())
	_refresh()
	value_changed.emit(index)
	if is_inside_tree():
		var tw := create_tween()
		_value.pivot_offset = _value.size * 0.5
		_value.scale = Vector2(1.12, 1.12)
		tw.tween_property(_value, "scale", Vector2.ONE, 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func set_index(i: int) -> void:
	index = clampi(i, 0, maxi(options.size() - 1, 0))
	_refresh()


func _refresh() -> void:
	if _value == null:
		return
	_value.text = options[index].to_upper() if index < options.size() else ""
	var focused := has_focus()
	var arrow_col := UiTheme.CYAN if focused else UiTheme.TEXT_FAINT
	_left.add_theme_color_override("font_color", arrow_col)
	_right.add_theme_color_override("font_color", arrow_col)
	_caption.add_theme_color_override("font_color", UiTheme.TEXT if focused else UiTheme.TEXT_DIM)
