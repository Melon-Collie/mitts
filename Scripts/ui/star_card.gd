class_name StarCard
extends Control

# One of the game's stars, on his club's colors: his rank on a tab, then his
# name, his night and the title he wears. The first star's is framed in gold.

const HEIGHT: float = 136.0

const _STRIPE_PX: float = 6.0
const _CREST_PX: float = 170.0
const _LEFT_PX: float = 18.0
# Clears the crest at the right end.
const _RIGHT_PX: float = 104.0
const _FRAME_PX: int = 4

var _ground: ClubBanner = null
var _name: Label = null
var _line: Label = null
var _title: Label = null
var _name_px: int = 0


func _init(width: float, rank_text: String, first: bool) -> void:
	custom_minimum_size = Vector2(width, HEIGHT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name_px = 38 if first else 30
	_ground = ClubBanner.new(_CREST_PX, _STRIPE_PX, 1.0)
	_ground.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_ground)

	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = _LEFT_PX
	column.offset_right = -_RIGHT_PX
	column.offset_bottom = -_STRIPE_PX - 6.0
	column.alignment = BoxContainer.ALIGNMENT_END
	column.add_theme_constant_override(&"separation", -3)
	add_child(column)
	_name = LobbyRosterRow.label(_name_px, Color.WHITE, MenuStyle.DISPLAY_FONT)
	_name.uppercase = true
	_name.clip_text = true
	column.add_child(_name)
	_line = LobbyRosterRow.label(18, Color.WHITE, MenuStyle.NAME_FONT)
	column.add_child(_line)
	_title = LobbyRosterRow.label(14, Color.WHITE, MenuStyle.name_font_spaced())
	_title.uppercase = true
	_title.clip_text = true
	column.add_child(_title)

	var tab := PanelContainer.new()
	tab.add_theme_stylebox_override(&"panel", MenuStyle.broadcast_panel(14, 3))
	add_child(tab)
	var rank: Label = LobbyRosterRow.label(16, MenuStyle.GOLD if first else MenuStyle.TEXT_BODY,
			MenuStyle.display_font_spaced())
	rank.text = rank_text
	tab.add_child(rank)
	if first:
		add_child(_gold_frame())


func show_star(player_name: String, line: String, title: String, club: int) -> void:
	_ground.set_club(maxi(club, 0))
	for label: Label in [_name, _line, _title]:
		label.add_theme_color_override(&"font_color", _ground.ink())
	_name.text = player_name
	_name.size.x = custom_minimum_size.x - _LEFT_PX - _RIGHT_PX
	MenuStyle.fit_label_to_width(_name, _name_px)
	_line.text = line
	_title.text = title
	_title.visible = not title.is_empty()


static func _gold_frame() -> Panel:
	var style := StyleBoxFlat.new()
	style.bg_color = Color.TRANSPARENT
	style.border_color = MenuStyle.GOLD
	style.set_border_width_all(_FRAME_PX)
	var frame := Panel.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override(&"panel", style)
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return frame
