class_name BugReportDialog
extends MenuModal

# Where a player writes up a bug. BugReporter sends it.

# The on-screen keyboard's ceiling, short of BugReporter.MAX_DESCRIPTION_CHARS:
# nobody types more than this a key at a time.
const _PAD_ENTRY_MAX_CHARS: int = 500
const _FIELD := Vector2(640.0, 190.0)
const _FIELD_PAD_PX: float = 14.0
const _BUTTON := Vector2(190.0, 52.0)
const _THANKS_S: float = 1.5

var _description: TextEdit = null
var _count: Label = null
var _pad_hint: Label = null
var _status: Label = null
var _send_btn: Button = null
var _keyboard: ControllerKeyboard = null
var _bug_reporter := BugReporter.new()
var _sending: bool = false
var _sent: bool = false


func _ready() -> void:
	layer = 22  # over the menus that open it
	_title.text = tr(&"REPORT_BUG")
	_description = _build_field()
	_body.add_child(_description)

	var under := HBoxContainer.new()
	_body.add_child(under)
	_pad_hint = LobbyRosterRow.label(15, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	under.add_child(_pad_hint)
	_count = LobbyRosterRow.label(15, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	under.add_child(_count)

	var goes_with: Label = LobbyRosterRow.label(15, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	goes_with.text = tr(&"BUG_GOES_WITH")
	_body.add_child(goes_with)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override(&"separation", 18)
	_body.add_child(foot)
	_send_btn = MenuStyle.popup_button(tr(&"BUG_SEND"))
	_send_btn.custom_minimum_size = _BUTTON
	_send_btn.theme_type_variation = &"ButtonPrimary"
	_send_btn.add_theme_font_override(&"font", MenuStyle.name_font_spaced())
	_send_btn.add_theme_font_size_override(&"font_size", 18)
	_send_btn.pressed.connect(_on_send_pressed)
	foot.add_child(_send_btn)
	_status = LobbyRosterRow.label(17, MenuStyle.TEXT_BODY, MenuStyle.NAME_FONT)
	foot.add_child(_status)

	_keyboard = ControllerKeyboard.new()
	_keyboard.submitted.connect(_on_keyboard_submitted)
	add_child(_keyboard)
	_bug_reporter.submit_completed.connect(_on_submit_completed)
	InputDeviceTracker.device_changed.connect(_refresh_pad_hint)
	_refresh_pad_hint(InputDeviceTracker.is_gamepad_active())


# `background` is the menu that opened this, walled off from the pad while it is up.
func open(background: Control = null) -> void:
	_description.text = ""
	_status.text = ""
	_sending = false
	_sent = false
	_refresh()
	_show_over(background, _description)
	_description.grab_focus()


func _build_field() -> TextEdit:
	var field := TextEdit.new()
	field.custom_minimum_size = _FIELD
	field.placeholder_text = tr(&"BUG_PLACEHOLDER")
	field.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	field.add_theme_font_override(&"font", MenuStyle.UI_FONT)
	field.add_theme_font_size_override(&"font_size", 18)
	field.add_theme_color_override(&"font_color", MenuStyle.TEXT_BODY)
	field.add_theme_color_override(&"font_placeholder_color", MenuStyle.TEXT_DIM)
	field.add_theme_color_override(&"caret_color", MenuStyle.TEAL)
	var well := StyleBoxFlat.new()
	well.bg_color = MenuStyle.SURFACE_INPUT
	well.set_corner_radius_all(4)
	well.set_content_margin_all(_FIELD_PAD_PX)
	var held: StyleBoxFlat = well.duplicate() as StyleBoxFlat
	held.draw_center = false
	held.border_color = MenuStyle.TEAL
	held.set_border_width_all(2)
	field.add_theme_stylebox_override(&"normal", well)
	field.add_theme_stylebox_override(&"focus", held)
	field.text_changed.connect(_refresh)
	return field


func _refresh() -> void:
	var length: int = _description.text.length()
	var is_over: bool = length > BugReporter.MAX_DESCRIPTION_CHARS
	_count.text = tr(&"TEXT_COUNT") % [length, BugReporter.MAX_DESCRIPTION_CHARS]
	_count.add_theme_color_override(&"font_color",
			MenuStyle.DANGER if is_over else MenuStyle.TEXT_DIM)
	_send_btn.disabled = _sending or _sent or is_over \
			or _description.text.strip_edges().is_empty()
	_send_btn.focus_mode = Control.FOCUS_NONE if _send_btn.disabled else Control.FOCUS_ALL


func _refresh_pad_hint(is_gamepad: bool) -> void:
	_pad_hint.visible = is_gamepad
	_pad_hint.text = tr(&"BUG_PAD_HINT") % ControllerGlyphs.joy_label(JOY_BUTTON_A)


# At _input, ahead of the field, which would take the pad's accept as a new line.
func _input(event: InputEvent) -> void:
	if not visible or not ControllerNav.active():
		return
	if _description.has_focus() and event.is_action_pressed(&"ui_accept"):
		_keyboard.open(tr(&"REPORT_BUG"), _description.text, _PAD_ENTRY_MAX_CHARS,
				focus_root(), true)
		get_viewport().set_input_as_handled()


func _on_keyboard_submitted(text: String) -> void:
	_description.text = text
	_refresh()  # a programmatic set doesn't emit
	if not _send_btn.disabled:
		ControllerNav.grab_focus(_send_btn)


func _on_send_pressed() -> void:
	_sending = true
	_status.text = tr(&"BUG_SENDING")
	_refresh()
	ControllerNav.grab_focus(_close_btn)
	_bug_reporter.submit(_description.text.strip_edges(), NetworkTelemetry.instance)


func _on_submit_completed(result: BugReporter.Result, _http_code: int) -> void:
	# The request outlives a scene change; the dialog doesn't.
	if not is_inside_tree():
		return
	_sending = false
	match result:
		BugReporter.Result.SUCCESS:
			_sent = true
			_status.text = tr(&"BUG_SENT")
			get_tree().create_timer(_THANKS_S).timeout.connect(_close_after_thanks)
		BugReporter.Result.RATE_LIMITED:
			_status.text = tr(&"BUG_TOO_SOON")
		BugReporter.Result.FAILED:
			_status.text = tr(&"BUG_FAILED")
	_refresh()


# Not when it has been closed and opened on a new report since.
func _close_after_thanks() -> void:
	if _sent:
		close()
