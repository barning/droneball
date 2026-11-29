extends CanvasLayer
## Pause overlay (process_mode ALWAYS). Opens on Events.pause_changed(true).
## Resume / Restart match / Main menu. Esc/Start is handled by main.gd ("pause" action);
## B / ui_cancel (when it is not also "pause") resumes from here.

var _root: Control
var _card: PanelContainer
var _resume: Button
var _buttons: Array[Button] = []


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.theme = UiTheme.get_theme()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	_root.add_child(UiTheme.dimmer(0.62))

	var v := UiTheme.vbox(10)
	v.custom_minimum_size = Vector2(420, 0)
	var title := UiTheme.label("PAUSED", 54, UiTheme.TEXT, 900, 0.12, true, 4)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var bar := UiTheme.gradient_bar(120, 4)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(bar)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 14)
	v.add_child(gap)

	_resume = _add_button(v, "Resume", _on_resume, true)
	_add_button(v, "Restart match", _on_restart)
	_add_button(v, "Main menu", _on_main_menu)

	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 6)
	v.add_child(gap2)
	var hint := UiTheme.hbox(8)
	hint.alignment = BoxContainer.ALIGNMENT_CENTER
	hint.add_child(UiTheme.keycap("ESC", false, 12))
	hint.add_child(UiTheme.label("/", 14, UiTheme.TEXT_FAINT))
	hint.add_child(UiTheme.keycap("START", false, 12))
	hint.add_child(UiTheme.label("to resume", 14, UiTheme.TEXT_DIM, 600))
	v.add_child(hint)

	_card = UiTheme.plate(v, UiTheme.BG, 14, 40, 34)
	_card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_card.grow_vertical = Control.GROW_DIRECTION_BOTH
	_root.add_child(_card)

	for i in _buttons.size():
		var b := _buttons[i]
		b.focus_neighbor_top = b.get_path_to(_buttons[posmod(i - 1, _buttons.size())])
		b.focus_neighbor_bottom = b.get_path_to(_buttons[posmod(i + 1, _buttons.size())])
		b.focus_neighbor_left = b.get_path_to(b)
		b.focus_neighbor_right = b.get_path_to(b)

	visible = false
	_root.visible = false
	Events.pause_changed.connect(_on_pause_changed)
	Events.match_started.connect(func() -> void: _close())
	Events.request_main_menu.connect(func() -> void: _close())


func _add_button(parent: Control, text: String, cb: Callable, primary: bool = false) -> Button:
	var b := Button.new()
	b.text = text.to_upper()
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 54)
	if primary:
		b.theme_type_variation = "PrimaryButton"
	b.pressed.connect(cb)
	UiTheme.hover_focus(b)
	parent.add_child(b)
	_buttons.append(b)
	return b


func _on_pause_changed(paused: bool) -> void:
	if paused:
		_open()
	else:
		_close()


func _open() -> void:
	visible = true
	_root.visible = true
	_card.pivot_offset = _card.size * 0.5
	_card.scale = Vector2(0.94, 0.94)
	_root.modulate.a = 0.0
	var tw := create_tween().set_ignore_time_scale(true).set_parallel(true)
	tw.tween_property(_root, "modulate:a", 1.0, 0.15)
	tw.tween_property(_card, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_resume.grab_focus.call_deferred()


func _close() -> void:
	if not visible:
		return
	var f := get_viewport().gui_get_focus_owner()
	if f and _root.is_ancestor_of(f):
		f.release_focus()
	visible = false
	_root.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") and not event.is_action("pause"):
		_on_resume()
		get_viewport().set_input_as_handled()


func _on_resume() -> void:
	_close()
	if get_tree().paused:
		get_tree().paused = false
		Events.pause_changed.emit(false)


func _on_restart() -> void:
	_close()
	Events.request_start_match.emit()


func _on_main_menu() -> void:
	_close()
	Events.request_main_menu.emit()
