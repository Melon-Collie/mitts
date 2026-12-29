class_name ReplayTransportButton
extends Button

# A playback control lettered with a drawn mark: the fonts carry none of them.
# Never takes focus, which would hand it the Space that plays and pauses.

enum Mark { PLAY, PAUSE, BACK, FORWARD, LAST_GOAL, NEXT_GOAL }

const _ARROW := Vector2(11.0, 18.0)
const _BAR_PX: float = 4.0

var _mark: Mark = Mark.PLAY
var _ink: Color = MenuStyle.TEXT_BODY


func _init(mark: Mark, side_px: float, filled: bool = false) -> void:
	_mark = mark
	_ink = MenuStyle.ON_TEAL if filled else MenuStyle.TEXT_BODY
	custom_minimum_size = Vector2(side_px, side_px)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	focus_mode = Control.FOCUS_NONE
	var rest := StyleBoxFlat.new()
	rest.bg_color = MenuStyle.TEAL if filled else MenuStyle.SURFACE_INPUT
	rest.set_corner_radius_all(4)
	var hover: StyleBoxFlat = rest.duplicate() as StyleBoxFlat
	hover.bg_color = MenuStyle.TEAL_HOVER if filled else MenuStyle.BTN_HOVER
	add_theme_stylebox_override(&"normal", rest)
	add_theme_stylebox_override(&"pressed", rest)
	add_theme_stylebox_override(&"hover", hover)
	SoundManager.wire_button(self)


func set_mark(mark: Mark) -> void:
	if mark == _mark:
		return
	_mark = mark
	queue_redraw()


func _draw() -> void:
	var mid: Vector2 = size * 0.5
	match _mark:
		Mark.PLAY:
			_arrow(mid.x - _ARROW.x * 0.55, 1.0, 1.4)
		Mark.PAUSE:
			_bar(mid.x - 7.0, 1.3)
			_bar(mid.x + 3.0, 1.3)
		Mark.BACK, Mark.FORWARD:
			var way: float = -1.0 if _mark == Mark.BACK else 1.0
			_arrow(mid.x - _ARROW.x * way, way, 1.0)
			_arrow(mid.x, way, 1.0)
		Mark.LAST_GOAL, Mark.NEXT_GOAL:
			var way: float = -1.0 if _mark == Mark.LAST_GOAL else 1.0
			_arrow(mid.x - _ARROW.x * 0.7 * way, way, 1.0)
			_bar(mid.x + _ARROW.x * 0.6 * way - _BAR_PX * 0.5, 1.0)


# Pointing `way` from its flat side at `x`.
func _arrow(x: float, way: float, times: float) -> void:
	var mid: float = size.y * 0.5
	var half: float = _ARROW.y * 0.5 * times
	draw_colored_polygon(PackedVector2Array([Vector2(x, mid - half), Vector2(x, mid + half),
			Vector2(x + _ARROW.x * times * way, mid)]), _ink)


func _bar(x: float, times: float) -> void:
	var tall: float = _ARROW.y * times
	draw_rect(Rect2(x, (size.y - tall) * 0.5, _BAR_PX, tall), _ink)
