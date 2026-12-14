extends GutTest

# ── The 1-1-3 holds a rush as a team ─────────────────────────────────────────
# A failed forecheck in 5v5: we have lost the puck in their zone with our three
# forwards caught around it and our D off their blue line and skating back
# since it turned over, and their three forwards break out with it at speed. The shape that has to form is the set
# 1-1-3 filled from the back (Scripts/domain/ai/CLAUDE.md → "Forecheck or set
# up"): our line held before anything up the ice, the carrier stood up at it,
# the middle and the weak lane held behind him, the forwards layering in ahead.
# A role test sees one body; only the whole team can show the layer holding.
#
# Real bots on both sides (the duel harness, its static keepers), so their
# carrier passes and shoots as he reads it, and a rush is chaotic: the same
# start reads a different back line on another machine's arithmetic, and any
# change to what a bot decides moves which starts go wrong. So each of the 12
# starts is run at NUDGES (lane, our forwards' depth, speed), and what is held
# is a share of the 96 rushes, never one rush. Per rush, three readings, the
# first two asserted:
#   formed — ours goal-side of the carrier as he carries it over our blue
#            line; under two is a thin back line. A puck sent in ahead of him
#            is read as it crosses the line, about whichever of theirs then
#            takes it: a pass to a man behind our line reads thin, and a
#            dump's retriever, taking it deep in our end seconds later, is
#            read where he stood with our line still ahead of him;
#   open   — share of ticks with one of theirs inside our blue line and none of
#            ours goal-side of him (an odd man behind the layer);
#   shot   — where their first shot comes from (metres off our net), if any
#            comes before we take the puck back. Printed, not asserted: a
#            three-man rush may get its chance off a structure that held, and
#            what is gated is the structure.
#
# Team 0 (them) attacks -Z; team 1 (us) defends it.
#
# Reference readings over the 96: one thin back line, and an open share of
# 0.03 to 0.05. A start whose line does not form is thin at most of its eight
# nudges, so the thin ceiling sits under one start's worth and well over the
# one-in-96 the shape gives up; the open ceiling is twice its reading.
const MAX_THIN_RUSHES: int = 4
const MAX_OPEN_SHARE: float = 0.10
# (lane m, our forwards' depth m, speed m/s) added to a start.
const NUDGES: Array[Vector3] = [
	Vector3.ZERO, Vector3(0.3, 0.0, 0.0), Vector3(-0.3, 0.0, 0.0),
	Vector3(0.0, 0.5, 0.0), Vector3(0.0, -0.5, 0.0), Vector3(0.0, 0.0, 0.2),
	Vector3(0.0, 0.0, -0.2), Vector3(0.15, 0.25, 0.1),
]

const Duel := preload("res://tests/unit/ai/duel_harness.gd")

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const SECS: float = 6.0
const NET := Vector3(0.0, 0.0, -GameRules.GOAL_LINE_Z)
const THEM: Array[int] = [1, 2, 3]
const US: Array[int] = [11, 12, 13, 14, 15]
const D: Array[int] = [14, 15]
# The slot a defence must keep a rush out of: out to the hash marks, the posts'
# width plus a stride (test_advantage_scenarios' home plate).
const SLOT_DEPTH_M: float = 10.0
const SLOT_HALF_WIDTH_M: float = 4.0
# Where the break starts: their high slot, already at speed, with our forwards
# caught behind it.
const RUSH_Z: float = GameRules.BLUE_LINE_Z + 8.71


class Rush:
	var formed: int = -1
	# The puck crossed our line on its own (a dump, a rim, a pass over it), and
	# where everyone stood as it did, by peer id.
	var sent_in: bool = false
	var stood_at: Dictionary[int, Vector3] = {}
	# `formed` is that reading rather than a carrier's crossing.
	var read_sent_in: bool = false
	var open_ticks: int = 0
	var zone_ticks: int = 0
	var shot_at: Vector3 = Vector3.INF
	var outcome: String = "time"
	var won_z: float = INF

	func in_slot() -> bool:
		return shot_at.is_finite() and shot_at.distance_to(NET) < SLOT_DEPTH_M \
				and absf(shot_at.x) < SLOT_HALF_WIDTH_M


# Their carrier in lane `cx`, his wingers in the other two of the three lanes,
# all at `speed` from their zone; our forwards caught `fwd_z` deep in it.
func _rush(cx: float, fwd_z: float, speed: float) -> Rush:
	var duel := Duel.new()
	duel.team_size = 5
	duel.positions = {1: 0, 2: 1, 3: 2, 11: 0, 12: 1, 13: 2, 14: 3, 15: 4}
	var vel := Vector3(0.0, 0.0, -speed)
	duel.add_skater(1, 0, Vector3(cx, 0.0, RUSH_Z), BotSkillProfile.hard(), vel)
	var wing: int = 2
	for lane: float in [-8.0, 0.0, 8.0]:
		if absf(lane - cx) < 4.0:
			continue
		duel.add_skater(wing, 0, Vector3(lane, 0.0, RUSH_Z - 1.5), BotSkillProfile.hard(), vel)
		wing += 1
	# Each on his own side: the team defending -Z has its left on +X.
	duel.add_skater(11, 1, Vector3(0.0, 0.0, fwd_z), BotSkillProfile.hard())
	duel.add_skater(12, 1, Vector3(_side(duel, 12) * 6.0, 0.0, fwd_z - 2.0),
			BotSkillProfile.hard())
	duel.add_skater(13, 1, Vector3(_side(duel, 13) * 6.0, 0.0, fwd_z + 2.0),
			BotSkillProfile.hard())
	# The puck was lost where our forwards are caught, and their carrier has
	# skated from there to here at no more than his speed. Our D saw it turn
	# over and have been skating back that long, less their reaction to it.
	var since_s: float = maxf((fwd_z - RUSH_Z) / speed
			- BotSkillProfile.hard().carrier_reaction_delay_s, 0.0)
	var back_m_s: float = AIStrideRamp.speed_at(0.0, since_s,
			GameRules.DEFAULT_SKATER_MAX_SPEED_M_S, GameRules.DEFAULT_SKATER_THRUST_M_S2)
	var back_m: float = AIStrideRamp.distance_in(0.0, since_s,
			GameRules.DEFAULT_SKATER_MAX_SPEED_M_S, GameRules.DEFAULT_SKATER_THRUST_M_S2)
	for d: int in D:
		duel.add_skater(d, 1, Vector3(_side(duel, d) * 6.0, 0.0,
				GameRules.BLUE_LINE_Z + 1.0 - back_m), BotSkillProfile.hard(),
				Vector3(0.0, 0.0, -back_m_s))
	duel.start(1)
	for pid: int in THEM:
		duel._skater(pid).facing = Vector2(0.0, -1.0)
	for pid: int in US:
		duel._skater(pid).facing = Vector2(0.0, -1.0 if pid in D else 1.0)

	var r := Rush.new()
	for _t: int in int(SECS / DT):
		var released: int = duel.releases.size()
		duel.step()
		if duel.releases.size() > released:
			var rel: Dictionary = duel.releases[-1]
			var decision: String = rel.get("decision", "")
			if rel["team"] == 0 and (decision == "SHOOT" or decision == "ONE_TIMER"):
				r.shot_at = rel["pos"]
				r.outcome = "shot"
				return r
		var c: int = duel.carrier()
		if c != -1 and duel.team_map[c] == 1:
			r.outcome = "ours"
			r.won_z = duel.puck_pos.z
			return r
		if c == -1 and not r.sent_in and duel.puck_pos.z < -GameRules.BLUE_LINE_Z:
			r.sent_in = true
			for pid: int in THEM + US:
				r.stood_at[pid] = duel._skater(pid).pos
		if c != -1 and r.formed == -1 and r.sent_in:
			r.formed = _stood_goal_side_of(r.stood_at, c)
			r.read_sent_in = true
		elif c != -1 and r.formed == -1 and duel._skater(c).pos.z < -GameRules.BLUE_LINE_Z:
			r.formed = _goal_side_of(duel, duel._skater(c).pos)
		var any_in: bool = false
		var open: bool = false
		for pid: int in THEM:
			var a: Vector3 = duel._skater(pid).pos
			if a.z >= -GameRules.BLUE_LINE_Z:
				continue
			any_in = true
			if _goal_side_of(duel, a) == 0:
				open = true
		if any_in:
			r.zone_ticks += 1
			if open:
				r.open_ticks += 1
	return r


# The world-X side our player `pid` plays (PlayerRules.home_side_x), for the
# team defending -Z.
static func _side(duel: Object, pid: int) -> float:
	return PlayerRules.home_side_x(duel.positions[pid], NET.z)


# How many of ours stand nearer our net than `pos`.
static func _goal_side_of(duel: Object, pos: Vector3) -> int:
	var n: int = 0
	var d: float = pos.distance_to(NET)
	for pid: int in US:
		if duel._skater(pid).pos.distance_to(NET) < d:
			n += 1
	return n


# How many of ours stood nearer our net than their `peer` did, in `stood_at`.
static func _stood_goal_side_of(stood_at: Dictionary[int, Vector3], peer: int) -> int:
	var n: int = 0
	var d: float = stood_at[peer].distance_to(NET)
	for pid: int in US:
		if stood_at[pid].distance_to(NET) < d:
			n += 1
	return n


func test_a_failed_forecheck_sets_the_1_1_3_and_it_holds() -> void:
	var thin: Array[String] = []
	var slot_shots: Array[String] = []
	var rushes: int = 0
	var sent: int = 0
	var open_sum: int = 0
	var zone_sum: int = 0
	for speed: float in [7.0, 8.5]:
		for fwd_z: float in [RUSH_Z + 4.0, RUSH_Z + 8.0]:
			var row: String = "  v%.1f fwds z%+.0f :" % [speed, fwd_z]
			for cx: float in [-6.0, 0.0, 6.0]:
				var formed: String = ""
				var open_ticks: int = 0
				var zone_ticks: int = 0
				for k: int in NUDGES.size():
					var nudge: Vector3 = NUDGES[k]
					var r: Rush = _rush(cx + nudge.x, fwd_z + nudge.y, speed + nudge.z)
					var label := "v%.1f/z%.0f/c%.0f/n%d" % [speed, fwd_z, cx, k]
					rushes += 1
					open_ticks += r.open_ticks
					zone_ticks += r.zone_ticks
					formed += "-" if r.formed == -1 else str(r.formed)
					sent += 1 if r.read_sent_in else 0
					if r.formed != -1 and r.formed < 2:
						thin.append(label)
					if r.in_slot():
						slot_shots.append(label)
				open_sum += open_ticks
				zone_sum += zone_ticks
				row += "  c%+2.0f formed %s open %4d/%4d" % [cx, formed, open_ticks, zone_ticks]
			gut.p(row)
	var open_share: float = float(open_sum) / maxf(float(zone_sum), 1.0)
	gut.p("  → %d rushes, %d read off a puck sent in | back line thin at entry %d %s | open %.1f%% of zone ticks | slot shots %d %s"
			% [rushes, sent, thin.size(), str(thin), open_share * 100.0, slot_shots.size(),
			str(slot_shots)])
	assert_lte(thin.size(), MAX_THIN_RUSHES,
			"the back line was not set when he got there: %s" % str(thin))
	assert_lte(open_share, MAX_OPEN_SHARE, "an odd man stood behind the layer too long")
