class_name TitleBackdrop
extends ArenaBackdrop

# The arena behind the title card: the player at center ice as themselves, in
# their club's home kit and the pose they strike among the stars, from a camera
# low on the ice.

# The camera looks up the ice at them from this far off and this high, aimed to
# their left on screen so they stand on the right, clear of the menu. Metres for
# a medium build; the framing scales with theirs, so a tall player's raised stick
# is in it.
const _DISTANCE: float = 5.5
const _HEIGHT: float = 0.95
const _AIM_HEIGHT: float = 1.25
const _AIM_ASIDE: float = 1.18
const _FOV: float = 32.0
# A slow sway either side of head on.
const _SWAY: float = deg_to_rad(5.0)
const _SWAY_PERIOD_S: float = 48.0
const _FIGURE_YAW: float = deg_to_rad(16.0)
# The bowl goes soft behind them.
const _BLUR_FROM: float = 9.0
const _BLUR_OVER: float = 16.0
const _BLUR_AMOUNT: float = 0.06
# The house lights hang straight overhead and leave a face in shadow: a soft
# lamp from beside the camera, on the figure alone.
const _LAMP_AT := Vector3(1.9, 2.3, -3.2)
const _LAMP_ENERGY: float = 1.6
const _LAMP_REACH: float = 6.5

var _figure: LockerMannequin = null
var _sway_s: float = 0.0
var _build: float = 1.0


func _ready() -> void:
	super()
	var blur := CameraAttributesPractical.new()
	blur.dof_blur_far_enabled = true
	blur.dof_blur_far_distance = _BLUR_FROM
	blur.dof_blur_far_transition = _BLUR_OVER
	blur.dof_blur_amount = _BLUR_AMOUNT
	_camera.attributes = blur
	var lamp := SpotLight3D.new()
	lamp.light_energy = _LAMP_ENERGY
	lamp.spot_range = _LAMP_REACH
	lamp.spot_angle = 22.0
	lamp.spot_angle_attenuation = 0.6
	add_child(lamp)
	lamp.look_at_from_position(_LAMP_AT, Vector3(0.0, 1.15, 0.0))


# Stands the player on the ice, in place of whoever stood there.
func show_player(draft: PlayerDraft) -> void:
	var away: int = TeamColorRegistry.DEFAULT_AWAY_SLOT
	if draft.color_slot == away:
		away = TeamColorRegistry.DEFAULT_HOME_SLOT
	set_team_color_slots(draft.color_slot, away)
	_build = float(draft.height) / float(PlayerAttributes.HEIGHT_MEDIUM)
	if _figure != null:
		_figure.queue_free()
	_figure = LockerMannequin.new()
	_figure.pose = draft.star_pose
	add_child(_figure)
	_figure.rotation.y = _FIGURE_YAW
	_figure.wear(draft.look(), TeamColorRegistry.get_colors(draft.color_slot, 0))


# A figure faces −Z, so the camera stands down the −Z ice and its right is −X.
func _move_camera(delta: float) -> void:
	_sway_s = fmod(_sway_s + delta, _SWAY_PERIOD_S)
	var around := Basis(Vector3.UP, sin(TAU * _sway_s / _SWAY_PERIOD_S) * _SWAY)
	_camera.fov = _FOV
	_camera.position = around * Vector3(0.0, _HEIGHT, -_DISTANCE) * _build
	_camera.look_at(around * Vector3(_AIM_ASIDE, _AIM_HEIGHT, 0.0) * _build)
