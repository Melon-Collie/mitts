extends GutTest

# FaceoffFormation — who stands where at a faceoff when a team is short.

const C: int = 0
const LW: int = 1
const RW: int = 2
const LD: int = 3
const RD: int = 4

const SEAT_COUNT: int = PlayerRules.MAX_PER_TEAM


func _mask(seats: Array[int]) -> int:
	var mask: int = 0
	for seat: int in seats:
		mask |= FaceoffFormation.seat_bit(seat)
	return mask


# Off the end zones unless a dot is named, where the cast fills the wings first.
func _cast(mask: int, dot: Vector2 = GameRules.CENTER_ICE_DOT, team_id: int = 0) \
		-> PackedInt32Array:
	return FaceoffFormation.cast(mask, team_id, dot, PlayerRules.MAX_PER_TEAM)


func _seats_of(mask: int) -> Array[int]:
	var seats: Array[int] = []
	for seat: int in SEAT_COUNT:
		if (mask & FaceoffFormation.seat_bit(seat)) != 0:
			seats.append(seat)
	return seats


# ── Full strength ────────────────────────────────────────────────────────────

func test_five_men_stand_in_their_own_spots() -> void:
	assert_eq(Array(_cast(_mask([C, LW, RW, LD, RD]))), [C, LW, RW, LD, RD])


func test_three_forwards_stand_in_their_own_spots() -> void:
	var none: int = FaceoffFormation.NO_SPOT
	assert_eq(Array(_cast(_mask([C, LW, RW]))), [C, LW, RW, none, none])


# ── Every way a team can be short ────────────────────────────────────────────

func test_every_man_on_the_ice_gets_a_spot_of_his_own() -> void:
	for mask: int in range(1, 1 << SEAT_COUNT):
		var spots: PackedInt32Array = _cast(mask)
		var taken: Dictionary = {}
		for seat: int in SEAT_COUNT:
			var on_ice: bool = (mask & FaceoffFormation.seat_bit(seat)) != 0
			if not on_ice:
				assert_eq(spots[seat], FaceoffFormation.NO_SPOT,
						"seat %d is off the ice in %s" % [seat, _seats_of(mask)])
				continue
			assert_ne(spots[seat], FaceoffFormation.NO_SPOT,
					"seat %d has no spot in %s" % [seat, _seats_of(mask)])
			assert_false(taken.has(spots[seat]),
					"two men share spot %d in %s" % [spots[seat], _seats_of(mask)])
			taken[spots[seat]] = true


func test_the_dot_is_always_taken_by_the_lowest_seat() -> void:
	for mask: int in range(1, 1 << SEAT_COUNT):
		var lowest: int = _seats_of(mask)[0]
		assert_eq(FaceoffFormation.draw_taker(mask), lowest)
		assert_eq(_cast(mask)[lowest], FaceoffFormation.CENTER_SPOT,
				"in %s" % [_seats_of(mask)])


func test_the_wings_are_filled_before_any_defense_spot() -> void:
	for mask: int in range(1, 1 << SEAT_COUNT):
		var men: int = _seats_of(mask).size()
		var spots: PackedInt32Array = _cast(mask)
		var wings: int = int(spots.has(LW)) + int(spots.has(RW))
		assert_eq(wings, mini(men - 1, 2),
				"%d men in %s fill %d wing spots" % [men, _seats_of(mask), wings])


func test_a_winger_not_taking_the_draw_keeps_his_wing() -> void:
	for mask: int in range(1, 1 << SEAT_COUNT):
		var spots: PackedInt32Array = _cast(mask)
		for wing: int in [LW, RW]:
			if spots[wing] != FaceoffFormation.NO_SPOT \
					and spots[wing] != FaceoffFormation.CENTER_SPOT:
				assert_eq(spots[wing], wing, "in %s" % [_seats_of(mask)])


func test_no_men_cast_nobody() -> void:
	assert_eq(FaceoffFormation.draw_taker(0), FaceoffFormation.NO_SPOT)
	assert_false(Array(_cast(0)).any(
			func(spot: int) -> bool: return spot != FaceoffFormation.NO_SPOT))


# ── The casts that matter ────────────────────────────────────────────────────

func test_with_the_centre_off_a_winger_draws_and_his_defenseman_steps_up() -> void:
	var spots: PackedInt32Array = _cast(_mask([LW, RW, LD, RD]))
	assert_eq(spots[LW], FaceoffFormation.CENTER_SPOT, "the left wing takes the draw")
	assert_eq(spots[LD], LW, "the left defenseman fills the wing he left")
	assert_eq(spots[RW], RW)
	assert_eq(spots[RD], RD)


func test_with_a_winger_off_his_own_sides_defenseman_steps_up() -> void:
	var spots: PackedInt32Array = _cast(_mask([C, LW, LD, RD]))
	assert_eq(spots[RD], RW)
	assert_eq(spots[LD], LD, "the other defenseman stays back")


func test_with_a_defenseman_off_nobody_moves() -> void:
	assert_eq(Array(_cast(_mask([C, LW, RW, RD]))),
			[C, LW, RW, FaceoffFormation.NO_SPOT, RD])


func test_three_men_are_the_draw_and_two_wings() -> void:
	var spots: PackedInt32Array = _cast(_mask([C, LD, RD]))
	assert_eq(spots[LD], LW)
	assert_eq(spots[RD], RW)


func test_a_defenseman_crosses_the_ice_only_when_that_sides_own_is_gone() -> void:
	var crossed: PackedInt32Array = _cast(_mask([C, RW, RD]))
	assert_eq(crossed[RD], LW, "nobody else can fill the left wing")
	var stayed: PackedInt32Array = _cast(_mask([C, RD]))
	assert_eq(stayed[RD], RW, "with both wings open he takes his own side's")


# ── End-zone draws a man short ───────────────────────────────────────────────

const PENALTY_FLOOR: int = 3


func _end_dot(team_id: int, own_end: bool, dot_x: float) -> Vector2:
	var end: float = PlayerRules.own_goal_dir(team_id) * (1.0 if own_end else -1.0)
	return Vector2(dot_x * GameRules.END_ZONE_FACEOFF_DOT_X,
			end * GameRules.ICING_FACEOFF_DOT_Z)


# Where each man off the dot stands at `dot`, by seat.
func _stands(mask: int, dot: Vector2, team_id: int) -> Dictionary[int, Vector3]:
	var spots: PackedInt32Array = _cast(mask, dot, team_id)
	var stands: Dictionary[int, Vector3] = {}
	for seat: int in _seats_of(mask):
		if spots[seat] != FaceoffFormation.CENTER_SPOT:
			stands[seat] = PlayerRules.faceoff_position(
					team_id, spots[seat], dot, 1.0, PlayerRules.MAX_PER_TEAM)
	return stands


func test_a_short_team_leaves_no_side_of_its_own_end_empty() -> void:
	for team_id: int in 2:
		for dot_x: float in [-1.0, 1.0]:
			var dot: Vector2 = _end_dot(team_id, true, dot_x)
			for mask: int in range(1, 1 << SEAT_COUNT):
				var men: int = _seats_of(mask).size()
				if men < PENALTY_FLOOR:
					continue
				var boards: int = 0
				var inside: int = 0
				for stand: Vector3 in _stands(mask, dot, team_id).values():
					if (stand.x - dot.x) * dot_x > 0.0:
						boards += 1
					else:
						inside += 1
				var who: String = "team %d dot %s in %s" % [team_id, dot, _seats_of(mask)]
				assert_eq(boards, 1, "one man on the boards, " + who)
				assert_eq(inside, men - 2, "the rest on the net side, " + who)


func test_four_men_in_their_own_end_hold_the_net_front() -> void:
	for team_id: int in 2:
		for dot_x: float in [-1.0, 1.0]:
			var dot: Vector2 = _end_dot(team_id, true, dot_x)
			for off: int in SEAT_COUNT:
				var mask: int = _mask([C, LW, RW, LD, RD]) & ~FaceoffFormation.seat_bit(off)
				var own_dir: float = PlayerRules.own_goal_dir(team_id)
				var behind: int = 0
				for stand: Vector3 in _stands(mask, dot, team_id).values():
					if own_dir * (stand.z - dot.y) > GameRules.FACEOFF_END_NET_FRONT_D_BEHIND_M:
						behind += 1
				assert_eq(behind, 1, "team %d dot %s without %d" % [team_id, dot, off])


func test_the_boards_hash_goes_to_a_defenseman_while_one_is_left() -> void:
	# Team 0 defends +Z facing -Z: its left side is -X.
	var left: Vector2 = _end_dot(0, true, -1.0)
	assert_eq(_cast(_mask([C, LW, RW, RD]), left)[LW], LD,
			"the left defenseman boxed, the left wing takes the boards")
	assert_eq(_cast(_mask([C, LW, RW, RD]), left)[RD], RD, "the net front keeps its own")
	assert_eq(_cast(_mask([C, RW, LD, RD]), left)[LD], LD, "his own boards")
	assert_eq(_cast(_mask([C, RW, LD, RD]), left)[RW], LW, "the inside hash is anyone's")


func test_a_lone_defenseman_on_the_attack_holds_the_middle_of_the_line() -> void:
	for team_id: int in 2:
		for dot_x: float in [-1.0, 1.0]:
			var dot: Vector2 = _end_dot(team_id, false, dot_x)
			for off: int in [LW, RW, LD, RD]:
				var mask: int = _mask([C, LW, RW, LD, RD]) & ~FaceoffFormation.seat_bit(off)
				var stands: Dictionary[int, Vector3] = _stands(mask, dot, team_id)
				var at_the_line: Array = stands.values().filter(
						func(p: Vector3) -> bool: return absf(p.z) < absf(dot.y) - 5.0)
				assert_eq(at_the_line.size(), 1)
				assert_almost_eq(absf(at_the_line[0].x),
						GameRules.FACEOFF_END_WEAK_POINT_X_M, 0.01)


func test_full_strength_stands_in_its_own_spots_at_every_dot() -> void:
	for team_id: int in 2:
		for own_end: bool in [true, false]:
			for dot_x: float in [-1.0, 1.0]:
				var dot: Vector2 = _end_dot(team_id, own_end, dot_x)
				assert_eq(Array(_cast(_mask([C, LW, RW, LD, RD]), dot, team_id)),
						[C, LW, RW, LD, RD])
				assert_eq(Array(FaceoffFormation.cast(_mask([C, LW, RW]), team_id, dot, 3)),
						[C, LW, RW, FaceoffFormation.NO_SPOT, FaceoffFormation.NO_SPOT])
