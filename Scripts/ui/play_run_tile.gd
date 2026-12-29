class_name PlayRunTile
extends VBoxContainer

# The Play popup's choice for something played over many games, a tournament or a
# season: continues the one under way, in its club's colors, with a smaller way
# to start over below, or sets one up when none is.

signal continue_pressed
signal new_pressed

const _BAND_CREST_PX: float = 240.0
const _BAND_STRIPE_PX: float = 6.0

var tile: PlayTile = null

var _new_btn: Button = null
var _under_way: bool = false


func _init(title: String, new_text: String) -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override(&"separation", 8)
	tile = PlayTile.new(title)
	tile.pressed.connect(func() -> void:
		if _under_way:
			continue_pressed.emit()
		else:
			new_pressed.emit())
	add_child(tile)
	_new_btn = PlayPopup.small_button(new_text)
	_new_btn.pressed.connect(new_pressed.emit)
	add_child(_new_btn)


func show_under_way(line: String, club: int) -> void:
	_under_way = true
	_new_btn.visible = true
	tile.set_line(tr(&"TOURNAMENT_CONTINUE") % line)
	var band := ClubBanner.new(_BAND_CREST_PX, _BAND_STRIPE_PX, 1.0)
	band.set_club(club)
	tile.set_ground(band, band.ink())


# `emblem` stands at the right of the plain ground, `side_px` square.
func show_idle(line: String, emblem: Control, side_px: float, in_px: float) -> void:
	_under_way = false
	_new_btn.visible = false
	tile.set_line(line)
	var ground := ColorRect.new()
	ground.color = MenuStyle.SURFACE_ELEV
	ground.mouse_filter = Control.MOUSE_FILTER_IGNORE
	emblem.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	emblem.offset_left = -in_px - side_px
	emblem.offset_right = -in_px
	emblem.offset_top = -side_px * 0.5
	emblem.offset_bottom = side_px * 0.5
	ground.add_child(emblem)
	tile.set_ground(ground, MenuStyle.TEXT_TITLE)
