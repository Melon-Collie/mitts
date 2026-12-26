extends GutTest

# AIThreatAssignment — pure man-on-threat partition of backline defenders to
# the carrier's potential receivers. Covers:
#   - no-doubling (each defender a distinct man),
#   - value priority (high-value man gets the closer defender),
#   - odd-man rush (cover the most dangerous, concede the least),
#   - hysteresis (marginal change doesn't flip; a clear change does; an open
#     man picked up with nobody dropped pays no margin),
#   - degenerate (no men / no defenders),
#   - cover_anchor geometry (goal-side of the man).

const OUR_NET := Vector3(0.0, 0.0, GameRules.GOAL_LINE_Z)


func _vel_zero(peers: Array) -> Dictionary:
	var d: Dictionary = {}
	for p: int in peers:
		d[p] = Vector3.ZERO
	return d


func _speed_caps(v: float) -> AISkaterCaps:
	var c := AISkaterCaps.new()
	c.max_speed = v
	return c


func test_faster_defender_takes_the_more_dangerous_man() -> void:
	# Two defenders at the same spot; two men equidistant from it (so distance
	# doesn't decide), one far more dangerous. Speed decides: the FAST defender's
	# higher reach multiplies the bigger threat value, so it's assigned the
	# dangerous man and the slow one takes the cheap man.
	var defenders: Array[int] = [1, 2]
	var men: Array[int] = [10, 20]
	var dpos: Dictionary = {1: Vector3(0, 0, 10), 2: Vector3(0, 0, 10)}
	var mpos: Dictionary = {10: Vector3(-6, 0, 15), 20: Vector3(6, 0, 15)}  # equidistant
	var mval: Dictionary = {10: 0.1, 20: 0.9}                               # 20 dangerous
	var caps: Dictionary = {1: _speed_caps(14.0), 2: _speed_caps(6.0)}
	var out: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), men, mpos, mval, OUR_NET, {}, caps)
	assert_eq(out[1], 20, "the faster defender covers the more dangerous man")
	assert_eq(out[2], 10, "the slower defender takes the cheap man")


# ── No doubling ───────────────────────────────────────────────────────────────

func test_two_defenders_two_men_distinct() -> void:
	var defenders: Array[int] = [1, 2]
	var men: Array[int] = [10, 20]
	# Defender 1 sits by man 10; defender 2 by man 20.
	var dpos: Dictionary = {1: Vector3(-5, 0, 15), 2: Vector3(5, 0, 15)}
	var mpos: Dictionary = {10: Vector3(-5, 0, 18), 20: Vector3(5, 0, 18)}
	var mval: Dictionary = {10: 0.5, 20: 0.5}
	var out: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), men, mpos, mval, OUR_NET, {})
	assert_eq(out.size(), 2, "both defenders assigned")
	assert_ne(out[1], out[2], "defenders take distinct men")
	assert_eq(out[1], 10, "nearer defender 1 covers man 10")
	assert_eq(out[2], 20, "nearer defender 2 covers man 20")


# ── Value priority ──────────────────────────────────────────────────────────

func test_high_value_man_gets_closer_defender() -> void:
	# Defender 1 is close to BOTH men; defender 2 is far. Man 20 is the
	# dangerous one. Maximizing value×reach puts the close defender (1) on
	# the high-value man (20) and the far defender (2) on the cheap man (10).
	var defenders: Array[int] = [1, 2]
	var men: Array[int] = [10, 20]
	var dpos: Dictionary = {1: Vector3(0, 0, 17), 2: Vector3(0, 0, 0)}
	var mpos: Dictionary = {10: Vector3(-4, 0, 19), 20: Vector3(4, 0, 19)}
	var mval: Dictionary = {10: 0.1, 20: 0.9}
	var out: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), men, mpos, mval, OUR_NET, {})
	assert_eq(out[1], 20, "close defender takes the dangerous man")
	assert_eq(out[2], 10, "far defender takes the cheap man")


# ── Odd-man rush: concede the least dangerous ──────────────────────────────

func test_outnumbered_covers_most_dangerous_concedes_least() -> void:
	# Two defenders, three men, all equally reachable (both defenders at the
	# same spot, men equidistant) so VALUE alone decides. The two highest-value
	# men are covered; the lowest-value man is conceded.
	var defenders: Array[int] = [1, 2]
	var men: Array[int] = [10, 20, 30]
	var dpos: Dictionary = {1: Vector3(0, 0, 20), 2: Vector3(0, 0, 20)}
	var mpos: Dictionary = {
		10: Vector3(0, 0, 16),    # lowest value
		20: Vector3(4, 0, 18),
		30: Vector3(-4, 0, 18),
	}
	var mval: Dictionary = {10: 0.1, 20: 0.6, 30: 0.9}
	var out: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), men, mpos, mval, OUR_NET, {})
	assert_eq(out.size(), 2, "two defenders cover two men")
	var covered: Array = out.values()
	assert_false(covered.has(10), "least dangerous man (10) is conceded")
	assert_true(covered.has(20) and covered.has(30),
			"both dangerous men covered; got %s" % str(covered))


# ── Hysteresis ────────────────────────────────────────────────────────────

func test_hysteresis_keeps_marginal_prev() -> void:
	# Symmetric geometry: 1->10/2->20 and 1->20/2->10 score nearly equally.
	# With prev = {1:20, 2:10}, a marginal fresh best must NOT flip it.
	var defenders: Array[int] = [1, 2]
	var men: Array[int] = [10, 20]
	var dpos: Dictionary = {1: Vector3(0, 0, 15), 2: Vector3(0, 0, 15)}
	var mpos: Dictionary = {10: Vector3(-3, 0, 18), 20: Vector3(3, 0, 18)}
	var mval: Dictionary = {10: 0.5, 20: 0.5}
	var prev: Dictionary = {1: 20, 2: 10}
	var out: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), men, mpos, mval, OUR_NET, prev)
	assert_eq(out[1], 20, "marginal change retains prev assignment")
	assert_eq(out[2], 10, "marginal change retains prev assignment")


func test_hysteresis_yields_to_clear_improvement() -> void:
	# Defender 1 right on man 10, defender 2 right on man 20 — the {1:10,2:20}
	# matching is clearly better than the stale prev {1:20,2:10}, so it flips.
	var defenders: Array[int] = [1, 2]
	var men: Array[int] = [10, 20]
	var dpos: Dictionary = {1: Vector3(-6, 0, 18), 2: Vector3(6, 0, 18)}
	var mpos: Dictionary = {10: Vector3(-6, 0, 20), 20: Vector3(6, 0, 20)}
	var mval: Dictionary = {10: 0.5, 20: 0.5}
	var prev: Dictionary = {1: 20, 2: 10}
	var out: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), men, mpos, mval, OUR_NET, prev)
	assert_eq(out[1], 10, "clear improvement flips to the better matching")
	assert_eq(out[2], 20, "clear improvement flips to the better matching")


func test_an_open_man_is_picked_up_without_the_margin() -> void:
	# Two men held by the defenders standing on their cover anchors, and a
	# third defender idle a long skate from a man of little value: covering him
	# adds less than the margin's share of what is already covered. Nobody is
	# traded, so the margin has nothing to damp.
	var defenders: Array[int] = [1, 2, 3]
	var men: Array[int] = [10, 20, 30]
	var mpos: Dictionary = {10: Vector3(-3, 0, 20), 20: Vector3(3, 0, 20),
			30: Vector3(-12, 0, 14)}
	var dpos: Dictionary = {
		1: AIThreatAssignment.cover_anchor(mpos[10], OUR_NET),
		2: AIThreatAssignment.cover_anchor(mpos[20], OUR_NET),
		3: Vector3(12, 0, 8)}
	var mval: Dictionary = {10: 0.8, 20: 0.8, 30: 0.1}
	var prev: Dictionary = {1: 10, 2: 20}
	var held: float = float(mval[10]) + float(mval[20])
	assert_lt(float(mval[30]), held * AIThreatAssignment.HYSTERESIS_MARGIN_FRAC,
			"fixture: the open man is worth less than the margin")
	var out: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), men, mpos, mval, OUR_NET, prev)
	assert_eq(out.get(1, -1), 10, "the held men stay with their defenders")
	assert_eq(out.get(2, -1), 20, "the held men stay with their defenders")
	assert_eq(out.get(3, -1), 30, "the idle defender takes the open man")


func test_an_open_man_is_picked_up_through_a_handoff() -> void:
	# The open man stands only in defender 1's ice and the idle defender may
	# only be handed the man 1 holds: covering him takes 1 off his man and the
	# idle defender onto him. Every held man is still held, so the handoff is
	# taken as soon as it is the better matching.
	var defenders: Array[int] = [1, 2]
	var men: Array[int] = [10, 30]
	var mpos: Dictionary = {10: Vector3(1, 0, 20), 30: Vector3(-8, 0, 18)}
	var dpos: Dictionary = {
		1: AIThreatAssignment.cover_anchor(mpos[10], OUR_NET) + Vector3(-1.5, 0, 0),
		2: AIThreatAssignment.cover_anchor(mpos[10], OUR_NET) + Vector3(1.5, 0, 0)}
	var mval: Dictionary = {10: 0.8, 30: 0.1}
	var prev: Dictionary = {1: 10}
	var eligible: Dictionary = {1: {10: true, 30: true}, 2: {10: true}}
	var out: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), men, mpos, mval, OUR_NET, prev,
			{}, {}, eligible)
	assert_eq(out.get(2, -1), 10, "the idle defender takes the held man over")
	assert_eq(out.get(1, -1), 30, "and his defender goes to the open man")


# ── Degenerate ────────────────────────────────────────────────────────────

func test_empty_inputs_yield_empty() -> void:
	var none: Array[int] = []
	var men: Array[int] = [10]
	assert_eq(AIThreatAssignment.assign(
			none, {}, {}, men, {10: Vector3.ZERO}, {10: 0.5}, OUR_NET, {}).size(),
			0, "no defenders → empty")
	var defs: Array[int] = [1]
	var no_men: Array[int] = []
	assert_eq(AIThreatAssignment.assign(
			defs, {1: Vector3.ZERO}, {1: Vector3.ZERO}, no_men, {}, {}, OUR_NET, {}).size(),
			0, "no men → empty")


# ── The house first ─────────────────────────────────────────────

func test_house_override_covers_a_man_pure_matching_would_concede() -> void:
	# Odd-man: 2 defenders, 3 men. Man 10 is a lethal backdoor (high finish
	# danger) but a LOW pass value (contested feed lane). Men 20/30 are higher
	# pass value. Pure value×reach concedes the backdoor; the override pins it.
	var defenders: Array[int] = [1, 2]
	var men: Array[int] = [10, 20, 30]
	var dpos: Dictionary = {1: Vector3(0, 0, 20), 2: Vector3(0, 0, 20)}
	var mpos: Dictionary = {
		10: Vector3(0, 0, 25),    # backdoor, right on the net
		20: Vector3(5, 0, 18),
		30: Vector3(-5, 0, 18),
	}
	var mval: Dictionary = {10: 0.2, 20: 0.8, 30: 0.7}

	# Baseline (no danger supplied): backdoor 10 is conceded.
	var base: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), men, mpos, mval, OUR_NET, {})
	assert_false(base.values().has(10),
			"without the override, the low-value backdoor is conceded")

	# With finish danger on 10 above the bar: it's covered regardless.
	var mdanger: Dictionary = {10: 0.9, 20: 0.1, 30: 0.1}
	var out: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), men, mpos, mval, OUR_NET, {}, {}, mdanger)
	assert_true(out.values().has(10),
			"the net-front override covers the lethal backdoor man")
	assert_true(out.values().has(20),
			"the remaining defender still takes the higher-value perimeter man (20)")
	assert_false(out.values().has(30),
			"the lower-value perimeter man (30) is the one conceded now")


func test_house_override_off_below_the_danger_bar() -> void:
	# Same geometry, but no man clears NET_FRONT_DANGER_BAR → the override is a
	# no-op and the result matches pure value×reach matching.
	var defenders: Array[int] = [1, 2]
	var men: Array[int] = [10, 20]
	var dpos: Dictionary = {1: Vector3(0, 0, 17), 2: Vector3(0, 0, 0)}
	var mpos: Dictionary = {10: Vector3(-4, 0, 19), 20: Vector3(4, 0, 19)}
	var mval: Dictionary = {10: 0.1, 20: 0.9}
	var low_danger: Dictionary = {10: 0.2, 20: 0.3}   # both under 0.45
	var out: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), men, mpos, mval, OUR_NET, {}, {}, low_danger)
	assert_eq(out[1], 20, "below the bar, the close defender still takes the high-value man")
	assert_eq(out[2], 10, "below the bar, the far defender takes the cheap man")


# The house man (10) and two defenders on his cover anchor's depth, `near_m` and
# `far_m` out from it, the far one holding him from last tick.
func _house_after_holding(near_m: float, far_m: float) -> Dictionary:
	var defenders: Array[int] = [1, 2]
	var men: Array[int] = [10, 20]
	var mpos: Dictionary = {10: Vector3(0, 0, 22), 20: Vector3(6, 0, 12)}
	var anchor: Vector3 = AIThreatAssignment.cover_anchor(mpos[10], OUR_NET)
	var dpos: Dictionary = {1: anchor + Vector3(near_m, 0, 0), 2: anchor - Vector3(far_m, 0, 0)}
	return AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), men, mpos, {10: 0.3, 20: 0.5}, OUR_NET,
			{2: 10, 1: 20}, {}, {10: 0.9, 20: 0.1})


func test_the_house_man_stays_with_his_defender_over_one_as_near() -> void:
	var out: Dictionary = _house_after_holding(1.5, 1.8)
	assert_eq(out.get(2, -1), 10, "no trade over a few tenths of a metre")
	assert_eq(out.get(1, -1), 20)


func test_the_house_man_goes_to_a_defender_clearly_nearer() -> void:
	var out: Dictionary = _house_after_holding(0.5, 9.0)
	assert_eq(out.get(1, -1), 10, "the body beside him has him, not the one drawn away")


func test_two_men_in_the_house_are_matched_before_the_perimeter() -> void:
	# Two lethal men and a dearer feed outside, two defenders: neither lethal
	# man is left for the feed.
	var defenders: Array[int] = [1, 2]
	var men: Array[int] = [10, 20, 30]
	var mpos: Dictionary = {10: Vector3(-2, 0, 24), 20: Vector3(2, 0, 20), 30: Vector3(6, 0, 16)}
	var dpos: Dictionary = {1: Vector3(-2, 0, 21), 2: Vector3(4, 0, 18)}
	var out: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), men, mpos, {10: 0.2, 20: 0.2, 30: 0.9},
			OUR_NET, {}, {}, {10: 0.9, 20: 0.7, 30: 0.1})
	assert_eq(out.get(1, -1), 10)
	assert_eq(out.get(2, -1), 20)


func test_the_house_breaks_exact_danger_ties_by_peer_id() -> void:
	# Two net-front men mirrored about the slot at equal depth. score_shoot is
	# x-symmetric, so this pair scores BIT-IDENTICALLY in live play — the faceoff
	# net-front. One defender, so only the house man is covered and the loser of
	# the tie is visibly conceded.
	#
	# `men` arrives in the snapshot's insertion order (peer registration), which
	# is not sorted, so the tie must be broken explicitly or the winner depends on
	# who joined the match first — and flips if that order ever changes, dragging
	# the sticky house defender back and forth across the crease.
	var defenders: Array[int] = [1]
	var dpos: Dictionary = {1: Vector3(0, 0, 20)}
	var mpos: Dictionary = {10: Vector3(-2, 0, 25), 20: Vector3(2, 0, 25)}
	var mval: Dictionary = {10: 0.5, 20: 0.5}
	var mdanger: Dictionary = {10: 0.9, 20: 0.9}

	var ascending: Array[int] = [10, 20]
	var descending: Array[int] = [20, 10]
	var a: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), ascending, mpos, mval,
			OUR_NET, {}, {}, mdanger)
	var b: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), descending, mpos, mval,
			OUR_NET, {}, {}, mdanger)
	assert_eq(a[1], 10, "the lower peer id wins the tie")
	assert_eq(b[1], 10,
			"and wins it from the other list order too — it is not "
			+ "decided by snapshot insertion order")


func test_a_more_dangerous_man_still_beats_a_lower_peer_id() -> void:
	# Guard on the tiebreak above: peer id orders EQUAL danger, it never
	# outranks danger itself. Man 20 is the lethal one despite the higher id.
	var defenders: Array[int] = [1]
	var dpos: Dictionary = {1: Vector3(0, 0, 20)}
	var mpos: Dictionary = {10: Vector3(-2, 0, 25), 20: Vector3(2, 0, 25)}
	var mval: Dictionary = {10: 0.5, 20: 0.5}
	var mdanger: Dictionary = {10: 0.6, 20: 0.95}
	var men: Array[int] = [10, 20]
	var out: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), men, mpos, mval,
			OUR_NET, {}, {}, mdanger)
	assert_eq(out[1], 20, "danger decides; the id is only the tiebreak")


# ── Matching ties ──────────────────────────────────────────────────────────

# Two defenders mirrored about x=0 at the same depth, two men stacked on the
# centreline (net-front + high slot). Every defender is EQUIDISTANT from both
# men, so reward[1][m] == reward[2][m] for each man and the two matchings sum
# the same pair of floats in opposite order — an exactly-equal total in IEEE754,
# not a near-tie. Realistic: two D flanking a net-front man with a high-slot
# man behind him.
func _tied_2v2() -> Array:
	var defenders: Array[int] = [1, 2]
	var dpos: Dictionary = {1: Vector3(-3, 0, 20), 2: Vector3(3, 0, 20)}
	var mpos: Dictionary = {10: Vector3(0, 0, 24), 20: Vector3(0, 0, 16)}
	var mval: Dictionary = {10: 0.7, 20: 0.4}
	return [defenders, dpos, mpos, mval]


func test_matching_ties_do_not_depend_on_men_order() -> void:
	# `men` follows the snapshot's insertion order (peer registration), not peer
	# order, so without an explicit tiebreak a standing tie resolves by who
	# joined the session first — and flips if a rejoin ever re-registers
	# mid-session. HYSTERESIS_MARGIN_FRAC cannot damp that flip: both matchings
	# score identically, so the retain branch holds and whichever arrived first
	# simply sticks.
	var f: Array = _tied_2v2()
	var defenders: Array[int] = f[0]
	var ascending: Array[int] = [10, 20]
	var descending: Array[int] = [20, 10]
	var a: Dictionary = AIThreatAssignment.assign(
			defenders, f[1], _vel_zero(defenders), ascending, f[2], f[3], OUR_NET, {})
	var b: Dictionary = AIThreatAssignment.assign(
			defenders, f[1], _vel_zero(defenders), descending, f[2], f[3], OUR_NET, {})
	assert_eq(a, b, "the tied matching is the same from both men orders")
	# And the winner is the named one: the earliest defender takes the lower id.
	assert_eq(a[1], 10, "the earliest defender takes the lower man peer id")
	assert_eq(a[2], 20, "the other defender takes the remaining man")


func test_a_better_matching_still_beats_the_peer_id_tiebreak() -> void:
	# Guard: the id orders EQUAL-reward matchings, it never outranks reward.
	# Same fixture, but defender 2 is parked on man 20 — pairing 1→10, 2→20 is
	# now strictly the better total AND happens to be the tiebreak's answer, so
	# push the far man's value up until crossing is strictly better instead.
	var defenders: Array[int] = [1, 2]
	var dpos: Dictionary = {1: Vector3(-3, 0, 20), 2: Vector3(3, 0, 20)}
	var mpos: Dictionary = {10: Vector3(6, 0, 22), 20: Vector3(-6, 0, 22)}
	var mval: Dictionary = {10: 0.5, 20: 0.5}
	var men: Array[int] = [10, 20]
	var out: Dictionary = AIThreatAssignment.assign(
			defenders, dpos, _vel_zero(defenders), men, mpos, mval, OUR_NET, {})
	assert_eq(out[1], 20, "defender 1 covers the man on its own side")
	assert_eq(out[2], 10, "reward decides; the lower id does not pull man 10 over")


# ── Cover anchor geometry ──────────────────────────────────────────────────

func test_cover_anchor_is_goal_side_of_man() -> void:
	var man := Vector3(5, 0, 10)
	var anchor: Vector3 = AIThreatAssignment.cover_anchor(man, OUR_NET)
	# Anchor is COVER_DEPTH_M from the man, toward our net.
	assert_almost_eq(man.distance_to(anchor),
			AIThreatAssignment.COVER_DEPTH_M, 0.001,
			"anchor sits COVER_DEPTH_M off the man")
	assert_lt(anchor.distance_to(OUR_NET), man.distance_to(OUR_NET),
			"anchor is closer to our net than the man (goal-side)")


func test_cover_anchor_stays_in_front_of_the_goal_line() -> void:
	# A man AT/BEHIND the goal line (corner lurker, wraparound walker) must
	# not station his marker behind the line with him — the anchor is held a
	# buffer in front (front him at the post; the goalie's RVH owns the wrap).
	var man := Vector3(3.0, 0.0, 27.5)   # behind the +Z goal line
	var anchor: Vector3 = AIThreatAssignment.cover_anchor(man, OUR_NET)
	assert_lt(anchor.z, GameRules.GOAL_LINE_Z - 0.99,
			"anchor clamps a buffer in front of the goal line; got z=%f"
			% anchor.z)
