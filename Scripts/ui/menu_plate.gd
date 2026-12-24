class_name MenuPlate
extends Button

# A choice in a menu popup, set like a line of a broadcast graphic: a big mark
# (a part number, or nothing), its name, and a few words at the right.

const _HEIGHT: float = 58.0
const _MARK_PX: float = 46.0


func _init(mark: String, title: String, note: String = "") -> void:
	custom_minimum_size.y = _HEIGHT
	var rest := StyleBoxFlat.new()
	rest.bg_color = MenuStyle.SURFACE_ELEV
	rest.set_corner_radius_all(4)
	var hover: StyleBoxFlat = rest.duplicate() as StyleBoxFlat
	hover.bg_color = MenuStyle.SURFACE_ELEV.lightened(0.09)
	hover.border_color = MenuStyle.TEAL
	hover.border_width_left = 4
	add_theme_stylebox_override(&"normal", rest)
	for state: StringName in [&"hover", &"pressed", &"hover_pressed"]:
		add_theme_stylebox_override(state, hover)
	MenuStyle.apply_focus_ring(self)
	SoundManager.wire_button(self)

	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 18.0
	row.offset_right = -18.0
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	if not mark.is_empty():
		var mark_label: Label = LobbyRosterRow.label(34, MenuStyle.TEXT_DIM, MenuStyle.DISPLAY_FONT)
		mark_label.text = mark
		mark_label.custom_minimum_size.x = _MARK_PX
		row.add_child(mark_label)
	var name_label: Label = LobbyRosterRow.label(21, MenuStyle.TEXT_BODY, MenuStyle.NAME_FONT)
	name_label.text = title
	name_label.clip_text = true
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var note_label: Label = LobbyRosterRow.label(14, MenuStyle.TEXT_DIM, MenuStyle.NAME_FONT)
	note_label.text = note
	row.add_child(note_label)
