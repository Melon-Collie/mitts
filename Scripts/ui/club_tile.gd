class_name ClubTile
extends Button

# One club to pick, on its own colors: a tall tile has the crest over the name, a
# low one the name with the crest running off the edge. The chosen one is framed and at full strength, the rest a little dark
# until they are pointed at.

const _FRAME_PX: int = 4
const _GAP_PX: int = 2
const _INSET_PX: float = _FRAME_PX + _GAP_PX
const _TALL_FROM_PX: float = 120.0
const _TALL_CREST_PX: float = 104.0
const _TALL_FONT_PX: int = 28
const _LOW_FONT_PX: int = 19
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
	var banner := ClubBanner.new(tile_size.y, _STRIPE_PX, 1.0)
	banner.set_club(club)
	banner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT,
			Control.PRESET_MODE_MINSIZE, int(_INSET_PX))
	add_child(banner)
	var lettering: Label = LobbyRosterRow.label(_TALL_FONT_PX if tall else _LOW_FONT_PX,
			banner.ink(), MenuStyle.display_font_spaced())
	lettering.text = TournamentCopy.club_name(club)
	lettering.uppercase = true
	if tall:
		banner.crest.hide()
		banner.add_child(_stacked(club, lettering))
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


func _stacked(club: int, lettering: Label) -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var crest := ClubCrest.new(_TALL_CREST_PX, club)
	crest.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stack.add_child(crest)
	lettering.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(lettering)
	return stack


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
