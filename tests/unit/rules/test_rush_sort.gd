extends GutTest

# AIRushSort — who has whom off the puck on a 5v5 rush. Team 0 defends +Z, their
# carrier (10) down the wall on the strong side (+x).

const OUR_NET_Z: float = GameRules.GOAL_LINE_Z
const CARRIER := 10
const DRIVER := 11
const WINGER := 12
const TRAILER := 13
# Ours, by role.
const STRONG_D := 1
const MID_D := 2
const WEAK := 3
const NZ_MID := 4
const F1 := 5

var _slots: Dictionary[int, int] = {
	STRONG_D: AIRoleSlots.Slot.BACK_STRONG, MID_D: AIRoleSlots.Slot.BACK_MID,
	WEAK: AIRoleSlots.Slot.BACK_WEAK, NZ_MID: AIRoleSlots.Slot.NZ_MID,
	F1: AIRoleSlots.Slot.NZ_F1,
}
# Everybody back but the high man.
var _home: Dictionary = {
	STRONG_D: Vector3(6.0, 0.0, 16.0), MID_D: Vector3(-1.5, 0.0, 18.5),
	WEAK: Vector3(-6.7, 0.0, 18.0), NZ_MID: Vector3(0.0, 0.0, 16.0),
	F1: Vector3(9.0, 0.0, 6.0),
}


# The read of a rush of `men` (peer → [position, pace down the ice]) against
# ours at `ours`.
func _read(men: Dictionary, ours: Dictionary) -> AIRushRead:
	var snap := WorldSnapshot.new()
	var teams: Dictionary = {}
	for pid: int in ours:
		var s := SkaterNetworkState.new()
		s.position = ours[pid]
		snap.skater_states[pid] = s
		teams[pid] = 0
	for pid: int in men:
		var s := SkaterNetworkState.new()
		s.position = men[pid][0]
		s.velocity = Vector3(0.0, 0.0, men[pid][1])
		snap.skater_states[pid] = s
		teams[pid] = 1
	snap.puck_state = PuckNetworkState.new()
	snap.puck_state.carrier_peer_id = CARRIER if men.has(CARRIER) else -1
	if men.has(CARRIER):
		snap.puck_state.position = men[CARRIER][0]
	var read := AIRushRead.new()
	read.fill(snap, 0, OUR_NET_Z, teams, {}, {})
	return read


func _sort(men: Dictionary, ours: Dictionary = _home, prev: Dictionary = {},
		carrier_slot: int = AIRoleSlots.Slot.BACK_STRONG) -> Dictionary[int, int]:
	return AIRushSort.sort(_slots, carrier_slot, _read(men, ours), 1.0, -1, {}, prev)


func _four_man_rush() -> Dictionary:
	return {
		CARRIER: [Vector3(9.0, 0.0, 9.0), 6.5], DRIVER: [Vector3(-4.0, 0.0, 13.0), 7.0],
		WINGER: [Vector3(-9.0, 0.0, 11.0), 6.0], TRAILER: [Vector3(2.0, 0.0, 7.0), 5.0],
	}


func test_a_full_back_line_has_every_man_of_a_four_man_rush() -> void:
	# The driver is off centre and the trailer dead in the middle: taken by who
	# is most central, the D has the trailer and their winger is nobody's.
	assert_eq(_sort(_four_man_rush()), {MID_D: DRIVER, WEAK: WINGER, NZ_MID: TRAILER} \
			as Dictionary[int, int])


func test_the_mirror_rush_sorts_the_same() -> void:
	var men: Dictionary = _four_man_rush()
	for pid: int in men:
		men[pid][0].x *= -1.0
	var ours: Dictionary = _home.duplicate()
	for pid: int in ours:
		ours[pid].x *= -1.0
	assert_eq(AIRushSort.sort(_slots, AIRoleSlots.Slot.BACK_STRONG, _read(men, ours), -1.0,
			-1, {}, {}), _sort(_four_man_rush()))


func test_the_net_comes_before_the_wall_with_no_d_home() -> void:
	# The middle D caught behind the rush: the weak back man has the driver, not
	# the wide man in his own lane, and the middle forward takes what is left.
	var ours: Dictionary = _home.duplicate()
	ours[MID_D] = Vector3(-1.5, 0.0, -10.0)
	var men: Dictionary = _four_man_rush()
	men[DRIVER][0].x = 1.0
	var picks: Dictionary = _sort(men, ours)
	assert_false(picks.has(MID_D), "a man on his way back has nobody")
	assert_eq(picks.get(WEAK, -1), DRIVER)
	assert_eq(picks.get(NZ_MID, -1), WINGER)


func test_outnumbered_the_late_man_is_the_one_left() -> void:
	var ours: Dictionary = _home.duplicate()
	ours[NZ_MID] = Vector3(0.0, 0.0, -10.0)
	var picks: Dictionary = _sort(_four_man_rush(), ours)
	assert_eq(picks, {MID_D: DRIVER, WEAK: WINGER} as Dictionary[int, int])


func test_the_weak_back_man_takes_a_second_man_through_the_middle() -> void:
	# Nobody in his lane, and more in the middle than the D and the forward have.
	var picks: Dictionary = _sort({
		CARRIER: [Vector3(9.0, 0.0, 9.0), 6.5], DRIVER: [Vector3(1.0, 0.0, 13.0), 7.0],
		WINGER: [Vector3(3.0, 0.0, 12.0), 7.0], TRAILER: [Vector3(5.0, 0.0, 8.0), 5.0],
	})
	assert_eq(picks, {MID_D: DRIVER, NZ_MID: WINGER, WEAK: TRAILER} as Dictionary[int, int])


func test_the_other_d_has_the_middle_when_his_partner_has_the_carrier() -> void:
	var picks: Dictionary = _sort(_four_man_rush(), _home, {}, AIRoleSlots.Slot.BACK_MID)
	assert_eq(picks.get(STRONG_D, -1), DRIVER)
	assert_false(picks.has(MID_D), "he is on the puck")


func test_the_passer_keeps_the_man_who_had_him() -> void:
	# The puck in the air: he is not a new man for a body with one already.
	var men: Dictionary = _four_man_rush()
	var read: AIRushRead = _read(men, _home)
	read.carrier_peer = -1
	var picks: Dictionary = AIRushSort.sort(_slots, AIRoleSlots.Slot.BACK_STRONG, read, 1.0,
			CARRIER, {}, {})
	assert_eq(picks, _sort(men))


func test_a_man_a_ping_gave_somebody_is_nobody_elses() -> void:
	var picks: Dictionary = AIRushSort.sort(_slots, AIRoleSlots.Slot.BACK_STRONG,
			_read(_four_man_rush(), _home), 1.0, -1, {F1: DRIVER}, {})
	assert_false(picks.values().has(DRIVER))


func test_two_men_level_do_not_trade_defenders() -> void:
	var men: Dictionary = {
		CARRIER: [Vector3(9.0, 0.0, 9.0), 6.5], DRIVER: [Vector3(-2.0, 0.0, 12.0), 7.0],
		WINGER: [Vector3(2.0, 0.0, 12.3), 7.0],
	}
	assert_eq(_sort(men).get(MID_D, -1), WINGER, "precondition: he is a hair sooner")
	assert_eq(_sort(men, _home, {MID_D: DRIVER}).get(MID_D, -1), DRIVER, "he keeps his man")
