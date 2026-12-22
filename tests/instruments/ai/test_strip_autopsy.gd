extends GutTest

# What a strip looks like. Plays the 5v5 possession starts, four jittered
# copies each, until our first shot, poke or picked-off pass, and prints one
# END line a run with a count of each at the end. A poke also prints the
# carrier and the man who took it (STRIP), and for a puck held longer than
# HELD_DETAIL_S the half second before it (DBG).
#
# MITTS_SEED picks the jitter; MITTS_FF_SHARD / MITTS_FF_SHARDS split the runs
# across processes. One seed's poke count moves by about six either way on the
# same code: compare several seeds before reading a difference.

const Ozone := preload("res://tests/instruments/ai/test_ozone_possession_5v5.gd")
const Duel := preload("res://tests/unit/ai/duel_harness.gd")
const SECS: float = 8.0
const NEAR_M: float = 3.0
const HELD_DETAIL_S: float = 0.6

var _oz: Node
var _ends: Dictionary = {}


func before_all() -> void:
	_oz = Ozone.new()
	add_child(_oz)
	_oz.before_all()


func after_all() -> void:
	_oz.after_all()
	_oz.queue_free()


func test_strip_autopsy() -> void:
	var shards: int = maxi(_oz._env_int("MITTS_FF_SHARDS", 1), 1)
	var shard: int = _oz._env_int("MITTS_FF_SHARD", 0)
	var g: int = -1
	for start: Array in _oz._starts():
		var vels: Array = [Vector3.ZERO] + start[3]
		for combo: int in 2 * vels.size() * 4:
			g += 1
			if g % shards != shard:
				continue
			var base: int = combo % (2 * vels.size())
			var m := Vector3(1.0 if base % 2 == 0 else -1.0, 1.0, 1.0)
			var vel: Vector3 = vels[(base >> 1) % vels.size()] * m
			var rng := RandomNumberGenerator.new()
			rng.seed = 7919 * g + 17 + 1000003 * _oz._env_int("MITTS_SEED", 0)
			var duel: Object = _oz._setup(start[0] * m, vel, start[1] * m, start[2] * m, false,
					rng)
			_watch(duel, g)
	gut.p("TOTAL|%s" % [_ends])
	assert_true(true)


func _watch(duel: Object, g: int) -> void:
	var near_s: float = 0.0
	var held_s: float = 0.0
	var hist: Array = []
	for i: int in int(SECS / Duel.DT):
		var c_before: int = duel.carrier_id
		var strips: int = duel.strips
		var snap: Dictionary = {}
		if c_before != -1 and duel.team_map[c_before] == 0:
			snap = _snap(duel, c_before)
			held_s += Duel.DT
			near_s = near_s + Duel.DT if snap.body_gap < NEAR_M else 0.0
			hist.append(snap)
		else:
			held_s = 0.0
			near_s = 0.0
			hist.clear()
		duel.step()
		if duel.releases.size() > 0 and Ozone._is_shot(duel.releases[-1]):
			_end(g, "shot", (i + 1) * Duel.DT)
			return
		if duel.strips > strips and not snap.is_empty():
			var ago: Dictionary = hist[maxi(hist.size() - 46, 0)]
			gut.p("STRIP|%d|t %.2f|held %.2f|near %.2f|at %.1f,%.1f|wall %.1f|spd %.1f was %.1f|intent %d|gain %.2f|safe %.2f|sh %.3f pa %.3f ca %.3f|gap %.2f was %.2f|opp spd %.1f|puck off %.2f ang %.0f was %.0f|blade gap %.2f was %.2f|move %.1f" % [
					g, (i + 1) * Duel.DT, held_s, near_s,
					snap.pos.x, Ozone._out(snap.pos), snap.wall, snap.speed, ago.speed,
					snap.intent, snap.gain, snap.safe, snap.shoot, snap.pass, snap.carry,
					snap.body_gap, ago.body_gap, snap.opp_speed, snap.off, snap.ang, ago.ang,
					snap.blade_gap, ago.blade_gap, snap.move])
			if held_s > HELD_DETAIL_S:
				for back: int in [60, 40, 20, 1]:
					var h: Dictionary = hist[maxi(hist.size() - back, 0)]
					gut.p("DBG|%d|-%d|gap %.2f gain %.2f ang %.0f off %.2f|%s" % [g, back, h.body_gap, h.gain, h.ang, h.off, h.dbg])
			_end(g, "poked", (i + 1) * Duel.DT)
			return
		if duel.carrier_id != -1 and duel.team_map[duel.carrier_id] == 1:
			_end(g, "picked", (i + 1) * Duel.DT)
			return


func _end(g: int, how: String, t: float) -> void:
	_ends[how] = int(_ends.get(how, 0)) + 1
	gut.p("END|%d|%s|%.2f" % [g, how, t])


func _snap(duel: Object, c: int) -> Dictionary:
	var me: Object = null
	for sk: Object in duel.skaters:
		if sk.peer_id == c:
			me = sk
	var opp: Object = null
	var best: float = INF
	for sk: Object in duel.skaters:
		if sk.team_id == 1 and sk.blade.distance_to(me.blade) < best:
			best = sk.blade.distance_to(me.blade)
			opp = sk
	var car: AIRoleCarrier = me.agent._carrier
	var off: Vector3 = me.blade - me.pos
	off.y = 0.0
	var to_opp: Vector3 = opp.pos - me.pos
	to_opp.y = 0.0
	return {"pos": me.pos, "speed": Vector2(me.vel.x, me.vel.z).length(),
			"wall": minf(GameRules.RINK_HALF_WIDTH - absf(me.pos.x),
					GameRules.RINK_HALF_LENGTH - absf(me.pos.z)),
			"intent": car.intended_action if car != null else -1,
			"gain": car.protect_gain if car != null else 0.0,
			"safe": car._phase_current_safety if car != null else 0.0,
			"shoot": car.debug_shoot_score if car != null else 0.0,
			"pass": car.debug_pass_score if car != null else 0.0,
			"carry": car.debug_carry_score if car != null else 0.0,
			"body_gap": to_opp.length(), "opp_speed": Vector2(opp.vel.x, opp.vel.z).length(),
			"off": off.length(), "ang": rad_to_deg(off.angle_to(to_opp)),
			"blade_gap": best,
			"move": Vector2(me.input.move_vector.x, me.input.move_vector.y).length(),
			"dbg": "st %d mode %d at %.1f,%.1f seam %.0f len %.2f smooth %.2f face %.0f mouse %.0f/%.2f" % [
					me.agent._state, me.agent._carry_cursor.mode, me.pos.x, Ozone._out(me.pos),
					rad_to_deg(car.protect_offset.angle_to(to_opp)) if car != null and car.protect_offset.length() > 0.01 else -1.0,
					car.protect_offset.length() if car != null else 0.0,
					me.agent._carry_cursor._protect_gain_smooth,
					rad_to_deg(Vector3(me.facing.x, 0, me.facing.y).angle_to(to_opp)),
					rad_to_deg((me.input.mouse_world_pos - me.pos).angle_to(to_opp)),
					(me.input.mouse_world_pos - me.pos).length()]}

