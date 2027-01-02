extends GutTest

# A client draws the loose puck onto the stick of another player who catches it, by the
# host's own test, ahead of the host's word (PuckController._predict_remote_catch).

const OWN_PEER: int = 1
const CATCHER_PEER: int = 3

var _catcher: Skater = null
var _other: Skater = null
var _pc: PuckController = null
var _catcher_peer: int = CATCHER_PEER


func before_each() -> void:
	_catcher_peer = CATCHER_PEER
	_catcher = _skater_at(Vector3(0.0, 0.0, -8.0))
	_other = _skater_at(Vector3(12.0, 0.0, 8.0))
	var puck: Puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	add_child_autofree(puck)
	puck.set_physics_process(false)
	puck.set_process(false)
	_pc = PuckController.new()
	add_child_autofree(_pc)
	_pc.set_physics_process(false)
	_pc.set_process(false)
	_pc.setup(puck, false)
	_pc.set_skater_getter(func() -> Array: return [_catcher, _other])
	_pc.set_peer_id_resolver(func(s: Skater) -> int: return _catcher_peer if s == _catcher else 4)


func _skater_at(at: Vector3) -> Skater:
	var skater: Skater = load("res://Scenes/Skater.tscn").instantiate() as Skater
	add_child_autofree(skater)
	skater.global_position = at
	skater.set_physics_process(false)
	skater.set_process(false)
	skater.capture_prev_blade_contact()
	return skater


# Slides the predicted puck onto the catcher's blade at `speed` along z.
func _feed(speed: float) -> void:
	var blade: Vector3 = _catcher.get_blade_contact_global()
	blade.y = _pc.puck.ice_height
	_pc._catch_prev_pos = blade + Vector3(0.0, 0.0, 0.6)
	_pc._catch_prev_frame = Engine.get_physics_frames() - 1
	_pc._sim_pos = blade
	_pc._sim_vel = Vector3(0.0, 0.0, -speed)
	_pc._sim_stopped = false
	_pc._predict_remote_catch()


func _snapshot(at: float, carrier: int) -> void:
	var b := BufferedPuckState.new()
	b.timestamp = at
	b.state = PuckNetworkState.new()
	b.state.carrier_peer_id = carrier
	_pc._state_buffer.append(b)


func test_a_pass_onto_his_stick_is_drawn_caught() -> void:
	_feed(5.0)
	assert_eq(_pc.drawn_carrier(), _catcher)
	assert_eq(_pc.get_client_carrier_peer_id(), -1, "the carrier view is the host's events' alone")
	assert_null(_pc.drawn_carrier_at(_pc._caught_at - 0.05), "nobody's before he caught it")


func test_a_puck_too_hot_to_hold_is_not() -> void:
	_feed(60.0)
	assert_null(_pc.drawn_carrier())


func test_another_stick_at_it_leaves_it_loose() -> void:
	_other.global_position = _catcher.global_position + Vector3(0.6, 0.0, 0.0)
	_other.capture_prev_blade_contact()
	_feed(5.0)
	assert_null(_pc.drawn_carrier())


func test_a_puck_just_off_a_stick_is_not_called() -> void:
	_pc._let_go_at = NetworkManager.local_time()
	_feed(5.0)
	assert_null(_pc.drawn_carrier())


func test_his_own_stick_is_not_this_prediction() -> void:
	_catcher_peer = NetworkManager.local_peer_id()
	_feed(5.0)
	assert_null(_pc.drawn_carrier())


func test_a_snapshot_from_before_the_catch_says_nothing() -> void:
	_feed(5.0)
	_snapshot(_pc._caught_at - 0.02, -1)
	assert_true(_pc._holds_predicted_catch())


func test_a_later_snapshot_with_it_loose_takes_it_back() -> void:
	_feed(5.0)
	_snapshot(_pc._caught_at + 0.1, -1)
	assert_false(_pc._holds_predicted_catch())
	assert_null(_pc.drawn_carrier())


func test_the_hosts_event_settles_it() -> void:
	_feed(5.0)
	_pc.notify_remote_pickup(_catcher, CATCHER_PEER)
	assert_eq(_pc.drawn_carrier(), _catcher)
	assert_null(_pc._caught_by)
