class_name HudPingWheel
extends Control

# The calls behind a held smart-ping key. A key that comes up before the wheel
# is out is a tap, and sends the smart ping; held longer, the wheel opens round
# the point he pressed on, a push of the mouse or the right stick picks a call,
# and the release sends it. The middle of the wheel is the smart ping still.
# What each call would say is SmartPingCoordinator's.

# The wheel is out (its cursor hold begins) or away again.
signal opened
signal closed

const OPEN_AFTER_S: float = 0.18
const _INNER_R: float = 56.0
const _OUTER_R: float = 184.0
const _LABEL_R: float = 126.0
const _PICKED_GROW: float = 10.0
const _GAP_RAD: float = 0.025
const _ARC_STEPS: int = 10
const _FONT_SIZE: int = 18
# Shrunk to fit a longer translation, never past legible.
const _FONT_SIZE_MIN: int = 13
const _LABEL_W: float = 98.0
const _PLATE_ALPHA: float = 0.7
const _DIM_ALPHA: float = 0.38
# How far the pointer has to be pushed to pick, of the full push.
const _PICK_AT: float = 0.4

var _held_s: float = -1.0
var _open: bool = false
var _slice: int = SmartPingCoordinator.TAP
var _types: PackedInt32Array = PackedInt32Array()
var _can_say: Array[bool] = []


func build(scale_root: Control) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_types.resize(PingRules.Wheel.size() + 1)
	_can_say.resize(PingRules.Wheel.size() + 1)
	scale_root.add_child(self)


func press() -> void:
	_held_s = 0.0
	_slice = SmartPingCoordinator.TAP


func is_open() -> bool:
	return _open


# The key up: the call it lands on, SmartPingCoordinator.TAP for the smart ping.
func release() -> int:
	var picked: int = _slice
	cancel()
	return picked


func cancel() -> void:
	_held_s = -1.0
	_slice = SmartPingCoordinator.TAP
	visible = false
	if _open:
		_open = false
		closed.emit()


func _process(delta: float) -> void:
	if _held_s < 0.0:
		return
	if not GameManager.is_smart_ping_held() or GameManager.is_input_blocked():
		GameManager.end_smart_ping(SmartPingCoordinator.CALLED_OFF)
		cancel()
		return
	_held_s += delta
	if not _open:
		if _held_s < OPEN_AFTER_S:
			return
		_open = true
		visible = true
		opened.emit()
	_slice = slice_at(GameManager.held_aim_offset())
	GameManager.preview_smart_ping(_slice)
	for slice: int in range(SmartPingCoordinator.TAP, PingRules.Wheel.size()):
		var res: PingRules.Resolution = GameManager.smart_ping_call(slice)
		_can_say[slice + 1] = res != null
		if res != null:
			_types[slice + 1] = res.type
		elif slice != SmartPingCoordinator.TAP:
			_types[slice + 1] = PingRules.wheel_default_type(slice)
	queue_redraw()


# The wheel slice a push of `offset` (1 long at full push, +y down the screen)
# points at.
static func slice_at(offset: Vector2) -> int:
	if offset.length() < _PICK_AT:
		return SmartPingCoordinator.TAP
	var count: int = PingRules.Wheel.size()
	return posmod(roundi(Vector2.UP.angle_to(offset) / (TAU / float(count))), count)


func _draw() -> void:
	if not _open:
		return
	var margin: float = _OUTER_R + _PICKED_GROW + 8.0
	var centre: Vector2 = _press_point().clamp(Vector2.ONE * margin,
			(size - Vector2.ONE * margin).max(Vector2.ONE * margin))
	var middle_picked: bool = _slice == SmartPingCoordinator.TAP
	draw_circle(centre, _INNER_R - 5.0, _plate(middle_picked and _can_say[0]))
	if _can_say[0]:
		_label(centre, _types[0], middle_picked, true)
	var count: int = PingRules.Wheel.size()
	for slice: int in count:
		var can_say: bool = _can_say[slice + 1]
		var picked: bool = slice == _slice
		var mid: float = -PI * 0.5 + TAU * float(slice) / float(count)
		draw_colored_polygon(_wedge(centre, mid, PI / float(count) - _GAP_RAD,
				_OUTER_R + (_PICKED_GROW if picked and can_say else 0.0)),
				_plate(picked and can_say))
		_label(centre + Vector2.from_angle(mid) * _LABEL_R, _types[slice + 1], picked, can_say)


# Where the call was pressed, on the HUD's own canvas.
func _press_point() -> Vector2:
	var cam: Camera3D = get_viewport().get_camera_3d()
	var at: Vector3 = GameManager.smart_ping_press_point()
	if cam == null or not at.is_finite() or cam.is_position_behind(at):
		return size * 0.5
	return get_global_transform().affine_inverse() * cam.unproject_position(at)


func _plate(picked: bool) -> Color:
	return Color(PingCallout.ACCENT, 0.95) if picked else Color(MenuStyle.BROADCAST_BG, _PLATE_ALPHA)


func _wedge(centre: Vector2, mid: float, half: float, outer: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i: int in _ARC_STEPS + 1:
		points.append(centre + Vector2.from_angle(
				mid - half + 2.0 * half * float(i) / float(_ARC_STEPS)) * outer)
	for i: int in _ARC_STEPS + 1:
		points.append(centre + Vector2.from_angle(
				mid + half - 2.0 * half * float(i) / float(_ARC_STEPS)) * _INNER_R)
	return points


func _label(at: Vector2, type: int, picked: bool, can_say: bool) -> void:
	var font: Font = MenuStyle.NAME_FONT
	var text: String = tr(PingRules.message_key_for(type))
	var font_size: int = _FONT_SIZE
	var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if width > _LABEL_W:
		font_size = maxi(int(float(font_size) * _LABEL_W / width), _FONT_SIZE_MIN)
		width = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var color: Color = MenuStyle.BROADCAST_BG if picked and can_say else MenuStyle.BROADCAST_CREAM
	color.a = 1.0 if can_say else _DIM_ALPHA
	draw_string(font, at + Vector2(-width * 0.5, float(font_size) * 0.35), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
