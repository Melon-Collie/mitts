extends GutTest

# Where the carry search has each defender once the carrier has skated a move:
# chasing the puck he can see to where it went (AICarrierCarrySearch._chase_to),
# never carried on at his present velocity.

const TARGET := Vector3(0.0, 0.0, -10.0)
const STICK: float = AIBotMechanics.BLADE_REACH_M
const SLACK: float = 1e-3


# One defender at `pos` moving at `vel`, read chasing the puck to TARGET over
# `time`: [where he is then, the velocity the search reads him at].
func _chased(pos: Vector3, vel: Vector3, time: float) -> Array[Vector3]:
	var field := AICarrierField.new()
	field.opponents = [pos]
	field.opponent_vels = [vel]
	field.opponent_caps = [null]
	var search := AICarrierCarrySearch.new(field)
	var out: Array[Vector3] = []
	search._chase_to(TARGET, time, out)
	return [out[0], search._chase_vels[0]]


func test_a_man_skating_at_the_puck_stops_a_stick_from_it() -> void:
	# Three metres off and closing at 8 m/s, a second on. Carried on at his
	# velocity he is five metres out the far side of the carrier.
	var pos: Vector3 = TARGET + Vector3(0, 0, 3.0)
	var then: Vector3 = _chased(pos, Vector3(0, 0, -8.0), 1.0)[0]
	assert_almost_eq((then - TARGET).length(), STICK, SLACK, "a stick off the puck")
	assert_gt(then.z, TARGET.z, "on the side he came from")


func test_a_man_already_on_the_puck_stays_where_he_is() -> void:
	var pos: Vector3 = TARGET + Vector3(0.5, 0, 0.5)
	var read: Array[Vector3] = _chased(pos, Vector3(0, 0, -6.0), 0.5)
	assert_eq(read[0], pos)
	assert_eq(read[1], Vector3.ZERO, "and is read standing on it")


func test_a_man_too_far_to_make_it_comes_up_short_on_his_own_line() -> void:
	var pos: Vector3 = TARGET + Vector3(12.0, 0, 0)
	var then: Vector3 = _chased(pos, Vector3.ZERO, 0.5)[0]
	assert_gt(then.x, TARGET.x + STICK, "short of the puck")
	assert_lt(then.x, pos.x, "nearer it than he started")
	assert_almost_eq(then.z, TARGET.z, SLACK, "on the line from him to it")


func test_a_man_skating_away_brakes_for_the_puck() -> void:
	# Four metres off and leaving at 6 m/s. A second on he is still further off,
	# since the brake takes that long, but by less than his coast: his present
	# velocity is not carried on.
	var pos: Vector3 = TARGET + Vector3(0, 0, 4.0)
	var vel := Vector3(0, 0, 6.0)
	var read: Array[Vector3] = _chased(pos, vel, 1.0)
	assert_lt((read[0] - TARGET).length(), (pos + vel - TARGET).length() - 1.0,
			"well short of where coasting has him")
	assert_lt(read[1].z, vel.z, "read slower than he is going")
	var later: Vector3 = _chased(pos, vel, 3.0)[0]
	assert_lt((later - TARGET).length(), 4.0, "and three seconds on, nearer than he started")


func test_the_velocity_read_is_the_chase_that_gets_him_there() -> void:
	var pos: Vector3 = TARGET + Vector3(6.0, 0, 2.0)
	var read: Array[Vector3] = _chased(pos, Vector3(1.0, 0, -2.0), 0.8)
	assert_almost_eq(read[1], (read[0] - pos) / 0.8, Vector3.ONE * SLACK)
