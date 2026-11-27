extends Node
## Registers all gameplay input actions at startup (autoload "InputSetup").
## Actions: p1_left/right/up/down, p1_hit, p1_lob, p1_dash (same for p2_), pause.
## "up" = away from the camera (screen-relative), for both players.

func _ready() -> void:
	_key("p1_up", KEY_W); _key("p1_down", KEY_S); _key("p1_left", KEY_A); _key("p1_right", KEY_D)
	_key("p1_hit", KEY_SPACE); _key("p1_lob", KEY_E)
	_key("p1_dash", KEY_SHIFT, KEY_LOCATION_LEFT)
	_key("p2_up", KEY_UP); _key("p2_down", KEY_DOWN); _key("p2_left", KEY_LEFT); _key("p2_right", KEY_RIGHT)
	_key("p2_hit", KEY_ENTER); _key("p2_hit", KEY_KP_ENTER)
	_key("p2_lob", KEY_SHIFT, KEY_LOCATION_RIGHT)
	_key("p2_dash", KEY_SLASH)
	_key("pause", KEY_ESCAPE); _key("pause", KEY_P)

	for i in 2:
		var p := "p%d_" % (i + 1)
		_axis(p + "left", i, JOY_AXIS_LEFT_X, -1.0)
		_axis(p + "right", i, JOY_AXIS_LEFT_X, 1.0)
		_axis(p + "up", i, JOY_AXIS_LEFT_Y, -1.0)
		_axis(p + "down", i, JOY_AXIS_LEFT_Y, 1.0)
		_button(p + "left", i, JOY_BUTTON_DPAD_LEFT)
		_button(p + "right", i, JOY_BUTTON_DPAD_RIGHT)
		_button(p + "up", i, JOY_BUTTON_DPAD_UP)
		_button(p + "down", i, JOY_BUTTON_DPAD_DOWN)
		_button(p + "hit", i, JOY_BUTTON_A)
		_button(p + "lob", i, JOY_BUTTON_B)
		_button(p + "dash", i, JOY_BUTTON_RIGHT_SHOULDER)
		_button("pause", i, JOY_BUTTON_START)


func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)


func _key(action: String, keycode: Key, location: KeyLocation = KEY_LOCATION_UNSPECIFIED) -> void:
	_ensure(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	ev.location = location
	InputMap.action_add_event(action, ev)


func _axis(action: String, device: int, axis: JoyAxis, value: float) -> void:
	_ensure(action)
	var ev := InputEventJoypadMotion.new()
	ev.device = device
	ev.axis = axis
	ev.axis_value = value
	InputMap.action_add_event(action, ev)


func _button(action: String, device: int, button: JoyButton) -> void:
	_ensure(action)
	var ev := InputEventJoypadButton.new()
	ev.device = device
	ev.button_index = button
	InputMap.action_add_event(action, ev)
