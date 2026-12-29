class_name AnalyticsSide
extends Control

# One end of the shot map: the club shooting at it, in its colors, over its
# goals. A game that never recorded its clubs gets the side's name on its ink.

const WIDTH: float = 168.0

const _CREST_PX: float = 116.0
const _STRIPE_PX: float = 6.0

var _side_name: StringName = &""
var _ground: ColorRect = null
var _stripe: ColorRect = null
var _crest: ClubCrest = null
var _name: Label = null
var _goals: Label = null


# `side_name` is the locale key a side without a club goes by.
func _init(side_name: StringName) -> void:
	_side_name = side_name
	custom_minimum_size.x = WIDTH
	_ground = ColorRect.new()
	_ground.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_ground)
	_stripe = ColorRect.new()
	_stripe.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_stripe.offset_top = -_STRIPE_PX
	add_child(_stripe)
	var column: VBoxContainer = LobbyRosterRow.column()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(column)
	_crest = ClubCrest.new(_CREST_PX)
	_crest.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(_crest)
	_name = LobbyRosterRow.label(32, Color.WHITE, MenuStyle.display_font_spaced())
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_name)
	_goals = LobbyRosterRow.label(96, Color.WHITE, MenuStyle.DISPLAY_FONT)
	_goals.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_goals)


func show_side(club: int, goals: int, ink: Color) -> void:
	var known: bool = club >= 0
	var lettering: Color = ink
	_ground.color = MenuStyle.SURFACE_ELEV
	_stripe.color = ink
	if known:
		var colors: Dictionary = TeamColorRegistry.get_ui_colors(club, 0)
		_ground.color = colors["base"]
		_stripe.color = colors["stripe"]
		lettering = colors["text"]
	_crest.visible = known
	_crest.set_club(club)
	_name.text = TeamColorRegistry.get_preset_abbr(club) if known else tr(_side_name)
	_goals.text = str(goals)
	for label: Label in [_name, _goals]:
		label.add_theme_color_override(&"font_color", lettering)
