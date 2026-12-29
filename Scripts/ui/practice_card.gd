class_name PracticeCard
extends PanelContainer

# The card at the top right of a tutorial or a drill: its name on a band in the
# player's club colors, a PracticeMarks row, a body to fill, and its actions.
# The actions never take focus: a clicked one would keep it, and Space, the
# brake, would press it again.

const _WIDTH: float = 440.0
const _EDGE_PX: float = 12.0
const _BAND_PX: float = 72.0
const _STRIPE_PX: float = 4.0
const _CREST_PX: float = 150.0
const _CREST_STRENGTH: float = 0.4
const _SIDE_PX: int = 22

var marks: PracticeMarks = null
var body: VBoxContainer = null

var _actions: HBoxContainer = null


func _init(title: String, note: String = "") -> void:
	theme = MenuStyle.ui_theme()
	add_theme_stylebox_override(&"panel", MenuStyle.broadcast_panel(0, 0))
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	offset_right = -_EDGE_PX
	offset_left = -_EDGE_PX
	offset_top = _EDGE_PX
	custom_minimum_size.x = _WIDTH
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 0)
	add_child(column)
	column.add_child(_build_band(title, note))
	var margin := MarginContainer.new()
	for side: StringName in [&"margin_left", &"margin_right"]:
		margin.add_theme_constant_override(side, _SIDE_PX)
	margin.add_theme_constant_override(&"margin_top", 16)
	margin.add_theme_constant_override(&"margin_bottom", 14)
	column.add_child(margin)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 12)
	margin.add_child(rows)
	marks = PracticeMarks.new()
	rows.add_child(marks)
	body = VBoxContainer.new()
	body.add_theme_constant_override(&"separation", 8)
	rows.add_child(body)
	_actions = HBoxContainer.new()
	_actions.add_theme_constant_override(&"separation", 22)
	_actions.visible = false
	rows.add_child(_actions)


func add_action(text: String, handler: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	for state: StringName in [&"normal", &"hover", &"pressed"]:
		btn.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	btn.add_theme_font_override(&"font", MenuStyle.name_font_spaced())
	btn.add_theme_font_size_override(&"font_size", 17)
	btn.add_theme_color_override(&"font_color", MenuStyle.TEXT_DIM)
	btn.add_theme_color_override(&"font_hover_color", MenuStyle.TEAL_HOVER)
	btn.pressed.connect(handler)
	SoundManager.wire_button(btn)
	_actions.add_child(btn)
	_actions.visible = true
	return btn


# Wrapping text that reads the key_name lettering.
static func prose(font_px: int, color: Color) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override(&"normal_font", MenuStyle.UI_FONT)
	label.add_theme_font_override(&"bold_font", MenuStyle.NAME_FONT)
	for font: StringName in [&"normal_font_size", &"bold_font_size"]:
		label.add_theme_font_size_override(font, font_px)
	label.add_theme_color_override(&"default_color", color)
	return label


# A key or button's name, set off from the prose round it.
static func key_name(text: String) -> String:
	return &"[b][color=#%s]%s[/color][/b]" % [MenuStyle.TEAL.to_html(false),
			text.replace("[", &"[lb]")]


static func _build_band(title: String, note: String) -> ClubBanner:
	var band := ClubBanner.new(_CREST_PX, _STRIPE_PX, _CREST_STRENGTH)
	band.custom_minimum_size.y = _BAND_PX
	band.set_club(PlayerDraft.from_prefs().color_slot)
	var lettering: VBoxContainer = LobbyRosterRow.column()
	lettering.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lettering.offset_left = _SIDE_PX
	lettering.offset_bottom = -_STRIPE_PX
	band.add_child(lettering)
	var name_label: Label = LobbyRosterRow.label(32, band.ink(), MenuStyle.display_font_spaced())
	name_label.text = title
	name_label.uppercase = true
	lettering.add_child(name_label)
	if not note.is_empty():
		var note_label: Label = LobbyRosterRow.label(14, band.ink(), MenuStyle.NAME_FONT)
		note_label.text = note
		lettering.add_child(note_label)
	return band
