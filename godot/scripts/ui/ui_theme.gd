class_name UiTheme
## Shared broadcast-style look for every Droneball UI screen: colours, fonts, the Theme
## resource and a few widget factories. Fonts are bundled (OFL, see CREDITS.md) so every
## platform renders the same: Inter for body text and labels, Barlow Condensed for display
## text (titles, scoreboard digits, banners). Glyphs outside their Latin subset fall back
## to the system fonts.

const BG := Color(0.03, 0.045, 0.08, 0.94)
const PANEL := Color(0.055, 0.075, 0.125, 0.92)
const PANEL_HI := Color(0.10, 0.13, 0.20, 0.96)
const LINE := Color(1, 1, 1, 0.09)
const TEXT := Color(0.96, 0.97, 1.0)
const TEXT_DIM := Color(0.63, 0.69, 0.79)
const TEXT_FAINT := Color(0.45, 0.50, 0.60)
const INK := Color(0.03, 0.05, 0.09)          ## dark text on bright plates
const GOLD := Color(1.0, 0.83, 0.32)
const BALL := Color(0.84, 1.0, 0.26)          ## serve indicator (tennis-ball yellow-green)
const CYAN := Court.COLOR_SIDE_POS
const ORANGE := Court.COLOR_SIDE_NEG

const DISPLAY_SCALE := 1.1   ## label(): size boost for the condensed display face
const FONT_DIR := "res://assets/third_party/fonts/"
const INTER := {400: "inter/inter-latin-400-normal.woff2", 500: "inter/inter-latin-500-normal.woff2",
	600: "inter/inter-latin-600-normal.woff2", 700: "inter/inter-latin-700-normal.woff2"}
const BARLOW := {600: "barlow_condensed/barlow-condensed-latin-600-normal.woff2",
	700: "barlow_condensed/barlow-condensed-latin-700-normal.woff2",
	800: "barlow_condensed/barlow-condensed-latin-800-normal.woff2"}

static var _fonts := {}
static var _theme: Theme


## A cached UI font. [param weight] 100..900 (snapped to the bundled cuts), [param slant]
## > 0 gives a sporty italic, [param display] picks Barlow Condensed for big numbers/titles.
static func font(weight: int = 500, slant: float = 0.0, display: bool = false, spacing: int = 0) -> Font:
	var key := "%d_%.2f_%s_%d" % [weight, slant, display, spacing]
	if _fonts.has(key):
		return _fonts[key]
	var cuts: Dictionary = BARLOW if display else INTER
	var best := 0
	for w: int in cuts:
		if best == 0 or absi(w - weight) < absi(best - weight):
			best = w
	var ff := load(FONT_DIR + String(cuts[best])) as FontFile
	ff.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	ff.hinting = TextServer.HINTING_LIGHT
	ff.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	ff.allow_system_fallback = true
	var fv := FontVariation.new()
	fv.base_font = ff
	if not display and weight > best + 50:
		fv.variation_embolden = clampf(float(weight - best) / 400.0, 0.0, 0.5)   # Inter 800/900
	if slant != 0.0:
		fv.variation_transform = Transform2D(Vector2(1, 0), Vector2(-slant, 1), Vector2.ZERO)
	if spacing != 0:
		fv.spacing_glyph = spacing
	_fonts[key] = fv
	return fv


static func side_color(side: int) -> Color:
	return Court.side_color(side)


## Flat stylebox helper.
static func box(bg: Color, radius: int = 0, border: Color = Color(0, 0, 0, 0), border_w: int = 0,
		pad_h: int = 0, pad_v: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	if border_w > 0:
		sb.border_color = border
		sb.set_border_width_all(border_w)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	sb.anti_aliasing = true
	return sb


static func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font(500)
	t.default_font_size = 20

	t.set_color("font_color", "Label", TEXT)
	t.set_constant("line_spacing", "Label", 2)

	# Buttons: dark slabs with a cyan focus/hover bar on the left.
	var normal := box(Color(1, 1, 1, 0.035), 6, Color(0, 0, 0, 0), 0, 24, 12)
	var hover := box(Color(CYAN.r, CYAN.g, CYAN.b, 0.16), 6, Color(0, 0, 0, 0), 0, 24, 12)
	hover.border_color = CYAN
	hover.border_width_left = 4
	var pressed := hover.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(CYAN.r, CYAN.g, CYAN.b, 0.30)
	var focus := box(Color(CYAN.r, CYAN.g, CYAN.b, 0.16), 6, Color(0, 0, 0, 0), 0, 24, 12)
	focus.border_color = CYAN
	focus.border_width_left = 4
	var disabled := box(Color(1, 1, 1, 0.02), 6, Color(0, 0, 0, 0), 0, 24, 12)
	for st: String in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
		var sb: StyleBox = {"normal": normal, "hover": hover, "pressed": pressed, "focus": focus,
			"disabled": disabled, "hover_pressed": pressed}[st]
		t.set_stylebox(st, "Button", sb)
	t.set_font("font", "Button", font(700, 0.0, false, 1))
	t.set_font_size("font_size", "Button", 22)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_hover_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", TEXT_FAINT)
	t.set_constant("h_separation", "Button", 12)

	# Primary call-to-action variation.
	t.add_type("PrimaryButton")
	t.set_type_variation("PrimaryButton", "Button")
	var p_norm := box(CYAN.darkened(0.05), 6, Color(0, 0, 0, 0), 0, 24, 14)
	var p_hover := box(CYAN.lightened(0.25), 6, Color(1, 1, 1, 0.9), 0, 24, 14)
	p_hover.border_width_left = 4
	p_hover.border_color = Color.WHITE
	t.set_stylebox("normal", "PrimaryButton", p_norm)
	t.set_stylebox("hover", "PrimaryButton", p_hover)
	t.set_stylebox("focus", "PrimaryButton", p_hover)
	t.set_stylebox("pressed", "PrimaryButton", box(CYAN.darkened(0.25), 6, Color(0, 0, 0, 0), 0, 24, 14))
	t.set_stylebox("hover_pressed", "PrimaryButton", box(CYAN.darkened(0.25), 6, Color(0, 0, 0, 0), 0, 24, 14))
	for c: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(c, "PrimaryButton", INK)
	t.set_font("font", "PrimaryButton", font(800, 0.0, false, 1))

	# Panels.
	t.set_stylebox("panel", "PanelContainer", box(PANEL, 10, LINE, 1, 0, 0))
	t.set_stylebox("panel", "Panel", box(PANEL, 10, LINE, 1, 0, 0))

	# Slider.
	var track := box(Color(1, 1, 1, 0.12), 3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill := box(CYAN, 3)
	fill.content_margin_top = 3
	fill.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	t.set_icon("grabber", "HSlider", _circle_texture(22, Color.WHITE))
	t.set_icon("grabber_highlight", "HSlider", _circle_texture(22, CYAN.lightened(0.4)))
	t.set_stylebox("focus", "HSlider", box(Color(0, 0, 0, 0), 6, CYAN, 2))

	# CheckButton: custom pill switch.
	for nm: String in ["checked", "checked_mirrored"]:
		t.set_icon(nm, "CheckButton", _toggle_texture(true, false))
	for nm: String in ["unchecked", "unchecked_mirrored"]:
		t.set_icon(nm, "CheckButton", _toggle_texture(false, false))
	for nm: String in ["checked_disabled", "checked_disabled_mirrored"]:
		t.set_icon(nm, "CheckButton", _toggle_texture(true, true))
	for nm: String in ["unchecked_disabled", "unchecked_disabled_mirrored"]:
		t.set_icon(nm, "CheckButton", _toggle_texture(false, true))
	t.set_stylebox("focus", "CheckButton", box(Color(0, 0, 0, 0), 6, CYAN, 2))
	t.set_stylebox("normal", "CheckButton", StyleBoxEmpty.new())
	t.set_stylebox("hover", "CheckButton", StyleBoxEmpty.new())
	t.set_stylebox("pressed", "CheckButton", StyleBoxEmpty.new())
	t.set_stylebox("hover_pressed", "CheckButton", StyleBoxEmpty.new())

	# Scrollbars: slim.
	t.set_stylebox("scroll", "VScrollBar", box(Color(1, 1, 1, 0.05), 3, Color(0, 0, 0, 0), 0, 3, 0))
	t.set_stylebox("grabber", "VScrollBar", box(Color(1, 1, 1, 0.25), 3, Color(0, 0, 0, 0), 0, 3, 0))
	t.set_stylebox("grabber_highlight", "VScrollBar", box(CYAN, 3, Color(0, 0, 0, 0), 0, 3, 0))
	t.set_stylebox("grabber_pressed", "VScrollBar", box(CYAN, 3, Color(0, 0, 0, 0), 0, 3, 0))

	t.set_font("normal_font", "RichTextLabel", font(400))
	t.set_font("bold_font", "RichTextLabel", font(700))
	t.set_font_size("normal_font_size", "RichTextLabel", 17)
	t.set_font_size("bold_font_size", "RichTextLabel", 17)
	t.set_color("default_color", "RichTextLabel", TEXT_DIM)
	_theme = t
	return t


## A 56x30 switch: rounded track + knob.
static func _toggle_texture(on: bool, disabled: bool) -> ImageTexture:
	var w := 56
	var h := 30
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var track := CYAN if on else Color(1, 1, 1, 0.16)
	if disabled:
		track.a *= 0.4
	var knob := Color(0.03, 0.05, 0.09) if on else Color(0.85, 0.88, 0.94)
	var r := h * 0.5
	var kc := Vector2(w - r, r) if on else Vector2(r, r)
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5)
			# capsule distance
			var cx := clampf(p.x, r, w - r)
			var d_track := p.distance_to(Vector2(cx, r))
			var a_track := clampf(r - d_track, 0.0, 1.0)
			var col := Color(track.r, track.g, track.b, track.a * a_track)
			var d_knob := p.distance_to(kc)
			var a_knob := clampf(r - 4.0 - d_knob, 0.0, 1.0)
			if a_knob > 0.0:
				col = col.lerp(Color(knob.r, knob.g, knob.b, 1.0), a_knob)
				col.a = maxf(col.a, a_knob)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


static func _circle_texture(size: int, col: Color) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var r := size * 0.5
	for y in size:
		for x in size:
			var d := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			var a := clampf(r - 1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, a))
	return ImageTexture.create_from_image(img)


# ----------------------------------------------------------------- widget factories

static func label(text: String, size: int = 20, col: Color = TEXT, weight: int = 500,
		slant: float = 0.0, display: bool = false, spacing: int = 0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(weight, slant, display, spacing))
	# Barlow Condensed reads smaller than Inter at the same pixel size.
	l.add_theme_font_size_override("font_size", roundi(size * DISPLAY_SCALE) if display else size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## A keyboard key cap ("SPACE") or a round gamepad face button ("A").
static func keycap(text: String, round_button: bool = false, size: int = 15) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb: StyleBoxFlat
	if round_button:
		sb = box(Color(0.30, 0.85, 0.45), 100, Color(0, 0, 0, 0), 0, 9, 2)
	else:
		sb = box(Color(1, 1, 1, 0.94), 5, Color(0, 0, 0, 0), 0, 9, 3)
		sb.border_width_bottom = 3
		sb.border_color = Color(0.62, 0.68, 0.78)
	pc.add_theme_stylebox_override("panel", sb)
	var l := label(text, size, INK, 800)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pc.add_child(l)
	return pc


## Wraps [param child] in a padded rounded plate.
static func plate(child: Control, bg: Color = PANEL, radius: int = 10, pad_h: int = 18, pad_v: int = 12) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_theme_stylebox_override("panel", box(bg, radius, LINE, 1, pad_h, pad_v))
	pc.add_child(child)
	return pc


static func hbox(sep: int = 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return h


static func vbox(sep: int = 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return v


## A thin horizontal cyan→orange gradient bar.
static func gradient_bar(width: float, height: float = 4.0) -> TextureRect:
	var g := Gradient.new()
	g.set_color(0, CYAN)
	g.set_color(1, ORANGE)
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 256
	gt.height = 4
	var bar := TextureRect.new()
	bar.texture = gt
	bar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bar.stretch_mode = TextureRect.STRETCH_SCALE
	bar.custom_minimum_size = Vector2(width, height)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bar


## Full-screen dim layer.
static func dimmer(alpha: float = 0.6) -> ColorRect:
	var cr := ColorRect.new()
	cr.color = Color(0.01, 0.015, 0.03, alpha)
	cr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cr.mouse_filter = Control.MOUSE_FILTER_STOP
	return cr


## Makes mouse hover move keyboard focus, so mouse and pad never show two highlights.
static func hover_focus(c: Control) -> void:
	c.mouse_entered.connect(func() -> void:
		if c.is_visible_in_tree() and c.focus_mode != Control.FOCUS_NONE:
			c.grab_focus())


## Adds left-stick events to ui_up/down/left/right so menus work with analog sticks too.
static func ensure_ui_stick() -> void:
	var dirs := {"ui_left": [JOY_AXIS_LEFT_X, -1.0], "ui_right": [JOY_AXIS_LEFT_X, 1.0],
		"ui_up": [JOY_AXIS_LEFT_Y, -1.0], "ui_down": [JOY_AXIS_LEFT_Y, 1.0]}
	for action: String in dirs:
		if not InputMap.has_action(action):
			continue
		var has_axis := false
		for ev in InputMap.action_get_events(action):
			if ev is InputEventJoypadMotion:
				has_axis = true
		if has_axis:
			continue
		var m := InputEventJoypadMotion.new()
		m.device = -1
		m.axis = dirs[action][0]
		m.axis_value = dirs[action][1]
		InputMap.action_add_event(action, m)
