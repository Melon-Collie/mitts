extends GutTest

# A client draws the body its own skater hit moving at once, from the contact
# it resolved itself, until the snapshots carry the hit.

const HIT_AT: float = 10.0
const DVEL := Vector3(0.0, 0.0, 4.0)
const SEP := Vector3(0.0, 0.0, 0.05)


func _knock() -> PredictedKnock:
	var k := PredictedKnock.new()
	k.add(HIT_AT, SEP, DVEL)
	return k


func test_a_snapshot_older_than_the_hit_is_owed_the_whole_of_it() -> void:
	var k := _knock()
	k.sum(9.95, 9.95, 0.0, 10.1, 0.0)
	assert_almost_eq(k.velocity.z, 4.0, 0.0001)
	assert_almost_eq(k.position.z, 0.05 + 4.0 * 0.1, 0.0001,
			"the push-out and the step's travel since the hit")


func test_a_snapshot_that_carries_the_hit_is_owed_nothing() -> void:
	var k := _knock()
	k.sum(10.01, 10.01, 0.0, 10.1, 0.0)
	assert_eq(k.position, Vector3.ZERO)
	assert_eq(k.velocity, Vector3.ZERO)


func test_a_blend_across_the_hit_is_owed_what_the_blend_lacks() -> void:
	var k := _knock()
	k.sum(9.99, 10.01, 0.25, 10.1, 0.0)
	assert_almost_eq(k.velocity.z, 3.0, 0.0001, "the later snapshot brought a quarter of it")


func test_the_tick_that_made_the_contact_samples_the_body_it_met() -> void:
	var k := _knock()
	k.sum(9.95, 9.95, 0.0, HIT_AT, 0.0)
	assert_eq(k.position, Vector3.ZERO, "a replay of the hit's own tick resolves it afresh")


func test_a_downed_body_sheds_speed_sliding() -> void:
	var k := _knock()
	k.sum(9.95, 9.95, 0.0, 10.1, 2.0)
	assert_almost_eq(k.velocity.z, 4.0 - 2.0 * 0.1, 0.0001)
	assert_almost_eq(k.position.z, 0.05 + 4.0 * 0.1 - 0.5 * 2.0 * 0.01, 0.0001)


func test_friction_stops_him_and_never_draws_him_back() -> void:
	var k := PredictedKnock.new()
	k.add(HIT_AT, Vector3.ZERO, Vector3(0.0, 0.0, 0.1))
	k.sum(9.95, 9.95, 0.0, 10.3, 2.0)
	assert_almost_eq(k.velocity.z, 0.0, 0.0001)
	assert_gt(k.position.z, 0.0)


func test_contacts_tick_after_tick_add_up() -> void:
	var k := _knock()
	k.add(HIT_AT + 0.011, Vector3.ZERO, Vector3(0.0, 0.0, 0.5))
	k.sum(9.95, 9.95, 0.0, 10.1, 0.0)
	assert_almost_eq(k.velocity.z, 4.5, 0.0001)


func test_a_contact_the_snapshots_reached_is_dropped() -> void:
	var k := _knock()
	k.add(HIT_AT + 0.05, Vector3.ZERO, DVEL)
	k.prune(10.01, 10.1)
	k.sum(9.0, 9.0, 0.0, 10.1, 0.0)
	assert_almost_eq(k.velocity.z, 4.0, 0.0001, "only the later one is left")
	k.prune(10.06, 10.1)
	assert_true(k.is_empty())


func test_a_contact_no_snapshot_reaches_runs_out() -> void:
	var k := _knock()
	k.prune(9.0, HIT_AT + PredictedKnock.MAX_AGE_S + 0.01)
	assert_true(k.is_empty())


func test_a_full_store_makes_room_for_the_newest() -> void:
	var k := PredictedKnock.new()
	for i: int in PredictedKnock.CAPACITY + 3:
		k.add(HIT_AT + 0.001 * i, Vector3.ZERO, Vector3(0.0, 0.0, 1.0))
	k.sum(9.0, 9.0, 0.0, 11.0, 0.0)
	assert_almost_eq(k.velocity.z, float(PredictedKnock.CAPACITY), 0.0001)


# The replay re-resolves each tick against sample_state_at, so it has to meet
# the body the live tick drew.
func test_the_replay_samples_the_knocked_body() -> void:
	var rc := RemoteController.new()
	autofree(rc)
	var entry := BufferedSkaterState.new()
	entry.timestamp = HIT_AT - 0.05
	entry.state = SkaterNetworkState.new()
	entry.state.facing = Vector2(0.0, 1.0)
	rc._state_buffer.append(entry)
	var still: float = rc.sample_state_at(HIT_AT + 0.05).position.z
	rc._knock.add(HIT_AT, SEP, DVEL)
	var knocked: SkaterNetworkState = rc.sample_state_at(HIT_AT + 0.05)
	assert_almost_eq(knocked.position.z - still, 0.05 + 4.0 * 0.05, 0.001)
	assert_almost_eq(knocked.velocity.z, 4.0, 0.001)
