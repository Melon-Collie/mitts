extends GutTest

# A client predicts the strip its own blade makes off a remote carrier
# (PuckController._predict_own_poke) with the host's swept test and the host's
# exit, so the two must agree: the same blade on the same carried puck is
# judged by a host controller (_check_interactions) and by a client one.

const DT: float = 1.0 / 90.0
const CARRIER_PEER: int = 3

var _checker: Skater = null
var _carrier: Skater = null
var _host: PuckController = null
var _client: PuckController = null


func before_each() -> void:
	_checker = _skater_at(Vector3(0.0, 0.0, -8.0))
	_carrier = _skater_at(Vector3(3.0, 0.0, -8.0))
	# Facing him: the two stand alike, so a checker facing the same way would
	# have to stand inside the carrier to reach his puck.
	_checker.rotation.y = PI
	_host = _controller(true)
	_client = _controller(false)
	_host.apply_scripted_grant(_carrier)
	_client.notify_remote_pickup(_carrier, CARRIER_PEER)
	_client.puck.set_puck_position(_host.puck.get_puck_position())


func _skater_at(at: Vector3) -> Skater:
	var skater: Skater = load("res://Scenes/Skater.tscn").instantiate() as Skater
	add_child_autofree(skater)
	skater.global_position = at
	skater.set_physics_process(false)
	skater.set_process(false)
	return skater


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
	pc.set_team_id_by_skater({_checker: 0, _carrier: 1})
	pc.set_skater_getter(func() -> Array: return [_checker, _carrier])
	pc.set_peer_id_resolver(func(s: Skater) -> int: return CARRIER_PEER if s == _carrier else 2)
	return pc


# Stands the checker's still blade `off` from the carried puck, on both machines.
func _reach(off: Vector3) -> void:
	var to_puck: Vector3 = _host.puck.get_puck_position() + off - _checker.get_blade_contact_global()
	to_puck.y = 0.0
	_checker.global_position += to_puck
	_checker.capture_prev_blade_contact()
	_host._prev_puck_pos = _host.puck.get_puck_position()
	_client._poke_prev_pos = _client.puck.get_puck_position()
	_client._poke_prev_frame = Engine.get_physics_frames() - 1
	_client.own_poke_skater = _checker


func test_a_blade_on_the_carried_puck_strips_it_alike_on_both() -> void:
	assert_eq(_host.puck.carrier, _carrier, "the carrier holds it to begin with")
	_reach(Vector3.ZERO)
	_client._predict_own_poke()
	_host._check_interactions()
	assert_null(_host.puck.carrier, "the host strips it")
	assert_null(_client.drawn_carrier(), "and the client draws it loose at once")
	assert_almost_eq(_client._release_seed_vel, _host.puck.get_puck_velocity(),
			Vector3.ONE * 0.001, "leaving with the host's exit")


func test_a_blade_short_of_the_puck_strips_nothing_on_either() -> void:
	_reach(Vector3(PuckController.POKE_RADIUS + 0.2, 0.0, 0.0))
	_client._predict_own_poke()
	_host._check_interactions()
	assert_eq(_host.puck.carrier, _carrier)
	assert_eq(_client.drawn_carrier(), _carrier)


func test_the_carrier_view_is_left_to_the_hosts_event() -> void:
	_reach(Vector3.ZERO)
	_client._predict_own_poke()
	assert_eq(_client.get_client_carrier_peer_id(), CARRIER_PEER,
			"a prediction never writes the carrier view")
	_client.notify_remote_carrier_changed(-1)
	assert_true(_client._release_seed_active, "the host's strip leaves the flight on its seed")
	assert_eq(_client._predicted_strip_deadline, -1.0)


func test_a_strip_the_host_never_confirms_eases_back_onto_his_stick() -> void:
	_reach(Vector3.ZERO)
	_client._predict_own_poke()
	var pin: Vector3 = _carrier.get_carry_target_global()
	pin.y = _client.puck.ice_height
	# Where the predicted flight had carried it by the deadline.
	_client.puck.set_puck_position(pin + Vector3(0.6, 0.0, 0.0))
	_client._predicted_strip_deadline = 0.0
	_client._physics_process(DT)
	assert_eq(_client.drawn_carrier(), _carrier, "the deadline hands it back")
	var first: float = _client.puck.get_puck_position().distance_to(pin)
	assert_between(first, 0.3, 0.6, "drawn part of the way back, not snapped")
	_client.own_poke_skater = _checker
	_client._physics_process(DT)
	assert_eq(_client.drawn_carrier(), _carrier, "and his blade predicts no other at once")
	for _i: int in 12:
		_client._physics_process(DT)
	assert_lt(_client.puck.get_puck_position().distance_to(pin), 0.01, "eased onto the pin")


# LocalController finds the drawn puck by its blade a tick before this
# controller draws it again; `loose_puck_within` is what stops that claim.
func test_a_puck_just_let_go_is_not_claimed_off_the_stick_it_left() -> void:
	var blade: Vector3 = _client.puck.get_puck_position()
	_client._physics_process(DT)
	assert_false(_client.loose_puck_within(blade, 0.5), "pinned to the carrier")
	_client.notify_remote_carrier_changed(-1)
	assert_eq(_client.get_client_carrier_peer_id(), -1, "the event says loose")
	assert_false(_client.loose_puck_within(blade, 0.5), "with the puck still where the pin left it")


func test_a_puck_eased_onto_its_flight_is_claimed_where_it_is_predicted() -> void:
	_client.notify_remote_carrier_changed(-1)
	var blade: Vector3 = _client.puck.get_puck_position()
	_client._sim_pos = blade + Vector3(0.0, 0.0, 1.2)
	_client._claim_puck = PuckController.ClaimPuck.PREDICTED
	assert_false(_client.loose_puck_within(blade, 0.5), "drawn by the blade, predicted past it")
	_client._sim_pos = blade + Vector3(0.0, 0.0, 0.3)
	assert_true(_client.loose_puck_within(blade, 0.5), "predicted by the blade")


func test_a_lift_draws_the_puck_carrying_on_as_the_hosts_does() -> void:
	_carrier.velocity = Vector3(2.0, 0.0, 1.0)
	watch_signals(_client)
	_client.predict_own_lift()
	_host._land_stick_lift(_checker, 1.0)
	assert_null(_host.puck.carrier, "the host's lift leaves the puck")
	assert_null(_client.drawn_carrier(), "and the client draws it loose at once")
	assert_eq(_client.get_client_carrier_skater(), _carrier, "the carrier view waits for the event")
	assert_almost_eq(_client._release_seed_vel, _host.puck.get_puck_velocity(),
			Vector3.ONE * 0.001, "at the carrier's pace, as the host leaves it")
	assert_signal_emitted(_client, "predicted_lift")


func test_a_lift_is_not_drawn_twice() -> void:
	watch_signals(_client)
	_client.predict_own_lift()
	_client.predict_own_lift()
	assert_signal_emit_count(_client, "predicted_lift", 1)
