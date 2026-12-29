class_name QuestionCard
extends Control

# A question over the screen: big lettering on a plate edged in the player's club
# color, a line under it, and its answers. Its owner decides what they do.

const _WIDTH: float = 620.0
const _EDGE_PX: int = 10
const _BUTTON := Vector2(190.0, 52.0)

var _question: Label = null
var _note: Label = null
var _answers: HBoxContainer = null


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = MenuStyle.controller_focus_theme()
	var scrim := ColorRect.new()
	scrim.color = MenuStyle.SCRIM
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(scrim)

	var plate := PanelContainer.new()
	var style: StyleBoxFlat = MenuStyle.broadcast_panel(40, 32)
	style.border_width_left = _EDGE_PX
	var club: Dictionary = TeamColorRegistry.get_ui_colors(PlayerDraft.from_prefs().color_slot, 0)
	style.border_color = TeamColorRegistry.readable_on(club["base"], MenuStyle.BROADCAST_BG)
	plate.add_theme_stylebox_override(&"panel", style)
	plate.set_anchors_preset(Control.PRESET_CENTER)
	plate.grow_horizontal = Control.GROW_DIRECTION_BOTH
	plate.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(plate)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = _WIDTH
	column.add_theme_constant_override(&"separation", 10)
	plate.add_child(column)

	_question = LobbyRosterRow.label(38, MenuStyle.TEXT_TITLE, MenuStyle.display_font_spaced())
	_question.uppercase = true
	_question.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_question)
	_note = LobbyRosterRow.label(18, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_note)
	var gap := Control.new()
	gap.custom_minimum_size.y = 8.0
	column.add_child(gap)
	_answers = HBoxContainer.new()
	_answers.add_theme_constant_override(&"separation", 14)
	column.add_child(_answers)


func ask(question: String, note: String = "") -> void:
	_question.text = question
	set_note(note)


func set_note(note: String) -> void:
	_note.text = note
	_note.visible = not note.is_empty()


# The first one added is the answer that goes ahead, and is set as such.
func add_answer(pressed: Callable) -> Button:
	var btn: Button = MenuStyle.popup_button("")
	btn.custom_minimum_size = _BUTTON
	btn.add_theme_font_override(&"font", MenuStyle.name_font_spaced())
	btn.add_theme_font_size_override(&"font_size", 18)
	if _answers.get_child_count() == 0:
		btn.theme_type_variation = &"ButtonPrimary"
	btn.pressed.connect(pressed)
	_answers.add_child(btn)
	return btn
