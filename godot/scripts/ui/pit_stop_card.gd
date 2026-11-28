class_name PitStopCard
extends PanelContainer
## "PIT STOP · BATTERY SWAP" card with a charge bar. The HUD calls begin(level) on
## Events.pit_stop(true), set_level() on Events.battery_changed and finish() on pit_stop(false).
## The bar eases toward ~90 % while the pack is being swapped, then snaps to the real level.

const EXPECTED_SWAP_SEC := 3.0

var _bar_fill: ColorRect
var _pct: Label
var _status: Label
var _tween: Tween
var _active := false
var _shown := 0.0
var _level := 0.0
var _t := 0.0
var _gen := 0


func _init() -> void:
	name = "PitStopCard"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.045, 0.08, 0.9), 10, UiTheme.LINE, 1, 20, 12))
	var v := UiTheme.vbox(8)
	add_child(v)
	var row := UiTheme.hbox(12)
	var chip := PanelContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.GOLD, 4, Color(0, 0, 0, 0), 0, 10, 2))
	chip.add_child(UiTheme.label("PIT STOP", 15, UiTheme.INK, 900, 0.1, true, 2))
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(chip)
	row.add_child(UiTheme.label("BATTERY SWAP", 18, UiTheme.TEXT, 800, 0.0, false, 2))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(sp)
	_pct = UiTheme.label("12%", 18, UiTheme.TEXT, 800, 0.0, true)
	row.add_child(_pct)
	v.add_child(row)

	var bar := Control.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.custom_minimum_size = Vector2(360, 8)
	var bg := ColorRect.new()
	bg.color = Color(1, 1, 1, 0.1)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bar.add_child(bg)
	_bar_fill = ColorRect.new()
	_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_fill.anchor_bottom = 1.0
	_bar_fill.anchor_right = 0.1
	bar.add_child(_bar_fill)
	# cell separators make it read as a battery
	for i in range(1, 10):
		var sep := ColorRect.new()
		sep.color = Color(0.03, 0.045, 0.08, 0.9)
		sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sep.anchor_left = i / 10.0
		sep.anchor_right = i / 10.0
		sep.anchor_bottom = 1.0
		sep.offset_right = 2
		bar.add_child(sep)
	v.add_child(bar)
	_status = UiTheme.label("Drone back to the pad · swapping the pack", 13, UiTheme.TEXT_DIM, 600)
	v.add_child(_status)
	visible = false


func begin(level: float) -> void:
	_gen += 1
	_active = true
	_level = level
	_shown = level
	_t = 0.0
	_status.text = "Drone back to the pad · swapping the pack"
	_status.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	_apply()
	visible = true
	if _tween:
		_tween.kill()
	modulate.a = 0.0
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", 1.0, 0.25)


func set_level(level: float) -> void:
	_level = level
	if not _active:
		_shown = level
		_apply()


func finish() -> void:
	if not visible:
		return
	_active = false
	_gen += 1
	var gen := _gen
	_level = 1.0  # a fresh pack, whatever the last battery_changed said
	_shown = 1.0
	_status.text = "Fresh pack · ready to serve"
	_status.add_theme_color_override("font_color", Color(0.45, 1.0, 0.6))
	_apply()
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_interval(0.9)
	_tween.tween_property(self, "modulate:a", 0.0, 0.3)
	_tween.tween_callback(func() -> void:
		if gen == _gen:
			visible = false)


func hide_now() -> void:
	_gen += 1
	_active = false
	if _tween:
		_tween.kill()
	visible = false


func _process(delta: float) -> void:
	if not _active:
		return
	_t += delta
	# ease toward 90 % over the expected swap time; never below the real level
	var p := clampf(_t / EXPECTED_SWAP_SEC, 0.0, 1.0)
	var fake := lerpf(_level, 0.9, 1.0 - pow(1.0 - p, 2.0))
	_shown = maxf(fake, _level)
	_apply()


func _apply() -> void:
	var v := clampf(_shown, 0.0, 1.0)
	_bar_fill.anchor_right = v
	_bar_fill.offset_right = 0
	_bar_fill.color = BatteryColors.for_level(v)
	_pct.text = "%d%%" % roundi(v * 100.0)


class BatteryColors:
	static func for_level(v: float) -> Color:
		if v < 0.2:
			return Color(1.0, 0.36, 0.33)
		if v < 0.5:
			return UiTheme.GOLD
		return Color(0.4, 0.95, 0.55)
