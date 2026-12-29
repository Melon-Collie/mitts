class_name OptionsInfoPanel
extends PanelContainer

# What the lit setting does, in words, and what it costs.

const _MIN_HEIGHT_PX: float = 300.0

var _title: Label = null
var _note: Label = null
var _cost: HBoxContainer = null
var _cost_value: Label = null


func _init() -> void:
	custom_minimum_size.y = _MIN_HEIGHT_PX
	add_theme_stylebox_override(&"panel", MenuStyle.broadcast_panel(28, 22))
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 10)
	add_child(column)
	_title = LobbyRosterRow.label(34, MenuStyle.BROADCAST_CREAM, MenuStyle.display_font_spaced())
	_title.uppercase = true
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_title)
	_note = LobbyRosterRow.label(18, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_note.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_note)
	_cost = HBoxContainer.new()
	column.add_child(_cost)
	var caption: Label = LobbyRosterRow.label(15, MenuStyle.TEXT_DIM, MenuStyle.name_font_spaced())
	caption.text = tr(&"OPTIONS_COST")
	caption.uppercase = true
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cost.add_child(caption)
	_cost_value = LobbyRosterRow.label(30, Color.WHITE, MenuStyle.display_font_spaced())
	_cost.add_child(_cost_value)


func show_row(row: OptionsRow) -> void:
	_title.text = row.title
	_note.text = row.note
	_cost.visible = row.impact != OptionsRow.Impact.UNRATED
	if _cost.visible:
		_cost_value.text = row.impact_text()
		_cost_value.add_theme_color_override(&"font_color", row.impact_color())
