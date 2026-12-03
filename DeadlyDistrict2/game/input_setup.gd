class_name InputSetup
extends RefCounted
## Управление: действия и клавиши по умолчанию (клавиатура с мышью и геймпад).

const ACTIONS := {
	# действие: [клавиши], [кнопки геймпада], [[ось, знак]]
	"move_forward": [[KEY_W, KEY_UP], [], [[JOY_AXIS_LEFT_Y, -1.0]]],
	"move_back": [[KEY_S, KEY_DOWN], [], [[JOY_AXIS_LEFT_Y, 1.0]]],
	"move_left": [[KEY_A, KEY_LEFT], [], [[JOY_AXIS_LEFT_X, -1.0]]],
	"move_right": [[KEY_D, KEY_RIGHT], [], [[JOY_AXIS_LEFT_X, 1.0]]],
	"sprint": [[KEY_SHIFT], [JOY_BUTTON_A], []],
	"walk": [[KEY_ALT], [], []],
	"jump": [[KEY_SPACE], [JOY_BUTTON_X], []],
	"interact": [[KEY_F], [JOY_BUTTON_Y], []],
	"accelerate": [[KEY_W, KEY_UP], [], [[JOY_AXIS_TRIGGER_RIGHT, 1.0]]],
	"brake": [[KEY_S, KEY_DOWN], [], [[JOY_AXIS_TRIGGER_LEFT, 1.0]]],
	"steer_left": [[KEY_A, KEY_LEFT], [], [[JOY_AXIS_LEFT_X, -1.0]]],
	"steer_right": [[KEY_D, KEY_RIGHT], [], [[JOY_AXIS_LEFT_X, 1.0]]],
	"handbrake": [[KEY_SPACE], [JOY_BUTTON_A], []],
	"headlights": [[KEY_H], [JOY_BUTTON_DPAD_UP], []],
	"horn": [[KEY_G], [JOY_BUTTON_LEFT_STICK], []],
	"look_left": [[], [], [[JOY_AXIS_RIGHT_X, -1.0]]],
	"look_right": [[], [], [[JOY_AXIS_RIGHT_X, 1.0]]],
	"look_up": [[], [], [[JOY_AXIS_RIGHT_Y, -1.0]]],
	"look_down": [[], [], [[JOY_AXIS_RIGHT_Y, 1.0]]],
	"pause": [[KEY_ESCAPE], [JOY_BUTTON_START], []],
	"time_forward": [[KEY_T], [], []],
}


static func setup() -> void:
	for action: String in ACTIONS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action, 0.25)
		var spec: Array = ACTIONS[action]
		for key: int in spec[0]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key as Key
			InputMap.action_add_event(action, ev)
		for btn: int in spec[1]:
			var jb := InputEventJoypadButton.new()
			jb.button_index = btn as JoyButton
			InputMap.action_add_event(action, jb)
		for axis: Array in spec[2]:
			var jm := InputEventJoypadMotion.new()
			jm.axis = axis[0] as JoyAxis
			jm.axis_value = axis[1]
			InputMap.action_add_event(action, jm)
