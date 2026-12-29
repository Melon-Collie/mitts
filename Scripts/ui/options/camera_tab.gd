class_name OptionsCameraTab
extends OptionsTab

# Camera tab — how the play camera frames the ice.

var _camera_mode_btn: OptionButton = null
var _tilt_slider: HSlider = null
var _fov_slider: HSlider = null
var _cam_dist_slider: HSlider = null
var _minimap_check: OnOffSwitch = null

func _build_content() -> void:
	_section(&"OPTIONS_SECTION_FRAMING")
	_camera_mode_btn = _add_choice(&"OPTIONS_CAMERA_MODE", PlayerPrefs.CAMERA_MODE_KEYS,
			PlayerPrefs.camera_mode)
	_tilt_slider = _add_slider(&"OPTIONS_CAMERA_TILT", PlayerPrefs.CAMERA_TILT_MIN,
			PlayerPrefs.CAMERA_TILT_MAX, 0.5, PlayerPrefs.camera_tilt_deg,
			func(v: float) -> String: return "%.1f°" % v)
	_fov_slider = _add_slider(&"OPTIONS_FOV", PlayerPrefs.FOV_MIN, PlayerPrefs.FOV_MAX, 1.0,
			PlayerPrefs.fov, func(v: float) -> String: return "%d°" % int(v))
	_cam_dist_slider = _add_slider(&"OPTIONS_CAMERA_DISTANCE", PlayerPrefs.CAMERA_DISTANCE_MIN,
			PlayerPrefs.CAMERA_DISTANCE_MAX, 0.05, PlayerPrefs.camera_distance,
			func(v: float) -> String: return "%.2f×" % v)
	# Here rather than in Gameplay: it turns with the camera, the "Always Attack
	# Up" flip included.
	_minimap_check = _add_toggle(&"OPTIONS_MINIMAP", PlayerPrefs.minimap_enabled)

func read_controls() -> Dictionary:
	return {
		"camera_mode": _camera_mode_btn.selected,
		"camera_tilt_deg": _tilt_slider.value,
		"fov": _fov_slider.value,
		"camera_distance": _cam_dist_slider.value,
		"minimap_enabled": _minimap_check.button_pressed,
	}

func apply_values(v: Dictionary) -> void:
	_camera_mode_btn.selected = v.camera_mode
	_tilt_slider.value = v.camera_tilt_deg
	_fov_slider.value = v.fov
	_cam_dist_slider.value = v.camera_distance
	_minimap_check.set_pressed_no_signal(v.minimap_enabled)
