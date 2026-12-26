class_name AIShotField
extends RefCounted

# One goalie tier's measured shot field, unpacked for AIShotOdds to weigh: the
# release spots and their cells, each cell's keeper and its odds per aim at each
# measured pace, and the settled keeper's own grid. Built whole and read-only
# from then on, so any thread may read it.

const Data := preload("res://Scripts/domain/ai/generated/shot_field_data.gd")

# The row columns of FLAT's goal intervals at full pace (LOW and HIGH follow),
# and of the first slower pace's, on the rows that have them.
const _INTERVAL_COLUMN: int = 26
const _SLOW_COLUMN: int = 29

# A deke's keeper within this many bandwidths of the spot's settled one, over the
# whole read, looks settled (AIShotOdds.CellKind.DEKE_LOOKS_SET).
const LOOKS_SET_BANDWIDTHS: float = 2.0

var tier: int = GoalieSkillProfile.Difficulty.HARD
# The rows as generated (AIShotFieldData's columns).
var rows: Array[String] = []
var set_rows: Array[String] = []

# Per row of spots: its first spot, and one past the last row's last. A spot's
# lateral grid is its row's: the close rows have more.
var row_first := PackedInt32Array()
# Per spot.
var spot_x := PackedFloat64Array()
# The first of a spot's cells, and how many (0: a spot in the boards).
var spot_first := PackedInt32Array()
var spot_count := PackedInt32Array()
# The least keeper travel any feed measured to it asks (AIShotOdds.feed_travel,
# m); INF where none was measured.
var least_travel := PackedFloat32Array()

# Per cell.
var cells: int = 0
var is_shot_sample := PackedByteArray()
var is_feed := PackedByteArray()
var one_timer := PackedByteArray()
var stance := PackedByteArray()
var kind := PackedByteArray()
var in_seal_zone := PackedByteArray()
var offset := PackedFloat32Array()
var velocity := PackedFloat32Array()
var depth := PackedFloat32Array()
var square := PackedFloat32Array()
var travel := PackedFloat32Array()
var flight := PackedFloat32Array()
# Per pace × cell: the best aim's odds, and per aim (loft × aim across), at
# AIShotOdds.REFERENCE_SPREAD_RAD. A cell measured at full pace alone has it at
# every pace: a one-timer, whose pace is its feed's, and a release from too far
# out for a slower one to score either.
var odds := PackedFloat32Array()
var aim_odds := PackedFloat32Array()
var aims_per_cell: int = 0
# Per pace × cell × loft: where its goal intervals start in edges, and how many
# floats (two an interval).
var edge_first := PackedInt32Array()
var edge_count := PackedInt32Array()
var edges := PackedFloat32Array()

# Per pace × settled-keeper spot (row by row, SET_X_STEP_M apart): its odds, -1
# where nothing was measured or the keeper ended up behind the puck.
var set_odds := PackedFloat32Array()
var set_columns: int = 0


static func load_tier(which: int) -> AIShotField:
	var field := AIShotField.new()
	field.tier = which
	var data: GDScript = load(AIShotOdds.FIELD_PATHS[which])
	field.rows = data.get_script_constant_map()["ROWS"]
	field.set_rows = data.get_script_constant_map()["SET_ROWS"]
	field._build_spots()
	field._build_cells()
	field._build_set_grid()
	return field


# The spot `x` across in row `fi`, -1 for none.
func spot_at(x: float, fi: int) -> int:
	for s: int in range(row_first[fi], row_first[fi + 1]):
		if is_equal_approx(spot_x[s], x):
			return s
	return -1


func cell_edges(pace: int, cell: int, loft_index: int) -> PackedFloat32Array:
	var k: int = (pace * cells + cell) * AIShotOdds.LOFTS.size() + loft_index
	return edges.slice(edge_first[k], edge_first[k] + edge_count[k])


func _build_spots() -> void:
	row_first.append(0)
	for fwd: float in Data.SPOT_FWD:
		var xs: Array[float] = Data.SPOT_X.duplicate()
		if fwd <= Data.SPOT_X_CLOSE_MAX_FWD_M:
			xs.append_array(Data.SPOT_X_CLOSE)
			xs.sort()
		spot_x.append_array(PackedFloat64Array(xs))
		row_first.append(spot_x.size())
	spot_first.resize(spot_x.size())
	spot_count.resize(spot_x.size())
	least_travel.resize(spot_x.size())
	least_travel.fill(INF)


func _build_cells() -> void:
	cells = rows.size()
	var paces: int = Data.PACES.size()
	var lofts: int = AIShotOdds.LOFTS.size()
	aims_per_cell = lofts * Data.AIM_POINTS
	for a: PackedFloat32Array in [offset, velocity, depth, square, travel, flight]:
		a.resize(cells)
	for a: PackedByteArray in [is_shot_sample, is_feed, one_timer, stance, kind, in_seal_zone]:
		a.resize(cells)
	odds.resize(paces * cells)
	aim_odds.resize(paces * cells * aims_per_cell)
	edge_first.resize(paces * cells * lofts)
	edge_count.resize(paces * cells * lofts)
	for c: int in cells:
		var t: PackedStringArray = rows[c].split("\t")
		var spot: int = spot_at(float(t[1]), Data.SPOT_FWD.find(float(t[2])))
		if spot_count[spot] == 0:
			spot_first[spot] = c
		spot_count[spot] += 1
		_read_cell(c, t, spot)
		for p: int in paces:
			_price_cell(c, p, t)
	for spot: int in spot_count.size():
		_mark_dekes_that_look_set(spot)


func _mark_dekes_that_look_set(spot: int) -> void:
	var run: Array = range(spot_first[spot], spot_first[spot] + spot_count[spot])
	var settled: int = -1
	for c: int in run:
		if kind[c] == AIShotOdds.CellKind.SET:
			settled = c
	if settled < 0:
		return
	for c: int in run:
		if kind[c] != AIShotOdds.CellKind.DEKE or stance[c] != stance[settled]:
			continue
		var off := Vector4((offset[c] - offset[settled]) / AIShotOdds.OFFSET_BANDWIDTH_M,
				(velocity[c] - velocity[settled]) / AIShotOdds.VELOCITY_BANDWIDTH_M_S,
				(depth[c] - depth[settled]) / AIShotOdds.DEPTH_BANDWIDTH_M,
				angle_difference(square[c], square[settled]) / AIShotOdds.SQUARE_BANDWIDTH_RAD)
		if off.length() < LOOKS_SET_BANDWIDTHS:
			kind[c] = AIShotOdds.CellKind.DEKE_LOOKS_SET


func _read_cell(c: int, t: PackedStringArray, spot: int) -> void:
	var goal: Vector3 = AIShotOdds.FIELD_GOAL
	var named: String = t[3]
	var release := Vector3(float(t[7]), 0.0, goal.z + float(t[8]))
	var pre := Vector3(float(t[9]), 0.0, float(t[10]))
	var now := Vector3(float(t[16]), 0.0, float(t[17]))
	var fed: bool = named == "FEED" or named == "PASSOUT"
	is_feed[c] = 1 if fed else 0
	kind[c] = AIShotOdds.cell_kind(named, float(t[5]), float(t[1]))
	one_timer[c] = 1 if t[4] == "O" else 0
	# A feed caught and charged is also the keeper as the receiver finds him.
	is_shot_sample[c] = 1 if not fed or t[4] == "K" else 0
	var probe := GoalieNetworkState.new()
	probe.state_enum = int(float(t[19]))
	stance[c] = AIShotOdds.stance_of(probe, goal)
	in_seal_zone[c] = 1 if AIGoalieModel.in_post_seal_zone(release, goal) else 0
	offset[c] = now.x - AIGoalieModel.goalie_arc_match_x(now, goal, release)
	velocity[c] = float(t[21])
	depth[c] = AIShotOdds.depth_of(now, goal)
	square[c] = AIShotOdds.squareness(now, float(t[18]), release)
	var receiver := Vector3(float(t[1]), 0.0, goal.z + float(t[2]))
	var passer := Vector3(float(t[5]), 0.0, receiver.z if named != "PASSOUT"
			else goal.z + AIShotOdds.PASS_OUT_PASSER_FWD_M)
	travel[c] = AIGoalieModel.goalie_arc_match_x(pre, goal, receiver) - pre.x
	flight[c] = passer.distance_to(receiver) / maxf(float(t[6]), 0.1)
	if fed:
		least_travel[spot] = minf(least_travel[spot], AIShotOdds.feed_travel(passer, receiver, goal))


func _price_cell(c: int, p: int, t: PackedStringArray) -> void:
	var lofts: int = AIShotOdds.LOFTS.size()
	var at: int = p * cells + c
	if p > 0 and t.size() <= _SLOW_COLUMN:
		odds[at] = odds[c]
		for li: int in lofts:
			edge_first[at * lofts + li] = edge_first[c * lofts + li]
			edge_count[at * lofts + li] = edge_count[c * lofts + li]
		for i: int in aims_per_cell:
			aim_odds[at * aims_per_cell + i] = aim_odds[c * aims_per_cell + i]
		return
	var sigma_m: float = _sigma_m(t)
	var best: float = 0.0
	for li: int in lofts:
		var gaps: PackedFloat32Array = AIShotOdds.decode_intervals(t[_interval_column(p) + li])
		edge_first[at * lofts + li] = edges.size()
		edge_count[at * lofts + li] = gaps.size()
		if gaps.is_empty():
			continue
		edges.append_array(gaps)
		for i: int in Data.AIM_POINTS:
			var o: float = AIShotOdds.interval_odds(gaps, AIShotOdds.aim_x(i), sigma_m)
			aim_odds[at * aims_per_cell + li * Data.AIM_POINTS + i] = o
			best = maxf(best, o)
	odds[at] = best


static func _interval_column(p: int) -> int:
	return _INTERVAL_COLUMN if p == 0 else _SLOW_COLUMN + (p - 1) * AIShotOdds.LOFTS.size()


static func _sigma_m(t: PackedStringArray) -> float:
	return AIShotOdds.crossing_sigma_m(Vector3(float(t[7]), 0.0, AIShotOdds.FIELD_GOAL.z + float(t[8])),
			AIShotOdds.FIELD_GOAL, AIShotOdds.REFERENCE_SPREAD_RAD)


func _build_set_grid() -> void:
	var goal: Vector3 = AIShotOdds.FIELD_GOAL
	set_columns = 2 * roundi(Data.SET_X_MAX_M / Data.SET_X_STEP_M) + 1
	var spots: int = set_columns * Data.SET_FWD.size()
	set_odds.resize(Data.PACES.size() * spots)
	set_odds.fill(-1.0)
	for row: String in set_rows:
		var t: PackedStringArray = row.split("\t")
		# Staged nearer the net than he plays, the puck went through him: he is
		# not set on it, and what it found behind him is not his answer.
		if AIShotOdds.depth_of(Vector3(float(t[16]), 0.0, float(t[17])), goal) \
				>= Vector2(float(t[7]), float(t[8])).length():
			continue
		var spot: int = Data.SET_FWD.find(float(t[2])) * set_columns \
				+ roundi((float(t[1]) + Data.SET_X_MAX_M) / Data.SET_X_STEP_M)
		var sigma_m: float = _sigma_m(t)
		for p: int in Data.PACES.size():
			var gaps: Array[PackedFloat32Array] = []
			var column: int = _interval_column(p if t.size() > _SLOW_COLUMN else 0)
			for li: int in AIShotOdds.LOFTS.size():
				gaps.append(AIShotOdds.decode_intervals(t[column + li]))
			set_odds[p * spots + spot] = AIShotOdds.best_odds(gaps, sigma_m)
