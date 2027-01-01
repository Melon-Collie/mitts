extends GutTest

# ReplayPlaybackEngine builds a fresh SkaterNetworkState per rendered frame and
# copies the recorded fields across by hand, so a field added to the wire and
# missed here plays back at its default — the leans did, and every goal replay
# showed the skaters bolt upright. Every field of the state reaches the
# controller with its recorded value unless listed below with its reason.

const _NOT_PLAYED_BACK: Dictionary = {
	# Hermite tangents and clocks: consumed by the interpolation itself.
	"facing_angular_velocity": "a tangent, consumed by the interpolation",
	"upper_body_angular_velocity": "a tangent, consumed by the interpolation",
	"last_processed_host_timestamp": "an input ack, meaningless in playback",
	"host_timestamp": "host-only, not serialized",
	"blade_contact_world": "host-only, not serialized",
	"top_hand_world": "host-only, not serialized",
	"settle_left_s": "host-only, not serialized",
	"slapshot_pin_offset": "places the carried puck, which the engine poses itself",
}


class StubGameState extends Node:
	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return false


class CaptureController extends SkaterController:
	var applied: SkaterNetworkState = null

	func apply_replay_state(state: SkaterNetworkState, _delta: float) -> void:
		applied = state


func _recorded_value(value: Variant) -> Variant:
	match typeof(value):
		TYPE_BOOL:
			return not value
		TYPE_INT:
			return -1 if value != -1 else 2
		TYPE_FLOAT:
			return 0.37
		TYPE_VECTOR2:
			return Vector2(0.6, -0.8)
		TYPE_VECTOR3:
			return Vector3(0.4, -0.3, 0.2)
	return null


func _state_fields() -> Array[String]:
	var out: Array[String] = []
	for prop: Dictionary in SkaterNetworkState.new().get_property_list():
		if int(prop["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			out.append(String(prop["name"]))
	return out


func test_every_recorded_field_reaches_the_controller() -> void:
	var recorded := SkaterNetworkState.new()
	var fields: Array[String] = _state_fields()
	assert_gt(fields.size(), 20, "the property scan must actually find the state's fields")
	for field: String in fields:
		var value: Variant = _recorded_value(recorded.get(field))
		assert_not_null(value, "%s has a type this test cannot fill" % field)
		recorded.set(field, value)
	var controller := CaptureController.new()
	autofree(controller)
	var record := PlayerRecord.new(7, 0, false, null)
	record.controller = controller
	var snap: Dictionary = {"skaters": {7: recorded}, "puck": null, "goalies": []}
	# Both bracket ends hold the recording, so any carry — lerp or newest end —
	# lands on it.
	ReplayPlaybackEngine.apply_interpolated_snapshot(
			snap, snap, 0.5, 1.0 / 60.0, 1.0 / 60.0, {7: record}, null, [])
	assert_not_null(controller.applied, "the engine applied a state")
	for field: String in fields:
		if _NOT_PLAYED_BACK.has(field):
			continue
		assert_eq(controller.applied.get(field), recorded.get(field),
				"%s plays back at its recorded value" % field)


# Carried is half of it: the replayed skater must address the side the shooter
# did, backhand included.
func test_a_replayed_wrister_addresses_the_recorded_side() -> void:
	var controller: SkaterController = _replayed_skater()
	var skater: Skater = controller.skater
	for side: int in [-1, 1]:
		var state := SkaterNetworkState.new()
		state.position = skater.global_position
		state.facing = Vector2(0.0, -1.0)
		state.shot_state = SkaterStateMachine.State.WRISTER_AIM
		state.blade_side = side
		state.blade_position = Vector3(0.3, -0.85, -1.0)
		state.top_hand_position = Vector3(0.2, -0.1, -0.2)
		controller.apply_replay_state(state, 1.0 / 60.0)
		skater._physics_process(1.0 / 120.0)
		assert_eq(skater.get_wrister_address_side(), side,
				"the replay addresses the recorded side (%d)" % side)


# A boxed skater is out of sight for as long as the clip has him in the box.
func test_a_replayed_skater_is_hidden_while_the_clip_has_him_in_the_box() -> void:
	var controller: SkaterController = _replayed_skater()
	var state := SkaterNetworkState.new()
	state.position = controller.skater.global_position
	state.facing = Vector2(0.0, -1.0)
	state.boxed = true
	controller.apply_replay_state(state, 1.0 / 60.0)
	assert_false(controller.skater.visible)
	state.boxed = false
	controller.apply_replay_state(state, 1.0 / 60.0)
	assert_true(controller.skater.visible, "and back on the ice when it lets him out")


# A live skater ghosted when the replay starts (he is in the box) is drawn solid
# through a clip that has him on the ice, and a ghost where the clip has one.
func test_a_replayed_skater_is_a_ghost_only_where_the_clip_has_one() -> void:
	var controller: SkaterController = _replayed_skater()
	var skater: Skater = controller.skater
	skater.set_ghost(true)
	var state := SkaterNetworkState.new()
	state.position = skater.global_position
	state.facing = Vector2(0.0, -1.0)
	controller.apply_replay_state(state, 1.0 / 60.0)
	assert_false(skater.is_ghost)
	assert_false(skater._paint.is_ghost(), "and painted solid")
	state.is_ghost = true
	controller.apply_replay_state(state, 1.0 / 60.0)
	assert_true(skater._paint.is_ghost(), "an offside in the clip is still a ghost")


# And a replayed carry keeps the side the carrier had, so its puck is pinned
# where it was; a live carry decides it again once the replay lets go.
func test_a_replayed_carry_keeps_the_recorded_side() -> void:
	var controller: SkaterController = _replayed_skater()
	var skater: Skater = controller.skater
	for side: int in [-1, 1, -1]:
		var state := SkaterNetworkState.new()
		state.position = skater.global_position
		state.facing = Vector2(0.0, -1.0)
		state.shot_state = SkaterStateMachine.State.SKATING_WITH_PUCK
		state.blade_side = side
		state.blade_position = Vector3(0.3, -0.85, -1.0)
		state.top_hand_position = Vector3(0.2, -0.1, -0.2)
		controller.apply_replay_state(state, 1.0 / 60.0)
		skater._physics_process(1.0 / 120.0)
		assert_eq(skater.wire_blade_side(state.shot_state), side, "the replay carries on the recorded side (%d)" % side)
	# The tick steps the carry again once a frame has gone by without the replay.
	await get_tree().process_frame
	await get_tree().process_frame
	for _i: int in 3:
		skater._physics_process(1.0 / 120.0)
	assert_eq(skater._wire_carry_age, Skater._WIRE_SIDE_LAPSE_TICKS,
			"with no recorded side coming, the skater decides it again")


# The render hook that turns a live head yields to a replay, which has to turn it
# itself: a shooter's to the net he shoots at, anyone else's to the puck.
func test_a_replayed_head_looks_where_a_live_one_does() -> void:
	var controller: SkaterController = _replayed_skater()
	var skater: Skater = controller.skater
	skater.set_team_id_resolver(func() -> int: return 0)
	var net: Vector3 = HeadLookRules.attacking_net(0)
	# Turned 40° off the net, with the puck off his other shoulder.
	var off_net: Vector2 = Vector2(0.0, signf(net.z)).rotated(deg_to_rad(40.0))
	var beside: Vector2 = off_net.rotated(deg_to_rad(40.0))
	controller.puck.global_position = skater.global_position + Vector3(beside.x, 0.0, beside.y) * 5.0
	var state := SkaterNetworkState.new()
	state.position = skater.global_position
	state.facing = off_net
	state.blade_position = Vector3(0.3, -0.85, -1.0)
	state.top_hand_position = Vector3(0.2, -0.1, -0.2)
	for shooting: bool in [true, false]:
		state.shot_state = SkaterStateMachine.State.WRISTER_AIM if shooting \
				else SkaterStateMachine.State.SKATING_WITHOUT_PUCK
		for _i: int in 90:
			controller.apply_replay_state(state, 1.0 / 60.0)
		var target: Vector3 = net if shooting else controller.puck.global_position
		var local: Vector3 = skater.upper_body_to_local(target)
		var bearing: float = atan2(local.x, -local.z)
		assert_gt(absf(bearing), deg_to_rad(20.0), "the target is off to one side")
		assert_almost_eq(controller._pose.head_angle, bearing, deg_to_rad(2.0),
				"his head is on the %s" % ("net" if shooting else "puck"))


# A live skater and its controller, both still, for apply_replay_state to drive.
func _replayed_skater() -> SkaterController:
	var puck: Puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	add_child_autofree(puck)
	var skater: Skater = load("res://Scenes/Skater.tscn").instantiate() as Skater
	add_child_autofree(skater)
	skater.global_position = Vector3(0.0, GameRules.FACEOFF_SPAWN_HEIGHT, 0.0)
	skater.set_process(false)
	skater.set_physics_process(false)
	var game_state := StubGameState.new()
	add_child_autofree(game_state)
	var controller := SkaterController.new()
	add_child_autofree(controller)
	controller.setup(skater, puck, game_state)
	controller.set_process(false)
	controller.set_physics_process(false)
	return controller
