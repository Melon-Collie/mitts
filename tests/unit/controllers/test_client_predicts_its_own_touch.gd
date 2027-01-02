extends GutTest

# A client predicts what a loose puck does off its own blade
# (PuckController._predict_own_touch) with the host's verdict and exits, so the
# two must agree: the same puck onto the same blade is judged by a host
# controller (_check_interactions) and by a client one, and the client's seed
# is held against the velocity the host's puck left with.

const DT: float = 1.0 / 90.0


class StubGameState extends Node:
	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return false

	func allows_blade_aim_during_lock() -> bool:
		return false

	func is_in_goal_celebration() -> bool:
		return false


var _skater: Skater = null
var _bot: AIController = null
var _host: PuckController = null
var _client: PuckController = null
var _input := InputState.new()


func before_each() -> void:
	var state := StubGameState.new()
	add_child_autofree(state)
	_skater = load("res://Scenes/Skater.tscn").instantiate() as Skater
	add_child_autofree(_skater)
	_skater.global_position = Vector3(0.0, 0.0, -8.0)
	_skater.set_physics_process(false)
	_skater.set_process(false)
	_host = _controller(true)
	_client = _controller(false)
	_bot = AIController.new()
	add_child_autofree(_bot)
	_bot.setup(_skater, _host.puck, state)
	_skater.capture_prev_blade_contact()   # a still blade
	_input = InputState.new()
	_input.delta = DT


func _controller(is_server: bool) -> PuckController:
	var puck: Puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	add_child_autofree(puck)
	puck.set_physics_process(false)
	puck.set_process(false)
	var pc := PuckController.new()
	add_child_autofree(pc)
	pc.set_physics_process(false)
	pc.set_process(false)
	pc.setup(puck, is_server)
	pc.set_team_id_by_skater({_skater: 0})
	pc.set_skater_getter(func() -> Array: return [_skater])
	pc.set_peer_id_resolver(func(_s: Skater) -> int: return 2)
	return pc


# Fires a puck at `speed` square onto the middle of the still blade, on both
# machines. Returns whether the client predicted a seed.
func _fire(speed: float, hop_m_s: float = 0.0) -> bool:
	var mid: Vector3 = _skater.get_blade_contact_global()
	var axis: Vector3 = PuckReceptionRules.blade_axis(mid,
			_skater.top_hand.global_position, Vector3.FORWARD)
	var normal := Vector3(-axis.z, 0.0, axis.x)
	var line := Vector3(mid.x, _host.puck.ice_height, mid.z)
	var from: Vector3 = line + normal * 0.8
	var at: Vector3 = line + normal * 0.05
	_host._prev_puck_pos = from
	_host.puck.set_puck_position(at)
	var vel: Vector3 = -normal * speed + Vector3.UP * hop_m_s
	_host.puck.set_puck_velocity(vel)
	_host._check_interactions()
	_client._own_prev_pos = from
	_client._own_prev_frame = Engine.get_physics_frames() - 1
	_client._sim_pos = at
	_client._sim_vel = vel
	_client._sim_stopped = false
	_client.own_blade_skater = _skater
	return _client._predict_own_touch()


func test_a_puck_too_hot_to_hold_leaves_both_blades_alike() -> void:
	_bot._process_input(_input, DT)
	assert_true(_fire(45.0), "the client predicts the touch the host makes")
	assert_null(_host.puck.carrier, "the host deflected it")
	assert_almost_eq(_client._release_seed_vel, _host.puck.get_puck_velocity(),
			Vector3.ONE * 0.001, "and the client seeds the host's exit")


func test_a_held_tip_leaves_both_blades_alike() -> void:
	_input.stick_lift_held = true
	_bot._process_input(_input, DT)
	assert_true(_fire(20.0))
	assert_almost_eq(_client._release_seed_vel, _host.puck.get_puck_velocity(),
			Vector3.ONE * 0.001, "the tip's aimed face is the same on both")


func test_a_swung_blade_strikes_alike_on_both() -> void:
	_bot._process_input(_input, DT)
	_skater.hit_intent = true
	_skater.swing_velocity = Vector3(3.0, 0.0, 5.0)
	assert_true(_fire(10.0))
	assert_null(_host.puck.carrier, "the host struck it")
	assert_almost_eq(_client._release_seed_vel, _host.puck.get_puck_velocity(),
			Vector3.ONE * 0.001, "and the client seeds the same strike")


func test_a_hard_catch_pins_on_the_client() -> void:
	_bot._process_input(_input, DT)
	assert_false(_fire(20.0), "a catch seeds no flight")
	assert_eq(_host.puck.carrier, _skater, "the host holds a puck on the line at 20 m/s")
	assert_eq(_client.drawn_carrier(), _skater, "and the client draws it held at once")


func test_a_slow_puck_hopping_high_bobbles_alike_on_both() -> void:
	_bot._process_input(_input, DT)
	assert_true(_fire(6.0, 1.2), "the client predicts the bobble")
	assert_null(_host.puck.carrier, "a 7 cm hop cannot be corralled, however slow")
	var out: Vector3 = _host.puck.get_puck_velocity()
	assert_almost_eq(_client._release_seed_vel, out, Vector3.ONE * 0.001)
	assert_almost_eq(Vector2(out.x, out.z).length(), _host.puck.live_bobble_min_pace, 0.01,
			"it comes off him close by")
	assert_gt(out.y, 0.0, "still hopping")
	assert_lt(_host.hop_load_of(_host.puck.get_puck_position(), out), _host.puck.settle_clean_load,
			"but low enough to gather clean at the second try")


func test_a_puck_fumbled_in_the_air_is_not_popped_back_up_from_there() -> void:
	_bot._process_input(_input, DT)
	var puck: Puck = _host.puck
	# Coming down through the top of the blade's plane, the height two sticks
	# meet a hopping puck at again and again.
	var at := Vector3(0.0, puck.ice_height + GameRules.PUCK_AIRBORNE_HEIGHT_M, 0.0)
	var vel := Vector3(2.0, -0.5, 0.0)
	var out: Vector3 = puck.bobble_exit(_skater, vel, at)
	assert_eq(out.y, 0.0, "it falls from where it was met")
	assert_lt(PuckReceptionRules.hop_height(at, out), PuckReceptionRules.hop_height(at, vel),
			"every fumble leaves less of the hop")


func test_a_soft_saucers_bounce_is_still_caught() -> void:
	_bot._process_input(_input, DT)
	assert_false(_fire(12.0, 0.67))
	assert_eq(_host.puck.carrier, _skater, "a 2 cm hop settles on the blade")


func test_no_touch_is_predicted_on_the_cooldown_of_the_last() -> void:
	_bot._process_input(_input, DT)
	assert_true(_fire(45.0))
	_client._release_seed_active = false
	assert_false(_fire(45.0), "the host has him on cooldown; the client waits it out too")


func test_a_touch_seed_waits_for_a_snapshot_past_the_touch() -> void:
	_bot._process_input(_input, DT)
	assert_true(_fire(45.0))
	var seeded: Vector3 = _client._release_seed_vel
	var untouched := PuckNetworkState.new()
	untouched.position = _client._release_seed_pos
	untouched.velocity = Vector3(1.0, 0.0, 0.0)
	untouched.carrier_peer_id = -1
	# Stamped at the touch itself: the host may not have met the blade yet.
	_client.apply_state(untouched, _client._release_seed_stamp)
	_client._predict_loose(DT)
	assert_true(_client._release_seed_active, "a snapshot from the touch's own tick confirms nothing")
	assert_almost_eq(_client._sim_vel.normalized(), seeded.normalized(), Vector3.ONE * 0.01)


func test_a_puck_into_his_chest_leaves_both_bodies_alike() -> void:
	_skater.global_position.y = GameRules.FACEOFF_SPAWN_HEIGHT
	var chest := Vector3(_skater.global_position.x, _skater.body_block_height,
			_skater.global_position.z)
	var from: Vector3 = chest + Vector3(1.0, 0.0, 0.0)
	var at: Vector3 = chest + Vector3(0.3, 0.0, 0.0)
	var vel := Vector3(-20.0, 0.0, 3.0)
	_host._prev_puck_pos = from
	_host.puck.set_puck_position(at)
	_host.puck.set_puck_velocity(vel)
	_host._check_interactions()
	_client._own_prev_pos = from
	_client._own_prev_frame = Engine.get_physics_frames() - 1
	_client._sim_pos = at
	_client._sim_vel = vel
	_client._sim_stopped = false
	_client.own_body_skater = _skater
	watch_signals(_client)
	assert_true(_client._predict_own_touch(), "the client predicts the block the host makes")
	assert_gt(_host.puck.get_puck_velocity().x, -20.0, "the host's puck came off him")
	assert_almost_eq(_client._release_seed_vel, _host.puck.get_puck_velocity(),
			Vector3.ONE * 0.001, "and the client seeds the host's exit")
	assert_signal_emitted(_client, "predicted_body_block")


func test_a_standing_body_blocks_from_the_shins_to_the_chest() -> void:
	# Stood where a match stands him, his origin well off the ice.
	_skater.global_position.y = GameRules.FACEOFF_SPAWN_HEIGHT
	for height: float in [0.3, 0.6, 1.1]:
		assert_true(_shot_hits_him(height), "%.1f m up is his body" % height)
	assert_false(_shot_hits_him(_host.puck.ice_height), "along the ice is for his feet")


func _shot_hits_him(height: float) -> bool:
	var through := Vector3(_skater.global_position.x, height, _skater.global_position.z)
	return _host._body_blocks(_skater, through + Vector3.RIGHT, through + Vector3.LEFT)


func test_a_swing_reaches_a_hopping_puck_alike_on_both() -> void:
	_bot._process_input(_input, DT)
	_skater.hit_intent = true
	_skater.swing_velocity = Vector3(3.0, 0.0, 5.0)
	assert_true(_fire_at_height(0.2))
	var out: Vector3 = _host.puck.get_puck_velocity()
	assert_almost_eq(_client._release_seed_vel, out, Vector3.ONE * 0.001)
	assert_gt(out.y, sqrt(2.0 * GameRules.GRAVITY_M_S2 * 0.2), "and it hops higher for it")


func test_a_swing_misses_a_puck_over_its_reach() -> void:
	_bot._process_input(_input, DT)
	_skater.hit_intent = true
	assert_false(_fire_at_height(0.6))


# A puck floating past the blade `height` up, on both machines.
func _fire_at_height(height: float) -> bool:
	var at: Vector3 = _skater.get_blade_contact_global()
	at.y = _host.puck.ice_height + height
	return _meet_both(at + Vector3(0.1, 0.0, 0.0), at, Vector3(-9.0, 0.0, 0.0))


func _meet_both(from: Vector3, at: Vector3, vel: Vector3) -> bool:
	_host._prev_puck_pos = from
	_host.puck.set_puck_position(at)
	_host.puck.set_puck_velocity(vel)
	_host._check_interactions()
	_client._own_prev_pos = from
	_client._own_prev_frame = Engine.get_physics_frames() - 1
	_client._sim_pos = at
	_client._sim_vel = vel
	_client._sim_stopped = false
	_client.own_blade_skater = _skater
	_client.own_body_skater = _skater
	return _client._predict_own_touch()


# Slides a puck along the ice at the middle of his feet from behind his stick.
func _slide_at_his_feet(speed: float) -> bool:
	_skater.global_position.y = GameRules.FACEOFF_SPAWN_HEIGHT
	var feet := Vector3(_skater.global_position.x, _host.puck.ice_height,
			_skater.global_position.z)
	var to_blade: Vector3 = _skater.get_blade_contact_global() - feet
	var side: Vector3 = Vector3(to_blade.z, 0.0, -to_blade.x).normalized()
	return _meet_both(feet + side * 0.35, feet + side * 0.2, -side * speed)


func test_a_pass_in_his_feet_is_kicked_to_his_blade_alike_on_both() -> void:
	_bot._process_input(_input, DT)
	assert_true(_slide_at_his_feet(6.0), "the client predicts the kick")
	assert_null(_host.puck.carrier, "loose on the way")
	var out: Vector3 = _host.puck.get_puck_velocity()
	assert_almost_eq(_client._release_seed_vel, out, Vector3.ONE * 0.001)
	var to_blade: Vector3 = _skater.get_blade_contact_global() - _host.puck.get_puck_position()
	to_blade.y = 0.0
	assert_gt(out.normalized().dot(to_blade.normalized()), 0.99)
	assert_false(_host.puck.is_on_cooldown(_skater), "his stick can take it at once")


func test_a_shot_into_his_feet_comes_off_alike_on_both() -> void:
	_bot._process_input(_input, DT)
	assert_true(_slide_at_his_feet(25.0))
	assert_almost_eq(_client._release_seed_vel, _host.puck.get_puck_velocity(),
			Vector3.ONE * 0.001)
	assert_lt(_host.puck.get_puck_velocity().length(), 10.0)


func test_his_feet_let_by_a_puck_bound_for_his_blade() -> void:
	_bot._process_input(_input, DT)
	_skater.global_position.y = GameRules.FACEOFF_SPAWN_HEIGHT
	var feet := Vector3(_skater.global_position.x, _host.puck.ice_height,
			_skater.global_position.z)
	var way: Vector3 = _skater.get_blade_contact_global() - feet
	way.y = 0.0
	way = way.normalized()
	assert_false(_meet_both(feet - way * 0.35, feet - way * 0.2, way * 6.0))
	assert_almost_eq(_host.puck.get_puck_velocity(), way * 6.0, Vector3.ONE * 0.001)


# A slow puck `off_middle` m along the blade from its middle, met by both
# machines while he skates into it at `skate`: the host's own test, and the pin
# this client draws as it sends its pickup claim.
func _claim(off_middle: float, skate: float) -> void:
	var mid: Vector3 = _skater.get_blade_contact_global()
	var axis: Vector3 = PuckReceptionRules.blade_axis(mid,
			_skater.top_hand.global_position, Vector3.FORWARD)
	var normal := Vector3(-axis.z, 0.0, axis.x)
	var at: Vector3 = Vector3(mid.x, _host.puck.ice_height, mid.z) + axis * off_middle
	var vel: Vector3 = -normal * 7.5
	_skater.velocity = normal * skate
	_host._prev_puck_pos = at + normal * 0.05
	_host.puck.set_puck_position(at)
	_host.puck.set_puck_velocity(vel)
	_host._check_interactions()
	var snapshot := PuckNetworkState.new()
	snapshot.position = at
	snapshot.velocity = vel
	snapshot.carrier_peer_id = -1
	_client.apply_state(snapshot, 1.0)
	_client.puck.set_puck_position(at)
	_client._sim_pos = at
	_client._sim_vel = vel
	_client._claim_puck = PuckController.ClaimPuck.PREDICTED
	_client.try_provisional_pickup(_skater)


func test_a_claim_pins_a_slow_puck_the_host_gives_him() -> void:
	_bot._process_input(_input, DT)
	_claim(0.0, 9.0)
	assert_eq(_host.puck.carrier, _skater, "on the middle of his blade he holds it")
	assert_eq(_client.drawn_carrier(), _skater, "and the client draws it held at once")


func test_a_claim_pins_no_slow_puck_the_host_bobbles() -> void:
	_bot._process_input(_input, DT)
	_claim(0.46, 9.0)
	assert_null(_host.puck.carrier, "skating hard into it at the rim of his reach, he bobbles it")
	assert_ne(_host.puck.get_puck_velocity(), _client._sim_vel, "the host's blade did meet it")
	assert_null(_client.drawn_carrier(), "so the client draws no catch to take back")
