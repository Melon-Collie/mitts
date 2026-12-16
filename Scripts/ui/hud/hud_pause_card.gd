class_name HudPauseCard
extends Node

# The card over a paused match, and the way to the menu through one: the HUD's
# own Escape handler is frozen with the tree, so this one runs through it.

signal menu_requested

var _root: Control = null
var _title_label: Label = null
var _detail_label: Label = null
var _resume_at_ms: int = -1


func build(scale_root: Control) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := CenterContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root = root
	scale_root.add_child(root)

	var style := StyleBoxFlat.new()
	style.bg_color = MenuStyle.BROADCAST_BG
	style.set_corner_radius_all(4)
	style.anti_aliasing = false
	style.set_content_margin(SIDE_LEFT, 40)
	style.set_content_margin(SIDE_RIGHT, 40)
	style.set_content_margin(SIDE_TOP, 16)
	style.set_content_margin(SIDE_BOTTOM, 16)
	style.set_border_width_all(2)
	style.border_color = MenuStyle.BROADCAST_BORDER_T

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)

	_title_label = HudChrome.lbl("", 40, MenuStyle.BROADCAST_CREAM)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_title_label)

	_detail_label = HudChrome.lbl("", 18, MenuStyle.BROADCAST_DIM)
	_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_detail_label)

	root.visible = false
	set_process(false)


# `host_name` is empty on the host's own card.
func show_paused(host_name: String) -> void:
	_resume_at_ms = -1
	set_process(false)
	_title_label.text = tr(&"PAUSE_MENU_PAUSED")
	_detail_label.text = "" if host_name.is_empty() else tr(&"PAUSE_CARD_BY_HOST") % host_name
	_detail_label.visible = not _detail_label.text.is_empty()
	_root.visible = true


func show_countdown(seconds: float) -> void:
	_resume_at_ms = Time.get_ticks_msec() + roundi(seconds * 1000.0)
	_detail_label.visible = true
	_root.visible = true
	set_process(true)
	_process(0.0)


func hide_card() -> void:
	_resume_at_ms = -1
	set_process(false)
	_root.visible = false


func is_showing() -> bool:
	return _root.visible


func detail_text() -> String:
	return _detail_label.text


func _process(_delta: float) -> void:
	var left: int = maxi(ceili((_resume_at_ms - Time.get_ticks_msec()) / 1000.0), 1)
	var text: String = tr(&"PAUSE_CARD_RESUMING") % left
	if _detail_label.text != text:
		_detail_label.text = text


# Keyboard Escape or the pad's Start, as the HUD opens the menu in live play.
func _unhandled_input(event: InputEvent) -> void:
	if not _root.visible:
		return
	var kb_open: bool = event.is_action_pressed(&"ui_cancel") and not (event is InputEventJoypadButton)
	var pad_open: bool = event is InputEventJoypadButton and event.pressed \
			and (event as InputEventJoypadButton).button_index == JOY_BUTTON_START
	if kb_open or pad_open:
		menu_requested.emit()
