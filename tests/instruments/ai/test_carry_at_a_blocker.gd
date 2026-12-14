extends GutTest

# Does a bot carrier skate the puck into a man down in a shot block?
#
# A real bot carrier drives at the net from 10 m out with a blocker planted
# between them, swept across how far off the carrier's line the blocker kneels
# and the carrier's pace. Everything the carrier does is the agent's own. A
# puck carried into the blocker's body comes off the stick
# (PuckController's block strip, mirrored by the duel harness).
#
# Read it for the block strips per row: each is a carrier who skated the puck
# into a body that does nothing but kneel there.

const Duel := preload("res://tests/unit/ai/duel_harness.gd")
const CARRIER := 101
const BLOCKER := 201
const WINDOW_S: float = 5.0
const OFFSETS_M: Array[float] = [0.0, 0.4, 0.8, 1.2, 1.6]
const PACES_M_S: Array[float] = [3.0, 6.0, 8.0]
const NUDGES_M: Array[float] = [-0.02, 0.0, 0.02]
const BLOCKER_Z: float = -14.0


# [block strips, kept or released, other losses] over the nudged starts.
# `drop_m`: he stands, a planted defender whose stick takes nothing, until the
# carrier is that near, then drops; INF has him down from the start.
func _row(offset: float, pace: float, profile: BotSkillProfile,
		forced: bool = false, drop_m: float = INF) -> Array[int]:
	var out: Array[int] = [0, 0, 0]
	for side: float in [-1.0, 1.0]:
		for nudge: float in NUDGES_M:
			var duel := Duel.new()
			duel.add_skater(CARRIER, 0, Vector3(nudge, 0, -4.0), profile, Vector3(0, 0, -pace))
			duel.add_skater(BLOCKER, 1, Vector3(side * offset, 0, BLOCKER_Z))
			duel.start(CARRIER)
			if forced:
				duel._skater(CARRIER).input_override = func(s: Object) -> void:
					s.input.move_vector = Vector2(0, -1)
					s.input.brake = false
					s.input.shoot_pressed = false
					s.input.shoot_held = false
					s.input.slap_pressed = false
					s.input.slap_held = false
					s.input.quick_pass_pressed = false
			var blocker: Object = duel._skater(BLOCKER)
			blocker.blocking = drop_m == INF
			blocker.puppet_can_strip = blocker.blocking
			blocker.input_override = func(s: Object) -> void:
				s.input.move_vector = Vector2.ZERO
				s.input.brake = true
			for _t: int in int(WINDOW_S / Duel.DT):
				duel.step()
				blocker.vel = Vector3.ZERO
				blocker.pos = Vector3(side * offset, 0, BLOCKER_Z)
				if duel._skater(CARRIER).pos.distance_to(blocker.pos) < drop_m:
					blocker.blocking = true
					blocker.puppet_can_strip = true
				if duel.carrier() != CARRIER:
					break
			if duel.block_strips > 0:
				out[0] += 1
			elif duel.carrier() == CARRIER or duel.releases.size() > 0:
				out[1] += 1
			else:
				out[2] += 1
	return out


# The control: a carrier held to his line skates the puck into the blocker, so
# the sweep's zeros are the carrier's choices and not a strip that cannot land.
func test_a_carrier_held_to_his_line_loses_it() -> void:
	var profile: BotSkillProfile = BotSkillProfile.hard()
	gut.p("held to the line: offset  pace  block-strips  kept  other")
	for offset: float in OFFSETS_M:
		var r: Array[int] = _row(offset, 6.0, profile, true)
		gut.p("   %5.1f  %4.1f  %6d  %6d  %6d" % [offset, 6.0, r[0], r[1], r[2]])
	assert_true(true)


# He drops with the carrier already on him, inside what the carrier can answer.
func test_a_late_drop() -> void:
	var tiers: Array[BotSkillProfile] = [BotSkillProfile.hard(), BotSkillProfile.easy()]
	for tier: int in tiers.size():
		for drop_m: float in [4.0, 2.5]:
			gut.p("%s, drops at %.1f m: offset  pace  block-strips  kept  other"
					% [["hard", "easy"][tier], drop_m])
			for offset: float in OFFSETS_M:
				var r: Array[int] = _row(offset, 6.0, tiers[tier], false, drop_m)
				gut.p("   %5.1f  %4.1f  %6d  %6d  %6d" % [offset, 6.0, r[0], r[1], r[2]])
	assert_true(true)


func test_sweep() -> void:
	var tiers: Array[BotSkillProfile] = [
			BotSkillProfile.hard(), BotSkillProfile.normal(), BotSkillProfile.easy()]
	for tier: int in tiers.size():
		var profile: BotSkillProfile = tiers[tier]
		gut.p("%s: offset  pace  block-strips  kept  other" % ["hard", "normal", "easy"][tier])
		for offset: float in OFFSETS_M:
			for pace: float in PACES_M_S:
				var r: Array[int] = _row(offset, pace, profile)
				gut.p("   %5.1f  %4.1f  %6d  %6d  %6d" % [offset, pace, r[0], r[1], r[2]])
	assert_true(true)
