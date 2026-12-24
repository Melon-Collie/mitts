class_name LobbyNameTag
extends PanelContainer

# A player's number and name on a small broadcast plate under his club's stripe,
# hung over him on the lobby's ice.

const _BG_ALPHA: float = 0.92
const _TEXT_SIZE: int = 26
const _STRIPE_PX: int = 5

var _plate: StyleBoxFlat = null
var _number: Label = null
var _name: Label = null


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plate = StyleBoxFlat.new()
	_plate.bg_color = Color(MenuStyle.BROADCAST_BG, _BG_ALPHA)
	_plate.border_width_bottom = _STRIPE_PX
	_plate.set_corner_radius_all(3)
	_plate.content_margin_left = 14
	_plate.content_margin_right = 14
	_plate.content_margin_top = 4
	_plate.content_margin_bottom = 4 + _STRIPE_PX
	add_theme_stylebox_override(&"panel", _plate)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	_number = LobbyRosterRow.label(_TEXT_SIZE, MenuStyle.BROADCAST_CREAM, MenuStyle.DISPLAY_FONT)
	row.add_child(_number)
	_name = LobbyRosterRow.label(_TEXT_SIZE, MenuStyle.BROADCAST_CREAM,
			MenuStyle.display_font_spaced())
	_name.uppercase = true
	row.add_child(_name)


func show_player(look: PlayerLook, club: int) -> void:
	_number.text = str(look.jersey_number)
	_name.text = look.player_name
	_plate.border_color = TeamColorRegistry.get_score_stripe_pair(club, club)["home"]
