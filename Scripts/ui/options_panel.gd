class_name OptionsPanel
extends Control

# The Options screen, full size over whatever opened it: the settings of one tab
# at a time, beside what the lit one does and a window onto the game behind, so
# an applied change to the picture is seen without leaving.
#
# Owns the tabs, the Apply/Defaults/Cancel footer, and the shared
# Apply/dirty-tracking machinery; each tab (OptionsTab subclass under
# Scripts/ui/options/) owns its own controls and its own slice of the settings
# dict. The screen merges every tab's read_controls() into one dictionary,
# compares it against the on-open snapshot to drive the Apply-enabled state, and
# writes it back to PlayerPrefs on Apply.
#
# A host adds it, calls open(), and watches visibility_changed: it closes itself.

const _TAB_KEYS: Array[StringName] = [
	&"OPTIONS_TAB_GAMEPLAY", &"OPTIONS_TAB_CAMERA", &"OPTIONS_TAB_VIDEO",
	&"OPTIONS_TAB_AUDIO", &"OPTIONS_TAB_CONTROLS", &"OPTIONS_TAB_ACCESSIBILITY",
]
const _SURFACE := Color(0.024, 0.039, 0.071, 0.97)
const _TAB_PX: float = 300.0
const _SIDE_COLUMN_PX: float = 560.0
const _GAP: int = 16
const _SCROLL_PX: int = 14   # reserved on every tab so columns line up scroll-or-not

var _banner: PlayerBanner = null
var _tab_bar: MenuTabs = null
var _info: OptionsInfoPanel = null
var _pages: Array[ScrollContainer] = []
var _tabs: Array[OptionsTab] = []
var _video_tab: OptionsVideoTab = null   # kept typed for the display-revert resync
var _status: Label = null
var _apply_btn: Button = null
var _original: Dictionary = {}
var _active_idx: int = 0
var _lit_row: OptionsRow = null
var _mark: Color = MenuStyle.TEAL


# The dimmed surround, all but the rectangle of `window`.
class Surround extends Control:
	const _FRAME_PX: float = 2.0
	var window: Control = null

	func _draw() -> void:
		var hole: Rect2 = get_global_transform().affine_inverse() * window.get_global_rect()
		draw_rect(Rect2(0.0, 0.0, size.x, hole.position.y), _SURFACE)
		draw_rect(Rect2(0.0, hole.end.y, size.x, size.y - hole.end.y), _SURFACE)
		draw_rect(Rect2(0.0, hole.position.y, hole.position.x, hole.size.y), _SURFACE)
		draw_rect(Rect2(hole.end.x, hole.position.y, size.x - hole.end.x, hole.size.y), _SURFACE)
		draw_rect(hole, MenuStyle.TEXT_SEP, false, _FRAME_PX)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = MenuStyle.controller_focus_theme()
	theme.default_font = MenuStyle.UI_FONT
	_build()
	_original = _snapshot()
	visible = false


func open() -> void:
	var club: int = PlayerDraft.from_prefs().color_slot
	_banner.show_title(club, tr(&"OPTIONS_TITLE"))
	_tab_bar.set_club(club)
	_mark = _banner.stripe_on(MenuStyle.SURFACE_ELEV)
	_original = _snapshot()
	_apply_values_to_controls(_original)
	visible = true
	_activate_tab(_active_idx)
	_focus_active_tab()


# Drops whatever was not applied.
func close() -> void:
	visible = false


# ── Input ────────────────────────────────────────────────────────────────────

# LB / RB cycle tabs — the console convention — so the pad doesn't have to walk
# the tab bar.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var delta: int = ControllerNav.bumper_tab_delta(event)
	if delta != 0:
		_activate_tab((_active_idx + delta + _tabs.size()) % _tabs.size())
		_focus_active_tab()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed(&"ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


# ── Construction ─────────────────────────────────────────────────────────────

func _build() -> void:
	var surround := Surround.new()
	surround.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surround.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(surround)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.add_theme_constant_override("separation", 0)
	add_child(column)
	_banner = PlayerBanner.new()
	_banner.close_pressed.connect(close)
	column.add_child(_banner)
	var titles: Array[String] = []
	for key: StringName in _TAB_KEYS:
		titles.append(tr(key))
	_tab_bar = MenuTabs.new(titles, _TAB_PX)
	_tab_bar.picked.connect(_activate_tab)
	for i: int in titles.size():
		SoundManager.wire_button(_tab_bar.button(i))
	column.add_child(_tab_bar)

	var page := MarginContainer.new()
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("margin_left", PlayerBanner.SIDE_PX)
	page.add_theme_constant_override("margin_right", PlayerBanner.SIDE_PX)
	page.add_theme_constant_override("margin_top", _GAP)
	page.add_theme_constant_override("margin_bottom", _GAP)
	column.add_child(page)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", _GAP)
	page.add_child(body)
	body.add_child(_build_settings())
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = _SIDE_COLUMN_PX
	side.add_theme_constant_override("separation", _GAP)
	body.add_child(side)
	surround.window = Control.new()
	surround.window.size_flags_vertical = Control.SIZE_EXPAND_FILL
	surround.window.mouse_filter = Control.MOUSE_FILTER_IGNORE
	side.add_child(surround.window)
	_info = OptionsInfoPanel.new()
	side.add_child(_info)
	for moved: Control in [surround.window, side, page]:
		moved.item_rect_changed.connect(surround.queue_redraw)
	column.add_child(_build_footer())


# Every tab in its own scroll viewport on the one panel; the tab bar shows one.
func _build_settings() -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", MenuStyle.broadcast_panel(14, 16))
	_video_tab = OptionsVideoTab.new()
	_tabs = [
		OptionsGameplayTab.new(),
		OptionsCameraTab.new(),
		_video_tab,
		OptionsAudioTab.new(),
		OptionsControlsTab.new(),
		OptionsAccessibilityTab.new(),
	]
	for tab: OptionsTab in _tabs:
		tab.build()
		tab.changed.connect(_update_apply_state)
		for row: OptionsRow in tab.rows():
			row.reached.connect(_light)
		var scroll: ScrollContainer = _scroll_wrap(tab)
		_pages.append(scroll)
		panel.add_child(scroll)
	return panel


func _scroll_wrap(content: Control) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# Keeps the pad's control in view as focus walks down a tall tab.
	scroll.follow_focus = true
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_right", _SCROLL_PX)
	margin.add_child(content)
	scroll.add_child(margin)
	return scroll


func _build_footer() -> Control:
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override("panel",
			MenuStyle.broadcast_panel(PlayerBanner.SIDE_PX, 12))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	strip.add_child(row)
	var defaults_btn: Button = _footer_button(tr(&"OPTIONS_DEFAULTS"), _on_reset_pressed)
	defaults_btn.tooltip_text = tr(&"OPTIONS_DEFAULTS_NOTE")
	row.add_child(defaults_btn)
	_status = LobbyRosterRow.label(16, MenuStyle.GOLD, MenuStyle.NAME_FONT)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_status)
	row.add_child(_footer_button(tr(&"EDITOR_CANCEL"), close))
	_apply_btn = _footer_button(tr(&"PLAYER_APPLY"), _on_apply_pressed)
	MenuStyle.apply_primary_cta(_apply_btn, 18)
	_apply_btn.disabled = true
	row.add_child(_apply_btn)
	return strip


func _footer_button(label: String, on_pressed: Callable) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = Vector2(160, 48)
	btn.add_theme_font_override("font", MenuStyle.NAME_FONT)
	btn.add_theme_font_size_override("font_size", 18)
	MenuStyle.apply_focus_ring(btn)
	SoundManager.wire_button(btn)
	btn.pressed.connect(on_pressed)
	return btn


# ── Tabs ─────────────────────────────────────────────────────────────────────

func _activate_tab(idx: int) -> void:
	_active_idx = idx
	for i: int in _pages.size():
		_pages[i].visible = i == idx
	_tab_bar.select(idx)
	_light(_tabs[idx].rows()[0])


func _light(row: OptionsRow) -> void:
	if _lit_row != null and _lit_row != row:
		_lit_row.set_lit(false, _mark)
	_lit_row = row
	row.set_lit(true, _mark)
	_info.show_row(row)


# The pad lands in the settings, not on the banner's close button.
func _focus_active_tab() -> void:
	ControllerNav.focus_first(_pages[_active_idx])


# ── Settings ─────────────────────────────────────────────────────────────────

# The live PlayerPrefs values at open time — the baseline the dirty-compare
# reads against. Keys must match the union of every tab's
# read_controls(), which test_options_snapshot_keys.gd holds.
func _snapshot() -> Dictionary:
	return {
		"window_mode": PlayerPrefs.window_mode,
		"resolution": PlayerPrefs.resolution,
		"display_monitor": PlayerPrefs.display_monitor,
		"vsync_mode": PlayerPrefs.vsync_mode,
		"fps_cap_index": PlayerPrefs.fps_cap_index,
		"show_fps": PlayerPrefs.show_fps,
		"gamma": PlayerPrefs.gamma,
		"color_grade_preset": PlayerPrefs.color_grade_preset,
		"gi_mode": PlayerPrefs.gi_mode,
		"shadow_quality": PlayerPrefs.shadow_quality,
		"crowd_density": PlayerPrefs.crowd_density,
		"ice_scratches_enabled": PlayerPrefs.ice_scratches_enabled,
		"arena_ads_enabled": PlayerPrefs.arena_ads_enabled,
		"puck_shadow_enabled": PlayerPrefs.puck_shadow_enabled,
		"player_shadows_enabled": PlayerPrefs.player_shadows_enabled,
		"animation_detail": PlayerPrefs.animation_detail,
		"volumetric_fog_enabled": PlayerPrefs.volumetric_fog_enabled,
		"reflections_enabled": PlayerPrefs.reflections_enabled,
		"ambient_occlusion_enabled": PlayerPrefs.ambient_occlusion_enabled,
		"render_scale": PlayerPrefs.render_scale,
		"scaling_3d_mode": PlayerPrefs.scaling_3d_mode,
		"anti_aliasing_mode": PlayerPrefs.anti_aliasing_mode,
		"master_volume": PlayerPrefs.master_volume,
		"sfx_volume": PlayerPrefs.sfx_volume,
		"ui_volume": PlayerPrefs.ui_volume,
		"arena_volume": PlayerPrefs.arena_volume,
		"organ_volume": PlayerPrefs.organ_volume,
		"master_muted": PlayerPrefs.master_muted,
		"mute_when_unfocused": PlayerPrefs.mute_when_unfocused,
		"shot_power_sensitivity": PlayerPrefs.shot_power_sensitivity,
		"disable_gamepad": PlayerPrefs.disable_gamepad,
		"confine_mouse": PlayerPrefs.confine_mouse,
		"cursor_style": PlayerPrefs.cursor_style,
		"cursor_color": PlayerPrefs.cursor_color,
		"cursor_size": PlayerPrefs.cursor_size,
		"attack_up": PlayerPrefs.attack_up,
		"ring_color_self": PlayerPrefs.ring_color_self,
		"ring_color_team": PlayerPrefs.ring_color_team,
		"ring_color_enemy": PlayerPrefs.ring_color_enemy,
		"self_beacon_mode": PlayerPrefs.self_beacon_mode,
		"carrier_ring_cue_enabled": PlayerPrefs.carrier_ring_cue_enabled,
		"possession_pulse_enabled": PlayerPrefs.possession_pulse_enabled,
		"loose_puck_halo_enabled": PlayerPrefs.loose_puck_halo_enabled,
		"teammate_pings_enabled": PlayerPrefs.teammate_pings_enabled,
		"defensive_guide_enabled": PlayerPrefs.defensive_guide_enabled,
		"freeplay_goalie_difficulty": PlayerPrefs.freeplay_goalie_difficulty,
		"locale": PlayerPrefs.locale,
		"screen_flash": PlayerPrefs.screen_flash,
		"screen_shake": PlayerPrefs.screen_shake,
		"camera_tilt_deg": PlayerPrefs.camera_tilt_deg,
		"fov": PlayerPrefs.fov,
		"camera_distance": PlayerPrefs.camera_distance,
		"camera_mode": PlayerPrefs.camera_mode,
		"minimap_enabled": PlayerPrefs.minimap_enabled,
		"hud_scale": PlayerPrefs.hud_scale,
		"share_gameplay_stats": PlayerPrefs.share_gameplay_stats,
		"bindings": PlayerPrefs.bindings.duplicate(true),
		"pad_bindings": PlayerPrefs.pad_bindings.duplicate(true),
	}

# The current control state, merged across every tab. Its key set equals
# _snapshot()'s (the tabs partition the keys), so the two compare directly.
func _read_controls() -> Dictionary:
	var merged: Dictionary = {}
	for tab: OptionsTab in _tabs:
		merged.merge(tab.read_controls())
	return merged

func _update_apply_state() -> void:
	var changed: bool = _read_controls() != _original
	var trouble: String = ""
	for tab: OptionsTab in _tabs:
		if trouble.is_empty():
			trouble = tab.problem()
	_apply_btn.disabled = not changed or not trouble.is_empty()
	_status.text = tr(&"EDIT_PENDING_NOTE") if changed and trouble.is_empty() else trouble
	_status.add_theme_color_override("font_color",
			MenuStyle.GOLD if trouble.is_empty() else MenuStyle.DANGER)

func _on_apply_pressed() -> void:
	var c: Dictionary = _read_controls()
	# Capture the pre-apply display state so a revert dialog can roll back a window
	# mode / resolution / monitor change that left the screen unusable.
	var display_changed: bool = (
		c.window_mode != _original.window_mode
		or c.resolution != _original.resolution
		or c.display_monitor != _original.display_monitor)
	var prev_mode: int = _original.window_mode
	var prev_res: Vector2i = _original.resolution
	var prev_mon: int = _original.display_monitor
	PlayerPrefs.window_mode = c.window_mode
	PlayerPrefs.resolution = c.resolution
	PlayerPrefs.display_monitor = c.display_monitor
	PlayerPrefs.vsync_mode = c.vsync_mode
	PlayerPrefs.fps_cap_index = c.fps_cap_index
	PlayerPrefs.show_fps = c.show_fps
	PlayerPrefs.gamma = c.gamma
	PlayerPrefs.color_grade_preset = c.color_grade_preset
	PlayerPrefs.gi_mode = c.gi_mode
	PlayerPrefs.shadow_quality = c.shadow_quality
	PlayerPrefs.crowd_density = c.crowd_density
	PlayerPrefs.ice_scratches_enabled = c.ice_scratches_enabled
	PlayerPrefs.arena_ads_enabled = c.arena_ads_enabled
	PlayerPrefs.puck_shadow_enabled = c.puck_shadow_enabled
	PlayerPrefs.player_shadows_enabled = c.player_shadows_enabled
	PlayerPrefs.animation_detail = c.animation_detail
	PlayerPrefs.volumetric_fog_enabled = c.volumetric_fog_enabled
	PlayerPrefs.reflections_enabled = c.reflections_enabled
	PlayerPrefs.ambient_occlusion_enabled = c.ambient_occlusion_enabled
	PlayerPrefs.render_scale = c.render_scale
	PlayerPrefs.scaling_3d_mode = c.scaling_3d_mode
	PlayerPrefs.anti_aliasing_mode = c.anti_aliasing_mode
	PlayerPrefs.master_volume = c.master_volume
	PlayerPrefs.sfx_volume = c.sfx_volume
	PlayerPrefs.ui_volume = c.ui_volume
	PlayerPrefs.arena_volume = c.arena_volume
	PlayerPrefs.organ_volume = c.organ_volume
	PlayerPrefs.master_muted = c.master_muted
	PlayerPrefs.mute_when_unfocused = c.mute_when_unfocused
	PlayerPrefs.shot_power_sensitivity = c.shot_power_sensitivity
	PlayerPrefs.disable_gamepad = c.disable_gamepad
	# The keyboard-only gate may have flipped — re-broadcast so is_gamepad_active()'s
	# new value reaches the device-aware UI (rings, prompts) without new input.
	InputDeviceTracker.notify_gate_changed()
	PlayerPrefs.confine_mouse = c.confine_mouse
	PlayerPrefs.cursor_style = c.cursor_style
	PlayerPrefs.cursor_color = c.cursor_color
	PlayerPrefs.cursor_size = c.cursor_size
	PlayerPrefs.attack_up = c.attack_up
	PlayerPrefs.ring_color_self = c.ring_color_self
	PlayerPrefs.ring_color_team = c.ring_color_team
	PlayerPrefs.ring_color_enemy = c.ring_color_enemy
	PlayerPrefs.self_beacon_mode = c.self_beacon_mode
	PlayerPrefs.carrier_ring_cue_enabled = c.carrier_ring_cue_enabled
	PlayerPrefs.possession_pulse_enabled = c.possession_pulse_enabled
	PlayerPrefs.loose_puck_halo_enabled = c.loose_puck_halo_enabled
	PlayerPrefs.teammate_pings_enabled = c.teammate_pings_enabled
	PlayerPrefs.defensive_guide_enabled = c.defensive_guide_enabled
	PlayerPrefs.freeplay_goalie_difficulty = c.freeplay_goalie_difficulty
	PlayerPrefs.locale = c.locale
	PlayerPrefs.screen_flash = c.screen_flash
	PlayerPrefs.screen_shake = c.screen_shake
	PlayerPrefs.camera_tilt_deg = c.camera_tilt_deg
	PlayerPrefs.fov = c.fov
	PlayerPrefs.camera_distance = c.camera_distance
	PlayerPrefs.camera_mode = c.camera_mode
	PlayerPrefs.minimap_enabled = c.minimap_enabled
	PlayerPrefs.hud_scale = c.hud_scale
	if PlayerPrefs.share_gameplay_stats != c.share_gameplay_stats:
		NetworkManager.send_stat_sharing(c.share_gameplay_stats)
		PlayerPrefs.stat_sharing_answered = true
	PlayerPrefs.share_gameplay_stats = c.share_gameplay_stats
	PlayerPrefs.bindings = (c.bindings as Dictionary).duplicate(true)
	PlayerPrefs.pad_bindings = (c.pad_bindings as Dictionary).duplicate(true)
	PlayerPrefs.apply_audio()
	PlayerPrefs.apply_video()
	PlayerPrefs.apply_input()
	PlayerPrefs.apply_cursor()
	PlayerPrefs.apply_bindings()
	PlayerPrefs.apply_locale()
	PlayerPrefs.save()
	# Live-apply the free-play goalie tier to the running goalies — free play has
	# no match reload, so this is how the dropdown takes effect (no-op elsewhere).
	GameManager.refresh_freeplay_goalie_difficulty()
	_original = _snapshot()
	_update_apply_state()
	if display_changed:
		_show_display_revert_dialog(prev_mode, prev_res, prev_mon)

# Spawns a 15-second "Keep these display settings?" confirmation after a window
# mode / resolution / monitor change. Lives at the scene-tree root so it stays
# reachable regardless of the Options screen; on timeout or "Revert" it restores
# the prior display values, re-applies, and resyncs the panel so an open one
# doesn't show stale settings.
func _show_display_revert_dialog(prev_mode: int, prev_res: Vector2i, prev_mon: int) -> void:
	var dialog := DisplayRevertDialog.new()
	var revert := func() -> void:
		PlayerPrefs.window_mode = prev_mode
		PlayerPrefs.resolution = prev_res
		PlayerPrefs.display_monitor = prev_mon
		PlayerPrefs.apply_video()
		PlayerPrefs.save()
		if is_instance_valid(self):
			_video_tab.resync_display_from_prefs()
			_original = _snapshot()
			_update_apply_state()
	get_tree().root.add_child(dialog)
	dialog.open(15.0, revert, self)

# Reverts every control to its factory default (the same values PlayerPrefs
# initializes to), as a preview only — nothing is written until Apply. Bindings reset to the project defaults
# captured at load.
func _on_reset_pressed() -> void:
	_apply_values_to_controls(_defaults())

# The factory-default control values. No `locale` key by design: Defaults leaves
# the language alone.
func _defaults() -> Dictionary:
	return {
		"window_mode": PlayerPrefs.WINDOW_MODE_BORDERLESS,
		"resolution": PlayerPrefs.RESOLUTION_DEFAULT,
		"display_monitor": -1,
		"vsync_mode": PlayerPrefs.VSYNC_ENABLED,
		"fps_cap_index": 5,
		"show_fps": false,
		"gamma": 1.0,
		"color_grade_preset": PlayerPrefs.COLOR_GRADE_BROADCAST,
		"gi_mode": PlayerPrefs.GI_MODE_OFF,
		"shadow_quality": PlayerPrefs.SHADOW_QUALITY_HIGH,
		"crowd_density": PlayerPrefs.CROWD_DENSITY_HIGH,
		"ice_scratches_enabled": true,
		"arena_ads_enabled": false,
		"puck_shadow_enabled": true,
		"player_shadows_enabled": true,
		"animation_detail": SkaterAnimationLod.DETAIL_BALANCED,
		"volumetric_fog_enabled": false,
		"reflections_enabled": true,
		"ambient_occlusion_enabled": true,
		"render_scale": 1.0,
		"scaling_3d_mode": PlayerPrefs.SCALING_3D_BILINEAR,
		"anti_aliasing_mode": PlayerPrefs.AA_MSAA_2X,
		"master_volume": 0.5,
		"sfx_volume": 1.0,
		"ui_volume": 1.0,
		"arena_volume": 1.0,
		"organ_volume": 1.0,
		"master_muted": false,
		"mute_when_unfocused": true,
		"shot_power_sensitivity": 1.0,
		"disable_gamepad": false,
		"confine_mouse": true,
		"cursor_style": PlayerPrefs.CURSOR_STYLE_DOT,
		"cursor_color": Color(1.0, 0.45, 0.1),
		"cursor_size": 28,
		"attack_up": false,
		"ring_color_self": MenuStyle.HUD_RING_SELF,
		"ring_color_team": MenuStyle.HUD_RING_TEAM,
		"ring_color_enemy": MenuStyle.HUD_RING_ENEMY,
		"self_beacon_mode": PlayerPrefs.BEACON_MODE_SMART,
		"carrier_ring_cue_enabled": true,
		"possession_pulse_enabled": true,
		"loose_puck_halo_enabled": true,
		"teammate_pings_enabled": true,
		"defensive_guide_enabled": true,
		"freeplay_goalie_difficulty": GoalieSkillProfile.Difficulty.EASY,
		"screen_flash": true,
		"screen_shake": true,
		"camera_tilt_deg": PlayerPrefs.CAMERA_TILT_DEFAULT,
		"fov": 50.0,
		"camera_distance": 1.0,
		"camera_mode": PlayerPrefs.CAMERA_MODE_DYNAMIC,
		"minimap_enabled": true,
		"hud_scale": 1.0,
		# A privacy choice has no default to go back to.
		"share_gameplay_stats": PlayerPrefs.share_gameplay_stats,
		"bindings": PlayerPrefs.default_bindings.duplicate(true),
		"pad_bindings": PlayerPrefs.PAD_DEFAULT_BUTTONS.duplicate(true),
	}

# Pushes a values dictionary (shaped like _snapshot / _read_controls) into every
# tab. Each tab reads only its own keys.
func _apply_values_to_controls(v: Dictionary) -> void:
	for tab: OptionsTab in _tabs:
		tab.apply_values(v)
	_update_apply_state()
