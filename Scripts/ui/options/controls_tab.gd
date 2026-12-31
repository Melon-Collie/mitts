class_name OptionsControlsTab
extends OptionsTab

# Controls tab — device behavior and the bindings, each action's key beside its
# pad button. Owns the rebind listen state; problem() speaks up while two actions
# share a binding.

const _MOVE_NOTE: StringName = &"CONTROLS_MOVE_NOTE"
# `pad` is what the pad does it with where that cannot be changed: the sticks,
# the triggers and the menu buttons. The rest are PlayerPrefs.PAD_REBINDABLE_ACTIONS.
const _ACTIONS: Array[Dictionary] = [
	{"action": &"move_up", "label": &"CONTROLS_MOVE_UP", "note": _MOVE_NOTE, "pad": Fixed.LEFT_STICK},
	{"action": &"move_down", "label": &"CONTROLS_MOVE_DOWN", "note": _MOVE_NOTE, "pad": Fixed.LEFT_STICK},
	{"action": &"move_left", "label": &"CONTROLS_MOVE_LEFT", "note": _MOVE_NOTE, "pad": Fixed.LEFT_STICK},
	{"action": &"move_right", "label": &"CONTROLS_MOVE_RIGHT", "note": _MOVE_NOTE, "pad": Fixed.LEFT_STICK},
	{"action": &"stance", "label": &"CONTROLS_STANCE"},
	{"action": &"brake", "label": &"CONTROLS_BRAKE"},
	{"action": &"hip_flip", "label": &"CONTROLS_HIP_FLIP"},
	{"action": &"shoot", "label": &"CONTROLS_SHOOT", "pad": Fixed.RIGHT_TRIGGER},
	{"action": &"slapshot", "label": &"CONTROLS_SLAPSHOT", "pad": Fixed.LEFT_TRIGGER},
	{"action": &"quick_pass", "label": &"CONTROLS_QUICK_PASS"},
	{"action": &"elevation_up", "label": &"CONTROLS_LOFT_UP"},
	{"action": &"elevation_down", "label": &"CONTROLS_LOFT_DOWN"},
	{"action": &"hit", "label": &"CONTROLS_HIT"},
	{"action": &"block", "label": &"CONTROLS_BLOCK"},
	{"action": &"stick_lift", "label": &"CONTROLS_DEFLECT"},
	{"action": &"stick_check", "label": &"CONTROLS_STICK_LIFT"},
	{"action": &"smart_ping", "label": &"CONTROLS_SMART_PING"},
	{"action": &"drop_gloves", "label": &"CONTROLS_FIGHT"},
]
enum Fixed { LEFT_STICK, RIGHT_STICK, RIGHT_TRIGGER, LEFT_TRIGGER, START, BACK }

# Buttons reserved for menu / scoreboard — not bindable to a gameplay action.
# Pressing one while listening CANCELS the rebind instead, so a pad-only player
# can always back out. Kept to Start / Back only: the D-pad is a legal bind
# target (it hosts the default Smart Ping and is otherwise free during play).
const _RESERVED_PAD_BUTTONS: Array = [JOY_BUTTON_START, JOY_BUTTON_BACK]
const _BIND_PX: float = 230.0

var _shot_power_slider: HSlider = null
var _shot_power_field: LineEdit = null
var _disable_gamepad_check: OnOffSwitch = null
var _confine_mouse_check: OnOffSwitch = null
var _listening_action: String = ""
var _pending_bindings: Dictionary = {}
var _binding_btns: Dictionary = {}
var _listening_pad_action: String = ""
var _pending_pad_bindings: Dictionary = {}
var _pad_binding_btns: Dictionary = {}
# The pad's own words follow the brand of the pad plugged in.
var _fixed_labels: Dictionary[Label, Fixed] = {}

func _build_content() -> void:
	_section(&"OPTIONS_SECTION_DEVICES")
	_disable_gamepad_check = _add_toggle(&"OPTIONS_NO_GAMEPAD", PlayerPrefs.disable_gamepad)
	_confine_mouse_check = _add_toggle(&"OPTIONS_CONFINE_CURSOR", PlayerPrefs.confine_mouse)
	_shot_power_slider = _slider(0.25, 4.0, 0.05, PlayerPrefs.shot_power_sensitivity)
	_shot_power_slider.value_changed.connect(func(v: float) -> void:
		_shot_power_field.text = "%.2f" % v)
	_shot_power_field = LineEdit.new()
	_shot_power_field.text = "%.2f" % PlayerPrefs.shot_power_sensitivity
	_shot_power_field.custom_minimum_size = Vector2(_VALUE_PX, _CONTROL_H)
	_shot_power_field.add_theme_font_size_override("font_size", _CONTROL_FONT_PX)
	_shot_power_field.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_shot_power_field.text_submitted.connect(_on_shot_power_typed)
	_shot_power_field.focus_exited.connect(func() -> void: _on_shot_power_typed(_shot_power_field.text))
	_add_row(&"OPTIONS_SHOT_POWER", _beside(_shot_power_slider, _shot_power_field))

	_section(&"OPTIONS_SECTION_BINDINGS")
	_section_note(&"OPTIONS_BIND_HELP")
	add_child(_column_heads())
	_pending_bindings = PlayerPrefs.bindings.duplicate(true)
	_pending_pad_bindings = PlayerPrefs.pad_bindings.duplicate(true)
	_add_fixed_row(&"CONTROLS_AIM", &"OPTIONS_BIND_MOUSE", Fixed.RIGHT_STICK)
	for entry: Dictionary in _ACTIONS:
		_add_binding_row(entry)
	_add_fixed_row(&"CONTROLS_SCOREBOARD", &"CONTROLS_KEY_TAB", Fixed.BACK)
	_add_fixed_row(&"CONTROLS_MENU", &"CONTROLS_KEY_ESC", Fixed.START)
	_update_binding_btns()
	_update_pad_binding_btns()


func _column_heads() -> Control:
	var heads := HBoxContainer.new()
	heads.add_theme_constant_override("separation", OptionsRow.GAP_PX)
	var gap := Control.new()
	gap.custom_minimum_size.x = OptionsRow.LABEL_PX
	heads.add_child(gap)
	for key: StringName in [&"OPTIONS_BIND_KEYBOARD", &"OPTIONS_BIND_GAMEPAD"]:
		var head: Label = LobbyRosterRow.label(14, MenuStyle.TEXT_DIM, MenuStyle.name_font_spaced())
		head.text = tr(key)
		head.uppercase = true
		head.custom_minimum_size.x = _BIND_PX
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		heads.add_child(head)
	return _indented(heads)


func _add_binding_row(entry: Dictionary) -> void:
	var action: String = entry.action
	var pair := _binding_pair()
	_binding_btns[action] = _bind_button(_on_bind_btn_pressed.bind(action))
	pair.add_child(_binding_btns[action])
	if entry.has("pad"):
		pair.add_child(_fixed_pad_label(entry.pad))
	else:
		_pad_binding_btns[action] = _bind_button(_on_pad_bind_btn_pressed.bind(action))
		pair.add_child(_pad_binding_btns[action])
	var label: StringName = entry.label
	var row := OptionsRow.new(tr(label), tr(entry.get("note", label + _NOTE_SUFFIX)), pair)
	_rows.append(row)
	add_child(row)


# An action nothing can rebind, listed so the table is the whole scheme.
func _add_fixed_row(label: StringName, key: StringName, pad: Fixed) -> void:
	var pair := _binding_pair()
	pair.add_child(_fixed_label(tr(key)))
	pair.add_child(_fixed_pad_label(pad))
	_add_row(label, pair)


func _binding_pair() -> HBoxContainer:
	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", OptionsRow.GAP_PX)
	return pair


func _bind_button(on_pressed: Callable) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(_BIND_PX, _CONTROL_H)
	btn.add_theme_font_size_override("font_size", _CONTROL_FONT_PX)
	btn.pressed.connect(on_pressed)
	SoundManager.wire_button(btn)
	return btn


func _fixed_label(words: String) -> Label:
	var made: Label = LobbyRosterRow.label(_CONTROL_FONT_PX, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	made.text = words
	made.custom_minimum_size.x = _BIND_PX
	made.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return made


func _fixed_pad_label(pad: Fixed) -> Label:
	var made: Label = _fixed_label("")
	_fixed_labels[made] = pad
	return made


func _fixed_pad_words(pad: Fixed) -> String:
	match pad:
		Fixed.LEFT_STICK: return tr(&"OPTIONS_BIND_LEFT_STICK")
		Fixed.RIGHT_STICK: return tr(&"OPTIONS_BIND_RIGHT_STICK")
		Fixed.RIGHT_TRIGGER: return ControllerGlyphs.trigger_label(true)
		Fixed.LEFT_TRIGGER: return ControllerGlyphs.trigger_label(false)
		Fixed.START: return ControllerGlyphs.joy_label(JOY_BUTTON_START)
		_: return ControllerGlyphs.joy_label(JOY_BUTTON_BACK)


# Leaving the tab mid-rebind cancels the pending key-listen. The tab is
# shown/hidden via its scroll-wrapper
# ancestor, so its own `visible` stays true — test visibility in the tree.
func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree() \
			and (not _listening_action.is_empty() or not _listening_pad_action.is_empty()):
		_listening_action = ""
		_listening_pad_action = ""
		_update_binding_btns()
		_update_pad_binding_btns()

func _on_shot_power_typed(text: String) -> void:
	var value: float = clampf(text.to_float(), 0.25, 4.0)
	if _shot_power_slider != null:
		_shot_power_slider.value = value

func _on_bind_btn_pressed(action: String) -> void:
	_listening_action = action
	_listening_pad_action = ""  # only one listen at a time
	_update_binding_btns()
	_update_pad_binding_btns()

func _input(event: InputEvent) -> void:
	if not _listening_pad_action.is_empty():
		_handle_pad_listen(event)
		return
	if _listening_action.is_empty():
		return
	if event is InputEventKey:
		if not (event as InputEventKey).pressed:
			return
		if (event as InputEventKey).physical_keycode == KEY_ESCAPE:
			_listening_action = ""
			_update_binding_btns()
			get_viewport().set_input_as_handled()
			return
		_pending_bindings[_listening_action] = {
			"type": String(&"key"),
			"physical_keycode": int((event as InputEventKey).physical_keycode),
		}
		_listening_action = ""
		_update_binding_btns()
		_notify_changed()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		if not (event as InputEventMouseButton).pressed:
			return
		_pending_bindings[_listening_action] = {
			"type": String(&"mouse"),
			"button_index": int((event as InputEventMouseButton).button_index),
		}
		_listening_action = ""
		_update_binding_btns()
		_notify_changed()
		get_viewport().set_input_as_handled()

func _on_pad_bind_btn_pressed(action: String) -> void:
	_listening_pad_action = action
	_listening_action = ""  # only one listen at a time
	_update_binding_btns()
	_update_pad_binding_btns()

# While listening for a gamepad rebind: a face/shoulder/stick button binds; a
# reserved button (Start / Back) or keyboard ESC cancels. Handled at
# _input so the captured button doesn't also navigate / activate the menu.
func _handle_pad_listen(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed \
			and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
		_cancel_pad_listen()
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventJoypadButton):
		return
	var jb := event as InputEventJoypadButton
	if not jb.pressed:
		return
	if jb.button_index in _RESERVED_PAD_BUTTONS:
		_cancel_pad_listen()
		get_viewport().set_input_as_handled()
		return
	_pending_pad_bindings[_listening_pad_action] = int(jb.button_index)
	_listening_pad_action = ""
	_update_pad_binding_btns()
	_notify_changed()
	get_viewport().set_input_as_handled()

func _cancel_pad_listen() -> void:
	_listening_pad_action = ""
	_update_pad_binding_btns()

# The pending pad binding for an action, falling back to the scheme default so a
# lookup always resolves (mirrors PlayerPrefs.pad_button).
func _pad_binding_value(action: String) -> int:
	return int(_pending_pad_bindings.get(action, PlayerPrefs.PAD_DEFAULT_BUTTONS.get(action, -1)))

func _pad_binding_display(button: int) -> String:
	return ControllerGlyphs.joy_label(button) if button >= 0 else "—"

func _update_pad_binding_btns() -> void:
	for action: String in _pad_binding_btns:
		var button: int = _pad_binding_value(action)
		_show_binding(_pad_binding_btns[action], action == _listening_pad_action,
				_pad_binding_display(button), _pad_conflicts().has(button))
	for label: Label in _fixed_labels:
		label.text = _fixed_pad_words(_fixed_labels[label])

func _update_binding_btns() -> void:
	for action: String in _binding_btns:
		var binding: Dictionary = _pending_bindings.get(action, {})
		_show_binding(_binding_btns[action], action == _listening_action,
				_binding_display(binding), _conflicts().has(_binding_fingerprint(binding)))

func _show_binding(btn: Button, listening: bool, words: String, clashes: bool) -> void:
	btn.text = tr(&"OPTIONS_BIND_WAITING") if listening else words
	var ink: Color = MenuStyle.TEXT_BODY
	if listening:
		ink = MenuStyle.GOLD
	elif clashes:
		ink = MenuStyle.DANGER
	for state: StringName in [&"font_color", &"font_hover_color", &"font_focus_color"]:
		btn.add_theme_color_override(state, ink)

# The keys and mouse buttons more than one action is bound to.
func _conflicts() -> Array:
	var held: Array = []
	for action: String in _pending_bindings:
		held.append(_binding_fingerprint(_pending_bindings[action]))
	return _repeated(held).filter(func(held_by: String) -> bool: return not held_by.is_empty())

# The same for the pad — a separate namespace, since a key and a pad button can
# never collide.
func _pad_conflicts() -> Array:
	var held: Array = []
	for action: String in _pending_pad_bindings:
		held.append(int(_pending_pad_bindings[action]))
	return _repeated(held)

static func _repeated(held: Array) -> Array:
	return held.filter(func(one: Variant) -> bool: return held.count(one) > 1)

func _binding_fingerprint(b: Dictionary) -> String:
	if b.get("type") == &"key":
		return "k:%d" % b.physical_keycode
	elif b.get("type") == &"mouse":
		return "m:%d" % b.button_index
	return ""

func _binding_display(b: Dictionary) -> String:
	if b.is_empty():
		return "—"
	if b.get("type") == &"key":
		return OS.get_keycode_string(b.physical_keycode as Key)
	elif b.get("type") == &"mouse":
		match int(b.button_index):
			MOUSE_BUTTON_LEFT:       return tr(&"OPTIONS_BIND_LMB")
			MOUSE_BUTTON_RIGHT:      return tr(&"OPTIONS_BIND_RMB")
			MOUSE_BUTTON_MIDDLE:     return tr(&"OPTIONS_BIND_MMB")
			MOUSE_BUTTON_WHEEL_UP:   return tr(&"OPTIONS_BIND_WHEEL_UP")
			MOUSE_BUTTON_WHEEL_DOWN: return tr(&"OPTIONS_BIND_WHEEL_DOWN")
			_: return tr(&"OPTIONS_BIND_MOUSE_N") % b.button_index
	return "—"

func problem() -> String:
	if _conflicts().is_empty() and _pad_conflicts().is_empty():
		return ""
	return tr(&"OPTIONS_BIND_CONFLICT")

func read_controls() -> Dictionary:
	return {
		"shot_power_sensitivity": _shot_power_slider.value,
		"disable_gamepad": _disable_gamepad_check.button_pressed,
		"confine_mouse": _confine_mouse_check.button_pressed,
		"bindings": _pending_bindings.duplicate(true),
		"pad_bindings": _pending_pad_bindings.duplicate(true),
	}

func apply_values(v: Dictionary) -> void:
	_shot_power_slider.value = v.shot_power_sensitivity
	_disable_gamepad_check.set_pressed_no_signal(v.disable_gamepad)
	_confine_mouse_check.set_pressed_no_signal(v.confine_mouse)
	_listening_action = ""
	_listening_pad_action = ""
	_pending_bindings = (v.get("bindings", {}) as Dictionary).duplicate(true)
	_pending_pad_bindings = (v.get("pad_bindings", {}) as Dictionary).duplicate(true)
	_update_binding_btns()
	_update_pad_binding_btns()
