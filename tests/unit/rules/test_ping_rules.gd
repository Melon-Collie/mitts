extends GutTest

# PingRules — the smart-ping decision table (cursor target × possession →
# context message), the wheel's calls and whom a call is addressed to. Peers: 1 = pinger (team 0),
# 2 = bot teammate, 3/4 = opponents (team 1).

const PINGER: int = 1
const MATE: int = 2
const OPP_A: int = 3
const OPP_B: int = 4
const TEAM: int = 0

const TEAM_BY_PEER: Dictionary = {1: 0, 2: 0, 3: 1, 4: 1}

var _positions: Dictionary = {}


func before_each() -> void:
	_positions = {
		PINGER: Vector3(0.0, 0.0, 10.0),
		MATE: Vector3(5.0, 0.0, 0.0),
		OPP_A: Vector3(-5.0, 0.0, 0.0),
		OPP_B: Vector3(-5.0, 0.0, -8.0),
	}


func _resolve(cursor: Vector3, carrier: int,
		puck_pos: Vector3 = Vector3(0.0, 0.0, -15.0)) -> PingRules.Resolution:
	return PingRules.resolve(cursor, PINGER, TEAM, _positions, TEAM_BY_PEER,
			carrier, puck_pos)


# ── Decision table ───────────────────────────────────────────────────────────

func test_self_ping_while_teammate_carries_is_pass_to_me() -> void:
	var r: PingRules.Resolution = _resolve(_positions[PINGER], MATE)
	assert_eq(r.type, PingRules.Type.PASS_TO_ME)
	assert_eq(r.target_peer, PINGER)


func test_self_ping_with_loose_puck_is_im_open() -> void:
	var r: PingRules.Resolution = _resolve(_positions[PINGER], -1)
	assert_eq(r.type, PingRules.Type.IM_OPEN)


func test_self_ping_while_opponent_carries_is_im_open() -> void:
	var r: PingRules.Resolution = _resolve(_positions[PINGER], OPP_A)
	assert_eq(r.type, PingRules.Type.IM_OPEN)


func test_self_ping_while_self_carries_is_a_no_op() -> void:
	assert_null(_resolve(_positions[PINGER], PINGER))


func test_ping_carrying_teammate_is_shoot() -> void:
	var r: PingRules.Resolution = _resolve(_positions[MATE], MATE)
	assert_eq(r.type, PingRules.Type.SHOOT)
	assert_eq(r.target_peer, MATE)


func test_ping_teammate_while_pinger_carries_is_get_open() -> void:
	var r: PingRules.Resolution = _resolve(_positions[MATE], PINGER)
	assert_eq(r.type, PingRules.Type.GET_OPEN)
	assert_eq(r.target_peer, MATE)


func test_ping_teammate_with_loose_puck_is_directed_get_puck() -> void:
	var puck := Vector3(0.0, 0.0, -15.0)
	var r: PingRules.Resolution = _resolve(_positions[MATE], -1, puck)
	assert_eq(r.type, PingRules.Type.GET_PUCK)
	assert_eq(r.target_peer, MATE)


func test_ping_teammate_while_opponents_carry_is_defend() -> void:
	var r: PingRules.Resolution = _resolve(_positions[MATE], OPP_A)
	assert_eq(r.type, PingRules.Type.DEFEND)
	assert_eq(r.target_peer, MATE)


func test_ping_opposing_carrier_is_pressure() -> void:
	var r: PingRules.Resolution = _resolve(_positions[OPP_A], OPP_A)
	assert_eq(r.type, PingRules.Type.PRESSURE_CARRIER)
	assert_eq(r.target_peer, OPP_A)


func test_ping_off_puck_opponent_is_cover_him() -> void:
	var r: PingRules.Resolution = _resolve(_positions[OPP_B], OPP_A)
	assert_eq(r.type, PingRules.Type.COVER_HIM)
	assert_eq(r.target_peer, OPP_B)


func test_ping_loose_puck_is_undirected_get_puck() -> void:
	var puck := Vector3(0.0, 0.0, -15.0)
	var r: PingRules.Resolution = _resolve(puck, -1, puck)
	assert_eq(r.type, PingRules.Type.GET_PUCK)
	assert_eq(r.target_peer, -1)


func test_carried_puck_resolves_through_its_carrier_not_the_puck() -> void:
	# Cursor on the carrier's body where the puck also is: the skater wins.
	var r: PingRules.Resolution = _resolve(_positions[MATE], MATE, _positions[MATE])
	assert_eq(r.type, PingRules.Type.SHOOT)


# Open ice is > PICK_RADIUS_M from everyone.
func test_open_ice_makes_the_call_the_play_asks_for() -> void:
	var spot := Vector3(3.0, 0.0, -12.0)
	assert_eq(_resolve(spot, MATE).type, PingRules.Type.PASS_TO_ME)
	assert_eq(_resolve(spot, -1, Vector3(9.0, 0.0, 9.0)).type, PingRules.Type.GET_PUCK)
	var r: PingRules.Resolution = _resolve(spot, OPP_A)
	assert_eq(r.type, PingRules.Type.PRESSURE_CARRIER)
	assert_eq(r.target_peer, OPP_A)
	assert_null(_resolve(spot, PINGER), "his own puck: nothing to ask for")


func test_nearest_skater_wins_the_pick() -> void:
	_positions[OPP_A] = Vector3(5.0, 0.0, 1.5)   # near MATE at (5,0,0)
	var cursor := Vector3(5.0, 0.0, 1.0)          # 1.0 m to OPP_A, 1.0+ to MATE
	var r: PingRules.Resolution = _resolve(cursor, -1, Vector3(0, 0, -15))
	assert_eq(r.type, PingRules.Type.COVER_HIM)
	assert_eq(r.target_peer, OPP_A)


# ── The wheel ────────────────────────────────────────────────────────────────

const _NOTHING: int = -1


# The type `slice` says, _NOTHING for none, with the cursor on `at`.
func _wheel(slice: int, carrier: int, at: Vector3 = Vector3.ZERO,
		puck_pos: Vector3 = Vector3.ZERO) -> PingRules.Resolution:
	return PingRules.wheel_call(slice, at, PINGER, TEAM, _positions, TEAM_BY_PEER,
			carrier, puck_pos)


func _wheel_type(slice: int, carrier: int, puck_pos: Vector3 = Vector3.ZERO) -> int:
	var r: PingRules.Resolution = _wheel(slice, carrier, Vector3.ZERO, puck_pos)
	return r.type if r != null else _NOTHING


func test_the_puck_calls_need_a_teammate_on_it() -> void:
	assert_eq(_wheel_type(PingRules.Wheel.PASS, MATE), PingRules.Type.PASS_TO_ME)
	assert_eq(_wheel_type(PingRules.Wheel.PASS, OPP_A), PingRules.Type.IM_OPEN)
	assert_eq(_wheel_type(PingRules.Wheel.PASS, PINGER), _NOTHING)
	for slice: int in [PingRules.Wheel.SHOOT, PingRules.Wheel.DUMP]:
		for carrier: int in [-1, PINGER, OPP_A]:
			assert_eq(_wheel_type(slice, carrier), _NOTHING, "%d with %d" % [slice, carrier])
		assert_eq(_wheel(slice, MATE).target_peer, MATE)


func test_the_dump_is_out_of_our_zone_and_in_from_anywhere_else() -> void:
	var deep := Vector3(0.0, 0.0, GameRules.BLUE_LINE_Z + 1.0)   # team 0 defends +z
	assert_eq(_wheel_type(PingRules.Wheel.DUMP, MATE, deep), PingRules.Type.GET_OUT)
	assert_eq(_wheel_type(PingRules.Wheel.DUMP, MATE, Vector3.ZERO), PingRules.Type.DUMP_IN)
	assert_eq(_wheel_type(PingRules.Wheel.DUMP, MATE, -deep), PingRules.Type.DUMP_IN)


func test_cover_and_claim_take_the_man_nearest_the_cursor() -> void:
	var near_b: Vector3 = _positions[OPP_B] + Vector3(4.0, 0.0, 0.0)
	var cover: PingRules.Resolution = _wheel(PingRules.Wheel.COVER, OPP_A, near_b)
	assert_eq([cover.type, cover.target_peer], [PingRules.Type.COVER_HIM, OPP_B])
	var claim: PingRules.Resolution = _wheel(PingRules.Wheel.CLAIM, OPP_A, near_b)
	assert_eq([claim.type, claim.target_peer], [PingRules.Type.CLAIM_HIM, OPP_B])
	var on_him: PingRules.Resolution = _wheel(PingRules.Wheel.COVER, OPP_A, _positions[OPP_A])
	assert_eq(on_him.type, PingRules.Type.PRESSURE_CARRIER)


func test_nobody_is_covered_or_traded_while_we_have_the_puck() -> void:
	for slice: int in [PingRules.Wheel.COVER, PingRules.Wheel.CLAIM, PingRules.Wheel.SWITCH]:
		assert_eq(_wheel_type(slice, MATE), _NOTHING)
		assert_ne(_wheel_type(slice, -1), _NOTHING, "loose is not ours yet")
	assert_eq(_wheel(PingRules.Wheel.SWITCH, OPP_A).target_peer, MATE)


func test_get_back_is_for_the_teammate_under_the_cursor_or_everyone() -> void:
	assert_eq(_wheel(PingRules.Wheel.GET_BACK, OPP_A, _positions[MATE]).target_peer, MATE)
	assert_eq(_wheel(PingRules.Wheel.GET_BACK, OPP_A, _positions[OPP_A]).target_peer, -1)
	assert_eq(_wheel(PingRules.Wheel.GET_BACK, OPP_A, _positions[PINGER]).target_peer, -1)


func test_help_is_about_the_pinger() -> void:
	assert_eq(_wheel(PingRules.Wheel.HELP, PINGER).target_peer, PINGER)


# ── Whom a call is for ───────────────────────────────────────────────────────

const FAR_MATE: int = 5


func _addressee(type: int, target: int, carrier: int, candidates: Array[int],
		puck_pos: Vector3 = Vector3(0.0, 0.0, -15.0)) -> int:
	return PingRules.choose_addressee(type, target, PINGER, carrier, puck_pos, candidates,
			_positions)


func test_a_call_for_the_puck_is_for_nobody_in_particular() -> void:
	assert_eq(_addressee(PingRules.Type.PASS_TO_ME, PINGER, MATE, [MATE]), -1)
	assert_eq(_addressee(PingRules.Type.IM_OPEN, PINGER, -1, [MATE]), -1)


func test_a_call_naming_a_teammate_is_his_if_he_can_take_it() -> void:
	for type: int in [PingRules.Type.SHOOT, PingRules.Type.DUMP_IN, PingRules.Type.GET_OUT,
			PingRules.Type.GET_OPEN, PingRules.Type.DEFEND, PingRules.Type.SWITCH,
			PingRules.Type.GET_BACK]:
		assert_eq(_addressee(type, MATE, -1, [MATE]), MATE)
		assert_eq(_addressee(type, MATE, -1, []), -1, "he cannot take it")
	assert_eq(_addressee(PingRules.Type.GET_BACK, -1, -1, [MATE]), -1, "the whole team")


func test_a_man_or_the_puck_goes_to_the_nearest_teammate() -> void:
	_positions[FAR_MATE] = Vector3(-5.0, 0.0, -7.0)   # right next to OPP_B
	assert_eq(_addressee(PingRules.Type.COVER_HIM, OPP_B, -1, [MATE, FAR_MATE]), FAR_MATE)
	assert_eq(_addressee(PingRules.Type.PRESSURE_CARRIER, OPP_A, OPP_A, [MATE, FAR_MATE]),
			FAR_MATE)
	assert_eq(_addressee(PingRules.Type.GET_PUCK, -1, -1, [MATE, FAR_MATE]), FAR_MATE)
	assert_eq(_addressee(PingRules.Type.HELP, PINGER, OPP_A, [MATE, FAR_MATE]), MATE)
	assert_eq(_addressee(PingRules.Type.GET_PUCK, MATE, -1, [MATE, FAR_MATE]), MATE, "named")


func test_the_teammate_with_the_puck_is_not_sent_after_a_man() -> void:
	_positions[FAR_MATE] = Vector3(20.0, 0.0, 10.0)
	assert_eq(_addressee(PingRules.Type.COVER_HIM, OPP_A, MATE, [MATE, FAR_MATE]), FAR_MATE)


func test_a_claim_is_the_pingers_own() -> void:
	assert_eq(_addressee(PingRules.Type.CLAIM_HIM, OPP_A, -1, [MATE]), PINGER)


# ── Lookup tables ────────────────────────────────────────────────────────────

func test_every_type_has_a_message_key_and_duration() -> void:
	for t: int in PingRules.Type.values():
		assert_true(PingRules.message_key_for(t).length() > 0)
		assert_gt(PingRules.directive_duration_s(t), 0.0)


func test_type_validation_bounds() -> void:
	assert_true(PingRules.is_valid_type(PingRules.Type.PASS_TO_ME))
	assert_true(PingRules.is_valid_type(PingRules.Type.GET_OUT))
	assert_false(PingRules.is_valid_type(-1))
	assert_false(PingRules.is_valid_type(PingRules.Type.size()))


func test_a_ping_off_the_wire_must_name_a_real_skater() -> void:
	assert_true(PingRules.is_well_formed(PingRules.Type.GET_PUCK, -1, _positions))
	assert_true(PingRules.is_well_formed(PingRules.Type.COVER_HIM, OPP_A, _positions))
	assert_false(PingRules.is_well_formed(PingRules.Type.size(), -1, _positions))
	assert_false(PingRules.is_well_formed(PingRules.Type.COVER_HIM, 99, _positions),
			"a target nobody holds")


func test_a_bot_answers_only_an_order_it_will_carry_out() -> void:
	assert_true(PingRules.acknowledges(PingRules.Type.GET_BACK, MATE))
	assert_true(PingRules.acknowledges(PingRules.Type.COVER_HIM, MATE))
	assert_false(PingRules.acknowledges(PingRules.Type.COVER_HIM, -1), "nobody took it")
	for type: int in [PingRules.Type.SHOOT, PingRules.Type.DUMP_IN, PingRules.Type.GET_OUT]:
		assert_false(PingRules.acknowledges(type, MATE), "his own read can refuse it")


# The display seam tr()s these keys off the domain, where the locale ratchet's
# scan for literal tr("KEY") calls cannot see them.
func test_every_call_has_a_catalogue_row() -> void:
	var rows: PackedStringArray = FileAccess.get_file_as_string(
			"res://locale/translations.csv").split("\n")
	var known: Dictionary[String, bool] = {}
	for row: String in rows:
		known[row.get_slice(",", 0)] = true
	for t: int in PingRules.Type.values():
		assert_true(known.has(PingRules.message_key_for(t)), PingRules.message_key_for(t))
	assert_true(known.has(PingRules.ACK_MESSAGE_KEY), PingRules.ACK_MESSAGE_KEY)
	assert_true(known.has(PingRules.TO_YOU_KEY), PingRules.TO_YOU_KEY)
