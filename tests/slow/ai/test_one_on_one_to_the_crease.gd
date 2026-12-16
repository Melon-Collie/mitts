extends GutTest

# ── A lone carrier never walks onto the crease unplayed ──────────────────────
# One carrier at speed against the one defender between him and the net, from
# 8 to 14 m goal-side of him at our blue line, on his line and off it, run on
# until he releases, loses the puck or reaches the net.
#
# Two carriers, held to two different things. The scripted one drives straight
# at the net front at his top carry speed, never protecting, never shooting,
# and can still be poked, lifted and knocked off the puck: he beats nobody, so
# reaching a stick off the crease untouched (the defender's body on his, or his
# blade in poke range of the puck, or a strip or lift) is the defence failing —
# alone, and with a second defender back beside him.
#
# The bot carrier goes wide and cuts in, and a faster man who wins that race
# with the defender on his hip has beaten him, which is hockey. What he is held
# to is the degenerate case: reaching the crease with the defender never within
# two sticks of him, a carrier nobody played.
#
# Each row reads the end of each rush (rel/lost/net/time @ metres off our net)
# and the closest the defender came. The keeper is the harness's static one on
# his crease: what the carrier prices his shot against, not a body in the way.

const Duel := preload("res://tests/unit/ai/duel_harness.gd")

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const SECS: float = 7.0
const START_Z: float = GameRules.BLUE_LINE_Z + 0.71
const CARRIER := 1
const DEFENDER := 2
# A defender who never came this near the carrier's body did not play him: two
# sticks, past his body's own width.
const UNPLAYED_STICKS: float = 2.0
# At the crease: a stick off its paint.
const NET_REACHED_M: float = CreaseRules.ARC_RADIUS + GameRules.DEFAULT_STICK_LENGTH_M


class Rush:
	var reached_net: bool = false
	var touched: bool = false
	var played: bool = false
	var outcome: String = "time"
	var end_net_m: float = INF
	var closest_m: float = INF


func _rush(carrier_x: float, d_x: float, depth: float, speed: float) -> Rush:
	var duel := Duel.new()
	duel.add_skater(CARRIER, 0, Vector3(carrier_x, 0.0, START_Z), BotSkillProfile.hard(),
			Vector3(0.0, 0.0, -speed))
	duel.add_skater(DEFENDER, 1, Vector3(d_x, 0.0, START_Z - depth), BotSkillProfile.hard())
	duel.start(CARRIER)
	duel._skater(CARRIER).facing = Vector2(0.0, -1.0)
	duel._skater(DEFENDER).facing = Vector2(0.0, 1.0)
	var contact_m: float = 2.0 * duel._match_body.radius
	var net := Vector3(0.0, 0.0, -GameRules.GOAL_LINE_Z)
	var r := Rush.new()
	for _t: int in int(SECS / DT):
		var released: int = duel.releases.size()
		duel.step()
		var car: Object = duel._skater(CARRIER)
		var def: Object = duel._skater(DEFENDER)
		r.closest_m = minf(r.closest_m, car.pos.distance_to(def.pos))
		r.end_net_m = car.pos.distance_to(net)
		if car.pos.distance_to(def.pos) <= contact_m \
				or def.blade.distance_to(duel.puck_pos) <= GameRules.POKE_RADIUS_M \
				or duel.strips > 0 or duel.lifts > 0:
			r.touched = true
		if car.pos.distance_to(def.pos) <= contact_m \
				+ UNPLAYED_STICKS * GameRules.DEFAULT_STICK_LENGTH_M:
			r.played = true
		if duel.releases.size() > released:
			r.outcome = "rel"
			return r
		if duel.carrier_id != CARRIER:
			r.outcome = "lost"
			return r
		if r.end_net_m <= NET_REACHED_M:
			r.reached_net = true
			r.outcome = "net"
			return r
	return r


# The net driver's rush: the same starts, the carrier scripted straight at the
# net front.
func _drive(carrier_x: float, d_x: float, depth: float, speed: float) -> Rush:
	var duel := Duel.new()
	var net_front := Vector3(0.0, 0.0, -(GameRules.GOAL_LINE_Z - CreaseRules.ARC_RADIUS))
	var start := Vector3(carrier_x, 0.0, START_Z)
	duel.add_scripted_attacker(CARRIER, 0, [start, net_front] as Array[Vector3],
			duel.move_cfg.max_speed * duel.move_cfg.puck_carry_speed_multiplier)
	var car: Object = duel._skater(CARRIER)
	car.script_skates = true
	car.script_strippable = true
	duel.add_skater(DEFENDER, 1, Vector3(d_x, 0.0, START_Z - depth), BotSkillProfile.hard())
	duel.start(CARRIER)
	car.vel = (net_front - start).normalized() * speed
	car.facing = Vector2(car.vel.x, car.vel.z).normalized()
	duel._skater(DEFENDER).facing = Vector2(0.0, 1.0)
	return _run_to_the_net(duel)


func _run_to_the_net(duel: Object) -> Rush:
	var contact_m: float = 2.0 * duel._match_body.radius
	var net := Vector3(0.0, 0.0, -GameRules.GOAL_LINE_Z)
	var r := Rush.new()
	for _t: int in int(SECS / DT):
		duel.step()
		var car: Object = duel._skater(CARRIER)
		var def: Object = duel._skater(DEFENDER)
		r.closest_m = minf(r.closest_m, car.pos.distance_to(def.pos))
		r.end_net_m = car.pos.distance_to(net)
		if car.pos.distance_to(def.pos) <= contact_m \
				or def.blade.distance_to(duel.puck_pos) <= GameRules.POKE_RADIUS_M \
				or duel.strips > 0 or duel.lifts > 0 or duel.hit_strips > 0:
			r.touched = true
		if duel.carrier_id != CARRIER:
			r.outcome = "lost"
			return r
		if r.end_net_m <= NET_REACHED_M:
			r.reached_net = true
			r.outcome = "net"
			return r
	return r


func test_a_net_driver_who_ignores_the_defender_is_stopped() -> void:
	var untouched: Array[String] = []
	var reached: int = 0
	var stopped: int = 0
	for speed: float in [7.5, 9.0]:
		for depth: float in [8.0, 10.0, 12.0, 14.0]:
			var row: String = "  v%.1f %2.0f m :" % [speed, depth]
			for lane: Array in [[0.0, 0.0], [-8.0, -3.0], [8.0, 3.0], [-8.0, -8.0]]:
				var r: Rush = _drive(lane[0], lane[1], depth, speed)
				row += "  c%+2.0f/d%+2.0f %4s@%4.1f closest %.1f%s" % [lane[0], lane[1],
						r.outcome, r.end_net_m, r.closest_m, "" if r.touched else " ·"]
				if r.outcome == "lost":
					stopped += 1
				if r.reached_net:
					reached += 1
					if not r.touched:
						untouched.append("v%.1f/%.0fm/c%.0f/d%.0f" % [speed, depth, lane[0],
								lane[1]])
			gut.p(row)
	gut.p("  → stopped %d/32 | reached the net %d | untouched %d %s  (· = never touched)"
			% [stopped, reached, untouched.size(), str(untouched)])
	assert_eq(untouched.size(), 0,
			"a carrier ignoring the defender drove onto the crease untouched: %s"
					% str(untouched))


# Two defenders back against the net driver: side by side `depth` ahead of him,
# 5 m apart across his lane.
func _drive_two(carrier_x: float, depth: float, speed: float) -> Dictionary:
	var duel := Duel.new()
	var net_front := Vector3(0.0, 0.0, -(GameRules.GOAL_LINE_Z - CreaseRules.ARC_RADIUS))
	var start := Vector3(carrier_x, 0.0, START_Z)
	duel.add_scripted_attacker(CARRIER, 0, [start, net_front] as Array[Vector3],
			duel.move_cfg.max_speed * duel.move_cfg.puck_carry_speed_multiplier)
	var car: Object = duel._skater(CARRIER)
	car.script_skates = true
	car.script_strippable = true
	duel.add_skater(DEFENDER, 1, Vector3(-2.5, 0.0, START_Z - depth), BotSkillProfile.hard())
	duel.add_skater(DEFENDER + 1, 1, Vector3(2.5, 0.0, START_Z - depth), BotSkillProfile.hard())
	duel.start(CARRIER)
	car.vel = (net_front - start).normalized() * speed
	car.facing = Vector2(car.vel.x, car.vel.z).normalized()
	for pid: int in [DEFENDER, DEFENDER + 1]:
		duel._skater(pid).facing = Vector2(0.0, 1.0)
	var contact_m: float = 2.0 * duel._match_body.radius
	var net := Vector3(0.0, 0.0, -GameRules.GOAL_LINE_Z)
	var out := {"outcome": "time", "end_net_m": INF, "first_touch": -1, "touch_t": INF}
	for t: int in int(SECS / DT):
		duel.step()
		car = duel._skater(CARRIER)
		out["end_net_m"] = car.pos.distance_to(net)
		for pid: int in [DEFENDER, DEFENDER + 1]:
			var def: Object = duel._skater(pid)
			if out["first_touch"] == -1 and (car.pos.distance_to(def.pos) <= contact_m
					or def.blade.distance_to(duel.puck_pos) <= GameRules.POKE_RADIUS_M):
				out["first_touch"] = pid
				out["touch_t"] = t * DT
		if duel.carrier_id != CARRIER:
			out["outcome"] = "lost"
			return out
		if out["end_net_m"] <= NET_REACHED_M:
			out["outcome"] = "net"
			return out
	return out


func test_two_back_stop_a_net_driver_short_of_the_crease() -> void:
	var failed: Array[String] = []
	for speed: float in [7.5, 9.0]:
		var row: String = "  v%.1f :" % speed
		for depth: float in [8.0, 10.0, 12.0, 14.0]:
			for x: float in [0.0, -8.0, 8.0]:
				var r: Dictionary = _drive_two(x, depth, speed)
				row += "  %2.0fm/c%+2.0f %4s@%4.1f by %d" % [depth, x, r["outcome"],
						r["end_net_m"], r["first_touch"]]
				if r["outcome"] == "net" and r["first_touch"] == -1:
					failed.append("v%.1f/%.0fm/c%.0f" % [speed, depth, x])
		gut.p(row)
	gut.p("  → two back, untouched at the net %d %s" % [failed.size(), str(failed)])
	assert_eq(failed.size(), 0, "two defenders back let a net driver in untouched: %s"
			% str(failed))


func test_a_carrier_who_reaches_the_net_was_played_by_the_defender() -> void:
	var unplayed: Array[String] = []
	var reached: int = 0
	var untouched: int = 0
	for speed: float in [7.5, 9.0]:
		for depth: float in [8.0, 10.0, 12.0, 14.0]:
			var row: String = "  v%.1f %2.0f m :" % [speed, depth]
			for lane: Array in [[0.0, 0.0], [-8.0, -3.0], [8.0, 3.0], [-8.0, -8.0]]:
				var r: Rush = _rush(lane[0], lane[1], depth, speed)
				row += "  c%+2.0f/d%+2.0f %4s@%4.1f closest %.1f%s" % [lane[0], lane[1],
						r.outcome, r.end_net_m, r.closest_m, "" if r.touched else " ·"]
				if r.reached_net:
					reached += 1
					if not r.touched:
						untouched += 1
					if not r.played:
						unplayed.append("v%.1f/%.0fm/c%.0f/d%.0f" % [speed, depth, lane[0],
								lane[1]])
			gut.p(row)
	gut.p("  → reached the net %d/32 | untouched %d | unplayed %d %s  (· = never touched)"
			% [reached, untouched, unplayed.size(), str(unplayed)])
	assert_eq(unplayed.size(), 0,
			"a lone carrier walked onto the crease with the defender never near him: %s"
					% str(unplayed))
