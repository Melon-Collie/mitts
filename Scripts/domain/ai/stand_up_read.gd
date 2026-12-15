class_name AIStandUpRead

# Whether a defender the carrier is about to skate into meets him with the
# shoulder: Ctrl pressed for the beat before contact, so the contact is a check
# that strips him instead of a bump he skates through (docs/hit-outcomes-plan.md,
# Phases 3 and 5). Pressed only that late, the commit costs no containment: the
# contact is already happening, and the commit's weaker edges can't matter in
# the time left to cut.

# How long before contact the shoulder goes in: the beat a defender squares to
# a carrier he can't avoid, inside which the carrier can no longer turn away.
const MEET_S: float = 0.15
# How long before contact a bot hunting a check re-presses to throw it: inside
# the drive's window with margin for a closing speed that eases.
const THROW_S: float = 0.2


# `me_*` the defender, `man_*` the carrier; `transfer` the defender's delivery,
# `my_thrust` his stride (the drive's kick) and `ref_impulse` the full check
# (BodyCheckRules.Config.ref_impulse). True when the contact lands inside MEET_S
# and, thrown then, it rocks him.
static func meets(me_pos: Vector3, me_vel: Vector3, my_weight: float,
		man_pos: Vector3, man_vel: Vector3, man_weight: float,
		transfer: float, ref_impulse: float,
		my_thrust: float = GameRules.DEFAULT_SKATER_THRUST_M_S2) -> bool:
	if AIPinThreatRead.time_to_contact(me_pos, me_vel, man_pos, man_vel) > MEET_S:
		return false
	var to_man := Vector2(man_pos.x - me_pos.x, man_pos.z - me_pos.z)
	var dist: float = to_man.length()
	if dist < 1e-4:
		return false
	var closing: float = Vector2(me_vel.x - man_vel.x, me_vel.z - man_vel.z).dot(to_man / dist)
	return SkaterCollisionRules.victim_kick(closing, my_weight, man_weight, transfer) \
			+ CheckDriveRules.kick_dv(my_thrust, my_weight, man_weight) >= ref_impulse


# How long (s) meeting him with the shoulder leaves the defender himself
# rocked (AIBodyCheck.own_rocked_s): his share of the contact along the line
# the two bodies meet on, each carried on to the contact, against `my_facing`.
# The drive's kick is taken by his skates, so it is not in it.
static func rocks_me(me_pos: Vector3, me_vel: Vector3, my_facing: Vector2, my_weight: float,
		man_pos: Vector3, man_vel: Vector3, man_weight: float, transfer: float) -> float:
	var ttc: float = AIPinThreatRead.time_to_contact(me_pos, me_vel, man_pos, man_vel)
	if not is_finite(ttc):
		return 0.0
	var rel: Vector3 = (man_pos + man_vel * ttc) - (me_pos + me_vel * ttc)
	var to_man := Vector2(rel.x, rel.z)
	if to_man.length() < 1e-4:
		return 0.0
	var line: Vector2 = to_man.normalized()
	var closing: float = Vector2(me_vel.x - man_vel.x, me_vel.z - man_vel.z).dot(line)
	var own_dv: float = SkaterCollisionRules.victim_kick(closing, my_weight, man_weight, transfer) \
			* man_weight / maxf(my_weight, 0.001)
	return AIBodyCheck.own_rocked_s(-line * own_dv, my_facing,
			Vector2(me_vel.x, me_vel.z).dot(line))
