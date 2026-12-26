extends GutTest

# Properties of AIShotOdds that hold whatever the measured field says.

const GOAL_Z: float = -GameRules.GOAL_LINE_Z


func _keeper_at(goal: Vector3, x: float, depth: float) -> Vector3:
	return Vector3(x, 0.0, goal.z - signf(goal.z) * depth)


func test_odds_are_probabilities_across_the_zone() -> void:
	var goal := Vector3(0.0, 0.0, GOAL_Z)
	for fwd: float in [0.5, 2.0, 5.0, 9.0, 14.0, 20.0]:
		for x: float in [-9.0, -4.0, 0.0, 4.0, 9.0]:
			var release := Vector3(x, 0.0, GOAL_Z + fwd)
			for kx: float in [-0.8, 0.0, 0.8]:
				var k: Vector3 = _keeper_at(goal, kx, 1.5)
				var now: float = AIShotOdds.shot_now(release, goal, k, kx * 2.0, AIShotOdds.Stance.UPRIGHT)
				assert_between(now, 0.0, 1.0, "shot_now at (%.1f, %.1f)" % [x, fwd])
				var fed: float = AIShotOdds.feed(release + Vector3(4.0, 0.0, 0.0), release,
						15.0, goal, k, true)
				assert_between(fed, 0.0, 1.0, "feed at (%.1f, %.1f)" % [x, fwd])


func test_no_shot_from_on_or_behind_the_goal_line() -> void:
	var goal := Vector3(0.0, 0.0, GOAL_Z)
	var k: Vector3 = _keeper_at(goal, 0.0, 1.0)
	for x: float in [-2.0, 0.0, 2.0]:
		for behind: float in [0.0, 1.0, 3.0]:
			var release := Vector3(x, 0.0, GOAL_Z - behind)
			assert_eq(AIShotOdds.shot_now(release, goal, k, 0.0, AIShotOdds.Stance.UPRIGHT), 0.0)
			assert_eq(AIShotOdds.feed(Vector3(0.0, 0.0, GOAL_Z + 6.0), release, 15.0, goal, k,
					false), 0.0)


func test_the_far_net_reads_as_the_measured_net_seen_from_the_other_end() -> void:
	# The field was measured at the -Z net. A query at the +Z net is the same
	# situation turned through 180°: x and z both flip, and the keeper's motion
	# with them.
	var near := Vector3(0.0, 0.0, GOAL_Z)
	var far := Vector3(0.0, 0.0, -GOAL_Z)
	for release_x: float in [-5.0, -1.5, 2.0, 6.0]:
		for fwd: float in [3.0, 6.5, 10.0]:
			var r_near := Vector3(release_x, 0.0, GOAL_Z + fwd)
			var r_far := Vector3(-release_x, 0.0, -GOAL_Z - fwd)
			var k_near: Vector3 = _keeper_at(near, 0.4, 1.4)
			var k_far: Vector3 = _keeper_at(far, -0.4, 1.4)
			assert_almost_eq(AIShotOdds.shot_now(r_far, far, k_far, -1.5, AIShotOdds.Stance.UPRIGHT),
					AIShotOdds.shot_now(r_near, near, k_near, 1.5, AIShotOdds.Stance.UPRIGHT), 1e-5,
					"shot_now mirrors at (%.1f, %.1f)" % [release_x, fwd])
			var yaw: float = PI - 0.5
			assert_almost_eq(
					AIShotOdds.shot_now(r_far, far, k_far, -1.5, AIShotOdds.Stance.UPRIGHT,
							yaw + PI),
					AIShotOdds.shot_now(r_near, near, k_near, 1.5, AIShotOdds.Stance.UPRIGHT,
							yaw), 1e-5,
					"shot_now with a facing mirrors at (%.1f, %.1f)" % [release_x, fwd])
			var p_near := Vector3(release_x + 3.0, 0.0, GOAL_Z + fwd + 2.0)
			var p_far := Vector3(-release_x - 3.0, 0.0, -GOAL_Z - fwd - 2.0)
			assert_almost_eq(AIShotOdds.feed(p_far, r_far, 16.0, far, k_far, true),
					AIShotOdds.feed(p_near, r_near, 16.0, near, k_near, true), 1e-5,
					"feed mirrors at (%.1f, %.1f)" % [release_x, fwd])


# A pass along the keeper's own line, to a man straight behind the passer, asks
# him to go nowhere: he is as set on the receiver as on a carry there, whatever
# the field measured of feeds across him. The share of a measured feed's odds
# the pass keeps grows with the travel it asks, and is all of them from the
# least travel any feed there was measured at.
func test_a_feed_that_moves_the_keeper_nowhere_is_a_shot_at_him_set() -> void:
	var goal := Vector3(0.0, 0.0, GOAL_Z)
	for out: float in [5.0, 6.5, 8.0, 11.0]:
		for x: float in [0.0, 3.0, -5.0]:
			var receiver := Vector3(x, 0.0, GOAL_Z + out)
			var passer: Vector3 = receiver.lerp(goal, 2.0 / receiver.distance_to(goal))
			var keeper: Vector3 = AIGoalieModel.goalie_squared_pos(_keeper_at(goal, 0.0,
					AIGoalieModel.GOALIE_RESTING_DEPTH_M), goal, passer)
			var what: String = "receiver (%.0f, %.1f out)" % [x, out]
			for one_timer: bool in [true, false]:
				assert_almost_eq(AIShotOdds.feed(passer, receiver, 14.0, goal, keeper, one_timer),
						AIShotOdds.shot_set(receiver, goal), 1e-4, "%s, straight back: set on him" % what)
			assert_almost_eq(AIShotOdds._travel_share(AIShotOdds._field(), passer, receiver, goal, keeper), 0.0, 1e-4, "%s: no share" % what)
			# Caught off the receiver's line when it leaves, he has that to make up.
			assert_gt(AIShotOdds._travel_share(AIShotOdds._field(), passer, receiver, goal, keeper + Vector3(0.6, 0.0, 0.0)), 0.5,
					"%s, the keeper 0.6 m off it: a feed to him" % what)
			# A passer further and further round to the other side of the net from
			# the receiver asks the keeper further and further across.
			var away: float = -1.0 if x >= 0.0 else 1.0
			var prev: float = 0.0
			for round_m: float in [0.2, 0.5, 1.0, 2.0, 4.0, 8.0]:
				var from: Vector3 = passer + Vector3(away * round_m, 0.0, 0.0)
				var share: float = AIShotOdds._travel_share(AIShotOdds._field(), from, receiver, goal,
						AIGoalieModel.goalie_squared_pos(keeper, goal, from))
				assert_gte(share, prev, "%s, from %.1f m round: no smaller a share" % [what, round_m])
				prev = share
			assert_eq(prev, 1.0, "%s: a pass across him keeps all of what was measured" % what)


func test_a_set_keeper_reads_the_measured_set_cell() -> void:
	# "Square and set on it" is a measured situation, so at every spot of the
	# settled keeper's grid the set read IS what was measured there. A spot in the
	# boards has none, nor one the keeper stood in front of.
	var goal := Vector3(0.0, 0.0, GOAL_Z)
	var field: AIShotField = AIShotOdds._field()
	var checked: int = 0
	for fi: int in AIShotFieldData.SET_FWD.size():
		for xi: int in field.set_columns:
			var measured: float = field.set_odds[fi * field.set_columns + xi]
			if measured < 0.0:
				continue
			checked += 1
			var x: float = xi * AIShotFieldData.SET_X_STEP_M - AIShotFieldData.SET_X_MAX_M
			var fwd: float = AIShotFieldData.SET_FWD[fi]
			assert_almost_eq(AIShotOdds.shot_set(Vector3(x, 0.0, GOAL_Z + fwd), goal), measured, 1e-5,
					"the set read at (%.1f, %.2f) is the measured one" % [x, fwd])
	assert_gt(checked, 0, "the field has a settled keeper to check")


# A keeper drifting across slower than this has stopped.
const STOPPED_M_S: float = 0.05


# The settled keeper's cell in each spot's kernel cells, -1 for a spot in the boards.
func _set_cells() -> PackedInt32Array:
	var field: AIShotField = AIShotOdds._field()
	var out := PackedInt32Array()
	out.resize(field.spot_first.size())
	out.fill(-1)
	for spot: int in out.size():
		for c: int in range(field.spot_first[spot], field.spot_first[spot] + field.spot_count[spot]):
			if field.kind[c] == AIShotOdds.CellKind.SET:
				out[spot] = c
	return out


func test_the_set_cells_read_square_on_the_shot() -> void:
	# squareness() and the generator's reads share a facing convention: a keeper
	# settled on the carrier faces him. Within a couple of metres of the line he
	# sets on the post rather than square; out from there every SET cell whose
	# keeper has stopped faces the shot. Far out by the boards the harness reads
	# him while he still drifts across (under its per-tick settle tolerance) and
	# still turning, so those cells are not this convention's evidence.
	var field: AIShotField = AIShotOdds._field()
	var checked: int = 0
	for c: int in _set_cells():
		if c < 0 or float(field.rows[c].get_slice("\t", 2)) < 2.5 \
				or absf(field.velocity[c]) > STOPPED_M_S:
			continue
		checked += 1
		assert_lt(absf(field.square[c]), deg_to_rad(5.0), "SET cell %d faces the shot" % c)
	assert_gt(checked, 0, "the field has settled SET cells to check")


# The cells at `c`'s spot, weighed by a query with `c`'s own read; returns the
# weight on `other`.
func _weight_of(other: int, c: int, use_facing: bool) -> float:
	var t: PackedStringArray = AIShotFieldData.ROWS[c].split("\t")
	var goal := Vector3(0.0, 0.0, GOAL_Z)
	var release := Vector3(float(t[7]), 0.0, GOAL_Z + float(t[8]))
	var keeper := Vector3(float(t[16]), 0.0, float(t[17]))
	AIShotOdds.shot_now(release, goal, keeper, float(t[21]), AIShotOdds._field().stance[c],
			float(t[18]) if use_facing else NAN)
	AIShotOdds._sync_cells(AIShotOdds._worker)
	for j: int in AIShotOdds._worker.cells.size():
		if AIShotOdds._worker.cells[j] == other:
			return AIShotOdds._worker.weights[j]
	return 0.0


func _spot_of(c: int) -> int:
	var t: PackedStringArray = AIShotFieldData.ROWS[c].split("\t")
	return AIShotOdds._field().spot_at(float(t[1]), AIShotFieldData.SPOT_FWD.find(float(t[2])))


func test_a_keeper_drawn_off_his_depth_is_told_from_a_set_one() -> void:
	# A decoy that leaves him deep in his net or out challenging, at the offset
	# a set keeper has: his depth alone is what tells the two apart.
	var field: AIShotField = AIShotOdds._field()
	var set_cells: PackedInt32Array = _set_cells()
	var checked: int = 0
	for c: int in AIShotFieldData.ROWS.size():
		if AIShotFieldData.ROWS[c].get_slice("\t", 3) != "DECOY":
			continue
		var set_cell: int = set_cells[_spot_of(c)]
		if absf(field.depth[c] - field.depth[set_cell]) \
				< 2.0 * AIShotOdds.DEPTH_BANDWIDTH_M \
				or field.stance[c] != field.stance[set_cell]:
			continue
		checked += 1
		assert_gt(_weight_of(c, c, false), _weight_of(set_cell, c, false),
				"decoy cell %d reads as itself, not the SET keeper" % c)
	assert_gt(checked, 0, "the field measures keepers drawn off their depth")


func test_a_keeper_turned_off_the_shot_is_told_from_a_set_one() -> void:
	# A feed can leave him at a set keeper's offset and depth, still, but turned
	# toward where the pass came from: his facing alone tells the two apart.
	var field: AIShotField = AIShotOdds._field()
	var set_cells: PackedInt32Array = _set_cells()
	var checked: int = 0
	for c: int in AIShotFieldData.ROWS.size():
		if field.is_shot_sample[c] == 0:
			continue
		var set_cell: int = set_cells[_spot_of(c)]
		if c == set_cell or field.stance[c] != field.stance[set_cell] \
				or absf(angle_difference(field.square[c], field.square[set_cell])) \
						< 2.0 * AIShotOdds.SQUARE_BANDWIDTH_RAD:
			continue
		checked += 1
		assert_gt(_weight_of(c, c, true), _weight_of(set_cell, c, true),
				"cell %d, turned off the shot, reads as itself" % c)
	assert_gt(checked, 0, "the field measures keepers turned off the shot")


func test_a_keeper_on_the_post_is_read_by_whether_the_puck_is_in_his_seal_zone() -> void:
	# Sealed with the puck inside his zone he is set on the post; with it outside,
	# it has been pulled off the line and he is leaving. Each query reads only the
	# cells on its own side of that trigger.
	var goal := Vector3(0.0, 0.0, GOAL_Z)
	var keeper: Vector3 = _keeper_at(goal, 0.85, 0.1)
	var read: Array[bool] = [false, false]
	for fwd: float in [0.6, 0.65, 0.8, 1.0, 1.5, 2.5]:
		for x: float in [-8.0, -5.0, -4.0, 4.0, 4.5, 6.0, 8.0]:
			var release := Vector3(x, 0.0, GOAL_Z + fwd)
			var k := Vector3(keeper.x * signf(x), 0.0, keeper.z)
			var inside: int = 1 if AIGoalieModel.in_post_seal_zone(release, goal) else 0
			AIShotOdds.shot_now(release, goal, k, 0.0, AIShotOdds.Stance.POST_SEAL)
			AIShotOdds._sync_cells(AIShotOdds._worker)
			for c: int in AIShotOdds._worker.cells:
				assert_eq(int(AIShotOdds._field().in_seal_zone[c]), inside,
						"a seal read at (%.1f, %.2f) reads cell %d" % [x, fwd, c])
			if not AIShotOdds._worker.cells.is_empty():
				read[inside] = true
	assert_true(read[0] and read[1], "the field measures the seal both held and being left")


# A caller off the AI worker reads through its own Query. It gets the worker's
# answer, and the worker's scratch is left as the worker's last read had it.
func test_a_query_of_its_own_leaves_the_workers_untouched() -> void:
	var goal := Vector3(0.0, 0.0, GOAL_Z)
	var keeper: Vector3 = _keeper_at(goal, 0.3, 1.2)
	var mine := AIShotOdds.Query.new()
	for x: float in [-6.0, -2.0, 0.0, 3.0, 7.0]:
		var release := Vector3(x, 0.0, GOAL_Z + 7.0)
		var worker_odds: float = AIShotOdds.shot_now(release, goal, keeper, 0.5,
				AIShotOdds.Stance.UPRIGHT)
		AIShotOdds._sync_cells(AIShotOdds._worker)
		var worker_cells: PackedInt32Array = AIShotOdds._worker.cells.duplicate()
		var other := Vector3(-x, 0.0, GOAL_Z + 3.0)
		AIShotOdds.shot_now_at_spread(other, goal, keeper, 0.0, AIShotOdds.Stance.UPRIGHT, 0.06,
				NAN, mine)
		AIShotOdds._sync_cells(AIShotOdds._worker)
		assert_eq(AIShotOdds._worker.cells, worker_cells, "x %.0f: the worker's cells kept" % x)
		assert_eq(AIShotOdds.shot_now(release, goal, keeper, 0.5, AIShotOdds.Stance.UPRIGHT,
				NAN, mine), worker_odds, "x %.0f: the same answer through either" % x)


# The xG stat reads the field on the main thread at a release while the AI worker
# reads it too: the main-thread game code reaches it only through its own query.
func test_the_main_thread_reads_the_field_through_its_own_query() -> void:
	var allowed: Array[String] = ["AIShotOdds.Query", "AIShotOdds.Stance", "AIShotOdds.History",
			"AIShotOdds.crosses_royal_road",
			"AIShotOdds.prepare", "AIShotOdds.use_tier", "AIShotOdds.native_factory", "AIShotOdds.attach_native"]
	var checked: int = 0
	for f: String in DirAccess.get_files_at("res://Scripts/game"):
		if not f.ends_with(".gd"):
			continue
		var src: String = FileAccess.get_file_as_string("res://Scripts/game".path_join(f))
		for token: String in ["AIShotOdds.", "AIShotValue.", "AIPossessionValue."]:
			var at: int = src.find(token)
			while at >= 0:
				var use: String = src.substr(at, 40)
				var ok: bool = false
				for a: String in allowed:
					if use.begins_with(a):
						ok = true
				assert_true(ok, "%s calls %s on the main thread" % [f, use.get_slice("(", 0)])
				at = src.find(token, at + 1)
		var call_at: int = src.find("expected_goals(")
		while call_at >= 0:
			checked += 1
			var args: String = src.substr(call_at, src.find("\n\n", call_at) - call_at)
			assert_true(args.contains("_xg_query"), "%s reads xG through its own query" % f)
			call_at = src.find("expected_goals(", call_at + 1)
	assert_gt(checked, 0, "the xG call was found")


func test_interval_odds_grow_with_the_open_net_and_add_over_disjoint_gaps() -> void:
	var sigma: float = 0.3
	var a := PackedFloat32Array([-0.2, -0.1])
	var b := PackedFloat32Array([0.2, 0.35])
	var both := PackedFloat32Array([-0.2, -0.1, 0.2, 0.35])
	var wider := PackedFloat32Array([-0.25, -0.1])
	assert_eq(AIShotOdds.interval_odds(PackedFloat32Array(), 0.0, sigma), 0.0, "a closed net")
	assert_gt(AIShotOdds.interval_odds(wider, -0.15, sigma),
			AIShotOdds.interval_odds(a, -0.15, sigma), "a wider gap is a better shot")
	assert_almost_eq(AIShotOdds.interval_odds(both, 0.0, sigma),
			AIShotOdds.interval_odds(a, 0.0, sigma) + AIShotOdds.interval_odds(b, 0.0, sigma),
			1e-5, "two gaps are worth what each is")
	assert_almost_eq(AIShotOdds.interval_odds(a, -0.15, 1e-4), 1.0, 1e-4,
			"a perfect hand aimed inside a gap scores")


func test_no_cell_scores_outside_the_posts() -> void:
	AIShotOdds.prepare()
	var reach: float = AIShotOdds.post_reach()
	for c: int in AIShotFieldData.ROWS.size():
		for li: int in AIShotOdds.LOFTS.size():
			var edges: PackedFloat32Array = AIShotOdds._field().cell_edges(0, c, li)
			for k: int in range(0, edges.size(), 2):
				if edges[k] < -reach - 0.0005 or edges[k + 1] > reach + 0.0005 \
						or edges[k] > edges[k + 1]:
					fail_test("cell %d loft %d has goal interval %.4f..%.4f outside the posts"
							% [c, li, edges[k], edges[k + 1]])
					return
	pass_test("every goal interval lies between the posts")


func test_a_slower_release_reads_between_the_paces_measured() -> void:
	var goal := Vector3(0.0, 0.0, GOAL_Z)
	var paces: Array[float] = AIShotFieldData.PACES
	var field: AIShotField = AIShotOdds._field()
	var keeper: Vector3 = _keeper_at(goal, 0.3, 1.2)
	for release: Vector3 in [Vector3(0.0, 0.0, GOAL_Z + 4.0), Vector3(3.0, 0.0, GOAL_Z + 4.5)]:
		var at: Array[float] = []
		var fired: Array[float] = []
		for pace: float in [paces[0] * 1.2, paces[0], (paces[0] + paces[1]) * 0.5, paces[1], paces[2],
				paces[2] * 0.5]:
			at.append(AIShotOdds.shot_set(release, goal, pace))
			fired.append(AIShotOdds.shot_now(release, goal, keeper, 0.5, AIShotOdds.Stance.UPRIGHT,
					NAN, null, AIShotOdds.History.ANY, pace))
		assert_almost_eq(at[2], (at[1] + at[3]) * 0.5, 1e-5, "halfway between two paces, halfway between their odds")
		assert_eq(at[0], at[1], "faster than any measured reads the fastest")
		assert_eq(at[4], at[5], "slower than any measured reads the slowest")
		assert_eq(fired[0], fired[1], "the shot now the same")
		assert_lte(fired[4], fired[1], "and a slow one beats this keeper no more than a hard one")
	assert_eq(field.odds.size(), paces.size() * field.cells)


# Turned six bandwidths from the shot, a decoyed keeper is no stand-in for a
# square one however near he is on the rest: of the cells a keeper unlike them
# all is read off, one he is worst like on some axis counts least.
func test_a_keeper_unlike_every_cell_leans_on_the_least_unlike() -> void:
	var goal := Vector3(0.0, 0.0, GOAL_Z)
	var release := Vector3(0.0, 0.0, GOAL_Z + 2.5)
	var keeper: Vector3 = _keeper_at(goal, 0.0, 6.0)
	var q := AIShotOdds.Query.new()
	AIShotOdds.shot_now(release, goal, keeper, 0.0, AIShotOdds.Stance.UPRIGHT, PI, q)
	AIShotOdds._sync_cells(q)
	assert_gt(q.cells.size(), 1, "several cells answer, not the nearest alone")
	var worst := func(c: int) -> float:
		return maxf(maxf(absf(q.field.offset[c]) / AIShotOdds.OFFSET_BANDWIDTH_M,
				absf(6.0 - q.field.depth[c]) / AIShotOdds.DEPTH_BANDWIDTH_M),
				absf(angle_difference(q.field.square[c], AIShotOdds.squareness(keeper, PI, release)))
						/ AIShotOdds.SQUARE_BANDWIDTH_RAD)
	for i: int in q.cells.size():
		for j: int in q.cells.size():
			if worst.call(q.cells[i]) < worst.call(q.cells[j]) - 0.01:
				assert_gte(q.weights[i], q.weights[j], "the less unlike keeper counts no less")


func test_each_tier_has_its_own_field() -> void:
	# A pass caught and shot beats a weaker goalie more often. (Not every look does:
	# settled on a mid-range shot, the Hard goalie's quicker drop shows the five-hole
	# to a low one that Normal's does not.)
	var goal := Vector3(0.0, 0.0, GOAL_Z)
	var by_tier: Array[float] = []
	for tier: int in [GoalieSkillProfile.Difficulty.EASY, GoalieSkillProfile.Difficulty.NORMAL,
			GoalieSkillProfile.Difficulty.HARD]:
		AIShotOdds.use_tier(tier)
		var sum: float = 0.0
		for fwd: float in [2.5, 3.5, 4.5, 6.0, 7.5, 9.5]:
			for x: float in [-4.0, -2.0, 0.0, 2.0, 4.0]:
				for across: float in [3.0, 6.0]:
					var spot := Vector3(x, 0.0, GOAL_Z + fwd)
					var passer := Vector3(x - across if x > 0.0 else x + across, 0.0, spot.z)
					sum += AIShotOdds.feed(passer, spot, 16.0, goal, _keeper_at(goal, 0.0, 1.2), false)
		by_tier.append(sum / 60.0)
	AIShotOdds.use_tier(GoalieSkillProfile.Difficulty.HARD)
	gut.p("a pass caught and shot, mean odds: Easy %.3f, Normal %.3f, Hard %.3f" % by_tier)
	assert_gt(by_tier[0], by_tier[1], "Easy concedes more than Normal")
	assert_gt(by_tier[1], by_tier[2], "and Normal more than Hard")
