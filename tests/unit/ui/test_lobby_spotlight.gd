extends GutTest

# Pointing at a roster row picks that player out on the ice: whose light and name
# it is, that the building comes back up after, and that the camera brings him
# out from behind the rosters and no further.

const _HOME_SLOT: int = 0
const _AWAY_SLOT: int = PlayerRules.MAX_PER_TEAM
const _FRAME_S: float = 1.0 / 60.0

var _backdrop: LobbyArenaBackdrop = null


func before_each() -> void:
	_backdrop = LobbyArenaBackdrop.new()
	add_child_autofree(_backdrop)
	_backdrop.set_process(false)
	var looks: Dictionary[int, PlayerLook] = {}
	for slot: int in [_HOME_SLOT, _AWAY_SLOT]:
		looks[slot] = PlayerLook.new()
		looks[slot].player_name = "Home" if slot == _HOME_SLOT else "Away"
	_backdrop.set_players(looks, 0, 1)
	var warmup: LobbyWarmup = _backdrop.get("_warmup") as LobbyWarmup
	warmup.set_physics_process(false)
	while warmup.player_at(_HOME_SLOT) == null or warmup.player_at(_AWAY_SLOT) == null:
		warmup._step_on()
	# Out on their halves, where the lap takes them, standing.
	for slot: int in [_HOME_SLOT, _AWAY_SLOT]:
		var player: LobbyWarmup.Player = warmup.player_at(slot)
		player.controller.set_physics_process(false)
		player.skater.set_physics_process(false)
		player.skater.global_position = Vector3(8.0, player.skater.global_position.y,
				16.0 if slot == _HOME_SLOT else -16.0)
		player.skater.reset_physics_interpolation()
	await wait_physics_frames(2)


func _run(seconds: float) -> void:
	for _i: int in int(seconds / _FRAME_S):
		_backdrop._process(_FRAME_S)


func _spotlight() -> LobbySpotlight:
	return _backdrop.get("_spotlight") as LobbySpotlight


func _tag_name() -> String:
	return ((_spotlight().get("_tag") as LobbyNameTag).get("_name") as Label).text


func _house_level() -> float:
	return (_spotlight().get("_house") as ArenaHouseLights).get("_level")


func test_pointing_lights_the_player_and_brings_the_house_down() -> void:
	var lamp: SpotLight3D = _spotlight().get("_lamp") as SpotLight3D
	_run(0.1)
	assert_false(lamp.visible)
	_backdrop.point_at(_HOME_SLOT)
	_run(3.0)
	assert_true(lamp.visible)
	assert_eq(_tag_name(), "Home")
	assert_lt(_house_level(), 0.5)
	_backdrop.point_away(_HOME_SLOT)
	_run(3.0)
	assert_false(lamp.visible)
	assert_almost_eq(_house_level(), 1.0, 0.001)


func test_leaving_one_row_for_the_next_keeps_the_next() -> void:
	_backdrop.point_at(_HOME_SLOT)
	_backdrop.point_at(_AWAY_SLOT)
	_backdrop.point_away(_HOME_SLOT)
	_run(0.1)
	assert_eq(_tag_name(), "Away")


func test_an_empty_seat_lights_nobody() -> void:
	_backdrop.point_at(_HOME_SLOT + 1)
	_run(1.0)
	assert_almost_eq(_house_level(), 1.0, 0.001)


func test_a_player_who_is_gone_mid_light_leaves_the_house_up() -> void:
	_backdrop.point_at(_HOME_SLOT)
	_run(1.0)
	var skater: Skater = (_backdrop.get("_warmup") as LobbyWarmup).player_at(_HOME_SLOT).skater
	_backdrop.set_players({} as Dictionary[int, PlayerLook], 0, 1)
	_backdrop._process(_FRAME_S)
	skater.free()
	_run(1.0)
	assert_almost_eq(_house_level(), 1.0, 0.001)


func test_the_camera_brings_either_side_into_the_open_middle_and_goes_back() -> void:
	var camera: Camera3D = _backdrop.get("_camera") as Camera3D
	var warmup: LobbyWarmup = _backdrop.get("_warmup") as LobbyWarmup
	for slot: int in [_HOME_SLOT, _AWAY_SLOT]:
		_backdrop.point_at(slot)
		_run(4.0)
		var chest: Vector3 = warmup.player_at(slot).skater.global_position
		chest.y = 1.1
		var seen: Vector3 = camera.global_transform.affine_inverse() * chest
		assert_lt(absf(rad_to_deg(atan2(seen.x, -seen.z))), 23.0, "between the rosters")
		assert_eq(seen.x < 0.0, slot == _HOME_SLOT, "home still to the left")
		_backdrop.point_away(slot)
	_run(4.0)
	var rest: Vector3 = (LobbyArenaBackdrop._LOOK_TARGET - camera.position).normalized()
	assert_almost_eq((-camera.global_basis.z).dot(rest), 1.0, 0.0001)


func test_a_player_already_in_the_open_turns_nothing() -> void:
	var rest := Vector3(-14.5, -4.0, 0.0)
	assert_eq(LobbyArenaBackdrop.turn_for(rest, rest.rotated(Vector3.UP, 0.2)), Vector3.ZERO)


func test_a_glide_starts_where_it_was_and_ends_on_the_target() -> void:
	var glide := Glide.new(5.0)
	glide.hand_over(Vector3(2.0, 0.0, 0.0))
	assert_almost_eq(glide.step(0.0).x, -2.0, 0.0001)
	var last: float = -2.0
	for _i: int in 180:
		var gap: float = glide.step(_FRAME_S).x
		assert_true(gap >= last and gap <= 0.0, "never past the target")
		last = gap
	assert_almost_eq(last, 0.0, 0.01)
