class_name InfractionRules

# Pure rules for hockey infractions that trigger ghost mode.
# Offside: skater in attacking zone before the puck.
# Icing: puck shot from own half past the opponent's goal line, then the hybrid
# race, called at the end-zone dots (IcingRace runs it).
#
# Team 0 attacks toward -Z (defends +Z goal at z = +GoalLineZ).
# Team 1 attacks toward +Z (defends -Z goal at z = -GoalLineZ).

# The blue line as depths of a CENTRE toward the attacking goal: the puck's,
# entering and leaving the zone, and the skater's, ruled offside past it.
const PUCK_ZONE_ENTRY_DEPTH_M: float = GameRules.BLUE_LINE_ZONE_EDGE_Z \
		+ GameRules.PUCK_COLLISION_RADIUS
const PUCK_ZONE_EXIT_DEPTH_M: float = GameRules.BLUE_LINE_NEUTRAL_EDGE_Z \
		- GameRules.PUCK_COLLISION_RADIUS
const OFFSIDE_DEPTH_M: float = GameRules.BLUE_LINE_ZONE_EDGE_Z + GameRules.OFFSIDE_LINE_SLACK

# Whether the puck is in `team_id`'s attacking zone, given whether it was last
# tick (`was_in`). The blue line belongs to the zone the puck is in (NHL 83.1):
# it enters once wholly past the line's zone-side edge, and stays in while any
# part of it still touches the line. PuckZoneTracker holds `was_in`.
static func puck_in_attacking_zone(puck_z: float, team_id: int, was_in: bool) -> bool:
	var attack_dir: float = -1.0 if team_id == 0 else 1.0
	var depth: float = puck_z * attack_dir
	if was_in:
		return depth >= PUCK_ZONE_EXIT_DEPTH_M
	return depth > PUCK_ZONE_ENTRY_DEPTH_M


# Whether this skater is offside: wholly past the blue line's zone-side edge
# while the puck is not in the zone. The body's trailing edge stands in for the
# trailing skate. Carriers are never offside.
static func is_offside(
		skater_z: float,
		skater_team_id: int,
		puck_in_zone: bool,
		is_carrier: bool) -> bool:
	if is_carrier or puck_in_zone:
		return false
	return not has_tagged_up(skater_z, skater_team_id)

enum IcingCall { NONE, ICING, WAVED_OFF }

# Whether a skater's body has reached the end-zone dots at the end
# `offender_team_id` iced toward: where the hybrid race is called.
static func at_icing_dots(skater_z: float, offender_team_id: int) -> bool:
	var end_sign: float = -1.0 if offender_team_id == 0 else 1.0
	return skater_z * end_sign >= GameRules.ICING_FACEOFF_DOT_Z


# Whether an icing-team skater is in the race: at the dots already, or skating
# at the end hard enough to be going for the puck.
static func is_racing_icing(skater_z: float, skater_vz: float, offender_team_id: int) -> bool:
	var end_sign: float = -1.0 if offender_team_id == 0 else 1.0
	return at_icing_dots(skater_z, offender_team_id) \
			or skater_vz * end_sign >= GameRules.ICING_RACE_PURSUIT_SPEED_M_S


# Hybrid icing: who would have touched the puck first (each team's soonest
# meeting with it, seconds; INF for nobody). The icing team waves it off only by
# being first by ICING_RACE_CLEAR_MARGIN_S — too close to call is icing.
static func judge_icing_race(icing_meet_s: float, defending_meet_s: float) -> IcingCall:
	if is_finite(icing_meet_s) \
			and defending_meet_s - icing_meet_s >= GameRules.ICING_RACE_CLEAR_MARGIN_S:
		return IcingCall.WAVED_OFF
	return IcingCall.ICING

# Whether the skater is onside of their attacking blue line: some part of the
# body still touching the line's zone-side edge, or behind it. Clears a served
# offside (the skate back on the line, NHL 83.3).
static func has_tagged_up(skater_z: float, team_id: int) -> bool:
	var attack_dir: float = -1.0 if team_id == 0 else 1.0
	return skater_z * attack_dir <= OFFSIDE_DEPTH_M

# Whether a puck at `puck_z` sits wholly behind the red line for a team
# attacking toward `attack_dir` (-1 = team 0, +1 = team 1) — the only spot an
# icing can be released from. Touching the paint has gained the line.
static func behind_red_line(puck_z: float, attack_dir: float) -> bool:
	return puck_z * attack_dir < -(GameRules.THICK_LINE_WIDTH_M * 0.5
			+ GameRules.PUCK_COLLISION_RADIUS)


# Detects a potential icing crossing. Returns the offending team id (0 or 1),
# or -1 if no icing condition is present. `last_touch_z` is the PUCK's Z where
# that team last touched it (behind_red_line), and the puck must be wholly past
# the goal line. The caller runs the hybrid race to confirm or wave off.
static func check_icing(
		last_touch_team_id: int,
		last_touch_z: float,
		puck_z: float) -> int:
	if last_touch_team_id != 0 and last_touch_team_id != 1:
		return -1
	var attack_dir: float = -1.0 if last_touch_team_id == 0 else 1.0
	if not behind_red_line(last_touch_z, attack_dir):
		return -1
	if puck_z * attack_dir > GameRules.GOAL_LINE_Z + GameRules.GOAL_LINE_WIDTH_M * 0.5 \
			+ GameRules.PUCK_COLLISION_RADIUS:
		return last_touch_team_id
	return -1
