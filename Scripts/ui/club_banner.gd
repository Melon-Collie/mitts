class_name ClubBanner
extends Control

# A band in a club's colors, its stripe along the bottom: a CrestBanner or a
# SleeveBanner by what it carries at the right. What is lettered on it goes in
# ink(), the club's own.

var stripe: ColorRect = null

var _fill: ColorRect = null
var _ink: Color = Color.WHITE


func _init(stripe_px: float) -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fill = ColorRect.new()
	_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fill)
	_build_mark()
	stripe = ColorRect.new()
	stripe.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	stripe.offset_top = -stripe_px
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stripe)


# Adds what the band carries, over its fill and under its stripe.
func _build_mark() -> void:
	pass


func set_club(club: int) -> void:
	var colors: Dictionary = TeamColorRegistry.get_ui_colors(club, 0)
	_fill.color = colors["base"]
	stripe.color = colors["stripe"]
	_ink = colors["text"]


func ink() -> Color:
	return _ink


# The stripe's color, adjusted to show on `surface`.
func stripe_on(surface: Color) -> Color:
	return TeamColorRegistry.readable_on(stripe.color, surface)
