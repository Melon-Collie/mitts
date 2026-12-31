class_name MenuPlate
extends SideMenuItem

# A choice in a menu popup: a big mark (a part number, or nothing), its name over
# a line about it, and a few words at the right. Lit, a bar in the player's club
# colors sweeps in behind it, as on a SideMenuRow.

const _HEIGHT: float = 80.0
const _LOW_HEIGHT: float = 58.0
const _LEFT_PX: float = 24.0
const _RIGHT_PX: float = 22.0
const _STEP_PX: float = 10.0
const _STRIPE_PX: float = 8.0
const _MARK_PX: float = 44.0
# Wide enough that the names line up whatever letters the marks are.
const _MARK_LETTER_PX: float = 25.0

var _bar: ColorRect = null
var _row: HBoxContainer = null
var _name: Label = null
var _line: Label = null
var _note: Label = null
# Everything set quieter than the name.
var _quiet: Array[Label] = []
var _lit_text: Color = MenuStyle.TEXT_BODY


func _init(mark: String, title: String, line: String = "", note: String = "") -> void:
	super()
	custom_minimum_size.y = _LOW_HEIGHT if line.is_empty() else _HEIGHT
	var rest := StyleBoxFlat.new()
	rest.bg_color = MenuStyle.SURFACE_ELEV
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]:
		add_theme_stylebox_override(state, rest)
	_build_bar()

	_row = HBoxContainer.new()
	_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_row.offset_left = _LEFT_PX
	_row.offset_right = -_RIGHT_PX
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_theme_constant_override(&"separation", 12)
	add_child(_row)
	if not mark.is_empty():
		var mark_label: Label = _quiet_label(44, MenuStyle.DISPLAY_FONT, mark)
		mark_label.custom_minimum_size.x = maxf(_MARK_PX, _MARK_LETTER_PX * mark.length())
		_row.add_child(mark_label)
	var lettering: VBoxContainer = LobbyRosterRow.column()
	lettering.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row.add_child(lettering)
	_name = LobbyRosterRow.label(26, MenuStyle.TEXT_BODY, MenuStyle.display_font_spaced())
	_name.text = title
	_name.uppercase = true
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lettering.add_child(_name)
	if not line.is_empty():
		_line = _quiet_label(15, MenuStyle.UI_FONT, line)
		lettering.add_child(_line)
	if not note.is_empty():
		set_note(note)


# Only a plate made with a line has room for one.
func set_line(line: String) -> void:
	_line.text = line


func set_note(note: String) -> void:
	if _note == null:
		_note = _quiet_label(15, MenuStyle.NAME_FONT, "")
		_row.add_child(_note)
	_note.text = note


# A club's crest at the right end.
func add_crest(club: int, side_px: float) -> void:
	var crest := ClubCrest.new(side_px, club)
	crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_row.add_child(crest)


func _build_bar() -> void:
	var colors: Dictionary = TeamColorRegistry.get_ui_colors(PlayerDraft.from_prefs().color_slot, 0)
	_lit_text = colors["text"]
	_bar = ColorRect.new()
	_bar.color = colors["base"]
	_bar.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	_bar.clip_contents = true
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bar)
	var stripe := ColorRect.new()
	stripe.color = colors["stripe"]
	stripe.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	stripe.offset_right = _STRIPE_PX
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.add_child(stripe)


func _quiet_label(font_px: int, font: Font, text_in: String) -> Label:
	var label: Label = LobbyRosterRow.label(font_px, MenuStyle.TEXT_DIM, font)
	label.text = text_in
	_quiet.append(label)
	return label


func _tween_light(tween: Tween, lit: bool) -> void:
	_name.add_theme_color_override(&"font_color", _lit_text if lit else MenuStyle.TEXT_BODY)
	for label: Label in _quiet:
		label.add_theme_color_override(&"font_color", _lit_text if lit else MenuStyle.TEXT_DIM)
	tween.tween_property(_bar, "anchor_right", 1.0 if lit else 0.0, _LIGHT_S)
	tween.tween_property(_row, "offset_left", _LEFT_PX + (_STEP_PX if lit else 0.0), _LIGHT_S)
