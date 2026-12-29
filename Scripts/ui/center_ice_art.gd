class_name CenterIceArt
extends Control

# Center ice from above, running off the right end: the red line, the blue circle
# and its dot.

const ICE := Color(0.92941177, 0.9490196, 0.972549)
const RED := Color(0.784, 0.063, 0.180)
const BLUE := Color(0.0, 0.220, 0.659)

const _DOT_FROM_RIGHT_PX: float = 74.0
const _CIRCLE_PX: float = 122.0
const _RED_LINE_PX: float = 15.0
const _CIRCLE_LINE_PX: float = 5.0
const _DOT_PX: float = 12.0


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var dot := Vector2(size.x - _DOT_FROM_RIGHT_PX, size.y * 0.5)
	draw_rect(Rect2(Vector2.ZERO, size), ICE)
	draw_rect(Rect2(dot.x - _RED_LINE_PX * 0.5, 0.0, _RED_LINE_PX, size.y), RED)
	draw_arc(dot, _CIRCLE_PX, 0.0, TAU, 96, BLUE, _CIRCLE_LINE_PX, true)
	draw_circle(dot, _DOT_PX, BLUE, true, -1.0, true)
