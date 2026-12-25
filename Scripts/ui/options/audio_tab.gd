class_name OptionsAudioTab
extends OptionsTab

# Audio tab — volume mix plus the two mute toggles.

var _volume_slider: HSlider = null
var _sfx_slider: HSlider = null
var _ui_slider: HSlider = null
var _arena_slider: HSlider = null
var _organ_slider: HSlider = null
var _mute_check: OnOffSwitch = null
var _mute_unfocused_check: OnOffSwitch = null

func _build_content() -> void:
	_section(&"OPTIONS_SECTION_VOLUME")
	_volume_slider = _add_volume(&"OPTIONS_VOLUME_MASTER", PlayerPrefs.master_volume)
	_sfx_slider = _add_volume(&"OPTIONS_VOLUME_SFX", PlayerPrefs.sfx_volume)
	_ui_slider = _add_volume(&"OPTIONS_VOLUME_UI", PlayerPrefs.ui_volume)
	_arena_slider = _add_volume(&"OPTIONS_VOLUME_ARENA", PlayerPrefs.arena_volume)
	_organ_slider = _add_volume(&"OPTIONS_VOLUME_ORGAN", PlayerPrefs.organ_volume)

	_section(&"OPTIONS_SECTION_MUTING")
	_mute_check = _add_toggle(&"OPTIONS_MUTE_ALL", PlayerPrefs.master_muted)
	_mute_unfocused_check = _add_toggle(&"OPTIONS_MUTE_UNFOCUSED", PlayerPrefs.mute_when_unfocused)

func _add_volume(key: StringName, value: float) -> HSlider:
	return _add_slider(key, 0.0, 1.0, 0.01, value, _percent)

func read_controls() -> Dictionary:
	return {
		"master_volume": _volume_slider.value,
		"sfx_volume": _sfx_slider.value,
		"ui_volume": _ui_slider.value,
		"arena_volume": _arena_slider.value,
		"organ_volume": _organ_slider.value,
		"master_muted": _mute_check.button_pressed,
		"mute_when_unfocused": _mute_unfocused_check.button_pressed,
	}

func apply_values(v: Dictionary) -> void:
	_volume_slider.value = v.master_volume
	_sfx_slider.value = v.sfx_volume
	_ui_slider.value = v.ui_volume
	_arena_slider.value = v.arena_volume
	_organ_slider.value = v.organ_volume
	_mute_check.set_pressed_no_signal(v.master_muted)
	_mute_unfocused_check.set_pressed_no_signal(v.mute_when_unfocused)
