class_name ArenaCrowdReactions
extends Node

# How the bowl reacts, and the clock it does it on: what each side's fans
# make of a moment (CrowdReactionRules, as the crowd's sound does), the fans at
# the glass, the turn to a fight, and the time the crowd shader sways by.
# ArenaStands owns one for its lifetime and hands it each rebuild's ArenaCrowd,
# which is only the sink these are written to.
#
# The crowd material is static (ArenaCrowd.shared_material), so a new bowl
# writes its idle state over whatever the last scene's left there.

# How long a reaction takes to come on, holds at full level (a smaller one
# holds less) and takes to settle back to the idle murmur sway.
const _EXCITE_RISE_TIME: float = 0.25
const _EXCITE_HOLD_TIME: float = 3.5
const _EXCITE_DECAY_TIME: float = 3.0
# [hold, settle] of the reactions shorter than a goal's.
const _BRIEFER: Dictionary[int, Vector2] = {
	CrowdReactionRules.Reaction.ROAR: Vector2(1.2, 2.0),
	CrowdReactionRules.Reaction.APPLAUSE: Vector2(2.4, 1.2),
	CrowdReactionRules.Reaction.BOO: Vector2(3.0, 1.2),
	CrowdReactionRules.Reaction.OOH: Vector2(0.9, 0.9),
}
# The longest a reaction is in the bowl, start to settled.
const EXCITE_SPAN_S: float = _EXCITE_RISE_TIME + _EXCITE_HOLD_TIME + _EXCITE_DECAY_TIME
const PREGAME_EXCITEMENT: float = 0.55
# The hardest hit's roar, against a goal's cheer.
const _ROAR_LEVEL: float = 0.6
const _SIDES: int = 2
# Through a fight's stoppage the bowl is on its feet the whole time, arms up,
# turned to the fight; it turns there quicker than it settles back after.
const _FIGHT_EXCITEMENT: float = 0.9
# A body into the boards brings the fans behind that glass up at once, holds
# them there, then lets them settle; the softest heard check still rouses them
# this much. The ones at the glass are startled back from it first.
const _BANG_RISE_TIME: float = 0.12
const _BANG_HOLD_TIME: float = 0.7
const _BANG_DECAY_TIME: float = 1.6
const _BANG_SOFT: float = 0.45
const _STARTLE_RISE_TIME: float = 0.05
const _STARTLE_DECAY_TIME: float = 0.4
const _LOOK_TURN_TIME: float = 0.6
const _CLOCK_WRAP_S: float = 3600.0

var _crowd: ArenaCrowd = null
# What each team's fans feel (ArenaCrowd.feeling), by team id.
var _feelings: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO]
var _feel_tweens: Array[Tween] = [null, null]
var _bang_tween: Tween = null
var _bang_at: Vector3 = Vector3.ZERO
var _bang: float = 0.0
var _startle: float = 0.0
# The look at a fight: how far the bowl has turned to it, and where it is.
var _look_weight: float = 0.0
var _look_tween: Tween = null
var _look_at: Vector3 = Vector3.ZERO
var _watching_fight: bool = false
# Where the fight the bowl is watching is, nearest a point: the game's, or a
# replay's own (set_fight_focus). Vector3.INF with no one fighting.
var _fight_focus: Callable = Callable()
# The rate the crowd's own time runs at against the frame's: its sway, its
# reactions and its flashbulbs, and the ribbon through clock_rate(). 1 live; a
# replay viewer writes its playback speed, and 0 while paused.
var _clock_rate: float = 1.0
var _crowd_clock: float = 0.0
# Whether a replay is on screen, and whether its frame has reached the goal.
var _replaying: bool = false
var _replay_after_goal: bool = false
# The score (home, away) going into the replayed goal, which says whose it was.
var _replay_score: Vector2i = Vector2i.ZERO
var _home_margin: int = 0
# -1 until GameManager announces one.
var _phase: int = -1
var _pk_clear := PkClearWatch.new()


func _ready() -> void:
	ArenaCrowd.shared_material().set_shader_parameter("engine_time", 0.0)
	_write_all()


# The crowd a rebuild just made: the sink from here on, written as things stand.
func set_crowd(crowd: ArenaCrowd) -> void:
	_crowd = crowd
	_write_all()


func _write_all() -> void:
	if _crowd == null:
		return
	_crowd.set_clock_rate(_clock_rate)
	for team_id: int in _SIDES:
		_set_feeling(_feelings[team_id], team_id)
	_set_look_weight(_look_weight)
	_write_bang()


# Both sides' fans up together.
func excite(level: float) -> void:
	_react(CrowdReactionRules.Reaction.CHEER, CrowdReactionRules.Reaction.CHEER, level)


# The home team's fans and the visitors' each to their own reaction, held, then
# settled. A side already feeling something stronger keeps it, and through a
# fight nothing else takes the bowl's eye.
func _react(home: CrowdReactionRules.Reaction, visitors: CrowdReactionRules.Reaction,
		level: float) -> void:
	if _watching_fight:
		return
	_feel(CrowdReactionRules.HOME_TEAM, home, level)
	_feel(1 - CrowdReactionRules.HOME_TEAM, visitors, level)


func _feel(team_id: int, reaction: CrowdReactionRules.Reaction, level: float) -> void:
	if reaction == CrowdReactionRules.Reaction.ROAR:
		level *= _ROAR_LEVEL
	level = clampf(level, 0.0, 1.0)
	var target: Vector4 = ArenaCrowd.feeling(reaction, level)
	if target == Vector4.ZERO or _strength(_feelings[team_id]) > level:
		return
	var pace: Vector2 = _BRIEFER.get(reaction, Vector2(_EXCITE_HOLD_TIME, _EXCITE_DECAY_TIME))
	var tween: Tween = _new_feel_tween(team_id)
	var write: Callable = _set_feeling.bind(team_id)
	tween.tween_method(write, _feelings[team_id], target, _EXCITE_RISE_TIME)
	tween.tween_interval(pace.x * level)
	tween.tween_method(write, target, Vector4.ZERO, pace.y)


static func _strength(felt: Vector4) -> float:
	var by_kind: Vector4 = felt.abs()
	return by_kind[by_kind.max_axis_index()]


func _new_feel_tween(team_id: int) -> Tween:
	_stop_feeling(team_id)
	_feel_tweens[team_id] = _reaction_tween()
	return _feel_tweens[team_id]


func _stop_feeling(team_id: int) -> void:
	if _feel_tweens[team_id] != null and _feel_tweens[team_id].is_valid():
		_feel_tweens[team_id].kill()


func _process(delta: float) -> void:
	# Wrapped where the engine wraps its own shader time, for the same float
	# precision in the shader's sines.
	_crowd_clock = fposmod(_crowd_clock + delta * _clock_rate, _CLOCK_WRAP_S)
	if _crowd != null:
		_crowd.set_clock(_crowd_clock)
	_watch_for_a_pk_clear()
	if _watching_fight and _fight_focus.is_valid():
		var at: Vector3 = _fight_focus.call(_look_at)
		if at.is_finite():
			_look_at = at
			_set_look_weight(_look_weight)


# ── What the fans feel ───────────────────────────────────────────────────────

func _set_feeling(felt: Vector4, team_id: int) -> void:
	_feelings[team_id] = felt
	if _crowd != null:
		_crowd.set_feeling(team_id, felt)


func on_goal_scored(team: Variant, _scorer: String, _a1: String, _a2: String) -> void:
	goal((team as Team).team_id if team is Team else CrowdReactionRules.HOME_TEAM)


func goal(team_id: int) -> void:
	_react(CrowdReactionRules.goal(team_id), CrowdReactionRules.goal(1 - team_id), 1.0)


# The horn at the end of a period or the game, on `home_margin` goals.
func horn(game_over: bool, home_margin: int) -> void:
	_react(CrowdReactionRules.horn(game_over, home_margin),
			CrowdReactionRules.horn(game_over, -home_margin), 1.0)


func on_goalie_stopped_puck(position: Vector3, speed: float) -> void:
	var shooters: int = CrowdEnergyRules.threatening_team(position.z)
	_react(CrowdReactionRules.save(shooters, speed), CrowdReactionRules.save(1 - shooters, speed),
			CrowdReactionRules.save_intensity(speed))


func on_post_struck(_position: Vector3, speed: float) -> void:
	var reaction: CrowdReactionRules.Reaction = CrowdReactionRules.post(speed)
	_react(reaction, reaction, CrowdReactionRules.save_intensity(speed))


# A check, live or replayed, by `hitter_team` (-1 when nobody knows whose).
func check_landed(hitter_team: int, force: float) -> void:
	if hitter_team < 0:
		return
	var intensity: float = SkaterVFX.check_intensity(force)
	_react(CrowdReactionRules.hit(hitter_team, intensity),
			CrowdReactionRules.hit(1 - hitter_team, intensity), intensity)


func on_penalty_called(peer_id: int, _foul: int) -> void:
	var record: PlayerRecord = GameManager.get_players().get(peer_id)
	if record != null and record.team != null:
		penalty(record.team.team_id)


func penalty(team_id: int) -> void:
	_react(CrowdReactionRules.penalty(team_id), CrowdReactionRules.penalty(1 - team_id), 1.0)


func _watch_for_a_pk_clear() -> void:
	var puck: Puck = GameManager.get_puck()
	var ledger: PenaltyLedger = GameManager.get_penalty_ledger()
	if _phase != GamePhase.Phase.PLAYING or _replaying or ledger == null \
			or not is_instance_valid(puck):
		_pk_clear.reset()
		return
	var carrier: Skater = GameManager.get_puck_carrier()
	var short_handed: int = ledger.short_handed_team(GameManager.get_team_size())
	if _pk_clear.update(short_handed, puck.global_position.z,
			carrier.get_team_id() if carrier != null else -1):
		penalty_kill_cleared(short_handed)


func penalty_kill_cleared(team_id: int) -> void:
	_react(CrowdReactionRules.pk_clear(team_id), CrowdReactionRules.pk_clear(1 - team_id),
			CrowdReactionRules.PK_CLEAR_INTENSITY)


func on_score_changed(home: int, away: int) -> void:
	_home_margin = home - away


func on_phase_changed(new_phase: int) -> void:
	_phase = new_phase
	watch_fight(new_phase == GamePhase.Phase.FIGHT)
	if new_phase == GamePhase.Phase.END_OF_PERIOD or new_phase == GamePhase.Phase.GAME_OVER:
		horn(new_phase == GamePhase.Phase.GAME_OVER, _home_margin)


# The gloves are off: the bowl gets up, arms raised, and turns to the fight
# (followed in _process), held there until the stoppage ends, then settles.
func is_watching_fight() -> bool:
	return _watching_fight


func watch_fight(on: bool) -> void:
	if on == _watching_fight:
		return
	_watching_fight = on
	var target: Vector4 = ArenaCrowd.feeling(CrowdReactionRules.Reaction.CHEER, _FIGHT_EXCITEMENT) \
			if on else Vector4.ZERO
	for team_id: int in _SIDES:
		_new_feel_tween(team_id).tween_method(_set_feeling.bind(team_id), _feelings[team_id],
				target, _EXCITE_RISE_TIME if on else _EXCITE_DECAY_TIME)
	if _look_tween != null and _look_tween.is_valid():
		_look_tween.kill()
	_look_tween = _reaction_tween()
	_look_tween.tween_method(_set_look_weight, _look_weight, 1.0 if on else 0.0,
			_LOOK_TURN_TIME if on else _EXCITE_DECAY_TIME)


func _set_look_weight(w: float) -> void:
	_look_weight = w
	if _crowd != null:
		_crowd.set_look(_look_at, w)


# A replay plays the crowd as it was: idle through the play it re-runs, taking
# the goal as it did from the goal frame. The live goal's burst is still running
# when the replay takes over, so the first frame before the goal cuts it —
# under the stinger, which covers the screen when that frame is posed.
func on_replay_frame(game_state: Dictionary, _carrier_team: int) -> void:
	var after_goal: bool = PhaseRules.is_after_goal(
			int(game_state.get("phase", GamePhase.Phase.PLAYING)))
	var score := Vector2i(int(game_state.get("score0", 0)), int(game_state.get("score1", 0)))
	if _replaying and after_goal == _replay_after_goal:
		return
	_replaying = true
	_replay_after_goal = after_goal
	if after_goal:
		goal(CrowdReactionRules.scorer_between(_replay_score, score))
	else:
		_calm()
		_replay_score = score


func on_replay_stopped() -> void:
	_replaying = false


func _calm() -> void:
	for team_id: int in _SIDES:
		_stop_feeling(team_id)
		_set_feeling(Vector4.ZERO, team_id)


# ── The crowd's clock ────────────────────────────────────────────────────────

# A reaction's tween, running at the crowd's rate.
func _reaction_tween() -> Tween:
	var tween: Tween = create_tween()
	_pace(tween)
	return tween


func _pace(tween: Tween) -> void:
	if tween == null or not tween.is_valid():
		return
	if _clock_rate > 0.0:
		tween.set_speed_scale(_clock_rate)
		tween.play()
	else:
		tween.pause()


func clock_rate() -> float:
	return _clock_rate


# See _clock_rate. At 0 the bowl holds the frame it is on, mid-reaction or not.
func set_clock_rate(rate: float) -> void:
	rate = maxf(rate, 0.0)
	if rate == _clock_rate:
		return
	_clock_rate = rate
	for tween: Tween in [_feel_tweens[0], _feel_tweens[1], _bang_tween, _look_tween]:
		_pace(tween)
	if _crowd != null:
		_crowd.set_clock_rate(rate)


# Every reaction dropped at once, a watched fight with them, the bowl back at
# its murmur: a replay's seek lands on a moment none of them belong to.
func reset() -> void:
	_calm()
	_watching_fight = false
	if _look_tween != null and _look_tween.is_valid():
		_look_tween.kill()
	_set_look_weight(0.0)
	if _bang_tween != null and _bang_tween.is_valid():
		_bang_tween.kill()
	_bang = 0.0
	_startle = 0.0
	_write_bang()


# Plays the running reactions `seconds` on at once, whatever the clock's rate: a
# replay's seek lands part-way through one that began before it.
func advance(seconds: float) -> void:
	if seconds <= 0.0:
		return
	for team_id: int in _SIDES:
		_feel_tweens[team_id] = _stepped(_feel_tweens[team_id], seconds)
	_bang_tween = _stepped(_bang_tween, seconds)
	_look_tween = _stepped(_look_tween, seconds)


# `tween` played `seconds` of its own time on, or null once that finishes it: a
# tween a manual step finished still reads as valid, and cannot be stepped again.
func _stepped(tween: Tween, seconds: float) -> Tween:
	if tween == null or not tween.is_valid():
		return null
	_step_finished = false
	tween.finished.connect(_on_stepped_finished)
	tween.set_speed_scale(1.0)
	tween.custom_step(seconds)
	tween.finished.disconnect(_on_stepped_finished)
	if _step_finished:
		return null
	_pace(tween)
	return tween


var _step_finished: bool = false


func _on_stepped_finished() -> void:
	_step_finished = true


func set_fight_focus(focus: Callable) -> void:
	_fight_focus = focus


# A body into the boards: the fans behind that glass jump, and those at it are
# startled back and then pound on it. Only contact hard enough to be heard.
func boards_hit(contact: Vector3, force: float) -> void:
	if contact == BoardCheckRules.NONE or not SkaterVFX.check_sound_audible(force):
		return
	_bang_at = contact
	var peak: float = lerpf(_BANG_SOFT, 1.0, SkaterVFX.check_intensity(force))
	if _bang_tween != null and _bang_tween.is_valid():
		_bang_tween.kill()
	_bang_tween = _reaction_tween().set_parallel()
	_bang_tween.tween_method(_set_bang, 0.0, peak, _BANG_RISE_TIME)
	_bang_tween.tween_method(_set_bang, peak, 0.0, _BANG_DECAY_TIME) \
			.set_delay(_BANG_RISE_TIME + _BANG_HOLD_TIME)
	_bang_tween.tween_method(_set_startle, 0.0, peak, _STARTLE_RISE_TIME)
	_bang_tween.tween_method(_set_startle, peak, 0.0, _STARTLE_DECAY_TIME) \
			.set_delay(_STARTLE_RISE_TIME)


func _set_bang(amount: float) -> void:
	_bang = amount
	_write_bang()


func _set_startle(amount: float) -> void:
	_startle = amount
	_write_bang()


func _write_bang() -> void:
	if _crowd != null:
		_crowd.set_bang(_bang_at, _bang, _startle)
