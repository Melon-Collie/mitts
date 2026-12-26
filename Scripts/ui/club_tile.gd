class_name ClubTile
extends Button

# One club to pick, on its own colors: a tall tile has the whole sleeve over the name,
# a low one the name with the forearm at the edge. The chosen one is framed and at full strength, the rest a little dark
# until they are pointed at.

const _FRAME_PX: int = 4
const _GAP_PX: int = 2
const _INSET_PX: float = _FRAME_PX + _GAP_PX
const _TALL_FROM_PX: float = 120.0
const _TALL_NAME_PX: float = 50.0
const _TALL_FONT_PX: int = 28
const _LOW_FONT_PX: int = 19
const _LOW_SLEEVE_PX: float = 104.0
const _LOW_LEFT_PX: float = 10.0
const _STRIPE_PX: float = 4.0
const _SHADE_ALPHA: float = 0.3
const _LIGHT_S: float = 0.12

var _frame := StyleBoxFlat.new()
var _shade: ColorRect = null
var _chosen: bool = false
var _light: Tween = null


func _init(club: int, tile_size: Vector2) -> void:
	custom_minimum_size = tile_size
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_frame.bg_color = Color.TRANSPARENT
	_frame.set_border_width_all(_FRAME_PX)
	_frame.border_color = Color.TRANSPARENT
	for state: StringName in [&"normal", &"hover", &"pressed"]:
		add_theme_stylebox_override(state, _frame)
	MenuStyle.apply_focus_ring(self)
	SoundManager.wire_button(self)

	var tall: bool = tile_size.y >= _TALL_FROM_PX
	var stripes := SleeveStripes.new(tile_size.x - _INSET_PX * 2.0 if tall else _LOW_SLEEVE_PX, tall)
	var banner := SleeveBanner.new(stripes, _STRIPE_PX)
	banner.set_club(club)
	banner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT,
			Control.PRESET_MODE_MINSIZE, int(_INSET_PX))
	add_child(banner)
	var lettering: Label = LobbyRosterRow.label(_TALL_FONT_PX if tall else _LOW_FONT_PX,
			banner.ink(), MenuStyle.display_font_spaced())
	lettering.text = TournamentCopy.club_name(club)
	lettering.uppercase = true
	if tall:
		stripes.offset_bottom = -_TALL_NAME_PX
		lettering.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		lettering.offset_top = -_TALL_NAME_PX
		lettering.offset_bottom = -_STRIPE_PX
		lettering.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		lettering.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		lettering.offset_left = _LOW_LEFT_PX
	banner.add_child(lettering)
	_shade = ColorRect.new()
	_shade.color = Color(MenuStyle.BROADCAST_BG, _SHADE_ALPHA)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_child(_shade)

	mouse_entered.connect(_shade_to.bind(0.0))
	focus_entered.connect(_shade_to.bind(0.0))
	mouse_exited.connect(_rest)
	focus_exited.connect(_rest)


func set_chosen(chosen: bool) -> void:
	_chosen = chosen
	_frame.border_color = MenuStyle.BROADCAST_CREAM if chosen else Color.TRANSPARENT
	_rest()


func _rest() -> void:
	_shade_to(0.0 if _chosen else 1.0)


func _shade_to(strength: float) -> void:
	if _light != null:
		_light.kill()
	if not is_inside_tree():
		_shade.modulate.a = strength
		return
	_light = create_tween()
	_light.tween_property(_shade, "modulate:a", strength, _LIGHT_S)
