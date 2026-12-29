class_name LobbyRosterRow
extends Button

# One seat of a lobby roster: stripe, number, name and title, position, and a
# bot tag, ping or ready state. Pressing it takes the seat. The host's button
# (add or remove a bot, kick) takes the status's place while the row is pointed
# at, or focused by the pad, whose X presses it.

signal acted
signal pointed_changed(pointed: bool)

const HEIGHT: float = 58.0
const _STRIPE_PX: float = 6.0
const _STATUS_PX: float = 96.0
const _NAME_SIZE: int = 21
const _OPEN_NAME_SIZE: int = 15
const _BG_ALPHA: float = 0.88
const _OPEN_BG_ALPHA: float = 0.78
const _COLOR_READY := Color(0.36, 0.85, 0.45, 1.0)
const _COLOR_WAITING := Color(0.95, 0.78, 0.22, 1.0)

var _seat := LobbySeat.new()
var _pointed: bool = false
var _over_row: bool = false
var _over_action: bool = false
var _rest_style: StyleBoxFlat = null
var _hover_style: StyleBoxFlat = null
var _stripe: ColorRect = null
var _number: Label = null
var _name: Label = null
var _title: Label = null
var _status: VBoxContainer = null
var _position: Label = null
var _you: Label = null
var _tag: Label = null
var _ping: PingReadout = null
var _action: Button = null


# `mirrored` lays the row out from the right, for the roster at the right edge.
func _init(mirrored: bool) -> void:
	custom_minimum_size.y = HEIGHT
	_rest_style = _plate()
	_hover_style = _plate()
	for state: StringName in [&"normal", &"disabled"]:
		add_theme_stylebox_override(state, _rest_style)
	for state: StringName in [&"hover", &"pressed", &"hover_pressed"]:
		add_theme_stylebox_override(state, _hover_style)
	MenuStyle.apply_focus_ring(self)
	SoundManager.wire_button(self)

	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override(&"separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Right-to-left layout reverses the row and its alignments; the lettering in it
	# is pinned left-to-right (label).
	row.layout_direction = Control.LAYOUT_DIRECTION_RTL if mirrored \
			else Control.LAYOUT_DIRECTION_LTR
	add_child(row)

	_stripe = ColorRect.new()
	_stripe.custom_minimum_size.x = _STRIPE_PX
	_stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_stripe)

	_number = label(34, MenuStyle.BROADCAST_CREAM, MenuStyle.DISPLAY_FONT)
	_number.custom_minimum_size.x = 48.0
	_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(_number)

	var lettering := column()
	lettering.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lettering)
	_name = label(_NAME_SIZE, MenuStyle.BROADCAST_CREAM, MenuStyle.NAME_FONT)
	_name.clip_text = true
	_name.resized.connect(_fit_name)
	lettering.add_child(_name)
	_title = label(11, MenuStyle.BROADCAST_DIM, MenuStyle.name_font_spaced())
	_title.clip_text = true
	lettering.add_child(_title)

	_status = column()
	_status.custom_minimum_size.x = _STATUS_PX
	row.add_child(_status)
	_position = label(14, MenuStyle.BROADCAST_DIM, MenuStyle.NAME_FONT)
	_position.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.add_child(_position)
	var tags := HBoxContainer.new()
	tags.alignment = BoxContainer.ALIGNMENT_END
	tags.add_theme_constant_override(&"separation", 8)
	tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status.add_child(tags)
	_ping = PingReadout.new()
	tags.add_child(_ping)
	_you = label(11, MenuStyle.TEAL, MenuStyle.NAME_FONT)
	tags.add_child(_you)
	_tag = label(11, MenuStyle.BROADCAST_DIM, MenuStyle.NAME_FONT)
	tags.add_child(_tag)

	_action = Button.new()
	_action.custom_minimum_size = Vector2(_STATUS_PX, 32.0)
	_action.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_action.add_theme_font_size_override(&"font_size", 12)
	_action.text_direction = Control.TEXT_DIRECTION_LTR
	# The row is the pad's one target here; its X reaches this.
	_action.focus_mode = Control.FOCUS_NONE
	SoundManager.wire_button(_action)
	_action.pressed.connect(acted.emit)
	_action.visible = false
	row.add_child(_action)

	var edge := Control.new()
	edge.custom_minimum_size.x = 2.0
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(edge)

	mouse_exited.connect(func() -> void: _set_over(false, _over_action))
	mouse_entered.connect(func() -> void: _set_over(true, _over_action))
	_action.mouse_entered.connect(func() -> void: _set_over(_over_row, true))
	_action.mouse_exited.connect(func() -> void: _set_over(_over_row, false))
	focus_entered.connect(_refresh_pointed)
	focus_exited.connect(_refresh_pointed)


func _ready() -> void:
	_you.text = tr(&"SLOT_YOU")
	InputDeviceTracker.device_changed.connect(_refresh_pointed.unbind(1))


func show_seat(seat: LobbySeat, position_badge: String, stripe: Color) -> void:
	_seat = seat
	var is_open: bool = seat.kind == LobbySeat.Kind.OPEN
	_stripe.color = MenuStyle.TEXT_SEP if is_open else stripe
	_number.text = str(seat.number) if seat.number > 0 else ""
	_title.visible = Titles.is_known(seat.title_id)
	if _title.visible:
		_title.text = TrophyCopy.title_name(seat.title_id).to_upper()
	match seat.hand:
		0:
			_position.text = "< %s" % position_badge
		1:
			_position.text = "%s >" % position_badge
		_:
			_position.text = position_badge
	_ping.show_peer(seat.peer_id, MenuStyle.BROADCAST_DIM)
	_you.visible = seat.is_local
	_show_tag()
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if seat.can_take \
			else Control.CURSOR_ARROW
	var alpha: float = _OPEN_BG_ALPHA if is_open else _BG_ALPHA
	_rest_style.bg_color = Color(MenuStyle.SURFACE_ELEV if seat.is_local
			else MenuStyle.BROADCAST_BG, alpha)
	_hover_style.bg_color = Color(MenuStyle.SURFACE_ELEV, 0.96) if _is_live() \
			else _rest_style.bg_color
	_rest_style.border_color = MenuStyle.TEAL if seat.is_local else Color.TRANSPARENT
	_hover_style.border_color = _rest_style.border_color
	_refresh_pointed()


func refresh_ping() -> void:
	_ping.refresh()


func _input(event: InputEvent) -> void:
	var button := event as InputEventJoypadButton
	if button == null or not button.pressed or button.button_index != JOY_BUTTON_X:
		return
	if has_focus() and is_visible_in_tree() and _seat.action != LobbySeat.Action.NONE:
		get_viewport().set_input_as_handled()
		acted.emit()


# Anything happens when it is pressed or pointed at.
func _is_live() -> bool:
	return _seat.can_take or _seat.action != LobbySeat.Action.NONE


# Deferred: crossing from the row onto its button leaves the one before it
# enters the other, and hiding the button in between would lose it.
func _set_over(over_row: bool, over_action: bool) -> void:
	_over_row = over_row
	_over_action = over_action
	_refresh_pointed.call_deferred()


func _refresh_pointed() -> void:
	var by_pad: bool = has_focus() and InputDeviceTracker.is_gamepad_active()
	var pointed: bool = _over_row or _over_action or by_pad
	_action.visible = pointed and _seat.action != LobbySeat.Action.NONE
	_status.visible = not _action.visible
	if _action.visible:
		_action.text = _action_text()
		if by_pad:
			_action.text = "%s  %s" % [ControllerGlyphs.joy_label(JOY_BUTTON_X), _action.text]
	_letter_name(pointed)
	if pointed != _pointed:
		_pointed = pointed
		pointed_changed.emit(pointed)


func _action_text() -> String:
	return tr(&"LOBBY_ADD_BOT") if _seat.action == LobbySeat.Action.ADD_BOT else tr(&"LOBBY_REMOVE")


func _letter_name(pointed: bool) -> void:
	if _seat.kind == LobbySeat.Kind.OPEN:
		_name.text = tr(&"LOBBY_TAKE_SPOT") if pointed and _seat.can_take else tr(&"SLOT_OPEN")
		_name.add_theme_color_override(&"font_color", MenuStyle.TEAL
				if pointed and _seat.can_take else MenuStyle.TEXT_DIM)
	else:
		_name.text = _seat.player_name.to_upper()
		_name.add_theme_color_override(&"font_color", MenuStyle.BROADCAST_CREAM)
	_fit_name()


func _fit_name() -> void:
	MenuStyle.fit_label_to_width(_name,
			_OPEN_NAME_SIZE if _seat.kind == LobbySeat.Kind.OPEN else _NAME_SIZE)


func _show_tag() -> void:
	_tag.visible = true
	_tag.add_theme_color_override(&"font_color", MenuStyle.BROADCAST_DIM)
	if _seat.kind == LobbySeat.Kind.BOT:
		_tag.text = tr(&"SLOT_BOT")
	elif _seat.ready == LobbySeat.Ready.READY:
		_tag.text = tr(&"SLOT_READY")
		_tag.add_theme_color_override(&"font_color", _COLOR_READY)
	elif _seat.ready == LobbySeat.Ready.WAITING:
		_tag.text = tr(&"SLOT_WAITING")
		_tag.add_theme_color_override(&"font_color", _COLOR_WAITING)
	else:
		_tag.visible = false


static func _plate() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(3)
	style.set_border_width_all(1)
	return style


static func column() -> VBoxContainer:
	var made := VBoxContainer.new()
	made.alignment = BoxContainer.ALIGNMENT_CENTER
	made.add_theme_constant_override(&"separation", -2)
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made


static func label(font_size: int, color: Color, font: Font) -> Label:
	var made := Label.new()
	made.add_theme_font_override(&"font", font)
	made.add_theme_font_size_override(&"font_size", font_size)
	made.add_theme_color_override(&"font_color", color)
	made.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	made.text_direction = Control.TEXT_DIRECTION_LTR
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made
