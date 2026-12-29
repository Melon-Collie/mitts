class_name PracticeCall
extends CenterContainer

# The call after an attempt, low on the screen and clear of the net: on the
# player's club color for a make, on the broadcast plate for a miss.

const _RISE_PX: float = 26.0
const _RISE_S: float = 0.14
const _TOP: float = -260.0
const _BOTTOM: float = -100.0

var _style: StyleBoxFlat = null
var _label: Label = null
var _club: Dictionary = {}
var _rise: Tween = null


func _init() -> void:
	set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	offset_top = _TOP
	offset_bottom = _BOTTOM
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_club = TeamColorRegistry.get_ui_colors(PlayerDraft.from_prefs().color_slot, 0)
	_style = MenuStyle.broadcast_panel(44, 10)
	_style.border_width_bottom = 5
	var plate := PanelContainer.new()
	plate.add_theme_stylebox_override(&"panel", _style)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(plate)
	_label = LobbyRosterRow.label(64, MenuStyle.BROADCAST_CREAM, MenuStyle.display_font_spaced())
	_label.uppercase = true
	plate.add_child(_label)


func show_call(text: String, made: bool) -> void:
	_label.text = text
	_label.add_theme_color_override(&"font_color",
			_club["text"] if made else MenuStyle.BROADCAST_CREAM)
	_style.bg_color = _club["base"] if made else MenuStyle.BROADCAST_BG
	_style.border_color = _club["stripe"] if made else MenuStyle.TEXT_SEP
	visible = true
	if _rise != null:
		_rise.kill()
	_shift(_RISE_PX)
	_rise = create_tween()
	_rise.tween_method(_shift, _RISE_PX, 0.0, _RISE_S) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _shift(down: float) -> void:
	offset_top = _TOP + down
	offset_bottom = _BOTTOM + down
	modulate.a = 1.0 - down / _RISE_PX
