class_name SleeveStripes
extends Control

# A club's home sleeve laid on its side and leaned over, drawn to this control's
# right edge: the shoulder to the left, the cuff to the right, and half the arm's
# girth down the height. What a menu wears of a kit.

# How far the top runs ahead of the bottom, in heights.
const _LEAN: float = 0.42
# Where a forearm starts down the sleeve: above every kit's elbow stripes, below
# its shoulder.
const _FOREARM_POS: float = 0.5
# Down the sleeve past any stripe's end, where the cuff's color still runs on.
const _PAST_CUFF_POS: float = 2.0

var _length_px: float = 0.0
var _from_pos: float = 0.0
var _clear_px: float = 0.0
var _club: int = -1


# `length_px` is the whole sleeve's, `whole` draws it from the shoulder rather
# than the elbow, and the last `clear_px` are cuff alone, for what sits over them.
func _init(length_px: float, whole: bool = false, clear_px: float = 0.0) -> void:
	_length_px = length_px
	_from_pos = 0.0 if whole else _FOREARM_POS
	_clear_px = clear_px
	custom_minimum_size.x = reach_px()
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE


# The width it needs: lettering kept this far off the right edge is clear of it.
func reach_px() -> float:
	return _length_px * (1.0 - _from_pos) + _clear_px


func set_club(club: int) -> void:
	_club = club
	queue_redraw()


func _draw() -> void:
	if _club < 0:
		return
	var sleeve: Dictionary = TeamColorRegistry.get_preset(_club).home.sleeve
	var stripes: Array[Dictionary] = []
	for stripe: Dictionary in sleeve.stripes:
		if _end_of(stripe) > _from_pos:
			stripes.append(stripe)
	var start: float = _start_of(stripes)
	draw_colored_polygon(_band(start, _PAST_CUFF_POS), sleeve.base)
	for stripe: Dictionary in stripes:
		if stripe.has("peak"):
			_draw_peaked(stripe)
			continue
		if stripe.has("fill_below"):
			draw_colored_polygon(_band(maxf(stripe.pos, start), _PAST_CUFF_POS), stripe.fill_below)
		draw_colored_polygon(_band(maxf(stripe.pos - stripe.width * 0.5, start), _end_of(stripe)),
				stripe.color)
	draw_colored_polygon(_band(1.0, _PAST_CUFF_POS), SleevePaint.color_at(sleeve, 1.0))


func _draw_peaked(stripe: Dictionary) -> void:
	if stripe.has("fill_below"):
		draw_colored_polygon(_laid(StripeOutline.below(stripe)), stripe.fill_below)
	for piece: PackedVector2Array in StripeOutline.of(stripe, _length_px, size.y * 2.0):
		draw_colored_polygon(_laid(piece), stripe.color)


# Where the sleeve comes in: the shoulder, or a forearm's first stripe, so that a
# sleeve of another color than the ground does not start on bare cloth.
func _start_of(stripes: Array[Dictionary]) -> float:
	if _from_pos <= 0.0:
		return 0.0
	var start: float = 1.0
	for stripe: Dictionary in stripes:
		start = minf(start, stripe.pos - stripe.width * 0.5)
	return maxf(start, _from_pos)


func _band(from_pos: float, to_pos: float) -> PackedVector2Array:
	return PackedVector2Array([_at(from_pos, 0.0), _at(to_pos, 0.0), _at(to_pos, 1.0),
			_at(from_pos, 1.0)])


# A StripeOutline's (U, V) on this control, the outside of the arm (U 0.5) midway down.
func _laid(uv: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Vector2 in uv:
		out.append(_at(p.y, (p.x - 0.25) * 2.0))
	return out


# `pos` along the sleeve at `down` the control's height (0 top, 1 bottom).
func _at(pos: float, down: float) -> Vector2:
	return Vector2(size.x - _clear_px - (1.0 - pos) * _length_px
			+ size.y * _LEAN * (1.0 - down), size.y * down)


static func _end_of(stripe: Dictionary) -> float:
	return float(stripe.pos) + float(stripe.width) * 0.5
