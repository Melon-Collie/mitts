extends GutTest

# The pass lane the carrier reads, held against the pass thrown anyway. Each
# 5v5 possession start (test_ozone_possession_5v5.gd's) is run to a feed tick
# with the carrier still on the puck; then, once per teammate, the puck is
# launched at him at the full-pace feed's speed, whatever the carrier's search
# made of it, and the duel played on until somebody has it. Prints a line a
# feed (the search's lane, its gate and EV for that receiver, the feed's
# length, who took it and when) and a table of completion by lane band.
#
# The carrier's own passes cannot answer this: he never throws one he reads
# closed.
#
# MITTS_FF_SHARD / MITTS_FF_SHARDS split the starts across processes.

const Ozone := preload("res://tests/instruments/ai/test_ozone_possession_5v5.gd")
const Duel := preload("res://tests/unit/ai/duel_harness.gd")
const FEED_AT_S: Array[float] = [0.25, 0.75]
const PLAY_ON_S: float = 2.5
const BANDS: Array[float] = [0.05, 0.25, 0.5, 0.75, 0.95, 1.01]

var _oz: Node


func before_all() -> void:
	_oz = Ozone.new()
	add_child(_oz)
	_oz.before_all()
	_oz._trace = true


func after_all() -> void:
	_oz.after_all()
	_oz.queue_free()


func test_forced_feed_lanes() -> void:
	var shards: int = maxi(_oz._env_int("MITTS_FF_SHARDS", 1), 1)
	var shard: int = _oz._env_int("MITTS_FF_SHARD", 0)
	var thrown: Array[int] = []
	var caught: Array[int] = []
	var ours: Array[int] = []
	for _b: float in BANDS:
		thrown.append(0)
		caught.append(0)
		ours.append(0)
	var g: int = -1
	for start: Array in _oz._starts():
		var vels: Array = [Vector3.ZERO] + start[3]
		for base: int in 2 * vels.size() * 2:
			g += 1
			if g % shards != shard:
				continue
			var m := Vector3(1.0 if base % 2 == 0 else -1.0, 1.0, 1.0)
			var vel: Vector3 = vels[(base >> 1) % vels.size()] * m
			var tight: bool = base >= 2 * vels.size()
			for at_s: float in FEED_AT_S:
				for k: int in range(1, 5):
					var duel: Object = _oz._setup(start[0] * m, vel, start[1] * m,
							start[2] * m, tight)
					var r: Dictionary = _feed(duel, at_s, Ozone.OURS[k])
					if r.is_empty():
						continue
					gut.p("FEED|%d|%.2f|%s|%.3f|%d|%.4f|%.1f|%s|%.2f|%.1f|%.1f" % [g, at_s,
							r.slot, r.lane, r.gate, r.ev, r.dist, r.end, r.t, r.from.x,
							Ozone._out(r.from)])
					for b: int in BANDS.size():
						if r.lane < BANDS[b]:
							thrown[b] += 1
							caught[b] += 1 if r.end == "his" else 0
							ours[b] += 1 if r.end in ["his", "mate"] else 0
							break
	var lo: float = 0.0
	for b: int in BANDS.size():
		gut.p("FFBAND|%.2f-%.2f|thrown %d|his %d|ours %d" % [lo, BANDS[b], thrown[b],
				caught[b], ours[b]])
		lo = BANDS[b]
	assert_true(true)


# Plays `duel` to `at_s` and throws the puck at `peer`: {} when the carrier no
# longer has it then or the search never read him.
func _feed(duel: Object, at_s: float, peer: int) -> Dictionary:
	var carrier: int = Ozone.OURS[0]
	for _i: int in int(at_s / Duel.DT):
		duel.step()
		if duel.carrier_id != carrier:
			return {}
	var agent: SkaterAgentStateMachine = null
	var mate: Object = null
	for sk: Object in duel.skaters:
		if sk.peer_id == carrier:
			agent = sk.agent
		if sk.peer_id == peer:
			mate = sk
	var trace: AICarrierPassTrace = agent._carrier._pass.trace
	var at: int = trace.peer.find(peer)
	if at < 0:
		return {}
	var from: Vector3 = duel.puck_pos
	var speed: float = AIPuckLane.expected_pass_speed(from, mate.pos)
	var lead: Vector3 = mate.pos + mate.vel * (from.distance_to(mate.pos) / speed)
	lead.y = 0.0
	var dir: Vector3 = lead - from
	dir.y = 0.0
	duel._release_grace[carrier] = duel.ticks + Duel.RELEASE_GRACE_TICKS
	duel.carrier_id = -1
	duel.loose_released_by = carrier
	duel.puck_vel = dir.normalized() * AIPuckLane.expected_pass_speed(from, lead)
	var brain: TeamBrain = duel.brains[0]
	var r: Dictionary = {"slot": AIRoleSlots.label(brain.slot_assignments.get(peer, 0)),
			"lane": trace.lane[at], "gate": trace.gate[at], "ev": trace.ev[at],
			"dist": from.distance_to(mate.pos), "from": from, "end": "loose",
			"t": PLAY_ON_S}
	for i: int in int(PLAY_ON_S / Duel.DT):
		duel.step()
		var c: int = duel.carrier_id
		if c == -1:
			continue
		r.t = (i + 1) * Duel.DT
		r.end = "his" if c == peer else ("mate" if c in Ozone.OURS else "theirs")
		break
	return r
