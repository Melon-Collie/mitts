class_name AIPossessionValue
extends RefCounted

# What the puck at a spot is worth to the side attacking `goal`, in the shot
# field's unit: the better of the continuation — keeping it there
# (base_at, docs/possession-floor-plan.md §2.2) — and the first shot that side
# gets to from it, against the defence as it stands:
#
#   in the zone   the shot from here, one straight drive in, and the best zone
#                 entry, as outside it
#   outside it    the best zone entry
#
# Every read is made from a puck he has to keep at the spot first, so each is
# taken at the odds he does (base_at's keep): a shot off it, a drive, an entry.
# A drive is then the odds of keeping the puck on it × the best shot it passes on
# the way in.
# An entry is the better of its shot and the drive in from it, × the skate there —
# the odds he keeps the puck on it (_skate_keep) — × the race to it: the side's
# man from the spot against the defence's first arrival (AIActionScoring
# .arrival_race, its band widened by the arrival clock's error). A read that
# does not come off leaves him the continuation where he stands (_taken); one
# that does is worth the continuation where it ends plus a premium that decays
# with the time it takes (_toward), so standing still never pays. An entry's
# worth against fill()'s defence is priced once per fill, and only when a read
# could use it: its worth on empty ice, which a defence only lowers, bounds it
# until then. With a body pushed it is priced again with him on the ice, when
# that bound still lets it win.
#
# Every shot is against a keeper who tracked the play: set and square
# (AIShotValue.set_keeper). Not modelled: passes — one man carries — and where
# the defence will be by the time he gets anywhere, beyond dead reckoning
# (read_from_puck: for the side with the puck, a man backing off ahead of it stops).

# Where a side enters: a stride past the line, in the middle and in each wall lane.
const ENTRY_LEAD_M: float = 3.0
const ENTRY_WALL_INSET_M: float = 2.0
# A drive in: straight at the net, stopping DRIVE_MIN_NET_DIST_M out, the odds
# he keeps the puck priced over its first DRIVE_MAX_M. Also how far a skate to
# an entry is priced as a carry: the read does not follow the defence's pursuit
# further.
const DRIVE_MAX_M: float = 12.0
const DRIVE_MIN_NET_DIST_M: float = 3.0
# How far out a drive's shots on the way in are read from: the range the carrier
# plans his own release in.
const DRIVE_SHOT_RANGE_M: float = 8.0
# Goalie halves memoized per fill (_goalie_half): a defence read prices the same
# few spots against every candidate body. Round-robin past this many.
const GOALIE_MEMO_CAP: int = 32
# Entry worths shared across reads (_SharedEntries): every bot on a side prices
# the same entries against the same defence in one AI batch. Round-robin past
# this many defences.
const SHARED_ENTRY_SLOTS: int = 4
# Defences carried on to a time, memoized per defence (_defence_at): one read
# carries the same defence to the same time for its continuation, its drive and
# its entries. Round-robin past this many times; a read holds at most one while
# making four more.
const PROJECTION_MEMO: int = 8
# The least at() returns for a side not a man up (fill): losing the puck where
# the other side's continuation is at its most. A turnover hands the other side
# its possession,
# so this is the most a turnover can ever pay the side that loses the puck: the
# bound the searches' exact prunes add to a total's gains.
const LEAST_VALUE: float = -AIPossessionFloor.MOST_CONTINUATION


# One defence's entry worths, keyed on the exact ice they were priced against.
# The goalie's tier is part of that ice. `generation` moves when the slot is handed to another defence, so a read that
# holds it can tell. Reads run on the AI worker alone (as AIShotOdds' do).
class _SharedEntries:
	var goal: Vector3 = Vector3.INF
	var defenders: Array[Vector3] = []
	var vels: Array[Vector3] = []
	var caps: Array = []
	var worth: Array[float] = []
	var tier: int = -1
	var generation: int = 0

	func matches(g: Vector3, d: Array[Vector3], v: Array[Vector3], c: Array) -> bool:
		return goal == g and tier == AIShotOdds.tier() and defenders == d and vels == v and caps == c

	func claim(g: Vector3, d: Array[Vector3], v: Array[Vector3], c: Array,
			entries: int) -> void:
		goal = g
		tier = AIShotOdds.tier()
		defenders.assign(d)
		vels.assign(v)
		caps.assign(c)
		worth.resize(entries)
		worth.fill(-1.0)
		generation += 1


static var _shared: Array[_SharedEntries] = []
static var _shared_next: int = 0

var _goal: Vector3 = Vector3.ZERO
# The goal the other side attacks: its continuation is read for it (a puck lost).
var _opp_goal: Vector3 = Vector3.ZERO
var _defenders: Array[Vector3] = []
var _defender_vels: Array[Vector3] = []
var _defender_caps: Array = []
# The side's own puck, up the ice (read_from_puck); NAN: not this side's read.
var _puck_z: float = NAN
# The side has more skaters on the ice (fill).
var _man_up: bool = false
var _entry_spots: Array[Vector3] = []
var _entry_worth: Array[float] = []   # < 0 until priced (_worth)
# The most each entry's continuation can read (base_ceiling), its bound until
# the read is made.
var _entry_base_max: Array[float] = []
var _shot_defence: Array[Vector3] = []
# Moves whenever the defence does (fill, push_defender, pop_defender, and
# _price_open's empty ice): the key of every memo of it.
var _defence_gen: int = 0
# _defence_at's memo: the defence carried on to `_proj_t[i]`, read at
# `_proj_gen[i]`.
var _proj: Array = []
var _proj_t: Array[float] = []
var _proj_gen: Array[int] = []
var _proj_next: int = 0
# Each entry's first opposing arrival (AIActionScoring.first_arrival), read at
# `_entry_opp_gen[i]`: the defence's half of every race to it.
var _entry_opp_t: Array[float] = []
var _entry_opp_gen: Array[int] = []
# The last base_at's keep odds.
var _base_keep: float = 1.0
# The last _drive: where it ends, when and how fast he gets there, the odds he
# keeps the puck that far, and the shot there (0 kept: no drive).
var _drive_end: Vector3 = Vector3.ZERO
var _drive_end_s: float = 0.0
var _drive_end_vel: Vector3 = Vector3.ZERO
var _drive_keep: float = 0.0
var _drive_shot: float = 0.0
# The entries' worth on empty ice at _open_goal: _worth's bound.
var _open_goal: Vector3 = Vector3.INF
var _open_tier: int = -1
var _open_worth: Array[float] = []
var _no_one: Array[Vector3] = []
var _no_caps: Array = []
# Bodies push_defender added since fill(), and _worth's scratch for setting them
# aside.
var _pushed: int = 0
var _stash_pos: Array[Vector3] = []
var _stash_vel: Array[Vector3] = []
var _stash_caps: Array = []
# _goalie_half's memo: a shot's quality from `_memo_from` (`_memo_to` INF), or a
# feed's odds from `_memo_from` to `_memo_to`, against the keeper at
# `_memo_keeper`.
var _memo_from: Array[Vector3] = []
var _memo_to: Array[Vector3] = []
var _memo_keeper: Array[Vector3] = []
var _memo_value: Array[float] = []
var _memo_next: int = 0
# The shared slot this fill's entries live in, and its generation when taken.
var _slot: _SharedEntries = null
var _slot_generation: int = -1


# Reads the ice for the side attacking `goal` against `defenders` (velocities and
# caps index-matched) and prices its entries, unless `in_zone_only`: then only
# spots in the zone may be read. The arrays are read, not copied: refill them in
# place and call fill() again when the ice changes. push_defender appends to
# them, so a read that is pushed onto needs its three arrays distinct.
# `man_up`: the side has more skaters on the ice, and a puck it loses costs it
# AIPossessionFloor.man_up_loss more.
func fill(goal: Vector3, defenders: Array[Vector3], defender_vels: Array[Vector3],
		defender_caps: Array, in_zone_only: bool = false, man_up: bool = false) -> void:
	_goal = goal
	_opp_goal = Vector3(-goal.x, goal.y, -goal.z)
	_defenders = defenders
	_defender_vels = defender_vels
	_defender_caps = defender_caps
	_puck_z = NAN
	_pushed = 0
	_defence_gen += 1
	_memo_from.clear()
	_memo_to.clear()
	_memo_keeper.clear()
	_memo_value.clear()
	_memo_next = 0
	_entry_spots.clear()
	_entry_worth.clear()
	_entry_base_max.clear()
	_entry_opp_t.clear()
	_entry_opp_gen.clear()
	_slot = null
	_man_up = man_up
	if in_zone_only:
		return
	var z: float = signf(goal.z) * (GameRules.BLUE_LINE_Z + ENTRY_LEAD_M)
	var wide_x: float = GameRules.RINK_HALF_WIDTH - ENTRY_WALL_INSET_M
	for x: float in [-wide_x, 0.0, wide_x]:
		var spot := Vector3(x, 0.0, z)
		_entry_spots.append(spot)
		_entry_worth.append(-1.0)
		_entry_base_max.append(base_ceiling(spot))
		_entry_opp_t.append(INF)
		_entry_opp_gen.append(-1)
	if goal != _open_goal or _open_tier != AIShotOdds.tier():
		_price_open()


# The read is the side's own, its puck at `puck_z` up the ice: a defender in
# front of the puck backing off toward his net is carried on no further than
# his stop takes (AICarrierField.project_opponents, the same man). Carried on at
# his retreat, every later read shows ice he has left and waiting for it pays.
# Until the next fill().
func read_from_puck(puck_z: float) -> void:
	_puck_z = puck_z
	_defence_gen += 1


# The puck at `pos` for the side fill() priced, its man there `start_s` from now
# and moving at `vel` (his skate to an entry or down the drive starts from it).
func at(pos: Vector3, start_s: float = 0.0, vel: Vector3 = Vector3.ZERO) -> float:
	var base: float = base_at(pos, start_s, vel)
	var keep: float = _base_keep
	var best: float = base
	if AIActionScoring.in_offensive_zone(pos, _goal):
		best = maxf(best, _taken(base, keep, _toward(base, _shot(pos), start_s)))
		_drive(pos, start_s, vel)
		var odds: float = keep * _drive_keep
		if odds > 0.0 and _taken(base, odds,
				_toward(base_ceiling(_drive_end), _drive_shot, _drive_end_s)) > best:
			best = maxf(best, _taken(base, odds, _toward(
					base_at(_drive_end, _drive_end_s, _drive_end_vel), _drive_shot, _drive_end_s)))
	return entry_at(pos, start_s, vel, best, base, keep)


# The best zone entry for the man at `pos` (as at() reads him), or `known` when
# none is worth more: a value already known prunes the entries it beats. `base`
# and `keep` are his continuation there and the odds he keeps the puck there
# (base_at; NAN: read them here). An entry's own continuation is only bounded
# (_entry_base_max) until it could win.
func entry_at(pos: Vector3, start_s: float, vel: Vector3, known: float,
		base: float = NAN, keep: float = NAN) -> float:
	var best: float = known
	for i: int in _entry_spots.size():
		var skate_s: float = AIArrival.time_to_arrive(pos, _entry_spots[i], vel)
		var t: float = start_s + skate_s
		var base_max: float = _entry_base_max[i]
		if _toward(base_max, _open_worth[i], t) <= best:
			continue
		var worth: float = _worth(i)
		var timed: float = _toward(base_max, worth, t)
		if timed <= best:
			continue
		if is_nan(base) or is_nan(keep):
			base = base_at(pos, start_s, vel)
			keep = _base_keep
		var race: float = keep * _entry_race(i, t)
		if _taken(base, race, timed) <= best:
			continue
		var kept: float = race * _skate_keep(pos, _entry_spots[i], vel, _defence_at(start_s))
		if _taken(base, kept, timed) <= best:
			continue
		if _pushed > 0:
			worth = _price_entry(_entry_spots[i])
		best = maxf(best, _taken(base, kept, _toward(base_at(_entry_spots[i], t,
				_arrive_vel(pos, _entry_spots[i], skate_s)), worth, t)))
	return best


# ── The continuation (docs/possession-floor-plan.md §2.2) ────────────────────

# Keeping the puck at `pos`, the man there `start_s` from now moving at `vel`:
#
#   keep · C(pos) − (1 − keep) · C_opp(pos)
#
# C the side's continuation (AIPossessionFloor), C_opp the other side's for a
# puck lost where he holds it, keep his evadability there (AIEvadeRead
# .evade_safety, the league carry-handle) against the defence carried on to then.
func base_at(pos: Vector3, start_s: float = 0.0, vel: Vector3 = Vector3.ZERO) -> float:
	var c: float = AIPossessionFloor.continuation(pos, _goal)
	var c_opp: float = AIPossessionFloor.continuation(pos, _opp_goal)
	if _man_up:
		c_opp += AIPossessionFloor.man_up_loss(pos, _goal)
	var keep: float = AIEvadeRead.evade_safety(pos, vel, _defence_at(start_s), _defender_vels,
			AIBotMechanics.EVADE_CARRY_HANDLE_M, _defender_caps)
	_base_keep = keep
	return keep * c - (1.0 - keep) * c_opp


# The most base_at can read at `pos`, whatever the defence: kept, or lost.
func base_ceiling(pos: Vector3) -> float:
	return maxf(AIPossessionFloor.continuation(pos, _goal),
			-AIPossessionFloor.continuation(pos, _opp_goal))


# A play that comes off with odds `odds` and is worth `read` when it does, made
# from where the continuation is `base`: when it does not come off he is left
# with the puck as the continuation prices it (its own keep odds price losing
# it). Never above the larger of the two, which is what the prunes bound it by.
static func _taken(base: float, odds: float, read: float) -> float:
	return base + odds * (read - base) if read > base else base


# A read worth `read` `t` from now of a spot whose continuation is `base`: the
# premium over the continuation goes stale with the read (delay_discount); the
# continuation does not. Non-decreasing in `base`.
static func _toward(base: float, read: float, t: float) -> float:
	return base + maxf(0.0, read - base) * AIActionScoring.delay_discount(t)


# A skate from `from` to `to` in `skate_s`, as it arrives: straight there at the
# pace that takes, never past the reference skater's top speed.
static func _arrive_vel(from: Vector3, to: Vector3, skate_s: float) -> Vector3:
	var leg := Vector3(to.x - from.x, 0.0, to.z - from.z)
	var d: float = leg.length()
	if d < 0.001 or skate_s <= 0.0:
		return Vector3.ZERO
	return leg * (minf(d / skate_s, AIArrival.SKATER_REF_SPEED_M_S) / d)


# The odds the man at `from`, moving at `vel`, keeps the puck on his skate toward
# `entry` against `defence`: priced over the drive's own horizon (DRIVE_MAX_M),
# the rest of the way left to the race for the entry.
func _skate_keep(from: Vector3, entry: Vector3, vel: Vector3,
		defence: Array[Vector3]) -> float:
	var leg: Vector3 = entry - from
	var d: float = leg.length()
	if d > DRIVE_MAX_M:
		leg *= DRIVE_MAX_M / d
	var t: float = AIArrival.time_to_arrive(from, from + leg, vel)
	return AICarrySpace.carry_safety(from, from + leg, t, defence, _defender_vels,
			_defender_caps, true)


# The defence carried on to `t` from now (AITrajectory.predict_at), fill()'s as
# it stands unless `t` > 0. The array is the memo's: read it before the next
# PROJECTION_MEMO projections, and never write it.
func _defence_at(t: float) -> Array[Vector3]:
	if not t > 0.0:
		return _defenders
	for i: int in _proj_t.size():
		if _proj_t[i] == t and _proj_gen[i] == _defence_gen:
			return _proj[i]
	var slot: int = _proj_next
	if _proj.size() < PROJECTION_MEMO:
		slot = _proj.size()
		var fresh: Array[Vector3] = []
		_proj.append(fresh)
		_proj_t.append(t)
		_proj_gen.append(_defence_gen)
	else:
		_proj_next = (_proj_next + 1) % PROJECTION_MEMO
	var out: Array[Vector3] = _proj[slot]
	out.clear()
	var toward_net: float = signf(_goal.z)
	for k: int in _defenders.size():
		var at_k: Vector3 = _defenders[k]
		var vel: Vector3 = _defender_vels[k]
		if not is_nan(_puck_z) and vel.z * toward_net > 0.0 and (at_k.z - _puck_z) * toward_net > 0.0:
			out.append(AITrajectory.predict_stopping(at_k, vel, t, AIArrival.REVERSAL_BRAKE_DECEL_M_S2))
		else:
			out.append(AITrajectory.predict_at(at_k, vel, t))
	_proj_t[slot] = t
	_proj_gen[slot] = _defence_gen
	return out


# The race to entry `i` for our man there at `t`, against the defence as it
# stands (AIActionScoring.arrival_race, its band widened by the clock's error).
func _entry_race(i: int, t: float) -> float:
	if _defenders.is_empty():
		return 1.0
	if _entry_opp_gen[i] != _defence_gen:
		_entry_opp_t[i] = AIActionScoring.first_arrival(_entry_spots[i], _defenders,
				_defender_vels)
		_entry_opp_gen[i] = _defence_gen
	return AIActionScoring.race_against(_entry_opp_t[i], t, true)


# Entry `i`'s worth against fill()'s defence, priced on first use with any body
# pushed since set aside.
func _worth(i: int) -> float:
	if _entry_worth[i] >= 0.0:
		return _entry_worth[i]
	var n: int = _pushed
	for _k: int in n:
		_stash_pos.push_back(_defenders.back())
		_stash_vel.push_back(_defender_vels.back())
		_stash_caps.push_back(_defender_caps.back() \
				if _defender_caps.size() == _defenders.size() else null)
		pop_defender()
	_entry_worth[i] = _shared_worth(i)
	for _k: int in n:
		push_defender(_stash_pos.pop_back(), _stash_vel.pop_back(), _stash_caps.pop_back())
	return _entry_worth[i]


# Entry `i` against fill()'s defence (no pushed bodies), from the shared slot
# when another read already priced it.
func _shared_worth(i: int) -> float:
	if _slot == null or _slot.generation != _slot_generation:
		_slot = _find_slot()
		_slot_generation = _slot.generation
	if _slot.worth[i] < 0.0:
		_slot.worth[i] = _price_entry(_entry_spots[i])
	return _slot.worth[i]


func _find_slot() -> _SharedEntries:
	for slot: _SharedEntries in _shared:
		if slot.matches(_goal, _defenders, _defender_vels, _defender_caps):
			return slot
	var slot: _SharedEntries
	if _shared.size() < SHARED_ENTRY_SLOTS:
		slot = _SharedEntries.new()
		_shared.append(slot)
	else:
		slot = _shared[_shared_next]
		_shared_next = (_shared_next + 1) % SHARED_ENTRY_SLOTS
	slot.claim(_goal, _defenders, _defender_vels, _defender_caps, _entry_spots.size())
	return slot


func _price_open() -> void:
	_open_goal = _goal
	_open_tier = AIShotOdds.tier()
	var defenders: Array[Vector3] = _defenders
	var vels: Array[Vector3] = _defender_vels
	var caps: Array = _defender_caps
	_defenders = _no_one
	_defender_vels = _no_one
	_defender_caps = _no_caps
	_defence_gen += 1
	_open_worth.clear()
	for spot: Vector3 in _entry_spots:
		_open_worth.append(_price_entry(spot))
	_defenders = defenders
	_defender_vels = vels
	_defender_caps = caps
	_defence_gen += 1


func _price_entry(spot: Vector3) -> float:
	return maxf(_shot(spot), _drive(spot, 0.0))


func _shot(pos: Vector3) -> float:
	return AIActionScoring.score_shoot_value(pos, _goal, Vector3.INF, _defenders, 0.0,
			AIShotOdds.Stance.UPRIGHT, AIBotMechanics.WRISTER_SHOT_SPEED_M_S, _defender_caps,
			_goalie_half(pos, Vector3.INF, Vector3.INF, 0.0))


# The defence-free half of a shot from `from` (`to` INF: AIActionScoring
# .shot_quality) or of a one-timer off a feed from `from` to `to` at `speed`
# (AIShotValue.feed), against the keeper at `keeper`, who has tracked the man
# with the puck (History.CARRIED).
func _goalie_half(from: Vector3, to: Vector3, keeper: Vector3, speed: float) -> float:
	for i: int in _memo_value.size():
		if _memo_from[i] == from and _memo_to[i] == to and _memo_keeper[i] == keeper:
			return _memo_value[i]
	var v: float = AIActionScoring.shot_quality(from, _goal, keeper, 0.0,
			AIShotOdds.Stance.UPRIGHT, AIShotOdds.History.CARRIED) if not to.is_finite() \
			else AIShotValue.feed(from, to, speed, _goal, keeper, true)
	if _memo_value.size() < GOALIE_MEMO_CAP:
		_memo_from.append(from)
		_memo_to.append(to)
		_memo_keeper.append(keeper)
		_memo_value.append(v)
	else:
		_memo_from[_memo_next] = from
		_memo_to[_memo_next] = to
		_memo_keeper[_memo_next] = keeper
		_memo_value[_memo_next] = v
		_memo_next = (_memo_next + 1) % GOALIE_MEMO_CAP
	return v


# One straight drive at the net from `from`, the man there `start_s` from now at
# `vel`:
# credited as far as the path stays clear and at the odds it is kept that far
# (AICarrySpace's reachable sets, a man he out-skates beaten — as the carrier's
# own drive-in is), against the defence carried on to when he sets off. Returns
# the shot where it ends × those odds × the delay discount of the skate, and
# leaves the pieces in _drive_* (_drive_keep 0: no drive).
func _drive(from: Vector3, start_s: float, vel: Vector3 = Vector3.ZERO) -> float:
	_drive_keep = 0.0
	var to_net := Vector3(_goal.x - from.x, 0.0, _goal.z - from.z)
	var d: float = to_net.length()
	if d <= DRIVE_MIN_NET_DIST_M + 0.1:
		return 0.0
	var reach: float = d - DRIVE_MIN_NET_DIST_M
	var target: Vector3 = from + to_net * (reach / d)
	if AINetObstacle.carry_path_blocked_by_net(from, target):
		return 0.0
	# The odds he keeps it are priced over the horizon; unstripped inside it, he
	# goes on to the net.
	var horizon: Vector3 = from + to_net * (minf(DRIVE_MAX_M, reach) / d)
	var defence: Array[Vector3] = _defence_at(start_s)
	var horizon_s: float = AIArrival.time_to_arrive(from, horizon, vel)
	var keep: float = AICarrySpace.carry_safety(from, horizon, horizon_s, defence, _defender_vels,
			_defender_caps, true)
	if keep <= 0.0:
		return 0.0
	var reached: Vector3 = target
	if keep < 1.0:
		var stripped: Vector3 = AICarrySpace.carry_strip_point(from, horizon, horizon_s, defence,
				_defender_vels, _defender_caps, true, true)
		if stripped != horizon:
			reached = stripped
	var t: float = AIArrival.time_to_arrive(from, reached, vel)
	_drive_keep = keep
	_drive_end = reached
	_drive_end_s = start_s + t
	_drive_shot = _shot(reached)
	var best: float = _drive_shot * AIActionScoring.delay_discount(_drive_end_s)
	# He lets it go where the drive's shot is best, not where it stops: read
	# where it crosses each row the shot field is measured at.
	var from_out: float = (_goal.z - from.z) * signf(_goal.z)
	var end_out: float = (_goal.z - reached.z) * signf(_goal.z)
	for row_out: float in AIShotOdds.rows_out():
		if row_out <= end_out:
			continue
		if row_out >= from_out or row_out > DRIVE_SHOT_RANGE_M:
			break
		var at_row: Vector3 = from.lerp(reached, (from_out - row_out) / (from_out - end_out))
		# The keeper's half bounds the shot (the defence only lowers it, and the
		# wait only decays it), so a row it cannot win on is read no further.
		# Off the field, not through the memo: a drive's rows are its own.
		var half: float = AIShotValue.set_keeper(at_row, _goal)
		if half <= best:
			continue
		var row_s: float = start_s + AIArrival.time_to_arrive(from, at_row, vel)
		var decay: float = AIActionScoring.delay_discount(row_s)
		if half * decay <= best:
			continue
		var shot: float = AIActionScoring.score_shoot_value(at_row, _goal, Vector3.INF, _defenders,
				0.0, AIShotOdds.Stance.UPRIGHT, AIBotMechanics.WRISTER_SHOT_SPEED_M_S,
				_defender_caps, half)
		var now: float = shot * decay
		if now > best:
			best = now
			_drive_end = at_row
			_drive_end_s = row_s
			_drive_shot = shot
	_drive_end_vel = _arrive_vel(from, _drive_end, _drive_end_s - start_s)
	return best * keep


# ── The defence's read of a man ──────────────────────────────────────────────
# Read off a fill() whose `defenders` are the defence and whose `goal` is the
# net it defends. The keeper is where he stands.

# What a man at `pos`, moving at `vel`, threatens with the puck on his stick:
# his shot where he stands, or what possession of his spot is worth; the man
# there `start_s` from now, against the defence carried on to then.
func threat_of_carrier(pos: Vector3, vel: Vector3, keeper: Vector3, start_s: float = 0.0) -> float:
	var shot: float = 0.0
	# Outside the zone with the keeper home a shot is dead by the hole geometry.
	if AIActionScoring.in_offensive_zone(pos, _goal) \
			or not AIGoalieModel.is_home(keeper, _goal):
		var defence: Array[Vector3] = _defenders
		if start_s > 0.0:
			_shot_defence.clear()
			for i: int in _defenders.size():
				_shot_defence.append(AITrajectory.predict_at(_defenders[i], _defender_vels[i], start_s))
			defence = _shot_defence
		shot = AIActionScoring.score_shoot_value(pos, _goal, keeper, defence, 0.0,
				AIShotOdds.Stance.UPRIGHT, AIBotMechanics.WRISTER_SHOT_SPEED_M_S,
				_defender_caps, _goalie_half(pos, Vector3.INF, keeper, 0.0)) \
				* AIActionScoring.delay_discount(start_s)
	return maxf(shot, at(pos, start_s, vel))


# What a feed from `from` to a man at `to`, moving at `to_vel`, threatens: his
# one-timer off it, or the lane × his possession of the spot once it gets there
# (feed_possession). `possession_bound` is an upper bound the caller holds on that
# possession, read against fewer defenders (more never raise it): when even the
# lane times it cannot beat the one-timer, the possession is not read, and the
# answer is the same.
func threat_of_feed(from: Vector3, to: Vector3, to_vel: Vector3,
		keeper: Vector3, possession_bound: float = INF) -> float:
	if AINetObstacle.pass_lane_blocked_by_net(from, to):
		return 0.0
	var speed: float = AIPuckLane.expected_pass_speed(from, to)
	var lane: float = AIPuckLane.lane_clear(from, to, _defenders, speed,
			AIActionScoring.EMPTY_VEC3, _defender_caps)
	var odds: float = _goalie_half(from, to, keeper, speed) if lane > 0.0 else 0.0
	var one_timer: float = AIActionScoring.score_pass_value(from, to, _goal, keeper,
			_defenders, speed, _defender_caps, true, lane, odds)
	if lane <= 0.0:
		return maxf(one_timer, 0.0)
	if lane * possession_bound <= one_timer:
		return one_timer
	return maxf(one_timer, lane * feed_possession(from, to, to_vel, speed))


# The possession threat_of_feed weighs: the man at `to` on the puck when a feed
# from `from` at `speed` (NAN: the pass the carrier would throw) gets there.
func feed_possession(from: Vector3, to: Vector3, to_vel: Vector3, speed: float = NAN) -> float:
	if is_nan(speed):
		speed = AIPuckLane.expected_pass_speed(from, to)
	return at(to, from.distance_to(to) / maxf(speed, 0.1), to_vel)


# A hypothetical defender added to the read's (the caller's) arrays for a read,
# and taken off again: a candidate spot priced with our body on it, the entries'
# worth included (entry_at).
# Caps ride along only when the read's caps were index-matched.
func push_defender(pos: Vector3, vel: Vector3, caps: AISkaterCaps) -> void:
	if _defender_caps.size() == _defenders.size():
		_defender_caps.push_back(caps)
	_defenders.push_back(pos)
	_defender_vels.push_back(vel)
	_pushed += 1
	_defence_gen += 1


func pop_defender() -> void:
	_pushed -= 1
	_defence_gen += 1
	_defenders.pop_back()
	_defender_vels.pop_back()
	if _defender_caps.size() > _defenders.size():
		_defender_caps.pop_back()
