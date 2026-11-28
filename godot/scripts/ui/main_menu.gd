extends CanvasLayer
## Title screen over the live attract-mode match.
## Play vs CPU (+ difficulty), Local Versus, match length, How to play, Settings, Quit.
## Sets GameConfig then emits Events.request_start_match. Keyboard, gamepad and mouse.
##
## PUBLIC API (used by main.gd): show_menu(), hide_menu()

const SETTINGS_PATH := "user://settings.cfg"
const LENGTHS := ["Single game to 11", "Best of 3 games", "Quick game to 7"]

var _root: Control
var _shade: TextureRect
var _left: VBoxContainer
var _menu_buttons: Array[Control] = []
var _play_btn: Button
var _diff_sel: OptionSelector
var _len_sel: OptionSelector
var _howto_btn: Button
var _settings_btn: Button

var _panel_host: Control
var _panel_dim: ColorRect
var _howto_panel: PanelContainer
var _settings_panel: PanelContainer
var _open_panel: PanelContainer
var _opened_from: Control

var _shake_toggle: CheckButton
var _volume_slider: HSlider
var _volume_value: Label
var _fullscreen_toggle: CheckButton
var _wind_toggle: CheckButton
var _crowd_slider: HSlider
var _crowd_value: Label
var _crowd_volume := 0.8

var _fade: Tween
var _length_index := 0


func _ready() -> void:
	layer = 10
	UiTheme.ensure_ui_stick()
	_load_settings()

	_root = Control.new()
	_root.name = "Root"
	_root.theme = UiTheme.get_theme()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_backdrop()
	_build_left_column()
	_build_footer()
	_panel_host = Control.new()
	_panel_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_panel_host)
	_panel_dim = UiTheme.dimmer(0.55)
	_panel_dim.visible = false
	_panel_dim.gui_input.connect(func(e: InputEvent) -> void:
		var mb := e as InputEventMouseButton
		if mb and mb.pressed:
			_close_panel())
	_panel_host.add_child(_panel_dim)
	_howto_panel = _build_howto()
	_settings_panel = _build_settings()
	_wire_focus()
	_play_btn.grab_focus.call_deferred()
	# Dev: `-- --menu-panel=howto|settings` opens a panel at start (for screenshots).
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--menu-panel="):
			await get_tree().create_timer(0.5).timeout
			if arg.ends_with("howto"):
				_toggle_panel(_howto_panel, _howto_btn)
			else:
				_toggle_panel(_settings_panel, _settings_btn)


# ======================================================================== layout

func _build_backdrop() -> void:
	# Left-to-right shade so the title and buttons read over the live match.
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.38, 0.62, 1.0])
	g.colors = PackedColorArray([Color(0.02, 0.03, 0.06, 0.93), Color(0.02, 0.03, 0.06, 0.80),
		Color(0.02, 0.03, 0.06, 0.25), Color(0.02, 0.03, 0.06, 0.0)])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 512
	gt.height = 4
	_shade = TextureRect.new()
	_shade.texture = gt
	_shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shade.stretch_mode = TextureRect.STRETCH_SCALE
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_shade)
	# Bottom vignette.
	var g2 := Gradient.new()
	g2.colors = PackedColorArray([Color(0.02, 0.03, 0.06, 0.0), Color(0.02, 0.03, 0.06, 0.7)])
	var gt2 := GradientTexture2D.new()
	gt2.gradient = g2
	gt2.fill_from = Vector2(0, 0)
	gt2.fill_to = Vector2(0, 1)
	gt2.width = 4
	gt2.height = 256
	var bottom := TextureRect.new()
	bottom.texture = gt2
	bottom.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bottom.stretch_mode = TextureRect.STRETCH_SCALE
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -220
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bottom)


func _build_left_column() -> void:
	_left = UiTheme.vbox(8)
	_left.name = "Column"
	_left.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	_left.offset_left = 110
	_left.offset_right = 110 + 480
	_left.offset_top = 0
	_left.offset_bottom = 0
	_left.alignment = BoxContainer.ALIGNMENT_CENTER
	_root.add_child(_left)

	var kicker := UiTheme.hbox(10)
	var chip := PanelContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_theme_stylebox_override("panel", UiTheme.box(Color(1, 1, 1, 0.08), 4, Color(0, 0, 0, 0), 0, 10, 3))
	chip.add_child(UiTheme.label("NET SPORT  ·  2026", 12, UiTheme.TEXT_DIM, 800, 0.0, false, 3))
	kicker.add_child(chip)
	_left.add_child(kicker)

	var title := UiTheme.label("DRONEBALL", 104, UiTheme.TEXT, 900, 0.14, true, 2)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	title.add_theme_constant_override("shadow_offset_y", 4)
	title.add_theme_constant_override("shadow_outline_size", 10)
	_left.add_child(title)
	_left.add_child(UiTheme.gradient_bar(300, 5))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	_left.add_child(gap)
	_left.add_child(UiTheme.label("The ball is a drone.", 28, UiTheme.TEXT, 600, 0.0, false))
	var sub := UiTheme.label("A caged autonomous quad, smart paddles, one touch per side.", 17, UiTheme.TEXT_DIM, 500)
	_left.add_child(sub)
	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 30)
	_left.add_child(gap2)

	_play_btn = _menu_button("Play vs CPU", _on_play_ai, true)
	_diff_sel = OptionSelector.new("CPU difficulty", PackedStringArray(["Easy", "Medium", "Hard"]), GameConfig.difficulty)
	_diff_sel.value_changed.connect(func(i: int) -> void: GameConfig.difficulty = i as GameConfig.Difficulty)
	_add_menu_control(_diff_sel)
	_menu_button("Local Versus", _on_play_versus)
	_len_sel = OptionSelector.new("Match length", PackedStringArray(LENGTHS), _length_index)
	_len_sel.value_changed.connect(func(i: int) -> void:
		_length_index = i
		_save_settings())
	_add_menu_control(_len_sel)
	var gap3 := Control.new()
	gap3.custom_minimum_size = Vector2(0, 8)
	_left.add_child(gap3)
	_howto_btn = _menu_button("How to play", func() -> void: _toggle_panel(_howto_panel, _howto_btn))
	_settings_btn = _menu_button("Settings", func() -> void: _toggle_panel(_settings_panel, _settings_btn))
	_menu_button("Quit", func() -> void: get_tree().quit())


func _menu_button(text: String, cb: Callable, primary: bool = false) -> Button:
	var b := Button.new()
	b.text = text.to_upper()
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 58 if primary else 52)
	if primary:
		b.theme_type_variation = "PrimaryButton"
		b.add_theme_font_size_override("font_size", 24)
	b.pressed.connect(cb)
	UiTheme.hover_focus(b)
	_add_menu_control(b)
	return b


func _add_menu_control(c: Control) -> void:
	_left.add_child(c)
	_menu_buttons.append(c)


func _build_footer() -> void:
	var row := UiTheme.hbox(8)
	row.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	row.offset_left = 110
	row.offset_bottom = -34
	for item: Array in [["↑↓", "Navigate"], ["←→", "Change"], ["ENTER", "Select"], ["ESC", "Back"]]:
		row.add_child(UiTheme.keycap(item[0], false, 12))
		row.add_child(UiTheme.label(item[1], 14, UiTheme.TEXT_DIM, 600))
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(10, 0)
		row.add_child(gap)
	row.add_child(UiTheme.keycap("A", true, 12))
	row.add_child(UiTheme.label("/", 14, UiTheme.TEXT_FAINT))
	var bpad := UiTheme.keycap("B", true, 12)
	(bpad.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = Color(0.95, 0.35, 0.35)
	row.add_child(bpad)
	row.add_child(UiTheme.label("Gamepad", 14, UiTheme.TEXT_DIM, 600))
	_root.add_child(row)


## A sub-page card. [param centered] = big modal card over a dimmed menu,
## otherwise a card docked on the right next to the menu column.
func _side_panel(title_text: String, width: float, centered: bool = false) -> Array:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.BG, 14, UiTheme.LINE, 1, 44, 34))
	pc.anchor_top = 0.5
	pc.anchor_bottom = 0.5
	pc.grow_vertical = Control.GROW_DIRECTION_BOTH
	if centered:
		pc.anchor_left = 0.5
		pc.anchor_right = 0.5
		pc.offset_left = -width * 0.5
		pc.offset_right = width * 0.5
		pc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	else:
		pc.anchor_left = 1.0
		pc.anchor_right = 1.0
		pc.offset_right = -90
		pc.offset_left = -90 - width
		pc.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	pc.set_meta("centered", centered)
	pc.visible = false
	var v := UiTheme.vbox(14)
	pc.add_child(v)
	var head := UiTheme.hbox(12)
	var t := UiTheme.label(title_text, 34, UiTheme.TEXT, 900, 0.12, true, 2)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	v.add_child(head)
	v.add_child(UiTheme.gradient_bar(90, 3))
	_panel_host.add_child(pc)
	return [pc, v]


func _build_howto() -> PanelContainer:
	var made := _side_panel("HOW TO PLAY", 1140, true)
	var pc: PanelContainer = made[0]
	var v: VBoxContainer = made[1]

	var cols := UiTheme.hbox(48)
	var a := UiTheme.vbox(10)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b := UiTheme.vbox(10)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(a)
	cols.add_child(b)
	v.add_child(cols)

	_section(a, "THE SPORT", "The ball is a [b]caged micro-drone[/b] with its own autopilot. Your smart paddle reads your swing and sends it a strike — the drone flies the arc itself and [b]projects its landing spot[/b] on the floor.")
	_section(a, "SCORING", "• Drone sinks below 45 cm in a half → point to the [b]other[/b] side\n• Down outside the lines → point against the [b]last hitter[/b]\n• Into the net → point against the hitter\n• One touch per side · every return [b]+4 % speed[/b] (max +60 %)\n• Winner serves · game to 11, win by 2, cap 15")
	_section(b, "SHOTS", "• [b]Hold[/b] to wind up, [b]release[/b] to swing — catch it near chest height, just in front\n• Light charge = placement, full charge = drive\n• [b]Aim[/b] with the move stick as you release: sideways, up = deep, down = short\n• [b]Smash[/b]: drone high near the net + strong charge\n• [b]Lob[/b]: high, slow and deep — a safe reset\n• [b]Drop[/b]: tiny charge near the net\n• [b]Dash[/b]: quick lunge (1.2 s cooldown)")
	_section(b, "LINE CALLS · PIT STOPS · WIND", "• Down within 25 cm of a line → [b]Hawk-Eye call[/b]: IN / OUT and the gap in cm (on the line is in)\n• Low drone battery → [b]pit stop[/b]: a quick pack swap at the pad before the next serve\n• [b]Wind[/b]: the autopilot holds its line, but the drone leans and drifts in the hover")

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 6)
	var rows: Array = [
		["CONTROLS", "P1 KEYBOARD", "P2 KEYBOARD", "GAMEPAD"],
		["Move", "W A S D", "Arrow keys", "Left stick / D-pad"],
		["Hit (hold · release)", "Space", "Enter", "A / Cross"],
		["Lob", "E", "Right Shift", "B / Circle"],
		["Dash", "Left Shift", "/", "RB / R1"],
		["Pause", "Esc", "Esc", "Start"],
	]
	for r in rows.size():
		for c in 4:
			var txt: String = rows[r][c]
			var l: Label
			if r == 0:
				l = UiTheme.label(txt, 12, UiTheme.CYAN if c == 0 else UiTheme.TEXT_FAINT, 800, 0.0, false, 2)
			elif c == 0:
				l = UiTheme.label(txt, 15, UiTheme.TEXT_DIM, 500)
			else:
				l = UiTheme.label(txt, 15, UiTheme.TEXT, 700)
			grid.add_child(l)
	var sep := ColorRect.new()
	sep.color = UiTheme.LINE
	sep.custom_minimum_size = Vector2(0, 1)
	v.add_child(sep)
	v.add_child(grid)

	var back := _back_button(pc)
	v.add_child(back)
	return pc


func _section(parent: VBoxContainer, title: String, bbcode: String) -> void:
	parent.add_child(UiTheme.label(title, 13, UiTheme.CYAN, 800, 0.0, false, 3))
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rt.text = bbcode
	rt.add_theme_constant_override("line_separation", 4)
	rt.add_theme_color_override("default_color", UiTheme.TEXT_DIM)
	rt.custom_minimum_size = Vector2(500, 0)
	parent.add_child(rt)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 4)
	parent.add_child(gap)


func _build_settings() -> PanelContainer:
	var made := _side_panel("SETTINGS", 600)
	var pc: PanelContainer = made[0]
	var v: VBoxContainer = made[1]

	_shake_toggle = CheckButton.new()
	_shake_toggle.button_pressed = GameConfig.camera_shake_enabled
	_shake_toggle.toggled.connect(func(on: bool) -> void:
		GameConfig.camera_shake_enabled = on
		_save_settings())
	v.add_child(_setting_row("CAMERA SHAKE", "Shake on smashes and big points", _shake_toggle))

	var vol_box := UiTheme.hbox(14)
	_volume_slider = HSlider.new()
	_volume_slider.min_value = 0.0
	_volume_slider.max_value = 100.0
	_volume_slider.step = 5.0
	_volume_slider.custom_minimum_size = Vector2(200, 28)
	_volume_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_volume_slider.value = roundf(db_to_linear(GameConfig.master_volume_db) * 100.0)
	_volume_value = UiTheme.label("", 17, UiTheme.TEXT, 800)
	_volume_value.custom_minimum_size = Vector2(52, 0)
	_volume_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_volume_slider.value_changed.connect(func(val: float) -> void:
		_apply_volume(val / 100.0)
		_volume_value.text = "%d%%" % roundi(val))
	_volume_slider.drag_ended.connect(func(_changed: bool) -> void: _save_settings())
	_volume_slider.focus_exited.connect(_save_settings)
	_volume_value.text = "%d%%" % roundi(_volume_slider.value)
	vol_box.add_child(_volume_slider)
	vol_box.add_child(_volume_value)
	v.add_child(_setting_row("MASTER VOLUME", "All game audio", vol_box))

	_fullscreen_toggle = CheckButton.new()
	_fullscreen_toggle.button_pressed = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	_fullscreen_toggle.toggled.connect(func(on: bool) -> void:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED))
	v.add_child(_setting_row("FULLSCREEN", "Toggle the window mode", _fullscreen_toggle))

	_wind_toggle = CheckButton.new()
	_wind_toggle.button_pressed = Wind.enabled
	_wind_toggle.toggled.connect(func(on: bool) -> void:
		Wind.set_enabled(on)
		_save_settings())
	v.add_child(_setting_row("WIND", "Breeze and gusts in the park", _wind_toggle))

	var crowd_box := UiTheme.hbox(14)
	_crowd_slider = HSlider.new()
	_crowd_slider.min_value = 0.0
	_crowd_slider.max_value = 100.0
	_crowd_slider.step = 5.0
	_crowd_slider.custom_minimum_size = Vector2(200, 28)
	_crowd_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_crowd_slider.value = roundf(_crowd_volume * 100.0)
	_crowd_value = UiTheme.label("", 17, UiTheme.TEXT, 800)
	_crowd_value.custom_minimum_size = Vector2(52, 0)
	_crowd_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_crowd_slider.value_changed.connect(func(val: float) -> void:
		_apply_crowd_volume(val / 100.0)
		_crowd_value.text = "%d%%" % roundi(val))
	_crowd_slider.drag_ended.connect(func(_changed: bool) -> void: _save_settings())
	_crowd_slider.focus_exited.connect(_save_settings)
	_crowd_value.text = "%d%%" % roundi(_crowd_slider.value)
	crowd_box.add_child(_crowd_slider)
	crowd_box.add_child(_crowd_value)
	v.add_child(_setting_row("CROWD", "Spectator murmur and cheers", crowd_box))

	for c: Control in [_shake_toggle, _volume_slider, _fullscreen_toggle, _wind_toggle, _crowd_slider]:
		UiTheme.hover_focus(c)
	v.add_child(_back_button(pc))
	return pc


func _setting_row(title: String, hint: String, ctrl: Control) -> PanelContainer:
	var row := UiTheme.hbox(16)
	var texts := UiTheme.vbox(0)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_child(UiTheme.label(title, 18, UiTheme.TEXT, 800, 0.0, false, 1))
	texts.add_child(UiTheme.label(hint, 14, UiTheme.TEXT_FAINT, 500))
	row.add_child(texts)
	ctrl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ctrl)
	return UiTheme.plate(row, Color(1, 1, 1, 0.035), 8, 18, 12)


func _back_button(panel: PanelContainer) -> Button:
	var b := Button.new()
	b.text = "‹  BACK"
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(180, 48)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.pressed.connect(func() -> void: _close_panel())
	b.set_meta("panel", panel)
	UiTheme.hover_focus(b)
	panel.set_meta("first_focus", b)
	return b


func _wire_focus() -> void:
	var n := _menu_buttons.size()
	for i in n:
		var c := _menu_buttons[i]
		c.focus_neighbor_top = c.get_path_to(_menu_buttons[posmod(i - 1, n)])
		c.focus_neighbor_bottom = c.get_path_to(_menu_buttons[posmod(i + 1, n)])
		c.focus_neighbor_left = c.get_path_to(c)
		c.focus_neighbor_right = c.get_path_to(c)
		c.focus_previous = c.focus_neighbor_top
		c.focus_next = c.focus_neighbor_bottom
	# Settings panel: vertical loop through its controls.
	var sc: Array[Control] = [_shake_toggle, _volume_slider, _fullscreen_toggle, _wind_toggle, _crowd_slider,
		_settings_panel.get_meta("first_focus")]
	for i in sc.size():
		sc[i].focus_neighbor_top = sc[i].get_path_to(sc[posmod(i - 1, sc.size())])
		sc[i].focus_neighbor_bottom = sc[i].get_path_to(sc[posmod(i + 1, sc.size())])
		if sc[i] != _volume_slider and sc[i] != _crowd_slider:
			sc[i].focus_neighbor_left = sc[i].get_path_to(sc[i])
			sc[i].focus_neighbor_right = sc[i].get_path_to(sc[i])
	_settings_panel.set_meta("first_focus", _shake_toggle)
	var hb: Control = _howto_panel.get_meta("first_focus")
	for side in ["focus_neighbor_top", "focus_neighbor_bottom", "focus_neighbor_left", "focus_neighbor_right"]:
		hb.set(side, hb.get_path_to(hb))


# ======================================================================== panels

func _toggle_panel(panel: PanelContainer, from: Control) -> void:
	if _open_panel == panel:
		_close_panel()
		return
	if _open_panel:
		_open_panel.visible = false
	_open_panel = panel
	_opened_from = from
	panel.visible = true
	panel.modulate.a = 0.0
	var centered: bool = panel.get_meta("centered", false)
	_panel_dim.visible = centered
	_left.modulate.a = 0.2 if centered else 1.0
	panel.reset_size()
	var tw := create_tween().set_ignore_time_scale(true).set_parallel(true)
	var target_left := panel.offset_left
	panel.offset_left = target_left + 40
	panel.offset_right += 40
	tw.tween_property(panel, "modulate:a", 1.0, 0.18)
	tw.tween_property(panel, "offset_left", target_left, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(panel, "offset_right", panel.offset_right - 40, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for c in _menu_buttons:
		c.focus_mode = Control.FOCUS_NONE
	var f: Control = panel.get_meta("first_focus")
	f.grab_focus.call_deferred()


func _close_panel() -> void:
	if _open_panel == null:
		return
	_open_panel.visible = false
	_open_panel = null
	_panel_dim.visible = false
	_left.modulate.a = 1.0
	for c in _menu_buttons:
		c.focus_mode = Control.FOCUS_ALL
	if _opened_from and _opened_from.is_visible_in_tree():
		_opened_from.grab_focus.call_deferred()
	_save_settings()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not _root.visible:
		return
	if event.is_action_pressed("ui_cancel"):
		if _open_panel:
			_close_panel()
			get_viewport().set_input_as_handled()
	elif get_viewport().gui_get_focus_owner() == null and (event.is_action_pressed("ui_down") or event.is_action_pressed("ui_up") or event.is_action_pressed("ui_accept")):
		# Focus got lost (e.g. mouse clicked the backdrop): recover it for pad/keyboard users.
		var f: Control = _open_panel.get_meta("first_focus") if _open_panel else _play_btn
		f.grab_focus()
		get_viewport().set_input_as_handled()


# ======================================================================== start

func _apply_length() -> void:
	match _length_index:
		1:
			GameConfig.points_to_win = 11
			GameConfig.games_to_win = 2
		2:
			GameConfig.points_to_win = 7
			GameConfig.games_to_win = 1
		_:
			GameConfig.points_to_win = 11
			GameConfig.games_to_win = 1
	GameConfig.win_by = 2
	GameConfig.points_cap = GameConfig.points_to_win + 4


func _on_play_ai() -> void:
	GameConfig.mode = GameConfig.Mode.VS_AI
	GameConfig.difficulty = _diff_sel.index as GameConfig.Difficulty
	_start()


func _on_play_versus() -> void:
	GameConfig.mode = GameConfig.Mode.LOCAL_VERSUS
	_start()


func _start() -> void:
	_apply_length()
	_save_settings()
	Events.request_start_match.emit()


# ======================================================================== show / hide

func show_menu() -> void:
	_close_panel()
	visible = true
	_root.visible = true
	if _fade:
		_fade.kill()
	_root.modulate.a = 0.0
	_left.offset_left = 80
	_fade = create_tween().set_ignore_time_scale(true).set_parallel(true)
	_fade.tween_property(_root, "modulate:a", 1.0, 0.35)
	_fade.tween_property(_left, "offset_left", 110.0, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_diff_sel.set_index(GameConfig.difficulty)
	_play_btn.grab_focus.call_deferred()


func hide_menu() -> void:
	_close_panel()
	var f := get_viewport().gui_get_focus_owner()
	if f and _root.is_ancestor_of(f):
		f.release_focus()
	if _fade:
		_fade.kill()
	_fade = create_tween().set_ignore_time_scale(true)
	_fade.tween_property(_root, "modulate:a", 0.0, 0.25)
	_fade.tween_callback(func() -> void:
		_root.visible = false
		visible = false)


# ======================================================================== settings

func _apply_volume(linear: float) -> void:
	var bus := AudioServer.get_bus_index("Master")
	if bus < 0:
		return
	GameConfig.master_volume_db = linear_to_db(maxf(linear, 0.0001))
	AudioServer.set_bus_volume_db(bus, GameConfig.master_volume_db)
	AudioServer.set_bus_mute(bus, linear <= 0.001)


func _apply_crowd_volume(linear: float) -> void:
	_crowd_volume = clampf(linear, 0.0, 1.0)
	var bus := Crowd.ensure_bus()
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(_crowd_volume, 0.0001)))
	AudioServer.set_bus_mute(bus, _crowd_volume <= 0.001)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		_apply_crowd_volume(_crowd_volume)
		return
	Wind.set_enabled(bool(cfg.get_value("settings", "wind", true)))
	_apply_crowd_volume(float(cfg.get_value("settings", "crowd_volume", _crowd_volume)))
	GameConfig.camera_shake_enabled = bool(cfg.get_value("settings", "camera_shake", true))
	_apply_volume(float(cfg.get_value("settings", "volume", 1.0)))
	GameConfig.difficulty = clampi(int(cfg.get_value("match", "difficulty", 1)), 0, 2) as GameConfig.Difficulty
	_length_index = clampi(int(cfg.get_value("match", "length", 0)), 0, LENGTHS.size() - 1)


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("settings", "camera_shake", GameConfig.camera_shake_enabled)
	cfg.set_value("settings", "volume", _volume_slider.value / 100.0 if _volume_slider else db_to_linear(GameConfig.master_volume_db))
	cfg.set_value("settings", "wind", Wind.enabled)
	cfg.set_value("settings", "crowd_volume", _crowd_volume)
	cfg.set_value("match", "difficulty", int(GameConfig.difficulty))
	cfg.set_value("match", "length", _length_index)
	cfg.save(SETTINGS_PATH)
