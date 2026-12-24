class_name OptionsAccessibilityTab
extends OptionsTab

# Accessibility tab — the colorblind / motion-comfort / readability settings in
# one home: flash & shake toggles, HUD scale, on-ice ring colors, and cursor look.

var _screen_flash_check: OnOffSwitch = null
var _screen_shake_check: OnOffSwitch = null
var _hud_scale_slider: HSlider = null
var _ring_preset_btn: OptionButton = null
var _ring_self_color_btn: ColorPickerButton = null
var _ring_team_color_btn: ColorPickerButton = null
var _ring_enemy_color_btn: ColorPickerButton = null
var _cursor_style_btn: OptionButton = null
var _cursor_color_btn: ColorPickerButton = null
var _cursor_size_slider: HSlider = null
var _suppress_ring_sync: bool = false   # guards re-entrancy while a preset writes the pickers

func _build_content() -> void:
	_section(&"OPTIONS_SECTION_VISUAL")
	_screen_flash_check = _add_toggle(&"OPTIONS_SCREEN_FLASH", PlayerPrefs.screen_flash)
	_screen_shake_check = _add_toggle(&"OPTIONS_CAMERA_SHAKE", PlayerPrefs.screen_shake)
	_hud_scale_slider = _add_slider(&"OPTIONS_HUD_SCALE", PlayerPrefs.HUD_SCALE_MIN,
			PlayerPrefs.HUD_SCALE_MAX, 0.05, PlayerPrefs.hud_scale, _percent)

	_section(&"OPTIONS_SECTION_RINGS")
	# Item 0 is "Custom"; items 1..n apply a curated self / ally / enemy palette to
	# the three pickers below. Tweaking any of them flips this back to "Custom".
	var preset_keys: Array[String] = ["OPTIONS_RING_CUSTOM"]
	for p: Dictionary in _ring_presets():
		preset_keys.append(p.name)
	_ring_preset_btn = _add_choice(&"OPTIONS_RING_PRESET", preset_keys, 0,
			OptionsRow.Impact.UNRATED, _on_ring_preset_picked)
	_ring_self_color_btn = _add_color(&"OPTIONS_RING_SELF", PlayerPrefs.ring_color_self,
			_on_ring_color_changed)
	_ring_team_color_btn = _add_color(&"OPTIONS_RING_TEAM", PlayerPrefs.ring_color_team,
			_on_ring_color_changed)
	_ring_enemy_color_btn = _add_color(&"OPTIONS_RING_ENEMY", PlayerPrefs.ring_color_enemy,
			_on_ring_color_changed)
	_sync_ring_preset_selection()

	_section(&"OPTIONS_SECTION_CURSOR")
	_cursor_style_btn = _add_choice(&"OPTIONS_CURSOR_STYLE", PlayerPrefs.CURSOR_STYLE_KEYS,
			PlayerPrefs.cursor_style)
	_cursor_color_btn = _add_color(&"OPTIONS_CURSOR_COLOR", PlayerPrefs.cursor_color,
			func(_c: Color) -> void: _notify_changed())
	_cursor_size_slider = _add_slider(&"OPTIONS_CURSOR_SIZE", PlayerPrefs.CURSOR_SIZE_MIN,
			PlayerPrefs.CURSOR_SIZE_MAX, 2.0, PlayerPrefs.cursor_size,
			func(v: float) -> String: return "%d" % int(v))

func _on_ring_color_changed(_color: Color) -> void:
	# A manual tweak (not a preset write) means the palette is no longer one of
	# the curated sets — reflect that as "Custom".
	if not _suppress_ring_sync:
		_sync_ring_preset_selection()
	_notify_changed()

# Curated self / ally / enemy ring palettes. "Default" restores the canonical
# green/blue/red; the three deficiency presets are starting points the player can
# fine-tune with the pickers (hues that stay separable under each common form of
# color blindness — light/neutral self, cool ally, warm enemy). Not persisted:
# the selection is re-derived from the live colors whenever the panel opens.
func _ring_presets() -> Array[Dictionary]:
	var presets: Array[Dictionary] = [
		{"name": &"OPTIONS_RING_DEFAULT",
			"self": MenuStyle.HUD_RING_SELF, "team": MenuStyle.HUD_RING_TEAM, "enemy": MenuStyle.HUD_RING_ENEMY},
		{"name": &"OPTIONS_RING_DEUTERANOPIA",
			"self": Color(0.95, 0.95, 0.95), "team": Color(0.30, 0.55, 0.95), "enemy": Color(0.95, 0.55, 0.10)},
		{"name": &"OPTIONS_RING_PROTANOPIA",
			"self": Color(0.97, 0.91, 0.30), "team": Color(0.25, 0.60, 0.95), "enemy": Color(0.90, 0.45, 0.10)},
		{"name": &"OPTIONS_RING_TRITANOPIA",
			"self": Color(0.95, 0.95, 0.95), "team": Color(0.10, 0.75, 0.55), "enemy": Color(0.90, 0.20, 0.30)},
	]
	return presets

func _on_ring_preset_picked() -> void:
	var idx: int = _ring_preset_btn.selected
	if idx <= 0:
		return  # "Custom" — leave the pickers as the player has them
	var p: Dictionary = _ring_presets()[idx - 1]
	_suppress_ring_sync = true
	_ring_self_color_btn.color = p["self"]
	_ring_team_color_btn.color = p["team"]
	_ring_enemy_color_btn.color = p["enemy"]
	_suppress_ring_sync = false
	_ring_preset_btn.selected = idx

# Selects the preset whose palette matches the current pickers, else "Custom".
func _sync_ring_preset_selection() -> void:
	if _ring_preset_btn == null:
		return
	var presets: Array[Dictionary] = _ring_presets()
	for i: int in presets.size():
		var p: Dictionary = presets[i]
		if _ring_self_color_btn.color.is_equal_approx(p["self"]) \
				and _ring_team_color_btn.color.is_equal_approx(p["team"]) \
				and _ring_enemy_color_btn.color.is_equal_approx(p["enemy"]):
			_ring_preset_btn.selected = i + 1
			return
	_ring_preset_btn.selected = 0  # Custom

func read_controls() -> Dictionary:
	return {
		"screen_flash": _screen_flash_check.button_pressed,
		"screen_shake": _screen_shake_check.button_pressed,
		"hud_scale": _hud_scale_slider.value,
		"ring_color_self": _ring_self_color_btn.color,
		"ring_color_team": _ring_team_color_btn.color,
		"ring_color_enemy": _ring_enemy_color_btn.color,
		"cursor_style": _cursor_style_btn.selected,
		"cursor_color": _cursor_color_btn.color,
		"cursor_size": int(_cursor_size_slider.value),
	}

func apply_values(v: Dictionary) -> void:
	_screen_flash_check.set_pressed_no_signal(v.screen_flash)
	_screen_shake_check.set_pressed_no_signal(v.screen_shake)
	_hud_scale_slider.value = v.hud_scale
	_ring_self_color_btn.color = v.ring_color_self
	_ring_team_color_btn.color = v.ring_color_team
	_ring_enemy_color_btn.color = v.ring_color_enemy
	_sync_ring_preset_selection()
	_cursor_style_btn.selected = v.cursor_style
	_cursor_color_btn.color = v.cursor_color
	_cursor_size_slider.value = v.cursor_size
