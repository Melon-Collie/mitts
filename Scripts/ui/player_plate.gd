class_name PlayerPlate
extends PanelContainer

# A broadcast lower third for one player: their club's stripe and crest, the
# number and name, and the title they wear under it.

const _HEIGHT: float = 84.0
const _STRIPE_PX: float = 8.0
const _BADGE_PX: float = 74.0
const _CREST_PX: float = 104.0
const _NUMBER_SIZE: int = 46
const _NAME_SIZE: int = 34
const _TITLE_SIZE: int = 15
const _BG_ALPHA: float = 0.92


func _init(look: PlayerLook, club: int) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size.y = _HEIGHT
	var style := StyleBoxFlat.new()
	style.bg_color = Color(MenuStyle.BROADCAST_BG, _BG_ALPHA)
	style.set_corner_radius_all(4)
	add_theme_stylebox_override(&"panel", style)

	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 0)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)

	var stripe := ColorRect.new()
	stripe.color = TeamColorRegistry.get_score_stripe_pair(club, club)["home"]
	stripe.custom_minimum_size.x = _STRIPE_PX
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(stripe)
	var badge := TeamBadge.new(_BADGE_PX, _CREST_PX, 1, 0.0)
	badge.set_team(club, "")
	row.add_child(badge)

	var number := _label(str(look.jersey_number), _NUMBER_SIZE, MenuStyle.BROADCAST_CREAM)
	number.add_theme_font_override(&"font", MenuStyle.DISPLAY_FONT)
	row.add_child(_padded(number, 18, 0))

	var lettering := VBoxContainer.new()
	lettering.alignment = BoxContainer.ALIGNMENT_CENTER
	lettering.add_theme_constant_override(&"separation", -2)
	lettering.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_label := _label(look.player_name.to_upper(), _NAME_SIZE, MenuStyle.BROADCAST_CREAM)
	name_label.add_theme_font_override(&"font", MenuStyle.display_font_spaced())
	lettering.add_child(name_label)
	if Titles.is_known(look.title_id):
		var title := _label(TrophyCopy.title_name(look.title_id).to_upper(), _TITLE_SIZE,
				MenuStyle.BROADCAST_DIM)
		title.add_theme_font_override(&"font", MenuStyle.name_font_spaced())
		lettering.add_child(title)
	row.add_child(_padded(lettering, 16, 30))


func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_color", color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _padded(content: Control, left: int, right: int) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override(&"margin_left", left)
	margin.add_theme_constant_override(&"margin_right", right)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(content)
	return margin
