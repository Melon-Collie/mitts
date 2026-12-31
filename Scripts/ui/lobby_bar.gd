class_name LobbyBar
extends PanelContainer

# The strip along the bottom of the lobby: the way out, asking friends in, where the match is played
# and who may come in, the match in one line (which opens its settings), who is
# watching, and the one loud button, Start for the host and Ready for everyone else.

signal back_pressed
signal invite_pressed
signal settings_pressed
signal spectate_pressed
signal fill_pressed
signal main_pressed

const _HEIGHT: float = 92.0
const _BG_ALPHA: float = 0.9

# Null for a guest, who cannot change it.
var visibility_picker: LobbyVisibilityPicker = null
# Null for a guest too.
var host_picker: LobbyHostPicker = null

var _summary: Label = null
var _watching: Label = null
var _spectate_btn: Button = null
var _fill_btn: Button = null
var _main_btn: Button = null


# A season or a tournament (not `custom`) is never public and fills its own bots.
func _init(is_host: bool, custom: bool) -> void:
	custom_minimum_size.y = _HEIGHT
	var style := StyleBoxFlat.new()
	style.bg_color = Color(MenuStyle.BROADCAST_BG, _BG_ALPHA)
	style.border_color = MenuStyle.BROADCAST_BORDER_T
	style.border_width_top = 1
	style.content_margin_left = 40
	style.content_margin_right = 40
	style.content_margin_top = 14
	style.content_margin_bottom = 14
	add_theme_stylebox_override(&"panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 24)
	add_child(row)

	var left_column := VBoxContainer.new()
	left_column.alignment = BoxContainer.ALIGNMENT_CENTER
	left_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(left_column)
	var left := _side(left_column, BoxContainer.ALIGNMENT_BEGIN)
	var back := _button(tr(&"LOBBY_BACK"))
	back.pressed.connect(back_pressed.emit)
	left.add_child(back)
	var invite := _button(tr(&"LOBBY_INVITE"))
	invite.disabled = not SteamManager.is_available
	invite.pressed.connect(invite_pressed.emit)
	left.add_child(invite)
	if is_host:
		host_picker = LobbyHostPicker.new(custom)
		left.add_child(host_picker)
		visibility_picker = LobbyVisibilityPicker.new(custom)
		left.add_child(visibility_picker)
		left_column.add_child(visibility_picker.hint)

	row.add_child(_build_settings_button())

	var right := _side(row, BoxContainer.ALIGNMENT_END)
	_watching = Label.new()
	_watching.add_theme_font_size_override(&"font_size", 12)
	_watching.add_theme_color_override(&"font_color", MenuStyle.TEXT_DIM)
	_watching.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_watching.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_watching.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_watching.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_watching.mouse_filter = Control.MOUSE_FILTER_PASS
	right.add_child(_watching)
	_spectate_btn = _button(tr(&"LOBBY_SPECTATE"))
	_spectate_btn.pressed.connect(spectate_pressed.emit)
	right.add_child(_spectate_btn)
	if is_host and custom:
		_fill_btn = _button(tr(&"LOBBY_FILL_BOTS"))
		_fill_btn.pressed.connect(fill_pressed.emit)
		right.add_child(_fill_btn)
	_main_btn = _button("")
	_main_btn.custom_minimum_size.x = 190.0
	MenuStyle.apply_primary_cta(_main_btn)
	_main_btn.pressed.connect(main_pressed.emit)
	right.add_child(_main_btn)


func main_button() -> Button:
	return _main_btn


func show_main(text: String, pressable: bool, shown: bool = true) -> void:
	_main_btn.text = text.to_upper()
	_main_btn.disabled = not pressable
	_main_btn.modulate.a = 1.0 if pressable else 0.5
	_main_btn.visible = shown


func show_summary(text: String) -> void:
	_summary.text = text


func show_can_fill(can_fill: bool) -> void:
	if _fill_btn != null:
		_fill_btn.disabled = not can_fill


func show_spectators(names: Array[String], may_join: bool, has_room: bool) -> void:
	_watching.text = "" if names.is_empty() else tr(&"LOBBY_WATCHING") % ", ".join(names)
	_watching.tooltip_text = _watching.text
	_spectate_btn.visible = may_join
	_spectate_btn.disabled = not has_room


func _build_settings_button() -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(480.0, 0.0)
	MenuStyle.apply_focus_ring(btn)
	SoundManager.wire_button(btn)
	btn.pressed.connect(settings_pressed.emit)
	var lines: VBoxContainer = LobbyRosterRow.column()
	lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lines.add_theme_constant_override(&"separation", 1)
	btn.add_child(lines)
	var caption: Label = LobbyRosterRow.label(11, MenuStyle.TEXT_DIM, MenuStyle.name_font_spaced())
	caption.text = tr(&"LOBBY_SETTINGS").to_upper()
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lines.add_child(caption)
	_summary = LobbyRosterRow.label(20, MenuStyle.TEXT_BODY, MenuStyle.NAME_FONT)
	_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lines.add_child(_summary)
	return btn


# Both sides stretch alike, which keeps the match line in the middle.
static func _side(row: BoxContainer, align: BoxContainer.AlignmentMode) -> HBoxContainer:
	var side := HBoxContainer.new()
	side.alignment = align
	side.add_theme_constant_override(&"separation", 14)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(side)
	return side


static func _button(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(130, 44)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	MenuStyle.wire_hover_scale(btn)
	SoundManager.wire_button(btn)
	MenuStyle.apply_focus_ring(btn)
	return btn
