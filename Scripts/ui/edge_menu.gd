class_name EdgeMenu
extends CanvasLayer

# A menu down the right edge over the rink: rows that light one at a time in the
# player's club colors, and a footer with the close hint, Report Bug and the
# version. SideMenu, PauseMenu and ReplayMenu fill it.

signal opened
signal closed
# The HUD owns the dialog, which its mouse-only bug icon opens too.
signal bug_report_requested

const PANEL_WIDTH: float = 440.0

const _BG_ALPHA: float = 0.94
# The dimming of the ice beside the panel, fading out this far from it.
const _SHADE_WIDTH: float = 200.0
const _SHADE_ALPHA: float = 0.32
# The whole of the ice behind a menu that stops the pointer (_add_dim).
const _DIM := Color(MenuStyle.SCRIM, 0.35)
const _SLIDE_PX: float = 70.0
const _SLIDE_S: float = 0.2

var _root: Control = null
var _panel: PanelContainer = null
# What the panel holds, top to bottom.
var _column: VBoxContainer = null
var _slide: Tween = null
# Everything that lights, top to bottom.
var _items: Array[SideMenuItem] = []
var _lit: SideMenuItem = null
# What the pad last had focus on, so closing a popup returns focus there rather
# than to the top of the list.
var _last_focus: Control = null
# Re-resolved to the active device (ESC ↔ back button) on a mid-session swap.
var _close_hint_label: Label = null


func _init() -> void:
	layer = 20
	visible = false
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = MenuStyle.ui_theme()
	add_child(_root)
	_root.add_child(_build_shade())

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(MenuStyle.BROADCAST_BG, _BG_ALPHA)
	# Drawn past the screen's edge, for the slide.
	panel_style.expand_margin_right = _SLIDE_PX
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override(&"panel", panel_style)
	_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_panel.offset_left = -PANEL_WIDTH
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_panel)
	_column = VBoxContainer.new()
	_column.add_theme_constant_override(&"separation", 0)
	_panel.add_child(_column)


# The panel, handed to a dialog that opens OVER this menu so it can wall focus off
# from the rows behind it.
func focus_root() -> Control:
	return _panel


func _set_open(on: bool) -> void:
	visible = on
	if on:
		_slide_in()
		opened.emit()
	else:
		_light(null)
		closed.emit()


func _slide_in() -> void:
	if _slide != null:
		_slide.kill()
	_panel.offset_left = -PANEL_WIDTH + _SLIDE_PX
	_panel.offset_right = _SLIDE_PX
	_root.modulate.a = 0.0
	_slide = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_slide.tween_property(_panel, "offset_left", -PANEL_WIDTH, _SLIDE_S)
	_slide.tween_property(_panel, "offset_right", 0.0, _SLIDE_S)
	_slide.tween_property(_root, "modulate:a", 1.0, _SLIDE_S)


func _return_focus_to_menu() -> void:
	ControllerNav.grab_focus(_last_focus if _last_focus != null else _items[0])


func _wear(club: int) -> void:
	for item: SideMenuItem in _items:
		if item is SideMenuRow:
			(item as SideMenuRow).set_club(club)


func _add_row(title: String, rank: SideMenuRow.Rank, handler: Callable) -> SideMenuRow:
	var row := SideMenuRow.new(title, rank)
	_add_item(row, handler)
	return row


func _add_item(item: SideMenuItem, handler: Callable) -> void:
	item.pressed.connect(handler)
	item.pointed.connect(_light)
	item.unpointed.connect(_on_item_unpointed)
	item.focus_entered.connect(func() -> void: _last_focus = item)
	_items.append(item)
	_column.add_child(item)


# Lights one item and puts out the one before it; null leaves none lit.
func _light(item: SideMenuItem) -> void:
	if item == _lit:
		return
	if _lit != null:
		_lit.set_lit(false)
	_lit = item
	if _lit != null:
		_lit.set_lit(true)


# The pad's place stays lit while the pointer it isn't using leaves the item.
func _on_item_unpointed(item: SideMenuItem) -> void:
	if item == _lit and not (item.has_focus() and ControllerNav.active()):
		_light(null)


func _add_gap(height: float) -> void:
	var gap := Control.new()
	gap.custom_minimum_size.y = height
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(gap)


# Dims the ice, and keeps the pointer off whatever is under the menu.
func _add_dim() -> void:
	var dim := ColorRect.new()
	dim.color = _DIM
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(dim)
	_root.move_child(dim, 0)


# The menu is off while Options is up: its window onto the game would otherwise
# show it.
func _add_options() -> OptionsPanel:
	var panel := OptionsPanel.new()
	panel.visibility_changed.connect(func() -> void:
		_root.visible = not panel.visible
		if visible and _root.visible:
			_return_focus_to_menu())
	add_child(panel)
	return panel


# Pushes what is added after it to the bottom of the panel.
func _add_spacer() -> void:
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(spacer)


static func _build_shade() -> TextureRect:
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(MenuStyle.SCRIM, 0.0),
			Color(MenuStyle.SCRIM, _SHADE_ALPHA)])
	var across := GradientTexture2D.new()
	across.gradient = ramp
	across.fill_to = Vector2(1.0, 0.0)
	var shade := TextureRect.new()
	shade.texture = across
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	shade.offset_left = -PANEL_WIDTH - _SHADE_WIDTH
	shade.offset_right = -PANEL_WIDTH
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return shade


func _add_footer() -> void:
	var strip := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(MenuStyle.SURFACE_INPUT, 0.6)
	style.border_color = MenuStyle.BROADCAST_BORDER_T
	style.border_width_top = 1
	style.expand_margin_right = _SLIDE_PX
	style.content_margin_left = SideMenuRow.LEFT_PX
	style.content_margin_right = 24.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	strip.add_theme_stylebox_override(&"panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	strip.add_child(row)

	var close_chip: PanelContainer = ControllerGlyphs.chip(_close_hint_text())
	_close_hint_label = close_chip.get_child(0) as Label
	row.add_child(close_chip)
	InputDeviceTracker.device_changed.connect(_refresh_device_prompt)
	var close_label: Label = LobbyRosterRow.label(13, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	close_label.text = tr(&"MENU_CLOSE")
	close_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(close_label)

	# The pad's ONLY route to the reporter — the HUD's bug icon is a mouse
	# affordance with a deliberately invisible focus ring.
	var bug_btn := Button.new()
	bug_btn.text = tr(&"REPORT_BUG")
	bug_btn.flat = true
	bug_btn.add_theme_font_size_override(&"font_size", 13)
	bug_btn.add_theme_color_override(&"font_color", MenuStyle.TEXT_DIM)
	bug_btn.add_theme_color_override(&"font_hover_color", MenuStyle.TEAL_HOVER)
	MenuStyle.apply_focus_ring(bug_btn)
	bug_btn.pressed.connect(func() -> void: bug_report_requested.emit())
	SoundManager.wire_button(bug_btn)
	row.add_child(bug_btn)

	var version_label: Label = LobbyRosterRow.label(13, MenuStyle.TEXT_MUTED, MenuStyle.UI_FONT)
	version_label.text = "v%s" % BuildInfo.VERSION
	row.add_child(version_label)
	_column.add_child(strip)


# Close-hint label for the active device: keyboard ESC, else the pad's back button
# (brand-aware — B on Xbox, ○ on PlayStation).
func _close_hint_text() -> String:
	return ControllerGlyphs.prompt(tr(&"MENU_CLOSE_KEY"), ControllerGlyphs.joy_label(JOY_BUTTON_B))


func _refresh_device_prompt(_is_gamepad: bool) -> void:
	_close_hint_label.text = _close_hint_text()
