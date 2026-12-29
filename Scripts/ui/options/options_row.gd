class_name OptionsRow
extends PanelContainer

# One setting's line: its name, its control, and what it costs where that is
# known. It lights when the mouse or the pad reaches it, and carries the words
# OptionsInfoPanel explains it with.

signal reached(row: OptionsRow)

# PROCESSOR is a setting that costs the CPU rather than the graphics card.
enum Impact { UNRATED, NONE, LOW, MEDIUM, HIGH, PROCESSOR }

const LABEL_PX: float = 350.0
const GAP_PX: int = 14
const PAD_PX: int = 18

const _HEIGHT_PX: float = 50.0
const _MARK_PX: int = 5
const _LABEL_FONT_PX: int = 19
const _RATING_FONT_PX: int = 15
const _IMPACT_KEYS: Dictionary[Impact, StringName] = {
	Impact.NONE: &"OPTIONS_IMPACT_NONE", Impact.LOW: &"OPTIONS_IMPACT_LOW",
	Impact.MEDIUM: &"OPTIONS_IMPACT_MEDIUM", Impact.HIGH: &"OPTIONS_IMPACT_HIGH",
	Impact.PROCESSOR: &"OPTIONS_IMPACT_PROCESSOR",
}
const _IMPACT_COLORS: Dictionary[Impact, Color] = {
	Impact.NONE: MenuStyle.TEXT_DIM, Impact.LOW: MenuStyle.TEAL,
	Impact.MEDIUM: MenuStyle.GOLD, Impact.HIGH: MenuStyle.DANGER,
	Impact.PROCESSOR: MenuStyle.TEXT_BODY,
}

var title: String = ""
var note: String = ""
var impact: Impact = Impact.UNRATED
var control: Control = null

var _label: Label = null
var _rest := StyleBoxFlat.new()
var _lit := StyleBoxFlat.new()


func _init(p_title: String, p_note: String, p_control: Control,
		p_impact: Impact = Impact.UNRATED, label_px: float = LABEL_PX) -> void:
	title = p_title
	note = p_note
	control = p_control
	impact = p_impact
	custom_minimum_size.y = _HEIGHT_PX
	mouse_filter = Control.MOUSE_FILTER_PASS
	_rest.bg_color = Color.TRANSPARENT
	_lit.bg_color = MenuStyle.SURFACE_ELEV
	_lit.border_width_left = _MARK_PX
	for style: StyleBoxFlat in [_rest, _lit]:
		style.content_margin_left = PAD_PX
		style.content_margin_right = PAD_PX
		style.content_margin_top = 4
		style.content_margin_bottom = 4
	add_theme_stylebox_override(&"panel", _rest)

	var line := HBoxContainer.new()
	line.add_theme_constant_override(&"separation", GAP_PX)
	line.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(line)
	_label = LobbyRosterRow.label(_LABEL_FONT_PX, MenuStyle.TEXT_BODY, MenuStyle.NAME_FONT)
	_label.text = title
	_label.custom_minimum_size.x = label_px
	line.add_child(_label)
	line.add_child(control)
	if impact != Impact.UNRATED:
		line.add_child(_rating())
	_watch(self)


func impact_text() -> String:
	return tr(_IMPACT_KEYS[impact]).to_upper()


func impact_color() -> Color:
	return _IMPACT_COLORS[impact]


func set_lit(lit: bool, mark: Color) -> void:
	_lit.border_color = mark
	add_theme_stylebox_override(&"panel", _lit if lit else _rest)


# For a setting another one has switched off.
func set_dimmed(dimmed: bool) -> void:
	_label.add_theme_color_override(&"font_color",
			MenuStyle.TEXT_MUTED if dimmed else MenuStyle.TEXT_BODY)


# At the right edge whether or not the control fills the line.
func _rating() -> Label:
	var made: Label = LobbyRosterRow.label(_RATING_FONT_PX, impact_color(),
			MenuStyle.name_font_spaced())
	made.text = impact_text()
	made.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	made.size_flags_horizontal = Control.SIZE_EXPAND | Control.SIZE_SHRINK_END
	return made


# A control that stops the mouse keeps it from the row, so each one reports for
# itself.
func _watch(node: Control) -> void:
	if node.mouse_filter != Control.MOUSE_FILTER_IGNORE:
		node.mouse_entered.connect(reached.emit.bind(self))
	node.focus_entered.connect(reached.emit.bind(self))
	for child: Node in node.get_children():
		if child is Control:
			_watch(child as Control)
