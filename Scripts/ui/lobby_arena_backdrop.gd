class_name LobbyArenaBackdrop
extends ArenaBackdrop

# The arena behind the lobby panel, under a slowly drifting camera. The crowd
# re-tints as the lobby's team colors resolve, so color votes repaint the bowl
# live, and the players are out on the ice in the pregame skate (LobbyWarmup).
# The one pointed at in the rosters is picked out (LobbySpotlight), and the camera
# turns as far as it takes to bring him out from behind them.

# Above the benches, over the glass, looking across: home skates one side of the
# lobby panel and away the other. It drifts along the boards and back.
const _STAND_X: float = 14.5
const _HEIGHT: float = 4.6
const _DRIFT_Z: float = 5.0
const _DRIFT_PERIOD_S: float = 80.0
const _LOOK_TARGET := Vector3(0.0, 0.6, 0.0)
const _CAMERA_FOV: float = 62.0

# How far off the middle of the screen the player pointed at may skate before the
# camera turns after him: clear of the rosters to the sides, the bar below, and the
# heading above.
const _OPEN_YAW: float = deg_to_rad(20.0)
const _OPEN_PITCH: float = deg_to_rad(13.0)
const _TURN_RATE: float = 5.0
const _CHEST_M: float = 1.1
const _NOBODY: int = -1

var _drift_s: float = 0.0
var _warmup: LobbyWarmup = null
var _spotlight: LobbySpotlight = null
var _pointed_slot: int = _NOBODY
var _followed: LobbyWarmup.Player = null
# Yaw and pitch, in x and y, off where the camera rests.
var _turn := Vector3.ZERO
var _turning := Glide.new(_TURN_RATE)


func _ready() -> void:
	super()
	_warmup = LobbyWarmup.new()
	add_child(_warmup)
	var house: ArenaHouseLights = null
	if _stands != null:
		house = _stands.find_child("ArenaHouseLights", false, false) as ArenaHouseLights
	_spotlight = LobbySpotlight.new(house)
	add_child(_spotlight)


func _move_camera(delta: float) -> void:
	_camera.fov = _CAMERA_FOV
	_drift_s = fmod(_drift_s + delta, _DRIFT_PERIOD_S)
	_camera.position = Vector3(_STAND_X, _HEIGHT,
			sin(TAU * _drift_s / _DRIFT_PERIOD_S) * _DRIFT_Z)
	_camera.look_at(_LOOK_TARGET)
	# The base class places the camera once before anyone is on the ice.
	if _warmup == null:
		return
	var player: LobbyWarmup.Player = _warmup.player_at(_pointed_slot)
	var wanted := Vector3.ZERO
	if player != null:
		var chest: Vector3 = player.skater.render_transform().origin
		chest.y = _CHEST_M
		wanted = turn_for(_LOOK_TARGET - _camera.position, chest - _camera.position)
	if player != _followed:
		_turning.hand_over(wanted - _turn)
		_followed = player
	_turn = wanted
	var turn: Vector3 = wanted + _turning.step(delta)
	_camera.global_basis = Basis(Vector3.UP, turn.x) * _camera.global_basis \
			* Basis(Vector3.RIGHT, turn.y)
	_spotlight.follow(player, _camera, delta)


# Picks out whoever is on the ice for this slot key.
func point_at(slot: int) -> void:
	_pointed_slot = slot


# Stops picking him out, unless another has been pointed at since.
func point_away(slot: int) -> void:
	if _pointed_slot == slot:
		_pointed_slot = _NOBODY


# The yaw (x) and pitch (y) that bring `to` inside the open part of the view when
# the camera rests along `rest`. Zero while it is already there.
static func turn_for(rest: Vector3, to: Vector3) -> Vector3:
	var yaw: float = Vector2(rest.z, rest.x).angle_to(Vector2(to.z, to.x))
	var pitch: float = _elevation(to) - _elevation(rest)
	return Vector3(yaw - clampf(yaw, -_OPEN_YAW, _OPEN_YAW),
			pitch - clampf(pitch, -_OPEN_PITCH, _OPEN_PITCH), 0.0)


static func _elevation(direction: Vector3) -> float:
	return atan2(direction.y, Vector2(direction.x, direction.z).length())


# Slot key -> PlayerLook of everyone fielded (LobbyLooks.looks_by_slot).
func set_players(looks: Dictionary[int, PlayerLook], home_slot: int, away_slot: int) -> void:
	set_team_color_slots(home_slot, away_slot)
	_warmup.set_players(looks, home_slot, away_slot)
