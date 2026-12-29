class_name PingReadout
extends HBoxContainer

# One peer's ping and a dot in its band's color. Empty for the host, a bot, or a
# peer with no reading yet.

const _GOOD_MS: int = 60
const _OKAY_MS: int = 120
const _COLOR_GOOD := Color(0.36, 0.85, 0.45, 1.0)
const _COLOR_OKAY := Color(0.95, 0.78, 0.22, 1.0)
const _COLOR_BAD := Color(0.92, 0.40, 0.40, 1.0)
const _DOT_PX: float = 6.0

var _peer_id: int = -1
var _label: Label = null
var _dot: ColorRect = null


func _init() -> void:
	add_theme_constant_override(&"separation", 6)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label = Label.new()
	_label.add_theme_font_size_override(&"font_size", 11)
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.text_direction = Control.TEXT_DIRECTION_LTR
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	_dot = ColorRect.new()
	_dot.custom_minimum_size = Vector2(_DOT_PX, _DOT_PX)
	_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dot)


# -1 shows nothing. `ink` letters the number.
func show_peer(peer_id: int, ink: Color) -> void:
	_peer_id = peer_id
	_label.add_theme_color_override(&"font_color", ink)
	refresh()


func refresh() -> void:
	var ms: int = _ping_ms()
	visible = ms > 0
	if ms <= 0:
		return
	_label.text = tr(&"PING_MS_TIGHT") % ms
	if ms <= _GOOD_MS:
		_dot.color = _COLOR_GOOD
	elif ms <= _OKAY_MS:
		_dot.color = _COLOR_OKAY
	else:
		_dot.color = _COLOR_BAD


func _ping_ms() -> int:
	if _peer_id < 0:
		return -1
	if _peer_id == NetworkManager.local_peer_id():
		return -1 if NetworkManager.is_host else int(NetworkManager.get_rtt_ms())
	return NetworkManager.get_peer_ping_ms(_peer_id)
