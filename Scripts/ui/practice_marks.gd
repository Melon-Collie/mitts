class_name PracticeMarks
extends Control

# One slot a step or an attempt: ticked, crossed, the one being taken, or still
# to come. Made ones wear the player's club color.

enum Mark { AHEAD, NOW, MADE, MISSED }

const _SLOT := Vector2(46.0, 26.0)
const _GAP: float = 5.0
const _LINE_PX: float = 3.0

var _marks: Array[Mark] = []
var _made: Color = MenuStyle.TEAL
var _ink: Color = MenuStyle.ON_TEAL


func _init() -> void:
	custom_minimum_size.y = _SLOT.y
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var club: Dictionary = TeamColorRegistry.get_ui_colors(PlayerDraft.from_prefs().color_slot, 0)
	_made = club["base"]
	_ink = club["text"]


# `results` are the ones taken so far, true for made; `current` marks the next.
func show_results(results: Array[bool], total: int, current: bool) -> void:
	_marks.clear()
	for made: bool in results:
		_marks.append(Mark.MADE if made else Mark.MISSED)
	while _marks.size() < total:
		_marks.append(Mark.NOW if current and _marks.size() == results.size() else Mark.AHEAD)
	queue_redraw()


func marks() -> Array[Mark]:
	return _marks


func _draw() -> void:
	var count: int = _marks.size()
	if count == 0:
		return
	var wide: float = minf((size.x - _GAP * (count - 1)) / count, _SLOT.x)
	for i: int in count:
		var slot := Rect2(i * (wide + _GAP), 0.0, wide, _SLOT.y)
		var mid: Vector2 = slot.get_center()
		draw_rect(slot, _made if _marks[i] == Mark.MADE else MenuStyle.SURFACE_ELEV)
		match _marks[i]:
			Mark.MADE:
				draw_polyline(PackedVector2Array([mid + Vector2(-7.0, 0.0), mid + Vector2(-2.0, 5.0),
						mid + Vector2(7.0, -5.0)]), _ink, _LINE_PX, true)
			Mark.MISSED:
				for side: float in [-1.0, 1.0]:
					draw_line(mid + Vector2(-5.0 * side, -5.0), mid + Vector2(5.0 * side, 5.0),
							MenuStyle.TEXT_DIM, _LINE_PX, true)
			Mark.NOW:
				draw_rect(slot.grow(-1.0), MenuStyle.BROADCAST_CREAM, false, 2.0)
