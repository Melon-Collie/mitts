class_name CareerHeatMap
extends Control

# Attacking-end GOAL density over a player's whole career. Attempts are not drawn:
# the map answers "where do I score from", and a shot-volume field with goals
# marked on top made the answer something you had to read off two channels at
# once. The buckets arrive
# already normalised to one attacking end by the shot_heatmap view (team 1's
# shots are rotated 180°), so a player who has skated both ends still reads as
# one coherent map — and their off-wing tendency survives the fold rather than
# cancelling itself out.
#
# Drawn goal-at-the-bottom: the attacking half is ~26 m wide by ~30 m deep, which
# fills a portrait panel far better than the landscape full-rink view the
# post-game map uses.

const _ICE := Color(0.075, 0.098, 0.141, 1.0)
const _BOARDS := Color(0.24, 0.27, 0.33, 1.0)
const _RED := Color(0.69, 0.31, 0.35, 0.70)
const _BLUE := Color(0.23, 0.44, 0.69, 0.70)
# Sequential ramp: one hue, dim -> bright. On a dark surface brightness is
# the magnitude channel (the inverse of light-mode's light -> dark).
const _HEAT_LOW := Color(0.13, 0.28, 0.52, 1.0)
const _HEAT_HIGH := Color(0.42, 0.83, 0.95, 1.0)
const _GOAL := Color(1.00, 0.85, 0.20, 1.0)

# The drawn region is the OFFENSIVE ZONE only, not the attacking half: shots
# from outside the blue line are rare, so half the panel was empty neutral-zone
# ice. Cropping to the zone is ~1.3x zoom where every cluster actually lives.
# One metre of lead-in above the line keeps the blue line itself visible as a
# reference edge rather than sitting exactly on the boundary.
const _LEAD_IN_M: float = 1.0

var _buckets: Array = []
var _peak: float = 1.0
var _scale: float = 1.0
var _origin := Vector2.ZERO
# Goals from outside the zone are counted rather than drawn — clamping them
# to the top row would invent a hot band along the blue line.
var _outside: int = 0


func configure(buckets: Array) -> void:
	_buckets = buckets
	_peak = 1.0
	_outside = 0
	for b: Variant in buckets:
		var d: Dictionary = b as Dictionary
		if float(d.get("bucket_z", 0)) > _top_z():
			_outside += int(d.get("goals", 0))
			continue
		_peak = maxf(_peak, float(d.get("goals", 0)))
	queue_redraw()


func outside_zone_goals() -> int:
	return _outside


static func heat_color(t: float) -> Color:
	return Color(_HEAT_LOW.lerp(_HEAT_HIGH, t), 0.30 + 0.65 * t)


static func _top_z() -> float:
	return -(GameRules.BLUE_LINE_Z - _LEAD_IN_M)


# Offensive zone (z in [-30, top_z], x in [-13, 13]) -> local pixels, goal
# at the bottom.
func _p(rx: float, rz: float) -> Vector2:
	return _origin + Vector2(rx * _scale, (_top_z() - rz) * _scale)


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 8.0 or h <= 8.0:
		return
	var half_w: float = GameRules.RINK_HALF_WIDTH
	var depth: float = GameRules.RINK_HALF_LENGTH + _top_z()
	_scale = minf(w / (half_w * 2.0 + 1.0), h / (depth + 1.0))
	_origin = Vector2(w * 0.5, (h - depth * _scale) * 0.5)
	_draw_ice(half_w)
	_draw_buckets()
	if _buckets.is_empty():
		_draw_empty_note(w, h)


# The zone outline carries the real rounded end boards (CORNER_RADIUS), so
# corner shots read as being in the corner rather than in a boxed-off square.
func _zone_outline(half_w: float) -> PackedVector2Array:
	var far_z: float = -GameRules.RINK_HALF_LENGTH
	var r: float = GameRules.CORNER_RADIUS
	var pts := PackedVector2Array()
	pts.append(_p(-half_w, _top_z()))
	pts.append(_p(half_w, _top_z()))
	pts.append(_p(half_w, far_z + r))
	var steps: int = 10
	var cx: float = half_w - r
	var cz: float = far_z + r
	for i: int in range(steps + 1):  # right corner, sweeping to the end boards
		var a: float = -PI * 0.5 * (float(i) / float(steps))
		pts.append(_p(cx + r * cos(a), cz + r * sin(a)))
	for i: int in range(steps + 1):  # left corner, back up the far side
		var a: float = -PI * 0.5 - PI * 0.5 * (float(i) / float(steps))
		pts.append(_p(-cx + r * cos(a), cz + r * sin(a)))
	pts.append(_p(-half_w, far_z + r))
	return pts


func _draw_ice(half_w: float) -> void:
	var outline: PackedVector2Array = _zone_outline(half_w)
	draw_colored_polygon(outline, _ICE)
	var closed := outline.duplicate()
	closed.append(outline[0])
	draw_polyline(closed, _BOARDS, 1.4)
	# Blue line, goal line, and the net mouth — enough reference to read
	# where a cluster sits without drawing a full rink diagram.
	var blue_z: float = -GameRules.BLUE_LINE_Z
	draw_line(_p(-half_w, blue_z), _p(half_w, blue_z), _BLUE, 2.0)
	var goal_z: float = -GameRules.GOAL_LINE_Z
	draw_line(_p(-half_w, goal_z), _p(half_w, goal_z), _RED, 1.2)
	var nhw: float = GameRules.NET_HALF_WIDTH
	draw_line(_p(-nhw, goal_z), _p(nhw, goal_z), _GOAL, 2.4)
	# Zone faceoff circles for scale.
	for fx: float in [-6.5, 6.5]:
		draw_arc(_p(fx, -20.0), 4.5 * _scale, 0.0, TAU, 28, _RED, 0.8)
		draw_circle(_p(fx, -20.0), maxf(1.2, 0.16 * _scale), _RED)


func _draw_buckets() -> void:
	var cell: float = _scale  # buckets are 1 m
	for b: Variant in _buckets:
		var d: Dictionary = b as Dictionary
		var goals: float = float(d.get("goals", 0))
		if goals <= 0.0:
			continue
		var bx: float = float(d.get("bucket_x", 0))
		var bz: float = float(d.get("bucket_z", 0))
		# Outside the drawn zone (or, for stale pre-normalisation rows, the
		# wrong end entirely) — counted in _outside, not drawn.
		if bz > _top_z():
			continue
		var t: float = clampf(goals / _peak, 0.0, 1.0)
		# sqrt keeps the low end visible — most buckets are one or two goals,
		# and a linear ramp renders them almost invisible next to a hot slot.
		var col: Color = heat_color(sqrt(t))
		var top_left: Vector2 = _p(bx - 0.5, bz + 0.5)
		draw_rect(Rect2(top_left, Vector2(cell, cell)), col, true)


func _draw_empty_note(w: float, h: float) -> void:
	var font: Font = MenuStyle.UI_FONT
	if font == null:
		return
	draw_string(font, Vector2(0.0, h * 0.5), tr(&"CAREER_NO_GOALS"),
			HORIZONTAL_ALIGNMENT_CENTER, w, 13, MenuStyle.TEXT_MUTED)


# The density scale as a horizontal gradient, for a legend.
class Ramp extends Control:
	func _draw() -> void:
		var steps: int = 24
		var step_w: float = size.x / float(steps)
		for i: int in steps:
			var t: float = float(i) / float(steps - 1)
			draw_rect(Rect2(Vector2(float(i) * step_w, 0.0), Vector2(step_w + 1.0, size.y)),
					CareerHeatMap.heat_color(t), true)
