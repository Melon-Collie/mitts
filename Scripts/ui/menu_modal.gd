class_name MenuModal
extends CanvasLayer

# A titled panel over a menu: a scrim, a heading, a × and a body to fill. Closes
# on the × and on ui_cancel, and keeps the pad off the menu behind it.

var _title: Label = null
var _note: Label = null
var _body: VBoxContainer = null
var _close_btn: Button = null
var _focus_background: Control = null
var _focus_restore: Control = null


func _init() -> void:
	layer = 20
	visible = false
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = MenuStyle.controller_focus_theme()
	add_child(root)

	var scrim := ColorRect.new()
	scrim.color = MenuStyle.SCRIM
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(scrim)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", MenuStyle.panel())
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	root.add_child(panel)

	_body = VBoxContainer.new()
	_body.add_theme_constant_override(&"separation", 16)
	panel.add_child(_body)

	var header := HBoxContainer.new()
	_body.add_child(header)
	_title = Label.new()
	MenuStyle.apply_heading(_title)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_close_btn = MenuStyle.close_button()
	_close_btn.pressed.connect(close)
	SoundManager.wire_button(_close_btn)
	header.add_child(_close_btn)

	_note = Label.new()
	_note.add_theme_font_size_override(&"font_size", 14)
	_note.add_theme_color_override(&"font_color", MenuStyle.TEXT_DIM)
	_body.add_child(_note)


# `background` is the menu this covers, `first` what the pad lands on (null: the ×).
func _show_over(background: Control, first: Control = null) -> void:
	_note.visible = not _note.text.is_empty()
	_focus_background = background
	_focus_restore = ControllerNav.focus_owner(self)
	visible = true
	ControllerNav.open_modal(background, self, first if first != null else _close_btn)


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
