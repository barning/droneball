class_name StatusChips
extends RefCounted
## Two compact HUD chips that sit beside the info strip under the scoreboard:
##   battery: drone pack glyph + "82%" (from Events.battery_changed; "SWAP" during a pit stop)
##   wind:    arrow (screen-relative to the broadcast view) + "2.4 m/s" from the Wind autoload
## Build with make_battery() / make_wind(); call update_wind() every frame or so.

const CHIP_BG := Color(0.03, 0.045, 0.08, 0.78)

var battery_chip: PanelContainer
var wind_chip: PanelContainer
var _batt_glyph: BatteryGlyph
var _batt_lbl: Label
var _wind_glyph: WindGlyph
var _wind_lbl: Label
var _level := 1.0
var _swapping := false


class BatteryGlyph:
	extends Control
	var level := 1.0
	var swapping := false
	var blink := 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(28, 14)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var body := Rect2(Vector2(0, 1), Vector2(size.x - 4, size.y - 2))
		var col := PitStopCard.BatteryColors.for_level(level)
		if swapping:
			col = UiTheme.GOLD
		draw_rect(body, Color(1, 1, 1, 0.85), false, 1.5)
		draw_rect(Rect2(Vector2(size.x - 3.5, size.y * 0.32), Vector2(3, size.y * 0.36)), Color(1, 1, 1, 0.85))
		var inner := body.grow(-2.5)
		var fill := clampf(level, 0.0, 1.0)
		if level < 0.2 and not swapping:
			col.a = 0.45 + 0.55 * (0.5 + 0.5 * sin(blink * 7.0))
		draw_rect(Rect2(inner.position, Vector2(inner.size.x * fill, inner.size.y)), col)


class WindGlyph:
	extends Control
	var dir := Vector2.ZERO          ## screen direction the wind blows toward
	var strength := 0.0              ## m/s
	var gust := 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(20, 20)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5
		draw_arc(c, r - 0.5, 0.0, TAU, 28, Color(1, 1, 1, 0.22), 1.0, true)
		if strength < 0.3 or dir.length_squared() < 0.0001:
			draw_circle(c, 2.5, Color(1, 1, 1, 0.6))
			return
		var d := dir.normalized()
		var n := Vector2(-d.y, d.x)
		var col := Color(0.75, 0.93, 1.0).lerp(UiTheme.GOLD, clampf(gust, 0.0, 1.0))
		var tip := c + d * (r - 2.0)
		var tail := c - d * (r - 3.0)
		draw_line(tail, tip - d * 4.0, col, 2.2, true)
		draw_colored_polygon(PackedVector2Array([tip, tip - d * 7.0 + n * 4.5, tip - d * 7.0 - n * 4.5]), col)


func make_battery() -> PanelContainer:
	var row := UiTheme.hbox(7)
	_batt_glyph = BatteryGlyph.new()
	row.add_child(_batt_glyph)
	_batt_lbl = UiTheme.label("100%", 14, UiTheme.TEXT, 800, 0.0, true)
	_batt_lbl.custom_minimum_size = Vector2(40, 0)
	_batt_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_batt_lbl)
	battery_chip = UiTheme.plate(row, CHIP_BG, 0, 10, 5)
	battery_chip.name = "BatteryChip"
	battery_chip.tooltip_text = "Drone battery"
	_refresh_battery()
	return battery_chip


func make_wind() -> PanelContainer:
	var row := UiTheme.hbox(7)
	_wind_glyph = WindGlyph.new()
	row.add_child(_wind_glyph)
	_wind_lbl = UiTheme.label("CALM", 14, UiTheme.TEXT, 800, 0.0, true)
	_wind_lbl.custom_minimum_size = Vector2(62, 0)
	_wind_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_wind_lbl)
	wind_chip = UiTheme.plate(row, CHIP_BG, 0, 10, 5)
	wind_chip.name = "WindChip"
	return wind_chip


func set_battery(level: float) -> void:
	_level = clampf(level, 0.0, 1.0)
	_refresh_battery()


func set_swapping(on: bool) -> void:
	_swapping = on
	if not on:
		_level = 1.0
	_refresh_battery()


func _refresh_battery() -> void:
	if _batt_glyph == null:
		return
	_batt_glyph.level = _level
	_batt_glyph.swapping = _swapping
	_batt_glyph.queue_redraw()
	if _swapping:
		_batt_lbl.text = "SWAP"
		_batt_lbl.add_theme_color_override("font_color", UiTheme.GOLD)
	else:
		_batt_lbl.text = "%d%%" % roundi(_level * 100.0)
		_batt_lbl.add_theme_color_override("font_color",
			PitStopCard.BatteryColors.for_level(_level) if _level < 0.5 else UiTheme.TEXT)


## Broadcast view: the camera looks from +z toward -z, so world +x = screen right and
## world -z = screen up (screen y grows downward = world +z).
func update_wind(delta: float) -> void:
	if _wind_glyph == null:
		return
	var v: Vector3 = Wind.velocity
	var spd := v.length()
	_wind_glyph.dir = Vector2(v.x, v.z)
	_wind_glyph.strength = spd
	_wind_glyph.gust = Wind.gust
	_wind_glyph.queue_redraw()
	_wind_lbl.text = "CALM" if spd < 0.3 else "%.1f m/s" % spd
	if _batt_glyph and _level < 0.2:
		_batt_glyph.blink += delta
		_batt_glyph.queue_redraw()
