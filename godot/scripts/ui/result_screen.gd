extends CanvasLayer
## Match result card, shown after Events.match_ended in VS_AI / LOCAL_VERSUS.
## Tracks its own stats from Events: points won, longest rally, fastest shot, smashes,
## per-game scores. Buttons: Rematch (Events.request_start_match) / Main menu.

const SHOW_DELAY := 2.6

var _root: Control
var _card: PanelContainer
var _kicker: Label
var _winner: Label
var _games_row: HBoxContainer
var _stats: GridContainer
var _rematch: Button
var _menu_btn: Button

var _mode: GameConfig.Mode = GameConfig.Mode.ATTRACT
var _points := {1: 0, -1: 0}
var _smashes := {1: 0, -1: 0}
var _shots := {1: 0, -1: 0}
var _fastest := {1: 0.0, -1: 0.0}
var _longest_rally := 0
var _game_scores: Array[Vector2i] = []
var _last_games := 0
var _gen := 0


func _ready() -> void:
	layer = 8
	_root = Control.new()
	_root.theme = UiTheme.get_theme()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	_root.add_child(UiTheme.dimmer(0.55))

	var v := UiTheme.vbox(6)
	v.custom_minimum_size = Vector2(640, 0)
	_kicker = UiTheme.label("MATCH COMPLETE", 14, UiTheme.TEXT_DIM, 800, 0.0, false, 4)
	_kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_kicker)
	_winner = UiTheme.label("P1 WINS", 76, UiTheme.CYAN, 900, 0.12, true, 3)
	_winner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_winner)
	_games_row = UiTheme.hbox(10)
	_games_row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(_games_row)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 18)
	v.add_child(gap)
	_stats = GridContainer.new()
	_stats.columns = 3
	_stats.add_theme_constant_override("h_separation", 0)
	_stats.add_theme_constant_override("v_separation", 0)
	v.add_child(_stats)

	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 22)
	v.add_child(gap2)
	var buttons := UiTheme.hbox(14)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_rematch = Button.new()
	_rematch.text = "REMATCH"
	_rematch.theme_type_variation = "PrimaryButton"
	_rematch.custom_minimum_size = Vector2(230, 56)
	_rematch.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rematch.pressed.connect(_on_rematch)
	_menu_btn = Button.new()
	_menu_btn.text = "MAIN MENU"
	_menu_btn.custom_minimum_size = Vector2(230, 56)
	_menu_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu_btn.pressed.connect(_on_menu)
	for b: Button in [_rematch, _menu_btn]:
		UiTheme.hover_focus(b)
		buttons.add_child(b)
		b.focus_neighbor_top = b.get_path_to(b)
		b.focus_neighbor_bottom = b.get_path_to(b)
	_rematch.focus_neighbor_right = _rematch.get_path_to(_menu_btn)
	_rematch.focus_neighbor_left = _rematch.get_path_to(_menu_btn)
	_menu_btn.focus_neighbor_left = _menu_btn.get_path_to(_rematch)
	_menu_btn.focus_neighbor_right = _menu_btn.get_path_to(_rematch)
	v.add_child(buttons)

	_card = UiTheme.plate(v, UiTheme.BG, 16, 48, 36)
	_card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_card.grow_vertical = Control.GROW_DIRECTION_BOTH
	_root.add_child(_card)
	_hide()

	Events.match_started.connect(_on_match_started)
	Events.request_main_menu.connect(_hide)
	Events.drone_hit.connect(_on_drone_hit)
	Events.rally_changed.connect(func(hits: int, _m: float) -> void: _longest_rally = maxi(_longest_rally, hits))
	Events.point_scored.connect(func(w: int, _r: String, _p: Vector3) -> void: _points[w] += 1)
	Events.score_changed.connect(_on_score_changed)
	Events.match_ended.connect(_on_match_ended)


func _on_match_started() -> void:
	_gen += 1
	_mode = GameConfig.mode
	_points = {1: 0, -1: 0}
	_smashes = {1: 0, -1: 0}
	_shots = {1: 0, -1: 0}
	_fastest = {1: 0.0, -1: 0.0}
	_longest_rally = 0
	_game_scores.clear()
	_last_games = 0
	_hide()


func _on_drone_hit(side: int, _idx: int, shot: Dictionary) -> void:
	if side == 0:
		return
	_shots[side] += 1
	if String(shot.get("kind", "")) == "smash":
		_smashes[side] += 1
	_fastest[side] = maxf(_fastest[side], float(shot.get("speed", 0.0)))


func _on_score_changed(sp: int, sn: int, gp: int, gn: int) -> void:
	if gp + gn > _last_games:
		_game_scores.append(Vector2i(sp, sn))
		_last_games = gp + gn


func _on_match_ended(winner: int) -> void:
	if _mode == GameConfig.Mode.ATTRACT:
		return
	_gen += 1
	var gen := _gen
	await get_tree().create_timer(SHOW_DELAY, false, false, true).timeout
	if gen != _gen:
		return
	_show(winner)


func _name(side: int) -> String:
	if side > 0:
		return "P1"
	return "P2" if _mode == GameConfig.Mode.LOCAL_VERSUS else "CPU"


func _show(winner: int) -> void:
	var col := UiTheme.side_color(winner)
	if _mode == GameConfig.Mode.VS_AI:
		_winner.text = "YOU WIN" if winner > 0 else "CPU WINS"
		_kicker.text = "MATCH COMPLETE  ·  VS CPU (%s)" % GameConfig.difficulty_name().to_upper()
	else:
		_winner.text = "%s WINS" % _name(winner)
		_kicker.text = "MATCH COMPLETE  ·  LOCAL VERSUS"
	_winner.add_theme_color_override("font_color", col)

	for c in _games_row.get_children():
		c.queue_free()
	for gs in _game_scores:
		var won_pos := gs.x > gs.y
		var row := UiTheme.hbox(6)
		row.add_child(UiTheme.label(str(gs.x), 26, UiTheme.CYAN if won_pos else UiTheme.TEXT_DIM, 900, 0.0, true))
		row.add_child(UiTheme.label("–", 20, UiTheme.TEXT_FAINT, 500))
		row.add_child(UiTheme.label(str(gs.y), 26, UiTheme.ORANGE if not won_pos else UiTheme.TEXT_DIM, 900, 0.0, true))
		_games_row.add_child(UiTheme.plate(row, UiTheme.PANEL_HI, 8, 16, 4))

	for c in _stats.get_children():
		c.queue_free()
	_stat_header()
	_stat_row("POINTS WON", str(_points[1]), str(_points[-1]), _points[1] - _points[-1])
	_stat_row("SHOTS", str(_shots[1]), str(_shots[-1]), 0)
	_stat_row("FASTEST SHOT", _kmh(_fastest[1]), _kmh(_fastest[-1]), signf(_fastest[1] - _fastest[-1]))
	_stat_row("SMASHES", str(_smashes[1]), str(_smashes[-1]), _smashes[1] - _smashes[-1])
	_stat_row("LONGEST RALLY", "", "", 0, "%d shots" % _longest_rally)

	visible = true
	_root.visible = true
	_root.modulate.a = 0.0
	_card.pivot_offset = _card.size * 0.5
	_card.scale = Vector2(0.92, 0.92)
	var tw := create_tween().set_ignore_time_scale(true).set_parallel(true)
	tw.tween_property(_root, "modulate:a", 1.0, 0.25)
	tw.tween_property(_card, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_rematch.grab_focus.call_deferred()


func _kmh(mps: float) -> String:
	return "–" if mps <= 0.0 else "%d km/h" % roundi(mps * 3.6)


func _stat_header() -> void:
	var a := UiTheme.label(_name(1), 14, UiTheme.CYAN, 900, 0.0, false, 3)
	var b := UiTheme.label("", 14)
	var c := UiTheme.label(_name(-1), 14, UiTheme.ORANGE, 900, 0.0, false, 3)
	a.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	c.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for l: Label in [a, b, c]:
		_stats.add_child(_cell(l, false))


func _stat_row(title: String, left: String, right: String, lead: float, center_value: String = "") -> void:
	var l := UiTheme.label(left, 22, UiTheme.TEXT if lead > 0 else UiTheme.TEXT_DIM, 800, 0.0, true)
	var r := UiTheme.label(right, 22, UiTheme.TEXT if lead < 0 else UiTheme.TEXT_DIM, 800, 0.0, true)
	var mid := UiTheme.vbox(0)
	var t := UiTheme.label(title, 12, UiTheme.TEXT_FAINT, 800, 0.0, false, 3)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(t)
	if center_value != "":
		var cv := UiTheme.label(center_value, 22, UiTheme.GOLD, 800, 0.0, true)
		cv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mid.add_child(cv)
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	r.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stats.add_child(_cell(l, true))
	_stats.add_child(_cell(mid, true))
	_stats.add_child(_cell(r, true))


func _cell(c: Control, line: bool) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := UiTheme.box(Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0, 6, 8)
	if line:
		sb.border_width_top = 1
		sb.border_color = UiTheme.LINE
	pc.add_theme_stylebox_override("panel", sb)
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pc.add_child(c)
	return pc


func _hide() -> void:
	_gen += 1
	if _root:
		var f := get_viewport().gui_get_focus_owner()
		if f and _root.is_ancestor_of(f):
			f.release_focus()
		_root.visible = false
	visible = false


func _on_rematch() -> void:
	_hide()
	Events.request_start_match.emit()


func _on_menu() -> void:
	_hide()
	Events.request_main_menu.emit()
