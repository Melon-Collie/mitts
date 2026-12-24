extends GutTest

# ── Backed in to the net front, the defender stays in front of the carrier ───
# One hard bot against a scripted carrier who cannot be stripped, so the rush
# always runs to the net: straight in, down a lane, and across the slot and
# back in front of the crease. From the house gate in, the defender is held to
# two things: he is never on the far side of the carrier from our net, and he is
# in front of him — no further off the carrier's line to our net, past his
# stick's reach, than he is goal-side of him. A defender backed off a carrier
# who is still out high has the time to cross; one a stride off him does not.

const Duel := preload("res://tests/unit/ai/duel_harness.gd")

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const SECS: float = 9.0
const NET := Vector3(0.0, 0.0, -GameRules.GOAL_LINE_Z)
const START_Z: float = GameRules.BLUE_LINE_Z
const DEFENDER_Z: float = -2.0
# The rush is over a stick off the crease's paint.
const NET_REACHED_M: float = CreaseRules.ARC_RADIUS + GameRules.DEFAULT_STICK_LENGTH_M
# Across the slot: a lane either side of the middle, at the house gate's depth.
const SLOT_X: float = GameRules.END_ZONE_FACEOFF_DOT_X * 0.5


class Read:
	var ticks: int = 0
	var least_goal_side_m: float = INF
	# The most he was off the carrier's line to our net, past his stick's reach
	# and the ground he held goal-side of him.
	var worst_out_of_front_m: float = -INF


func _rush(path: Array[Vector3], speed: float, d_x: float) -> Read:
	var duel := Duel.new()
	duel.add_scripted_attacker(1, 0, path, speed)
	var car: Object = duel._skater(1)
	car.script_skates = true
	car.script_strippable = false
	car.vel = (path[1] - path[0]).normalized() * speed
	duel.add_skater(2, 1, Vector3(d_x, 0.0, DEFENDER_Z), BotSkillProfile.hard())
	duel.start(1)
	var def: Object = duel._skater(2)
	def.facing = Vector2(0.0, 1.0)
	var out := Read.new()
	for _t: int in int(SECS / DT):
		duel.step()
		var to_net: Vector3 = NET - car.pos
		var dist: float = to_net.length()
		if dist <= NET_REACHED_M:
			break
		if dist > AIZoneCoverage.HOUSE_TOP_DEPTH_M:
			continue
		var dir: Vector3 = to_net / dist
		var rel: Vector3 = def.pos - car.pos
		var along: float = rel.dot(dir)
		out.ticks += 1
		out.least_goal_side_m = minf(out.least_goal_side_m, along)
		out.worst_out_of_front_m = maxf(out.worst_out_of_front_m,
				(rel - dir * along).length() - GameRules.DEFAULT_STICK_LENGTH_M - along)
	return out


func _paths() -> Dictionary:
	var gate_z: float = NET.z + AIZoneCoverage.HOUSE_TOP_DEPTH_M - 1.0
	return {
		"straight in": [Vector3(0.0, 0.0, START_Z), NET] as Array[Vector3],
		"down a lane": [Vector3(SLOT_X, 0.0, START_Z), NET] as Array[Vector3],
		"across the slot": [Vector3(-SLOT_X, 0.0, START_Z), Vector3(-SLOT_X, 0.0, gate_z),
				Vector3(SLOT_X, 0.0, gate_z), Vector3(-SLOT_X, 0.0, gate_z), NET] as Array[Vector3],
	}


func test_backed_in_he_stays_between_the_carrier_and_our_net() -> void:
	var paths: Dictionary = _paths()
	for label: String in paths:
		for speed: float in [4.0, 5.5, 7.0]:
			var path: Array[Vector3] = paths[label]
			var r: Read = _rush(path, speed, path[0].x * 0.5)
			var row: String = "%s at %.1f m/s" % [label, speed]
			gut.p("%s: %d ticks in the house, least goal-side %+.2f m, most out of his front %+.2f m"
					% [row, r.ticks, r.least_goal_side_m, r.worst_out_of_front_m])
			assert_gt(r.ticks, 0, "%s: the carrier never reached the house" % row)
			assert_gt(r.least_goal_side_m, 0.0,
					"%s: the carrier got between him and our net" % row)
			assert_lt(r.worst_out_of_front_m, 0.0,
					"%s: he was wider of the carrier's line than he was goal-side of him" % row)
