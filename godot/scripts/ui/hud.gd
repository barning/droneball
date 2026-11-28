extends CanvasLayer
## In-game HUD: broadcast scorebug, rally/speed strip, game/match-point callouts, animated
## point banners, serve prompt, F1 controls card and a tiny LIVE bug in attract mode.
## Wave 2: drone battery + wind chips beside the info strip, Hawk-Eye line-call card
## (Events.line_call), pit-stop card (Events.pit_stop / battery_changed), and point badges
## (ACE, "3 IN A ROW", "RALLY OF THE MATCH").
## Listens to Events only (+ reads GameConfig, Wind). Also owns the pause menu and the
## match-result screen (instantiated as children, so main.gd needs no changes).
## `-- --mode=watch` (AI vs AI broadcast) shows the full broadcast HUD instead of the LIVE bug.

const PauseMenuScene := preload("res://scenes/ui/pause_menu.tscn")
const ResultScene := preload("res://scenes/ui/result_screen.tscn")

const SERVE_NAG_SEC := 12.0
const REASON_WORDS := {"DOWN": "DOWN!", "OUT": "OUT!", "NET": "NET!", "FAULT": "FAULT"}
const REASON_LINES := {
	"DOWN": "Drone down in court",
	"OUT": "Drone down outside the lines",
	"NET": "Into the net",
	"FAULT": "Serve fault",
}

const STREAK_CALLOUT := 3
const RALLY_OF_MATCH_MIN := 6

static var _controls_seen := false

var _root: Control
var _top: VBoxContainer
var _name_lbl := {}
var _tag_lbl := {}
var _pts_lbl := {}
var _pts_plate := {}
var _serve_dot := {}
var _games_caption: Label
var _games_lbl: Label
var _info_plate: PanelContainer
var _info_lbl: Label
var _speed_bar: Control
var _speed_fill: ColorRect
var _callout: PanelContainer
var _callout_lbl: Label
var _callout_tween: Tween
var _info_row: HBoxContainer
var _chips := StatusChips.new()
var _line_card: LineCallCard
var _pit_card: PitStopCard
var _banner_badge: PanelContainer
var _banner_badge_lbl: Label

var _banner: VBoxContainer
var _banner_band: PanelContainer
var _banner_word: Label
var _banner_sub_plate: PanelContainer
var _banner_sub: Label
var _banner_line: Label
var _banner_line_plate: PanelContainer
var _banner_queue: Array[Dictionary] = []
var _banner_running := false
var _banner_gen := 0

var _prompt: PanelContainer
var _prompt_row: HBoxContainer
var _prompt_sub: Label
var _prompt_tween: Tween
var _serve_gen := 0

var _controls_card: PanelContainer
var _controls_grid: GridContainer
var _hint_row: HBoxContainer
var _hint_plate: PanelContainer

var _mini: PanelContainer
var _mini_pos: Label
var _mini_neg: Label
var _live_dot: Panel

var _pause_menu: CanvasLayer
var _result: CanvasLayer

var _mode: GameConfig.Mode = GameConfig.Mode.ATTRACT
var _score := {1: 0, -1: 0}
var _games := {1: 0, -1: 0}
var _server := 0
var _game_number := 1
var _rally_hits := 0
var _rally_mult := 1.0
var _watch := false
var _streak_side := 0
var _streak := 0
var _longest_rally := 0
var _battery := 1.0
var _demo_hold := 0.0


func _ready() -> void:
	layer = 5
	_root = Control.new()
	_root.name = "Root"
	_root.theme = UiTheme.get_theme()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	_build_scoreboard()
	_build_banner()
	_build_prompt()
	_build_controls()
	_build_mini()
	_build_wave2()

	_pause_menu = PauseMenuScene.instantiate()
	add_child(_pause_menu)
	_result = ResultScene.instantiate()
	add_child(_result)

	Events.match_started.connect(_on_match_started)
	Events.serve_started.connect(_on_serve_started)
	Events.point_scored.connect(_on_point_scored)
	Events.score_changed.connect(_on_score_changed)
	Events.game_ended.connect(_on_game_ended)
	Events.match_ended.connect(_on_match_ended)
	Events.rally_changed.connect(_on_rally_changed)
	Events.drone_hit.connect(_on_drone_hit)
	Events.line_call.connect(_on_line_call)
	Events.pit_stop.connect(_on_pit_stop)
	Events.battery_changed.connect(_on_battery_changed)

	_watch = OS.get_cmdline_user_args().has("--mode=watch")
	_apply_mode()
	_dev_demo()


# ======================================================================== building

func _build_scoreboard() -> void:
	_top = UiTheme.vbox(8)
	_top.name = "Scoreboard"
	_top.alignment = BoxContainer.ALIGNMENT_BEGIN
	_top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_top.offset_top = 22
	_root.add_child(_top)

	var board := UiTheme.hbox(0)
	board.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_top.add_child(board)

	board.add_child(_name_panel(1))
	board.add_child(_points_plate(1))

	var mid := UiTheme.vbox(0)
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	var mid_plate := PanelContainer.new()
	mid_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid_plate.custom_minimum_size = Vector2(104, 62)
	mid_plate.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.PANEL_HI, 0, Color(0, 0, 0, 0), 0, 10, 4))
	_games_caption = UiTheme.label("GAMES", 11, UiTheme.TEXT_FAINT, 700, 0.0, false, 2)
	_games_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_games_lbl = UiTheme.label("0 – 0", 21, UiTheme.TEXT, 800, 0.0, true)
	_games_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(_games_caption)
	mid.add_child(_games_lbl)
	mid_plate.add_child(mid)
	board.add_child(mid_plate)

	board.add_child(_points_plate(-1))
	board.add_child(_name_panel(-1))

	# Info strip: "GAME 1 · FIRST TO 11"  /  "RALLY 7 · SPEED +28%" with a speed bar.
	var info := UiTheme.hbox(12)
	_info_lbl = UiTheme.label("", 14, UiTheme.TEXT_DIM, 700, 0.0, false, 2)
	_info_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	info.add_child(_info_lbl)
	_speed_bar = Control.new()
	_speed_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speed_bar.custom_minimum_size = Vector2(90, 6)
	_speed_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bar_bg := ColorRect.new()
	bar_bg.color = Color(1, 1, 1, 0.12)
	bar_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speed_bar.add_child(bar_bg)
	_speed_fill = ColorRect.new()
	_speed_fill.color = UiTheme.GOLD
	_speed_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speed_fill.anchor_bottom = 1.0
	_speed_fill.anchor_right = 0.0
	_speed_bar.add_child(_speed_fill)
	info.add_child(_speed_bar)
	_info_plate = UiTheme.plate(info, Color(0.03, 0.045, 0.08, 0.78), 0, 16, 5)
	_info_row = UiTheme.hbox(6)
	_info_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_info_row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_info_row.add_child(_chips.make_battery())
	_info_row.add_child(_info_plate)
	_info_row.add_child(_chips.make_wind())
	_top.add_child(_info_row)

	_callout_lbl = UiTheme.label("GAME POINT", 16, UiTheme.INK, 900, 0.1, true, 3)
	_callout_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_callout = PanelContainer.new()
	_callout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callout.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.GOLD, 4, Color(0, 0, 0, 0), 0, 18, 5))
	_callout.add_child(_callout_lbl)
	_callout.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_callout.visible = false
	_top.add_child(_callout)


func _name_panel(side: int) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.custom_minimum_size = Vector2(212, 62)
	var sb := UiTheme.box(UiTheme.PANEL, 0, Color(0, 0, 0, 0), 0, 18, 6)
	sb.border_color = UiTheme.side_color(side)
	if side > 0:
		sb.border_width_left = 6
		sb.corner_radius_top_left = 8
		sb.corner_radius_bottom_left = 8
	else:
		sb.border_width_right = 6
		sb.corner_radius_top_right = 8
		sb.corner_radius_bottom_right = 8
	pc.add_theme_stylebox_override("panel", sb)

	var row := UiTheme.hbox(10)
	var names := UiTheme.vbox(-4)
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	var n := UiTheme.label("P1" if side > 0 else "CPU", 26, UiTheme.TEXT, 800, 0.08, true, 1)
	var tag := UiTheme.label("", 11, UiTheme.side_color(side), 800, 0.0, false, 2)
	names.add_child(n)
	names.add_child(tag)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if side > 0 else HORIZONTAL_ALIGNMENT_RIGHT
	tag.horizontal_alignment = n.horizontal_alignment
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var dot := Panel.new()
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.custom_minimum_size = Vector2(13, 13)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var dsb := UiTheme.box(UiTheme.BALL, 7)
	dsb.shadow_color = Color(UiTheme.BALL.r, UiTheme.BALL.g, UiTheme.BALL.b, 0.55)
	dsb.shadow_size = 6
	dot.add_theme_stylebox_override("panel", dsb)
	dot.modulate.a = 0.0

	if side > 0:
		row.add_child(names)
		row.add_child(dot)
	else:
		row.add_child(dot)
		row.add_child(names)
	pc.add_child(row)
	_name_lbl[side] = n
	_tag_lbl[side] = tag
	_serve_dot[side] = dot
	return pc


func _points_plate(side: int) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.custom_minimum_size = Vector2(78, 62)
	pc.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.side_color(side), 0, Color(0, 0, 0, 0), 0, 6, 0))
	var l := UiTheme.label("0", 40, UiTheme.INK, 900, 0.0, true)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pc.add_child(l)
	_pts_lbl[side] = l
	_pts_plate[side] = pc
	return pc


func _build_banner() -> void:
	_banner = UiTheme.vbox(0)
	_banner.name = "Banner"
	_banner.alignment = BoxContainer.ALIGNMENT_CENTER
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.grow_vertical = Control.GROW_DIRECTION_BOTH
	_banner.offset_top = -150
	_banner.offset_bottom = -150
	_root.add_child(_banner)

	_banner_badge_lbl = UiTheme.label("ACE", 17, UiTheme.INK, 900, 0.1, true, 3)
	_banner_badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_badge = PanelContainer.new()
	_banner_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bsb := UiTheme.box(UiTheme.GOLD, 0, Color(0, 0, 0, 0), 0, 22, 5)
	bsb.skew = Vector2(0.22, 0)
	bsb.anti_aliasing = false
	_banner_badge.add_theme_stylebox_override("panel", bsb)
	_banner_badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_badge.add_child(_banner_badge_lbl)
	_banner.add_child(_banner_badge)
	var bgap := Control.new()
	bgap.custom_minimum_size = Vector2(0, 8)
	bgap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_badge.set_meta("gap", bgap)
	_banner.add_child(bgap)

	_banner_band = PanelContainer.new()
	_banner_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := UiTheme.box(Color(0.025, 0.04, 0.075, 0.86), 0, Color(0, 0, 0, 0), 0, 90, 0)
	sb.skew = Vector2(0.22, 0)
	sb.anti_aliasing = false
	sb.border_width_bottom = 5
	sb.border_color = UiTheme.CYAN
	_banner_band.add_theme_stylebox_override("panel", sb)
	_banner_band.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_word = UiTheme.label("OUT!", 118, UiTheme.TEXT, 900, 0.14, true, 4)
	_banner_word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_band.add_child(_banner_word)
	_banner.add_child(_banner_band)

	_banner_sub_plate = PanelContainer.new()
	_banner_sub_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ssb := UiTheme.box(UiTheme.CYAN, 0, Color(0, 0, 0, 0), 0, 34, 6)
	ssb.skew = Vector2(0.22, 0)
	ssb.anti_aliasing = false
	_banner_sub_plate.add_theme_stylebox_override("panel", ssb)
	_banner_sub_plate.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_sub = UiTheme.label("POINT · P1", 24, UiTheme.INK, 900, 0.1, true, 3)
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub_plate.add_child(_banner_sub)
	_banner.add_child(_banner_sub_plate)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 10)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_child(gap)
	_banner_line = UiTheme.label("", 16, UiTheme.TEXT, 600, 0.0, false, 1)
	_banner_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_line_plate = UiTheme.plate(_banner_line, Color(0.03, 0.045, 0.08, 0.8), 14, 16, 4)
	_banner_line_plate.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner.add_child(_banner_line_plate)
	_banner.visible = false


func _build_prompt() -> void:
	var v := UiTheme.vbox(6)
	_prompt_row = UiTheme.hbox(10)
	_prompt_row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(_prompt_row)
	_prompt_sub = UiTheme.label("", 14, UiTheme.TEXT_DIM, 500)
	_prompt_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_prompt_sub)
	_prompt = UiTheme.plate(v, Color(0.03, 0.045, 0.08, 0.86), 30, 26, 12)
	_prompt.name = "ServePrompt"
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_prompt.offset_bottom = -54
	_prompt.visible = false
	_root.add_child(_prompt)


func _build_controls() -> void:
	var v := UiTheme.vbox(10)
	var title := UiTheme.hbox(10)
	title.add_child(UiTheme.label("CONTROLS", 14, UiTheme.TEXT, 800, 0.0, false, 3))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_child(sp)
	title.add_child(UiTheme.keycap("F1", false, 12))
	v.add_child(title)
	_controls_grid = GridContainer.new()
	_controls_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_controls_grid.add_theme_constant_override("h_separation", 18)
	_controls_grid.add_theme_constant_override("v_separation", 7)
	v.add_child(_controls_grid)
	_controls_card = UiTheme.plate(v, Color(0.03, 0.045, 0.08, 0.86), 10, 18, 14)
	_controls_card.name = "ControlsCard"
	_controls_card.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_controls_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_controls_card.offset_left = 26
	_controls_card.offset_bottom = -26
	_controls_card.visible = false
	_root.add_child(_controls_card)

	_hint_row = UiTheme.hbox(8)
	_hint_row.name = "Hints"
	_hint_row.add_child(UiTheme.keycap("F1", false, 12))
	_hint_row.add_child(UiTheme.label("Controls", 14, UiTheme.TEXT_DIM, 600))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(10, 0)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_row.add_child(gap)
	_hint_row.add_child(UiTheme.keycap("ESC", false, 12))
	_hint_row.add_child(UiTheme.label("Pause", 14, UiTheme.TEXT_DIM, 600))
	_hint_plate = UiTheme.plate(_hint_row, Color(0.03, 0.045, 0.08, 0.78), 18, 12, 6)
	_hint_plate.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_hint_plate.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint_plate.offset_left = 26
	_hint_plate.offset_bottom = -24
	_root.add_child(_hint_plate)


func _fill_controls_grid() -> void:
	for c in _controls_grid.get_children():
		c.queue_free()
	var versus := _mode == GameConfig.Mode.LOCAL_VERSUS
	var rows: Array = [
		["", "P1 KEYS" if versus else "KEYBOARD", "P2 KEYS", "GAMEPAD"],
		["Move", "W A S D", "Arrows", "Left stick"],
		["Hit · hold, release", "Space", "Enter", "A"],
		["Lob", "E", "R-Shift", "B"],
		["Dash", "L-Shift", "/", "RB"],
		["Pause", "Esc", "Esc", "Start"],
	]
	_controls_grid.columns = 4 if versus else 3
	for r in rows.size():
		var row: Array = rows[r]
		for c in row.size():
			if c == 2 and not versus:
				continue
			var txt: String = row[c]
			var l: Label
			if r == 0:
				l = UiTheme.label(txt, 11, UiTheme.TEXT_FAINT, 800, 0.0, false, 2)
			elif c == 0:
				l = UiTheme.label(txt, 14, UiTheme.TEXT_DIM, 500)
			else:
				var col := UiTheme.TEXT
				if versus and c == 1:
					col = UiTheme.CYAN
				elif versus and c == 2:
					col = UiTheme.ORANGE
				l = UiTheme.label(txt, 14, col, 700)
			_controls_grid.add_child(l)


func _build_mini() -> void:
	var row := UiTheme.hbox(10)
	_live_dot = Panel.new()
	_live_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_live_dot.custom_minimum_size = Vector2(9, 9)
	_live_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_live_dot.add_theme_stylebox_override("panel", UiTheme.box(Color(1.0, 0.27, 0.3), 5))
	row.add_child(_live_dot)
	row.add_child(UiTheme.label("LIVE", 13, UiTheme.TEXT, 800, 0.0, false, 3))
	var sep := ColorRect.new()
	sep.color = UiTheme.LINE
	sep.custom_minimum_size = Vector2(1, 18)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(sep)
	row.add_child(UiTheme.label("CPU", 13, UiTheme.TEXT_DIM, 700, 0.0, false, 1))
	_mini_pos = UiTheme.label("0", 18, UiTheme.CYAN, 900, 0.0, true)
	row.add_child(_mini_pos)
	row.add_child(UiTheme.label("–", 14, UiTheme.TEXT_FAINT, 600))
	_mini_neg = UiTheme.label("0", 18, UiTheme.ORANGE, 900, 0.0, true)
	row.add_child(_mini_neg)
	row.add_child(UiTheme.label("CPU", 13, UiTheme.TEXT_DIM, 700, 0.0, false, 1))
	_mini = UiTheme.plate(row, Color(0.03, 0.045, 0.08, 0.72), 18, 16, 6)
	_mini.name = "LiveBug"
	_mini.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_mini.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_mini.offset_right = -28
	_mini.offset_top = 26
	_root.add_child(_mini)
	var tw := create_tween().set_loops()
	tw.tween_property(_live_dot, "modulate:a", 0.25, 0.7).set_trans(Tween.TRANS_SINE)
	tw.tween_property(_live_dot, "modulate:a", 1.0, 0.7).set_trans(Tween.TRANS_SINE)


# ======================================================================== state

func _apply_mode() -> void:
	var attract := not _broadcast()
	_top.visible = not attract
	_hint_plate.visible = _mode != GameConfig.Mode.ATTRACT and not _controls_card.visible
	_mini.visible = attract
	if attract:
		_controls_card.visible = false
		_prompt.visible = false
		_banner.visible = false
		_line_card.hide_now()
		_pit_card.hide_now()
	_name_lbl[1].text = "P1"
	_tag_lbl[1].text = "PLAYER 1" if _mode == GameConfig.Mode.LOCAL_VERSUS else "YOU"
	if _mode == GameConfig.Mode.ATTRACT:
		_name_lbl[1].text = "CPU 1"
		_tag_lbl[1].text = "HARD AI"
		_name_lbl[-1].text = "CPU 2"
		_tag_lbl[-1].text = "HARD AI"
	elif _mode == GameConfig.Mode.LOCAL_VERSUS:
		_name_lbl[-1].text = "P2"
		_tag_lbl[-1].text = "PLAYER 2"
	else:
		_name_lbl[-1].text = "CPU"
		_tag_lbl[-1].text = GameConfig.difficulty_name().to_upper()
	_games_caption.text = "GAMES" if _games_to_win() > 1 else "GAME TO"
	_fill_controls_grid()
	_refresh_score()


func _side_name(side: int) -> String:
	if _mode == GameConfig.Mode.ATTRACT:
		return "CPU 1" if side > 0 else "CPU 2"
	if side > 0:
		return "P1"
	return "P2" if _mode == GameConfig.Mode.LOCAL_VERSUS else "CPU"


func _on_match_started() -> void:
	_mode = GameConfig.mode
	_score = {1: 0, -1: 0}
	_games = {1: 0, -1: 0}
	_game_number = 1
	_server = 0
	_banner_gen += 1
	_banner_queue.clear()
	_banner_running = false
	_banner.visible = false
	_hide_prompt()
	_set_callout("", 0)
	_controls_card.visible = false
	_streak_side = 0
	_streak = 0
	_longest_rally = 0
	_line_card.hide_now()
	_pit_card.hide_now()
	_chips.set_swapping(false)
	_apply_mode()
	if _mode != GameConfig.Mode.ATTRACT and not _controls_seen:
		_controls_seen = true
		_set_controls_visible(true)
	_update_info()


func _on_score_changed(sp: int, sn: int, gp: int, gn: int) -> void:
	var changed_pos: bool = sp != _score[1]
	var changed_neg: bool = sn != _score[-1]
	if sp + sn == 0 and gp + gn > 0:
		_game_number = gp + gn + 1
	_score = {1: sp, -1: sn}
	_games = {1: gp, -1: gn}
	_refresh_score()
	if changed_pos and sp > 0:
		_pop(_pts_lbl[1])
	if changed_neg and sn > 0:
		_pop(_pts_lbl[-1])
	_update_callout()
	_update_info()


func _refresh_score() -> void:
	_pts_lbl[1].text = str(_score[1])
	_pts_lbl[-1].text = str(_score[-1])
	if _games_to_win() > 1:
		_games_lbl.text = "%d – %d" % [_games[1], _games[-1]]
	else:
		_games_lbl.text = str(_points_to_win())
	_mini_pos.text = str(_score[1])
	_mini_neg.text = str(_score[-1])


func _on_serve_started(server_side: int) -> void:
	_server = server_side
	for s: int in [1, -1]:
		var dot: Panel = _serve_dot[s]
		var tw := create_tween()
		tw.tween_property(dot, "modulate:a", 1.0 if s == server_side else 0.0, 0.25)
	_update_info()
	_update_callout()
	if _mode != GameConfig.Mode.ATTRACT and GameConfig.is_side_human(server_side):
		_show_prompt(server_side, false)
		_serve_gen += 1
		var gen := _serve_gen
		await get_tree().create_timer(SERVE_NAG_SEC, false, false, true).timeout
		if gen == _serve_gen and _prompt.visible:
			_show_prompt(server_side, true)


func _on_drone_hit(_side: int, _idx: int, _shot: Dictionary) -> void:
	if _prompt.visible:
		_hide_prompt()


func _on_rally_changed(hits: int, mult: float) -> void:
	var t := clampf((mult - 1.0) / maxf(Court.RALLY_SPEED_CAP - 1.0, 0.001), 0.0, 1.0)
	_speed_fill.anchor_right = t
	_speed_fill.offset_right = 0
	_speed_fill.color = UiTheme.GOLD.lerp(Color(1.0, 0.35, 0.3), t)
	_rally_hits = hits
	_rally_mult = mult
	_update_info()
	if hits >= 2:
		_pop(_info_lbl, 1.08)


func _update_info() -> void:
	if _rally_hits >= 1:
		var pct := roundi((_rally_mult - 1.0) * 100.0)
		if _rally_hits >= 2:
			_info_lbl.text = "RALLY %d   ·   SPEED +%d%%" % [_rally_hits, pct]
		else:
			_info_lbl.text = "RALLY 1"
		_info_lbl.add_theme_color_override("font_color", UiTheme.TEXT)
		_speed_bar.visible = _rally_hits >= 2
		return
	_speed_bar.visible = false
	_info_lbl.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	var parts: Array[String] = []
	if _games_to_win() > 1:
		parts.append("GAME %d  ·  BEST OF %d" % [_game_number, _games_to_win() * 2 - 1])
	else:
		parts.append("SINGLE GAME")
	parts.append("FIRST TO %d" % _points_to_win())
	if _server != 0:
		parts.append("%s TO SERVE" % _side_name(_server))
	_info_lbl.text = "   ·   ".join(parts)


# ======================================================================== callouts

func _is_game_point(side: int) -> bool:
	var s: int = _score[side] + 1
	var o: int = _score[-side]
	return s >= _points_cap() or (s >= _points_to_win() and s - o >= 2)


func _update_callout() -> void:
	if not _broadcast():
		_set_callout("", 0)
		return
	for side: int in [1, -1]:
		if _is_game_point(side):
			var is_match: bool = _games[side] + 1 >= _games_to_win()
			_set_callout(("MATCH POINT" if is_match else "GAME POINT") + "  ·  " + _side_name(side), side)
			return
	_set_callout("", 0)


func _set_callout(text: String, side: int) -> void:
	if text == "":
		if _callout_tween:
			_callout_tween.kill()
		_callout.visible = false
		return
	var was_visible := _callout.visible and _callout_lbl.text == text
	_callout_lbl.text = text
	var col := UiTheme.GOLD if text.begins_with("MATCH") else UiTheme.side_color(side)
	(_callout.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = col
	_callout.visible = true
	if was_visible:
		return
	if _callout_tween:
		_callout_tween.kill()
	_callout.modulate.a = 0.0
	_callout_tween = create_tween().set_ignore_time_scale(true)
	_callout_tween.tween_property(_callout, "modulate:a", 1.0, 0.25)
	_callout_tween.tween_callback(func() -> void:
		if _callout_tween:
			_callout_tween.kill()
		_callout_tween = create_tween().set_loops().set_ignore_time_scale(true)
		_callout_tween.tween_property(_callout, "modulate:a", 0.72, 0.6).set_trans(Tween.TRANS_SINE)
		_callout_tween.tween_property(_callout, "modulate:a", 1.0, 0.6).set_trans(Tween.TRANS_SINE))


# ======================================================================== banners

## Streak / rally bookkeeping for this point; returns badge texts ("ACE" first if any).
func _point_badges(winner: int, reason: String) -> PackedStringArray:
	var out := PackedStringArray()
	if reason == "DOWN" and _rally_hits == 1 and winner == _server:
		out.append("ACE")
	if winner == _streak_side:
		_streak += 1
	else:
		_streak_side = winner
		_streak = 1
	if _rally_hits > _longest_rally:
		if _rally_hits >= RALLY_OF_MATCH_MIN:
			out.append("RALLY OF THE MATCH  ·  %d HITS" % _rally_hits)
		_longest_rally = _rally_hits
	if _streak >= STREAK_CALLOUT:
		out.append("%d IN A ROW  ·  %s" % [_streak, _side_name(winner)])
	return out


func _on_point_scored(winner: int, reason: String, _pos: Vector3) -> void:
	_hide_prompt()
	if _controls_card.visible:
		_set_controls_visible(false)
	if not _broadcast():
		return
	var badges := _point_badges(winner, reason)
	var ace := badges.has("ACE")
	badges.erase("ACE")
	_queue_banner({
		"word": "ACE!" if ace else REASON_WORDS.get(reason, reason),
		"sub": "POINT  ·  %s" % _side_name(winner),
		"line": "Serve unreturned" if ace else REASON_LINES.get(reason, ""),
		"side": winner,
		"hold": 1.15 if badges.is_empty() else 1.45,
		"badge": "   ·   ".join(badges),
	})


func _on_game_ended(winner: int) -> void:
	if not _broadcast():
		return
	_queue_banner({"word": "GAME", "sub": "%s  ·  GAME %d" % [_side_name(winner), _game_number],
		"line": "", "side": winner, "hold": 1.4, "kind": "game", "score_line": true})


func _on_match_ended(winner: int) -> void:
	_hide_prompt()
	_set_callout("", 0)
	if not _broadcast():
		return
	if not _banner_queue.is_empty() and _banner_queue.back().get("kind", "") == "game":
		_banner_queue.pop_back()
	var who := "YOU WIN" if (_mode == GameConfig.Mode.VS_AI and winner > 0) else "%s WINS" % _side_name(winner)
	if _mode == GameConfig.Mode.VS_AI and winner < 0:
		who = "CPU WINS"
	_queue_banner({"word": "MATCH", "sub": who, "line": "", "side": winner, "hold": 1.6,
		"kind": "match", "score_line": true})


func _queue_banner(d: Dictionary) -> void:
	# Never lag behind play: a new banner replaces any plain point banner still waiting.
	var kept: Array[Dictionary] = []
	for q in _banner_queue:
		if q.has("kind"):
			kept.append(q)
	_banner_queue = kept
	_banner_queue.append(d)
	if not _banner_running:
		_run_banners()


func _run_banners() -> void:
	_banner_running = true
	var gen := _banner_gen
	while not _banner_queue.is_empty():
		var d: Dictionary = _banner_queue.pop_front()
		await _play_banner(d, gen)
		if gen != _banner_gen:
			return
	_banner_running = false


func _play_banner(d: Dictionary, gen: int) -> void:
	var side: int = d.get("side", 0)
	var col := UiTheme.GOLD if d.get("kind", "") == "match" else UiTheme.side_color(side)
	_banner_word.text = d.get("word", "")
	_banner_sub.text = d.get("sub", "")
	var line: String = d.get("line", "")
	if d.get("score_line", false):
		line = "%d – %d" % [_score[side], _score[-side]]
		if _games_to_win() > 1:
			line += "      GAMES %d – %d" % [_games[side], _games[-side]]
	_banner_line.text = line
	_banner_line_plate.visible = line != ""
	var badge: String = d.get("badge", "")
	_banner_badge_lbl.text = badge
	_banner_badge.visible = badge != ""
	(_banner_badge.get_meta("gap") as Control).visible = badge != ""
	(_banner_band.get_theme_stylebox("panel") as StyleBoxFlat).border_color = col
	(_banner_sub_plate.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = col
	_banner.visible = true
	_banner.modulate.a = 0.0
	_banner.reset_size()
	await get_tree().process_frame
	if gen != _banner_gen:
		return
	_banner.pivot_offset = _banner.size * 0.5
	_banner_word.pivot_offset = _banner_word.size * 0.5
	_banner.scale = Vector2(1.35, 1.35)
	var tw := create_tween().set_ignore_time_scale(true)
	tw.set_parallel(true)
	tw.tween_property(_banner, "modulate:a", 1.0, 0.16)
	tw.tween_property(_banner, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.chain().tween_interval(float(d.get("hold", 1.2)) + _demo_hold)
	tw.chain().tween_property(_banner, "modulate:a", 0.0, 0.25)
	tw.parallel().tween_property(_banner, "scale", Vector2(0.92, 0.92), 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await tw.finished
	if gen != _banner_gen:
		return
	_banner.visible = false


# ======================================================================== serve prompt

func _show_prompt(server_side: int, nag: bool) -> void:
	for c in _prompt_row.get_children():
		c.queue_free()
	var versus := _mode == GameConfig.Mode.LOCAL_VERSUS
	if versus:
		var chip := PanelContainer.new()
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.side_color(server_side), 4, Color(0, 0, 0, 0), 0, 10, 2))
		chip.add_child(UiTheme.label("P1" if server_side > 0 else "P2", 15, UiTheme.INK, 900))
		_prompt_row.add_child(chip)
	if nag:
		_prompt_row.add_child(UiTheme.label("YOUR SERVE!", 18, UiTheme.GOLD, 900, 0.08, true, 2))
	_prompt_row.add_child(UiTheme.label("Hold", 18, UiTheme.TEXT, 600))
	if server_side > 0:
		_prompt_row.add_child(UiTheme.keycap("SPACE"))
	else:
		_prompt_row.add_child(UiTheme.keycap("ENTER"))
	_prompt_row.add_child(UiTheme.label("/", 18, UiTheme.TEXT_FAINT, 500))
	_prompt_row.add_child(UiTheme.keycap("A", true))
	_prompt_row.add_child(UiTheme.label("to wind up,  release to serve", 18, UiTheme.TEXT, 600))
	var lob_key := "E" if server_side > 0 else "R-SHIFT"
	_prompt_sub.text = "Lob serve: %s / B   ·   aim with the move keys as you release" % lob_key
	_prompt.reset_size()
	_prompt.offset_left = 0
	_prompt.offset_right = 0
	if not _prompt.visible:
		_prompt.visible = true
		_prompt.modulate.a = 0.0
	if _prompt_tween:
		_prompt_tween.kill()
	_prompt_tween = create_tween()
	_prompt_tween.tween_property(_prompt, "modulate:a", 1.0, 0.25)
	if nag:
		_prompt_tween.tween_callback(func() -> void:
			if _prompt_tween:
				_prompt_tween.kill()
			_prompt_tween = create_tween().set_loops()
			_prompt_tween.tween_property(_prompt, "modulate:a", 0.55, 0.5).set_trans(Tween.TRANS_SINE)
			_prompt_tween.tween_property(_prompt, "modulate:a", 1.0, 0.5).set_trans(Tween.TRANS_SINE))


func _hide_prompt() -> void:
	_serve_gen += 1
	if _prompt_tween:
		_prompt_tween.kill()
		_prompt_tween = null
	_prompt.visible = false


# ======================================================================== misc

func _set_controls_visible(v: bool) -> void:
	_controls_card.visible = v
	_hint_plate.visible = not v and _mode != GameConfig.Mode.ATTRACT
	if v:
		_controls_card.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_property(_controls_card, "modulate:a", 1.0, 0.2)


func _unhandled_input(event: InputEvent) -> void:
	if _mode == GameConfig.Mode.ATTRACT:
		return
	var k := event as InputEventKey
	if k and k.pressed and not k.echo and k.physical_keycode == KEY_F1:
		_set_controls_visible(not _controls_card.visible)
		get_viewport().set_input_as_handled()


func _pop(c: Control, amount: float = 1.3) -> void:
	c.pivot_offset = c.size * 0.5
	c.scale = Vector2(amount, amount)
	var tw := create_tween().set_ignore_time_scale(true)
	tw.tween_property(c, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# ======================================================================== wave 2

## Full broadcast HUD: real matches, and AI vs AI when launched with --mode=watch.
func _broadcast() -> bool:
	return _mode != GameConfig.Mode.ATTRACT or _watch


func _points_to_win() -> int:
	return MatchManager.ATTRACT_POINTS if _mode == GameConfig.Mode.ATTRACT else GameConfig.points_to_win


func _points_cap() -> int:
	return MatchManager.ATTRACT_POINTS + 3 if _mode == GameConfig.Mode.ATTRACT else GameConfig.points_cap


func _games_to_win() -> int:
	return 1 if _mode == GameConfig.Mode.ATTRACT else GameConfig.games_to_win


func _build_wave2() -> void:
	_line_card = LineCallCard.new()
	_line_card.anchor_left = 1.0
	_line_card.anchor_right = 1.0
	_line_card.anchor_top = 0.5
	_line_card.anchor_bottom = 0.5
	_line_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_line_card.grow_vertical = Control.GROW_DIRECTION_BOTH
	_line_card.offset_left = -28
	_line_card.offset_right = -28
	_line_card.offset_top = -40
	_line_card.offset_bottom = -40
	_root.add_child(_line_card)

	_pit_card = PitStopCard.new()
	_pit_card.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_pit_card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pit_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_pit_card.offset_bottom = -54
	_root.add_child(_pit_card)


func _on_line_call(pos: Vector3, margin_m: float, is_in: bool) -> void:
	if not _broadcast():
		return
	_line_card.show_call(pos, margin_m, is_in)


func _on_pit_stop(active: bool) -> void:
	_chips.set_swapping(active)
	if active:
		_hide_prompt()
		if _broadcast():
			_pit_card.begin(_battery)
	else:
		_battery = 1.0
		_pit_card.finish()


func _on_battery_changed(level: float) -> void:
	_battery = level
	_chips.set_battery(level)
	_pit_card.set_level(level)


func _process(delta: float) -> void:
	if _top.visible:
		_chips.update_wind(delta)


## Dev only (screenshots): `-- --mode=watch --hud-demo` fires a fake line call and pit stop a
## few seconds in; `--hud-demo=point` fakes a 14-hit rally won by the near side (banner badges,
## crowd celebration). Software rendering runs far slower than real time, so cards hold longer.
func _dev_demo() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--hud-demo=point"):
		await get_tree().create_timer(2.0, false).timeout
		_longest_rally = 9
		_demo_hold = 60.0
		_streak_side = 1
		_streak = 2
		Events.rally_changed.emit(14, 1.6)
		Events.point_scored.emit(1, "DOWN", Vector3(1.0, 0.4, -4.0))
		return
	if not args.has("--hud-demo"):
		return
	await get_tree().create_timer(2.0, false).timeout
	Events.battery_changed.emit(0.16)
	Events.line_call.emit(Vector3(2.4, 0.0, -6.57), 0.07, false)
	_line_card.show_call(Vector3(2.4, 0.0, -6.57), 0.07, false, 60.0)
	await get_tree().create_timer(0.8, false).timeout
	Events.pit_stop.emit(true)
