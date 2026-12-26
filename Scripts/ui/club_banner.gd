class_name ClubBanner
extends Control

# A band in a club's colors: its crest running off the right edge and its stripe
# along the bottom. What is lettered on it goes in ink(), the club's own.

const _CREST_OFF_EDGE: float = 0.3

var crest: ClubCrest = null
var stripe: ColorRect = null

var _fill: ColorRect = null
var _ink: Color = Color.WHITE


func _init(crest_px: float, stripe_px: float, crest_strength: float) -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fill = ColorRect.new()
	_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fill)

	crest = ClubCrest.new(crest_px)
	crest.anchor_left = 1.0
	crest.anchor_right = 1.0
	crest.anchor_top = 0.5
	crest.anchor_bottom = 0.5
	crest.offset_left = -crest_px * (1.0 - _CREST_OFF_EDGE)
	crest.offset_right = crest_px * _CREST_OFF_EDGE
	crest.offset_top = -crest_px * 0.5
	crest.offset_bottom = crest_px * 0.5
	crest.strength = crest_strength
	add_child(crest)

	stripe = ColorRect.new()
	stripe.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	stripe.offset_top = -stripe_px
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stripe)


func set_club(club: int) -> void:
	var colors: Dictionary = TeamColorRegistry.get_ui_colors(club, 0)
	_fill.color = colors["base"]
	stripe.color = colors["stripe"]
	_ink = colors["text"]
	crest.ground = _fill.color
	crest.set_club(club)


func ink() -> Color:
	return _ink


# The stripe's color, adjusted to show on `surface`.
func stripe_on(surface: Color) -> Color:
	return TeamColorRegistry.readable_on(stripe.color, surface)
