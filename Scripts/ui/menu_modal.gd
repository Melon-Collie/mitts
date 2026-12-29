class_name MenuModal
extends CanvasLayer

# A titled panel over a menu: a scrim, a heading and a × on a band in a club's
# colors (the player's, unless _worn_club says another), and a body to fill. Closes on the × and on ui_cancel, and keeps the
# pad off the menu behind it.

const _BAND_PX: float = 84.0
const _BAND_STRIPE_PX: float = 5.0
const _BAND_CREST_PX: float = 190.0
const _BAND_CREST_STRENGTH: float = 0.4
const _SIDE_PX: int = 28
const _PAD_PX: int = 24

var _root: Control = null
var _scrim: ColorRect = null
var _band: ClubBanner = null
var _title: Label = null
var _note: Label = null
var _body: VBoxContainer = null
var _close_btn: Button = null
var _focus_background: Control = null
var _focus_restore: Control = null


func _init() -> void:
	layer = 20
	visible = false
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.theme = MenuStyle.controller_focus_theme()
	add_child(_root)

	_scrim = ColorRect.new()
	_scrim.color = MenuStyle.SCRIM
	_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_scrim)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", MenuStyle.broadcast_panel(0, 0))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_root.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 0)
	panel.add_child(column)
	_build_band()
	column.add_child(_band)
	var margin := MarginContainer.new()
	for side: StringName in [&"margin_left", &"margin_right"]:
		margin.add_theme_constant_override(side, _SIDE_PX)
	for side: StringName in [&"margin_top", &"margin_bottom"]:
		margin.add_theme_constant_override(side, _PAD_PX)
	column.add_child(margin)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override(&"separation", 16)
	margin.add_child(_body)


func _build_band() -> void:
	_band = ClubBanner.new(_BAND_CREST_PX, _BAND_STRIPE_PX, _BAND_CREST_STRENGTH)
	_band.custom_minimum_size.y = _BAND_PX
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = _SIDE_PX
	row.offset_right = -_SIDE_PX
	row.offset_bottom = -_BAND_STRIPE_PX
	_band.add_child(row)
	var lettering: VBoxContainer = LobbyRosterRow.column()
	lettering.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lettering)
	_title = LobbyRosterRow.label(40, Color.WHITE, MenuStyle.display_font_spaced())
	_title.uppercase = true
	lettering.add_child(_title)
	_note = LobbyRosterRow.label(14, Color.WHITE, MenuStyle.NAME_FONT)
	lettering.add_child(_note)
	_close_btn = PlayerBanner.close_button_on_club()
	_close_btn.pressed.connect(close)
	row.add_child(_close_btn)


# What a question asked over this popup walls the pad off from.
func focus_root() -> Control:
	return _root


# `background` is the menu this covers, `first` what the pad lands on (null: the ×).
func _show_over(background: Control, first: Control = null) -> void:
	_note.visible = not _note.text.is_empty()
	_wear_club()
	_focus_background = background
	_focus_restore = ControllerNav.focus_owner(self)
	visible = true
	ControllerNav.open_modal(background, self, first if first != null else _close_btn)


func _worn_club() -> int:
	return PlayerDraft.from_prefs().color_slot


func _wear_club() -> void:
	_band.set_club(_worn_club())
	for label: Label in [_title, _note]:
		label.add_theme_color_override(&"font_color", _band.ink())


# For a popup that holds nothing to lose: a click outside the panel closes it too.
func _close_on_outside_click() -> void:
	_scrim.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.is_pressed():
			close())


func close() -> void:
	if not visible:
		return
	visible = false
	ControllerNav.close_modal(_focus_background, _focus_restore)
	_focus_background = null
	_focus_restore = null


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
