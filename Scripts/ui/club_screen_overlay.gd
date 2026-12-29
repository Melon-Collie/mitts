class_name ClubScreenOverlay
extends CanvasLayer
## A full screen over the lobby in the player's club's colors: its name on a
## banner, one thing in the middle, and a button back. Closes on that, its × and
## ui_cancel.

const _SURFACE := Color(0.024, 0.039, 0.071, 0.97)

var _root: Control = null
var _banner: PlayerBanner = null
var _done_btn: Button = null
var _focus_background: Control = null
var _focus_restore: Control = null


func _ready() -> void:
	layer = 20
	_build()
	visible = false


func close() -> void:
	if not visible:
		return
	visible = false
	ControllerNav.close_modal(_focus_background, _focus_restore)
	_focus_background = null
	_focus_restore = null


# What goes in the middle; the subclass's to make.
func _build_content() -> Control:
	return Control.new()


# `background` is the menu this covers, walled off from the pad while it is up.
func _show_for(club: int, title: String, background: Control) -> void:
	_banner.show_title(club, title)
	_focus_background = background
	_focus_restore = ControllerNav.focus_owner(self)
	visible = true
	ControllerNav.open_modal(_focus_background, self, _done_btn)


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.theme = MenuStyle.controller_focus_theme()
	_root.theme.default_font = MenuStyle.UI_FONT
	add_child(_root)
	var surface := ColorRect.new()
	surface.color = _SURFACE
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(surface)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.add_theme_constant_override(&"separation", 0)
	_root.add_child(column)
	_banner = PlayerBanner.new()
	_banner.close_pressed.connect(close)
	column.add_child(_banner)
	var middle := CenterContainer.new()
	middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(middle)
	middle.add_child(_build_content())

	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override(&"panel",
			MenuStyle.broadcast_panel(PlayerBanner.SIDE_PX, 12))
	column.add_child(strip)
	_done_btn = MenuStyle.popup_button(tr(&"TOURNAMENT_BRACKET_DONE"))
	MenuStyle.apply_primary_cta(_done_btn)
	_done_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_done_btn.pressed.connect(close)
	strip.add_child(_done_btn)
