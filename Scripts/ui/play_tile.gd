class_name PlayTile
extends Button

# One of the Play popup's big choices: a title over a line about it, on whatever
# ground it is given. Framed while the pointer is on it.

const _HEIGHT: float = 216.0
const _FRAME_PX: int = 3
const _LEFT_PX: float = 24.0
# Clears the art at the right end of the ground.
const _RIGHT_PX: float = 150.0

var _holder: Control = null
var _title: Label = null
var _line: Label = null


func _init(title: String) -> void:
	custom_minimum_size.y = _HEIGHT
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	add_theme_stylebox_override(&"normal", _frame(Color.TRANSPARENT))
	var lit: StyleBoxFlat = _frame(MenuStyle.BROADCAST_CREAM)
	for state: StringName in [&"hover", &"pressed", &"hover_pressed"]:
		add_theme_stylebox_override(state, lit)
	MenuStyle.apply_focus_ring(self)
	SoundManager.wire_button(self)

	_holder = Control.new()
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_holder.clip_contents = true
	_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT,
			Control.PRESET_MODE_MINSIZE, _FRAME_PX)
	add_child(_holder)
	var lettering: VBoxContainer = LobbyRosterRow.column()
	lettering.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lettering.offset_left = _LEFT_PX
	lettering.offset_right = -_RIGHT_PX
	add_child(lettering)
	_title = LobbyRosterRow.label(46, Color.WHITE, MenuStyle.display_font_spaced())
	_title.uppercase = true
	_title.text = title
	lettering.add_child(_title)
	_line = LobbyRosterRow.label(17, Color.WHITE, MenuStyle.NAME_FONT)
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lettering.add_child(_line)


func set_line(line: String) -> void:
	_line.text = line


# What the lettering stands on, and the color it is set in there.
func set_ground(ground: Control, ink: Color) -> void:
	for old: Node in _holder.get_children():
		_holder.remove_child(old)
		old.queue_free()
	ground.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_holder.add_child(ground)
	_title.add_theme_color_override(&"font_color", ink)
	_line.add_theme_color_override(&"font_color", ink)


static func _frame(color: Color) -> StyleBoxFlat:
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color.TRANSPARENT
	frame.set_border_width_all(_FRAME_PX)
	frame.border_color = color
	return frame
