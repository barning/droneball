class_name LineCallCard
extends PanelContainer
## "Hawk-Eye" line-call card: verdict + distance, a mini top-down court with the touchdown
## dot, and a zoomed lens on the nearest boundary line with a measured gap.
## Used by the HUD: show_call(position, margin_m, is_in). Hides itself after a few seconds.

const COL_IN := Color(0.4, 0.95, 0.55)
const COL_OUT := Color(1.0, 0.36, 0.33)
const COURT_FILL := Color(0.16, 0.33, 0.6)
const OUT_FILL := Color(0.1, 0.27, 0.2)
const LINE_W := 0.05            ## painted line width (m); its outer edge is the boundary
const HOLD := 3.4

var _verdict: Label
var _dist: Label
var _bar: Panel
var _mini: MiniCourt
var _lens: Lens
var _tween: Tween
var _gen := 0


## Full court, top-down as seen from the broadcast camera (+x right, -z up).
class MiniCourt:
	extends Control
	var pos := Vector3.ZERO
	var dot_color := Color.WHITE
	var anim := 1.0

	func _init() -> void:
		custom_minimum_size = Vector2(62, 132)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var k := (size.y - 12.0) / (Court.HALF_LENGTH * 2.0)
		var w := Court.HALF_WIDTH * 2.0 * k
		var o := Vector2((size.x - w) * 0.5, 6.0)
		var court := Rect2(o, Vector2(w, Court.HALF_LENGTH * 2.0 * k))
		draw_rect(court.grow(5.0), LineCallCard.OUT_FILL)
		draw_rect(court, LineCallCard.COURT_FILL)
		var white := Color(1, 1, 1, 0.9)
		draw_rect(court, white, false, 1.5)
		var mid := o.y + Court.HALF_LENGTH * k
		draw_line(Vector2(o.x - 3, mid), Vector2(o.x + w + 3, mid), Color(0.6, 0.9, 1.0, 0.9), 2.0)
		for sz: float in [-2.0, 2.0]:
			var y := o.y + (Court.HALF_LENGTH + sz) * k
			draw_line(Vector2(o.x, y), Vector2(o.x + w, y), Color(1, 1, 1, 0.35), 1.0)
		draw_line(Vector2(o.x + w * 0.5, o.y), Vector2(o.x + w * 0.5, o.y + court.size.y), Color(1, 1, 1, 0.25), 1.0)
		var p := o + Vector2((pos.x + Court.HALF_WIDTH) * k, (pos.z + Court.HALF_LENGTH) * k)
		var box := 0.7 * k * 2.0
		draw_rect(Rect2(p - Vector2(box, box) * 0.5, Vector2(box, box)), Color(UiTheme.GOLD, 0.9 * anim), false, 1.5)
		draw_circle(p, 3.2, dot_color)


## Zoomed lens on the nearest boundary line.
class Lens:
	extends Control
	var pos := Vector3.ZERO
	var margin := 0.0
	var is_in := true
	var anim := 1.0                ## 0 → 1 drop-in animation of the mark
	var scale_px := 420.0          ## pixels per metre

	func _init() -> void:
		custom_minimum_size = Vector2(236, 132)
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	static func nearest_boundary(p: Vector2) -> Vector2:
		var hw := Court.HALF_WIDTH
		var hl := Court.HALF_LENGTH
		if absf(p.x) <= hw and absf(p.y) <= hl:
			var to_side := hw - absf(p.x)
			var to_end := hl - absf(p.y)
			if to_side < to_end:
				return Vector2(signf(p.x) * hw if p.x != 0.0 else hw, p.y)
			return Vector2(p.x, signf(p.y) * hl if p.y != 0.0 else hl)
		return Vector2(clampf(p.x, -hw, hw), clampf(p.y, -hl, hl))

	func _draw() -> void:
		var p := Vector2(pos.x, pos.z)
		var b := nearest_boundary(p)
		var centre := (p + b) * 0.5
		var c := size * 0.5
		var s := scale_px
		var to_px := func(w: Vector2) -> Vector2: return c + (w - centre) * s
		draw_rect(Rect2(Vector2.ZERO, size), LineCallCard.OUT_FILL)
		var hw := Court.HALF_WIDTH
		var hl := Court.HALF_LENGTH
		var tl: Vector2 = to_px.call(Vector2(-hw, -hl))
		var br: Vector2 = to_px.call(Vector2(hw, hl))
		draw_rect(Rect2(tl, br - tl), LineCallCard.COURT_FILL)
		# 10 cm grid for a sense of scale
		var grid := Color(1, 1, 1, 0.06)
		var step := 0.1 * s
		var gx := fposmod(c.x - centre.x * s, step)
		while gx < size.x:
			draw_line(Vector2(gx, 0), Vector2(gx, size.y), grid, 1.0)
			gx += step
		var gy := fposmod(c.y - centre.y * s, step)
		while gy < size.y:
			draw_line(Vector2(0, gy), Vector2(size.x, gy), grid, 1.0)
			gy += step
		# painted lines (inside the boundary)
		var lw := LineCallCard.LINE_W * s
		var white := Color(0.96, 0.97, 1.0)
		draw_rect(Rect2(tl, Vector2(br.x - tl.x, lw)), white)
		draw_rect(Rect2(Vector2(tl.x, br.y - lw), Vector2(br.x - tl.x, lw)), white)
		draw_rect(Rect2(tl, Vector2(lw, br.y - tl.y)), white)
		draw_rect(Rect2(Vector2(br.x - lw, tl.y), Vector2(lw, br.y - tl.y)), white)

		var col := LineCallCard.COL_IN if is_in else LineCallCard.COL_OUT
		var pp: Vector2 = to_px.call(p)
		var bp: Vector2 = to_px.call(b)
		var a := clampf(anim * 2.5, 0.0, 1.0)
		var grow := lerpf(3.0, 1.0, ease(a, 0.4))
		draw_circle(pp, 15.0 * grow, Color(col, 0.18 * a))
		draw_circle(pp, 7.0 * grow, Color(col, a))
		draw_arc(pp, 7.0 * grow, 0.0, TAU, 24, Color(1, 1, 1, a), 2.0, true)
		# measured gap
		var m := clampf((anim - 0.45) / 0.3, 0.0, 1.0)
		if m > 0.0 and pp.distance_to(bp) > 2.0:
			var gold := Color(UiTheme.GOLD, m)
			var dir := (bp - pp).normalized()
			var nrm := Vector2(-dir.y, dir.x)
			var off := nrm * 22.0
			draw_line(pp + off, pp.lerp(bp, m) + off, gold, 2.0, true)
			draw_line(pp + off - nrm * 6.0, pp + off + nrm * 6.0, gold, 2.0, true)
			if m >= 1.0:
				draw_line(bp + off - nrm * 6.0, bp + off + nrm * 6.0, gold, 2.0, true)
			draw_line(pp, pp + off, Color(1, 1, 1, 0.25 * m), 1.0)
			draw_line(bp, bp + off, Color(1, 1, 1, 0.25 * m), 1.0)
			var f := UiTheme.font(800)
			var txt := "%d cm" % roundi(margin * 100.0)
			var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			var mid := (pp + bp) * 0.5 + off + nrm * (10.0 + absf(nrm.x) * tw * 0.5 + absf(nrm.y) * 8.0)
			draw_string(f, mid - Vector2(tw * 0.5, -5.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, gold)


func _init() -> void:
	name = "LineCallCard"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := UiTheme.box(Color(0.03, 0.045, 0.08, 0.9), 10, UiTheme.LINE, 1, 14, 12)
	add_theme_stylebox_override("panel", sb)

	var v := UiTheme.vbox(8)
	add_child(v)
	var head := UiTheme.hbox(10)
	_bar = Panel.new()
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.custom_minimum_size = Vector2(4, 40)
	_bar.add_theme_stylebox_override("panel", UiTheme.box(COL_OUT, 2))
	head.add_child(_bar)
	var texts := UiTheme.vbox(-2)
	texts.add_child(UiTheme.label("HAWK-EYE  ·  LINE CALL", 11, UiTheme.TEXT_FAINT, 800, 0.0, false, 2))
	var row := UiTheme.hbox(10)
	_verdict = UiTheme.label("OUT", 30, COL_OUT, 900, 0.1, true, 2)
	_dist = UiTheme.label("7 cm", 22, UiTheme.TEXT, 700, 0.0, true)
	_dist.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(_verdict)
	row.add_child(_dist)
	texts.add_child(row)
	head.add_child(texts)
	v.add_child(head)

	var diag := UiTheme.hbox(10)
	_mini = MiniCourt.new()
	_lens = Lens.new()
	diag.add_child(_mini)
	diag.add_child(_lens)
	v.add_child(diag)
	visible = false


func show_call(pos: Vector3, margin_m: float, is_in: bool, hold: float = HOLD) -> void:
	_gen += 1
	var gen := _gen
	var col := COL_IN if is_in else COL_OUT
	_verdict.text = "IN" if is_in else "OUT"
	_verdict.add_theme_color_override("font_color", col)
	_dist.text = "%d cm" % roundi(margin_m * 100.0)
	(_bar.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = col
	_mini.pos = pos
	_mini.dot_color = col
	_lens.pos = pos
	_lens.margin = margin_m
	_lens.is_in = is_in
	_lens.anim = 0.0
	_mini.anim = 0.0
	_lens.queue_redraw()
	_mini.queue_redraw()
	visible = true
	modulate.a = 0.0
	if _tween:
		_tween.kill()
	_tween = create_tween().set_ignore_time_scale(true)
	_tween.tween_property(self, "modulate:a", 1.0, 0.2)
	_tween.parallel().tween_method(_set_anim, 0.0, 1.0, 1.1)
	_tween.tween_interval(hold)
	_tween.tween_property(self, "modulate:a", 0.0, 0.35)
	_tween.tween_callback(func() -> void:
		if gen == _gen:
			visible = false)


func hide_now() -> void:
	_gen += 1
	if _tween:
		_tween.kill()
	visible = false


func _set_anim(a: float) -> void:
	_lens.anim = a
	_mini.anim = a
	_lens.queue_redraw()
	_mini.queue_redraw()
