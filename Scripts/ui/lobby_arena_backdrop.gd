class_name LobbyArenaBackdrop
extends ArenaBackdrop

# The arena behind the lobby panel, under a slowly drifting camera. The crowd
# re-tints as the lobby's team colors resolve, so color votes repaint the bowl
# live, and the players are out on the ice in the pregame skate (LobbyWarmup).

# Above the benches, over the glass, looking across: home skates one side of the
# lobby panel and away the other. It drifts along the boards and back.
const _STAND_X: float = 14.5
const _HEIGHT: float = 4.6
const _DRIFT_Z: float = 5.0
const _DRIFT_PERIOD_S: float = 80.0
const _LOOK_TARGET := Vector3(0.0, 0.6, 0.0)
const _CAMERA_FOV: float = 62.0

var _drift_s: float = 0.0
var _warmup: LobbyWarmup = null


func _ready() -> void:
	super()
	_warmup = LobbyWarmup.new()
	add_child(_warmup)


func _move_camera(delta: float) -> void:
	_camera.fov = _CAMERA_FOV
	_drift_s = fmod(_drift_s + delta, _DRIFT_PERIOD_S)
	_camera.position = Vector3(_STAND_X, _HEIGHT,
			sin(TAU * _drift_s / _DRIFT_PERIOD_S) * _DRIFT_Z)
	_camera.look_at(_LOOK_TARGET)


# Slot key -> PlayerLook of everyone fielded (LobbyLooks.looks_by_slot).
func set_players(looks: Dictionary[int, PlayerLook], home_slot: int, away_slot: int) -> void:
	set_team_color_slots(home_slot, away_slot)
	_warmup.set_players(looks, home_slot, away_slot)
