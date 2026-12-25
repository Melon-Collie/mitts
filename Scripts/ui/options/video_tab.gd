class_name OptionsVideoTab
extends OptionsTab

# Video tab — display mode, image adjustments, and performance/quality knobs.
# Owns the resolution/monitor population logic, the upscaling/AA compatibility
# gating, and resync_display_from_prefs() (called by the parent's revert dialog).
#
# Each row's impact is read from tools/graphics_cost.gd's table
# (docs/performance-findings.md → *What each Video setting costs*), not guessed.

const _FPS_CAP_KEYS: Array[String] = ["30", "60", "120", "144", "240", "OPTIONS_FPS_UNLIMITED"]
const _DETAIL_KEYS: Array[String] = [
	"OPTIONS_DETAIL_LOW", "OPTIONS_DETAIL_BALANCED", "OPTIONS_DETAIL_FULL",
]

var _res_row: OptionsRow = null   # dimmed in fullscreen modes (resolution disabled)
var _window_mode_btn: OptionButton = null
var _monitor_btn: OptionButton = null
var _res_btn: OptionButton = null
var _res_values: Array[Vector2i] = []   # parallel to _res_btn items
var _windowed_res_idx: int = 0          # the committed windowed pick (survives fullscreen display swap)
var _native_res_idx: int = 0            # the monitor's native entry, shown (greyed) in fullscreen modes
var _vsync_btn: OptionButton = null
var _fps_btn: OptionButton = null
var _show_fps_check: OnOffSwitch = null
var _gamma_slider: HSlider = null
var _color_grade_btn: OptionButton = null
var _gi_mode_btn: OptionButton = null
var _shadow_quality_btn: OptionButton = null
var _crowd_density_btn: OptionButton = null
var _ice_scratches_check: OnOffSwitch = null
var _arena_ads_check: OnOffSwitch = null
var _puck_shadow_check: OnOffSwitch = null
var _player_shadows_check: OnOffSwitch = null
var _animation_detail_btn: OptionButton = null
var _fog_check: OnOffSwitch = null
var _reflections_check: OnOffSwitch = null
var _ao_check: OnOffSwitch = null
var _render_scale_slider: HSlider = null
var _scaling_3d_btn: OptionButton = null
var _aa_btn: OptionButton = null

func _build_content() -> void:
	_build_display()
	_build_image()
	_build_performance()


func _build_display() -> void:
	_section(&"OPTIONS_SECTION_DISPLAY")
	_window_mode_btn = _add_choice(&"OPTIONS_WINDOW_MODE", PlayerPrefs.WINDOW_MODE_KEYS,
			PlayerPrefs.window_mode, OptionsRow.Impact.UNRATED, _on_window_mode_picked)

	# Item 0 = Automatic (follow the window); items 1..n target screen index
	# 0..n-1. The row is only there with more than one screen to pick from.
	_monitor_btn = _choice(_populate_resolutions)
	_monitor_btn.add_item(tr(&"OPTIONS_AUTOMATIC"))
	var screen_count: int = DisplayServer.get_screen_count()
	for s: int in screen_count:
		_monitor_btn.add_item(tr(&"OPTIONS_MONITOR_N") % (s + 1))
	_monitor_btn.selected = clampi(PlayerPrefs.display_monitor + 1, 0, screen_count)
	if screen_count > 1:
		_add_row(&"OPTIONS_MONITOR", _monitor_btn)
	else:
		_monitor_btn.hide()
		add_child(_monitor_btn)

	_res_btn = _choice(_on_resolution_picked)
	_populate_resolutions()
	_res_row = _add_row(&"OPTIONS_RESOLUTION", _res_btn)
	_apply_res_disabled_state(PlayerPrefs.window_mode != PlayerPrefs.WINDOW_MODE_WINDOWED)

	_vsync_btn = _add_choice(&"OPTIONS_VSYNC", PlayerPrefs.VSYNC_KEYS, PlayerPrefs.vsync_mode,
			OptionsRow.Impact.NONE)
	_fps_btn = _add_choice(&"OPTIONS_FPS_CAP", _FPS_CAP_KEYS, PlayerPrefs.fps_cap_index)
	_show_fps_check = _add_toggle(&"OPTIONS_SHOW_FPS", PlayerPrefs.show_fps)


func _build_image() -> void:
	_section(&"OPTIONS_SECTION_IMAGE")
	_gamma_slider = _add_slider(&"OPTIONS_GAMMA", 0.5, 2.0, 0.05, PlayerPrefs.gamma,
			func(v: float) -> String: return "%.2f" % v, OptionsRow.Impact.NONE)
	_color_grade_btn = _add_choice(&"OPTIONS_COLOR_GRADE", PlayerPrefs.COLOR_GRADE_KEYS,
			PlayerPrefs.color_grade_preset, OptionsRow.Impact.NONE)
	_arena_ads_check = _add_toggle(&"OPTIONS_ARENA_ADS", PlayerPrefs.arena_ads_enabled,
			OptionsRow.Impact.NONE)


func _build_performance() -> void:
	_section(&"OPTIONS_SECTION_PERFORMANCE")
	_section_note(&"OPTIONS_PERFORMANCE_INTRO")
	_render_scale_slider = _add_slider(&"OPTIONS_RENDER_SCALE", PlayerPrefs.RENDER_SCALE_MIN,
			PlayerPrefs.RENDER_SCALE_MAX, PlayerPrefs.RENDER_SCALE_STEP, PlayerPrefs.render_scale,
			_percent, OptionsRow.Impact.HIGH)
	_render_scale_slider.value_changed.connect(func(_v: float) -> void: _update_upscaling_enabled())
	_scaling_3d_btn = _add_choice(&"OPTIONS_UPSCALING", PlayerPrefs.SCALING_3D_KEYS,
			PlayerPrefs.scaling_3d_mode, OptionsRow.Impact.MEDIUM, _update_aa_compatibility)
	_update_upscaling_enabled()
	_aa_btn = _add_choice(&"OPTIONS_ANTI_ALIASING", PlayerPrefs.AA_KEYS,
			PlayerPrefs.anti_aliasing_mode, OptionsRow.Impact.HIGH)
	_update_aa_compatibility()
	_gi_mode_btn = _add_choice(&"OPTIONS_GI", PlayerPrefs.GI_MODE_KEYS, PlayerPrefs.gi_mode,
			OptionsRow.Impact.HIGH)
	_shadow_quality_btn = _add_choice(&"OPTIONS_SHADOW_QUALITY", PlayerPrefs.SHADOW_QUALITY_KEYS,
			PlayerPrefs.shadow_quality, OptionsRow.Impact.HIGH)
	_crowd_density_btn = _add_choice(&"OPTIONS_CROWD_DENSITY", PlayerPrefs.CROWD_DENSITY_KEYS,
			PlayerPrefs.crowd_density, OptionsRow.Impact.MEDIUM)
	_ice_scratches_check = _add_toggle(&"OPTIONS_ICE_SCRATCHES", PlayerPrefs.ice_scratches_enabled,
			OptionsRow.Impact.LOW)
	_puck_shadow_check = _add_toggle(&"OPTIONS_PUCK_SHADOW", PlayerPrefs.puck_shadow_enabled,
			OptionsRow.Impact.LOW)
	_player_shadows_check = _add_toggle(&"OPTIONS_PLAYER_SHADOWS",
			PlayerPrefs.player_shadows_enabled, OptionsRow.Impact.LOW)
	_animation_detail_btn = _add_choice(&"OPTIONS_ANIMATION_DETAIL", _DETAIL_KEYS,
			PlayerPrefs.animation_detail, OptionsRow.Impact.PROCESSOR)
	# Atmosphere passes, heaviest first.
	_fog_check = _add_toggle(&"OPTIONS_FOG", PlayerPrefs.volumetric_fog_enabled,
			OptionsRow.Impact.HIGH)
	_reflections_check = _add_toggle(&"OPTIONS_REFLECTIONS", PlayerPrefs.reflections_enabled,
			OptionsRow.Impact.HIGH)
	_ao_check = _add_toggle(&"OPTIONS_AMBIENT_OCCLUSION", PlayerPrefs.ambient_occlusion_enabled,
			OptionsRow.Impact.MEDIUM)

# --- Display handlers --------------------------------------------------------

func _on_window_mode_picked() -> void:
	_apply_res_disabled_state(_window_mode_btn.selected != PlayerPrefs.WINDOW_MODE_WINDOWED)
	_refresh_res_display()

func _on_resolution_picked() -> void:
	# Only fires when the box is enabled (windowed); record the new windowed pick.
	_windowed_res_idx = _res_btn.selected

func _update_upscaling_enabled() -> void:
	if _scaling_3d_btn != null and _render_scale_slider != null:
		_scaling_3d_btn.disabled = is_equal_approx(_render_scale_slider.value, 1.0)

# FSR2 has its own temporal reconstruction and Godot disallows TAA on top. Grey
# out the TAA item in the AA dropdown whenever FSR2 is the upscaling mode; if TAA
# happened to be selected, fall back to MSAA 2x so the dropdown reflects what
# will actually render.
func _update_aa_compatibility() -> void:
	if _aa_btn == null or _scaling_3d_btn == null:
		return
	var fsr2: bool = _scaling_3d_btn.selected == PlayerPrefs.SCALING_3D_FSR2
	_aa_btn.set_item_disabled(PlayerPrefs.AA_TAA, fsr2)
	if fsr2 and _aa_btn.selected == PlayerPrefs.AA_TAA:
		_aa_btn.selected = PlayerPrefs.AA_MSAA_2X

# Resolution only matters in windowed mode. We disable rather than hide the row
# so changing window mode doesn't change the panel's height.
func _apply_res_disabled_state(disabled: bool) -> void:
	if _res_btn != null:
		_res_btn.disabled = disabled
	if _res_row != null:
		_res_row.set_dimmed(disabled)

# Builds the resolution dropdown from the monitor-filtered list. Records the entry
# nearest the saved resolution (_windowed_res_idx — the committed windowed pick)
# and the monitor's native entry (_native_res_idx, tagged "(Native)"). In
# fullscreen modes the box is greyed and shows the native entry, since that IS
# what those modes render at; windowed modes show the picked size.
func _populate_resolutions() -> void:
	var screen: int = _query_screen()
	_res_values = PlayerPrefs.get_available_resolutions(screen)
	var native: Vector2i = DisplayServer.screen_get_size(screen)
	var target: int = PlayerPrefs.resolution.x * PlayerPrefs.resolution.y
	_res_btn.clear()
	var best_idx: int = 0
	var best_delta: int = 1 << 62
	_native_res_idx = 0
	for i: int in _res_values.size():
		var r: Vector2i = _res_values[i]
		var label: String = "%d × %d" % [r.x, r.y]
		if r == native:
			label = tr(&"OPTIONS_RESOLUTION_NATIVE") % label
			_native_res_idx = i
		_res_btn.add_item(label, i)
		var delta: int = absi(r.x * r.y - target)
		if delta < best_delta:
			best_delta = delta
			best_idx = i
	_windowed_res_idx = best_idx
	_refresh_res_display()

# Points the (possibly greyed) dropdown at the right entry for the current mode:
# the native resolution while fullscreen — what the GPU actually renders — or the
# committed windowed pick otherwise. Programmatic, so it never disturbs
# _windowed_res_idx.
func _refresh_res_display() -> void:
	if _window_mode_btn.selected == PlayerPrefs.WINDOW_MODE_WINDOWED:
		_res_btn.selected = _windowed_res_idx
	else:
		_res_btn.selected = _native_res_idx

# Screen the resolution list should be queried against: the monitor picked in the
# dropdown, or the current window's screen when set to Automatic.
func _query_screen() -> int:
	var sel: int = _selected_monitor()
	if sel >= 0 and sel < DisplayServer.get_screen_count():
		return sel
	return DisplayServer.window_get_current_screen()

# The committed windowed resolution — driven by _windowed_res_idx, NOT the greyed
# native size shown in fullscreen — so applying in fullscreen leaves the saved
# windowed size intact.
func _selected_resolution() -> Vector2i:
	if _windowed_res_idx >= 0 and _windowed_res_idx < _res_values.size():
		return _res_values[_windowed_res_idx]
	return PlayerPrefs.resolution

# Item 0 is "Automatic" → -1; items 1..n map to screen index 0..n-1.
func _selected_monitor() -> int:
	return _monitor_btn.selected - 1

# Points the resolution dropdown at the entry matching `res` (the committed
# windowed pick), leaving the nearest-match from _populate_resolutions if the
# exact size isn't offered on the current monitor.
func _select_windowed_resolution(res: Vector2i) -> void:
	for i: int in _res_values.size():
		if _res_values[i] == res:
			_windowed_res_idx = i
			break
	_refresh_res_display()

# Rebuilds the display controls from the live PlayerPrefs values, so the panel
# reflects a reverted state cleanly. Called by the parent's display-revert dialog;
# the parent re-baselines its snapshot afterward.
func resync_display_from_prefs() -> void:
	if _window_mode_btn == null:
		return
	_window_mode_btn.selected = PlayerPrefs.window_mode
	_apply_res_disabled_state(PlayerPrefs.window_mode != PlayerPrefs.WINDOW_MODE_WINDOWED)
	_monitor_btn.selected = clampi(PlayerPrefs.display_monitor + 1, 0, _monitor_btn.item_count - 1)
	_populate_resolutions()

func read_controls() -> Dictionary:
	return {
		"window_mode": _window_mode_btn.selected,
		"resolution": _selected_resolution(),
		"display_monitor": _selected_monitor(),
		"vsync_mode": _vsync_btn.selected,
		"fps_cap_index": _fps_btn.selected,
		"show_fps": _show_fps_check.button_pressed,
		"gamma": _gamma_slider.value,
		"color_grade_preset": _color_grade_btn.selected,
		"gi_mode": _gi_mode_btn.selected,
		"shadow_quality": _shadow_quality_btn.selected,
		"crowd_density": _crowd_density_btn.selected,
		"ice_scratches_enabled": _ice_scratches_check.button_pressed,
		"arena_ads_enabled": _arena_ads_check.button_pressed,
		"puck_shadow_enabled": _puck_shadow_check.button_pressed,
		"player_shadows_enabled": _player_shadows_check.button_pressed,
		"animation_detail": _animation_detail_btn.selected,
		"volumetric_fog_enabled": _fog_check.button_pressed,
		"reflections_enabled": _reflections_check.button_pressed,
		"ambient_occlusion_enabled": _ao_check.button_pressed,
		"render_scale": _render_scale_slider.value,
		"scaling_3d_mode": _scaling_3d_btn.selected,
		"anti_aliasing_mode": _aa_btn.selected,
	}

func apply_values(v: Dictionary) -> void:
	_window_mode_btn.selected = v.window_mode
	_apply_res_disabled_state(int(v.window_mode) != PlayerPrefs.WINDOW_MODE_WINDOWED)
	_monitor_btn.selected = clampi(int(v.display_monitor) + 1, 0, _monitor_btn.item_count - 1)
	_populate_resolutions()
	_select_windowed_resolution(v.resolution)
	_vsync_btn.selected = v.vsync_mode
	_fps_btn.selected = v.fps_cap_index
	_show_fps_check.set_pressed_no_signal(v.show_fps)
	_gamma_slider.value = v.gamma
	_color_grade_btn.selected = v.color_grade_preset
	_gi_mode_btn.selected = v.gi_mode
	_shadow_quality_btn.selected = v.shadow_quality
	_crowd_density_btn.selected = v.crowd_density
	_ice_scratches_check.set_pressed_no_signal(v.ice_scratches_enabled)
	_arena_ads_check.set_pressed_no_signal(v.arena_ads_enabled)
	_puck_shadow_check.set_pressed_no_signal(v.puck_shadow_enabled)
	_player_shadows_check.set_pressed_no_signal(v.player_shadows_enabled)
	_animation_detail_btn.selected = v.animation_detail
	_fog_check.set_pressed_no_signal(v.volumetric_fog_enabled)
	_reflections_check.set_pressed_no_signal(v.reflections_enabled)
	_ao_check.set_pressed_no_signal(v.ambient_occlusion_enabled)
	_render_scale_slider.value = v.render_scale
	_scaling_3d_btn.selected = v.scaling_3d_mode
	_aa_btn.selected = v.anti_aliasing_mode
	_update_aa_compatibility()
	_update_upscaling_enabled()
