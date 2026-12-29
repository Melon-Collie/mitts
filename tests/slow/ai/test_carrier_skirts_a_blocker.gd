extends GutTest

# A bot carrier does not skate the puck into a man down in a shot block. His
# carry already keeps the puck out of every opponent's stick reach
# (AICarrySpace), and a blocker's body is well inside the reach he is priced
# at, so nothing about the block is modelled apart; this holds the outcome.
# tests/instruments/ai/test_carry_at_a_blocker.gd is the full sweep.

const Duel := preload("res://tests/unit/ai/duel_harness.gd")
const CARRIER := 101
const BLOCKER := 201
const WINDOW_S: float = 5.0
const PACE_M_S: float = 6.0
const BLOCKER_AT := Vector3(0.4, 0.0, -14.0)
const NUDGES_M: Array[float] = [-0.02, 0.0, 0.02]


# Carriers, of the nudged starts, who lost the puck into the blocker's body.
func _block_strips(held_to_his_line: bool) -> int:
	var lost: int = 0
	for nudge: float in NUDGES_M:
		var duel := Duel.new()
		duel.add_skater(CARRIER, 0, Vector3(nudge, 0, -4.0), BotSkillProfile.hard(),
				Vector3(0, 0, -PACE_M_S))
		duel.add_skater(BLOCKER, 1, BLOCKER_AT)
		duel.start(CARRIER)
		if held_to_his_line:
			duel._skater(CARRIER).input_override = func(s: Object) -> void:
				s.input.move_vector = Vector2(0, -1)
				s.input.brake = false
				s.input.shoot_pressed = false
				s.input.shoot_held = false
				s.input.slap_pressed = false
				s.input.slap_held = false
				s.input.quick_pass_pressed = false
		var blocker: Object = duel._skater(BLOCKER)
		blocker.blocking = true
		blocker.input_override = func(s: Object) -> void:
			s.input.move_vector = Vector2.ZERO
			s.input.brake = true
		for _t: int in int(WINDOW_S / Duel.DT):
			duel.step()
			blocker.vel = Vector3.ZERO
			blocker.pos = BLOCKER_AT
			if duel.carrier() != CARRIER:
				break
		if duel.block_strips > 0:
			lost += 1
	return lost


func test_a_carrier_held_to_his_line_loses_it_to_the_block() -> void:
	assert_eq(_block_strips(true), NUDGES_M.size(),
			"the control: skated straight in, the puck comes off on his body")


func test_a_bot_carrier_keeps_it_off_the_block() -> void:
	assert_eq(_block_strips(false), 0, "a bot should not carry the puck into a blocker")
