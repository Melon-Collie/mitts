class_name CrowdAudioController
extends Node

# The crowd's voice: a looping murmur that rides the danger on the ice and the
# building's mood, and the reactions CrowdReactionRules picks for a goal, a
# save, iron, a hit, a penalty and a horn. Everything plays through the crowd's
# buses into the "Arena" bus, the horn's and the buzzer's, so one slider is the
# building.

@export var ambient_stream_path: String = "res://Sounds/crowd_ambient.wav"
@export var ambient_volume_db: float = -26.2
@export var duck_volume_db: float = -14.2
@export var duck_recover_time: float = 4.0
# Stoppage "settle": a brief murmur swell above ambient when the whistle blows,
# easing back to baseline — so a whistle doesn't drop into dead air. Smaller and
# gentler than a goal cheer (no separate one-shot; just rides the ambient bed).
@export var settle_swell_db: float = 6.0
@export var settle_rise_time: float = 0.2
@export var settle_recover_time: float = 2.5

# ── Live energy ──────────────────────────────────────────────────────────────
# The bed tracks how good a chance the puck is sitting on rather than sitting
# flat between events (CrowdEnergyRules): a rush swells it, a cycle keeps it
# warm, a clear lets it settle. Peak swell sits above the whistle's, so the
# loudest thing in the building is still a live scoring chance.
var energy_swell_db: float = 8.0

var _energy: float = 0.0
var _pressure: float = 0.0
var _mood: float = 0.0
var _home_margin: int = 0
var _last_goal_team: int = CrowdReactionRules.HOME_TEAM
# -1 until GameManager announces one — no phase means no live play to read.
var _phase: int = -1
# While a goal replay plays, the bed rides the replayed puck: the puck node is
# posed by the replay, and the carrier comes from the recorded frame.
var _replaying: bool = false
var _replay_carrier_team: int = -1
var _replay_after_goal: bool = false
var _pk_clear := PkClearWatch.new()

# A goal's cheer, the travelling fans' under a groan, and a save and a hit in
# the scramble before it can all be sounding at once.
const _VOICE_POOL_SIZE: int = 5
# The far side of the building answers this much after the near one.
const _FAR_SIDE_LAG_S: float = 0.035
# Two halves that share no waveform sum to this much over either.
const _PAIR_SUM_DB: float = 3.0
# The goal's cheer and horn fade under the replay's incoming wipe: the replay
# re-runs the play before the goal, and the crowd sounds the way it did then.
const _REPLAY_FADE_S: float = 0.4
# A punch this hard (FightPunchRules.intensity) swells the crowd.
const _PUNCH_SWELL_MIN: float = 0.5

var _ambient_player: AudioStreamPlayer = null
# A reaction sounds from both sides of the building at once: a voice here and
# its pair in _far_voices, on the other side's bus with another take.
var _voices: Array[AudioStreamPlayer] = []
var _far_voices: Array[AudioStreamPlayer] = []
var _takes: Dictionary[int, Array] = {}   # Reaction -> Array[AudioStream]
var _last_take: Dictionary[int, int] = {}
var _last_played_ms: Dictionary[int, int] = {}
var _tween: Tween = null


func _ready() -> void:
	_ambient_player = AudioStreamPlayer.new()
	_ambient_player.bus = SoundManager.CROWD_BUS
	_ambient_player.volume_db = ambient_volume_db
	add_child(_ambient_player)

	if ResourceLoader.exists(ambient_stream_path):
		_ambient_player.stream = load(ambient_stream_path)
		_ambient_player.play()

	_load_takes()
	for i: int in _VOICE_POOL_SIZE:
		_voices.append(_new_voice(SoundManager.CROWD_LEFT_BUS))
		_far_voices.append(_new_voice(SoundManager.CROWD_RIGHT_BUS))

	var gm: Node = get_node_or_null("/root/GameManager")
	if gm != null:
		if gm.has_signal("goal_scored"):
			gm.goal_scored.connect(_on_goal_scored)
		if gm.has_signal("phase_changed"):
			gm.phase_changed.connect(_on_phase_changed)
		if gm.has_signal("replay_started"):
			gm.replay_started.connect(_on_goal_replay_started)
		if gm.has_signal("goal_replay_frame_changed"):
			gm.goal_replay_frame_changed.connect(_on_goal_replay_frame)
		if gm.has_signal("replay_stopped"):
			gm.replay_stopped.connect(_on_goal_replay_stopped)
		if gm.has_signal("score_changed"):
			gm.score_changed.connect(func(home: int, away: int) -> void: _home_margin = home - away)
		if gm.has_signal("goalie_stopped_puck"):
			gm.goalie_stopped_puck.connect(_on_goalie_stopped_puck)
		if gm.has_signal("post_struck"):
			gm.post_struck.connect(_on_post_struck)
		if gm.has_signal("body_check_by_team"):
			gm.body_check_by_team.connect(_on_body_check)
		if gm.has_signal("penalty_called"):
			gm.penalty_called.connect(_on_penalty_called)
		# The gloves dropping is the loudest the crowd gets short of a goal; a
		# punch that lands hard swells it again.
		if gm.has_signal("fight_called"):
			gm.connect("fight_called", func(_a: int, _b: int) -> void:
				_react(CrowdReactionRules.Reaction.CHEER, 1.0)
				_duck_ambient())
		if gm.has_signal("punch_landed"):
			gm.connect("punch_landed", func(_v: int, intensity: float) -> void:
				if intensity >= _PUNCH_SWELL_MIN:
					settle())
		# Whistle stoppages — a small crowd murmur so the dead-play beat has life.
		for sig: String in ["icing_called", "offside_called", "puck_out_of_play"]:
			if gm.has_signal(sig):
				gm.connect(sig, settle)


func _new_voice(bus: StringName) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = bus
	add_child(p)
	return p


func _load_takes() -> void:
	for reaction: int in CrowdReactionRules.Reaction.values():
		if reaction == CrowdReactionRules.Reaction.NONE:
			continue
		var takes: Array[AudioStream] = []
		for take: int in CrowdReactionRules.MAX_TAKES:
			var path: String = CrowdReactionRules.path(reaction as CrowdReactionRules.Reaction, take)
			if not ResourceLoader.exists(path):
				break
			takes.append(load(path) as AudioStream)
		_takes[reaction] = takes


func _on_goal_scored(scoring_team: Variant, _scorer: String, _a1: String, _a2: String) -> void:
	goal((scoring_team as Team).team_id if scoring_team is Team else CrowdReactionRules.HOME_TEAM)


# A goal by `team_id`. Public for the replay viewer, whose recorded goals never
# pass through GameManager.goal_scored.
func goal(team_id: int) -> void:
	_last_goal_team = team_id
	_mood = CrowdReactionRules.mood_after_goal(_mood, team_id)
	_sound_goal(team_id)


func _sound_goal(team_id: int) -> void:
	_react(CrowdReactionRules.goal(team_id), 1.0)
	if not CrowdReactionRules.is_home(team_id):
		_play(CrowdReactionRules.Reaction.CHEER, CrowdReactionRules.AWAY_POCKET_DB)
	_duck_ambient()


func _on_goalie_stopped_puck(position: Vector3, speed: float) -> void:
	var shooters: int = CrowdEnergyRules.threatening_team(position.z)
	_mood = CrowdReactionRules.mood_after_save(_mood, shooters, speed)
	_react(CrowdReactionRules.save(shooters, speed), CrowdReactionRules.save_intensity(speed))


func _on_post_struck(_position: Vector3, speed: float) -> void:
	_react(CrowdReactionRules.post(speed), CrowdReactionRules.save_intensity(speed))


func _on_body_check(hitter_team: int, force: float) -> void:
	if hitter_team < 0:
		return
	var intensity: float = SkaterVFX.check_intensity(force)
	_mood = CrowdReactionRules.mood_after_hit(_mood, hitter_team, intensity)
	_react(CrowdReactionRules.hit(hitter_team, intensity), intensity)


func _on_penalty_called(peer_id: int, _foul: int) -> void:
	var record: PlayerRecord = GameManager.get_players().get(peer_id)
	if record == null or record.team == null:
		return
	_mood = CrowdReactionRules.mood_after_penalty(_mood, record.team.team_id)
	_react(CrowdReactionRules.penalty(record.team.team_id), 1.0)


func _on_phase_changed(new_phase: int) -> void:
	_phase = new_phase
	if new_phase == GamePhase.Phase.END_OF_PERIOD or new_phase == GamePhase.Phase.GAME_OVER:
		_react(CrowdReactionRules.horn(new_phase == GamePhase.Phase.GAME_OVER, _home_margin), 1.0)
		_duck_ambient()


func _on_goal_replay_started() -> void:
	_replay_after_goal = false
	for p: AudioStreamPlayer in _voices + _far_voices:
		if p.playing:
			var fade: Tween = create_tween()
			fade.tween_property(p, "volume_db", -60.0, _REPLAY_FADE_S)
			fade.tween_callback(p.stop)
	SoundManager.fade_out_crowd(_REPLAY_FADE_S)
	# The goal duck would otherwise own the bed for its whole recovery.
	if _tween != null and _tween.is_valid():
		_tween.kill()


# The replay's goal frame sounds again as the goal did live: the start of the
# replay faded the live reaction out.
func _on_goal_replay_frame(game_state: Dictionary, carrier_team: int) -> void:
	_replaying = true
	_replay_carrier_team = carrier_team
	var after_goal: bool = PhaseRules.is_after_goal(
			int(game_state.get("phase", GamePhase.Phase.PLAYING)))
	if after_goal and not _replay_after_goal:
		_sound_goal(_last_goal_team)
	_replay_after_goal = after_goal


func _on_goal_replay_stopped() -> void:
	_replaying = false


# Cosmetic, and sharing no spatial relationship with anything drawn, so it runs
# at render rate rather than on the tick.
func _process(delta: float) -> void:
	_advance_energy(delta)


func _advance_energy(delta: float) -> void:
	if _ambient_player == null or _ambient_player.stream == null:
		return
	var live: bool = false
	var sustained: bool = false
	var chance: float = 0.0
	if _phase == GamePhase.Phase.PLAYING or _replaying:
		var puck: Puck = GameManager.get_puck()
		if is_instance_valid(puck):
			live = true
			var carrier_team: int = _replay_carrier_team
			if not _replaying:
				var carrier: Skater = GameManager.get_puck_carrier()
				carrier_team = carrier.get_team_id() if carrier != null else -1
			var pos: Vector3 = puck.global_position
			sustained = CrowdEnergyRules.is_sustaining_pressure(pos.z, carrier_team)
			chance = CrowdEnergyRules.chance(pos.x, pos.z, carrier_team) \
					* CrowdReactionRules.chance_weight(CrowdEnergyRules.threatening_team(pos.z))
			if not _replaying:
				_watch_for_a_pk_clear(pos.z, carrier_team)
	if not live or _replaying:
		_pk_clear.reset()
	_pressure = CrowdEnergyRules.advance_pressure(_pressure, sustained, delta)
	# A dead puck targets silence outright rather than the decaying pressure:
	# whatever the shift had built, the whistle ended it, and the settle swell
	# is what covers the beat after.
	var target: float = CrowdEnergyRules.target_energy(chance, _pressure) if live else 0.0
	_energy = CrowdEnergyRules.advance_energy(_energy, target, delta)
	_mood = CrowdReactionRules.advance_mood(_mood, delta)
	# A goal duck or a whistle swell owns the bed while it runs: those are the
	# crowd reacting to something that just happened, which outranks the ambient
	# read of a live play. Both tweens land back on the bed's level, and the
	# energy has decayed through the dead phase by then, so the handover is
	# silent.
	if _tween != null and _tween.is_valid():
		return
	_ambient_player.volume_db = _bed_db() + _energy * energy_swell_db


func _watch_for_a_pk_clear(puck_z: float, carrier_team: int) -> void:
	var ledger: PenaltyLedger = GameManager.get_penalty_ledger()
	if ledger == null:
		return
	var short_handed: int = ledger.short_handed_team(GameManager.get_team_size())
	if _pk_clear.update(short_handed, puck_z, carrier_team):
		_react(CrowdReactionRules.pk_clear(short_handed), CrowdReactionRules.PK_CLEAR_INTENSITY)


# The murmur's level with nothing happening: louder in a building that is up.
func _bed_db() -> float:
	return ambient_volume_db + CrowdReactionRules.mood_db(_mood)


func set_reactions_paused(paused: bool) -> void:
	for p: AudioStreamPlayer in _voices + _far_voices:
		p.stream_paused = paused


# Cuts every reaction and hands the bed back from its duck at once.
func stop_reactions() -> void:
	for p: AudioStreamPlayer in _voices + _far_voices:
		p.stop()
	if _tween != null and _tween.is_valid():
		_tween.kill()


# Sounds `reaction` at `intensity` (0..1), unless the same one has only just
# sounded.
func _react(reaction: CrowdReactionRules.Reaction, intensity: float) -> void:
	if reaction == CrowdReactionRules.Reaction.NONE:
		return
	var now_ms: int = Time.get_ticks_msec()
	if _last_played_ms.has(reaction) and not CrowdReactionRules.may_repeat(
			(now_ms - _last_played_ms[reaction]) / 1000.0):
		return
	_last_played_ms[reaction] = now_ms
	_play(reaction, CrowdReactionRules.level_db(reaction, intensity))


func _play(reaction: CrowdReactionRules.Reaction, volume_db: float) -> void:
	var takes: Array = _takes.get(reaction, [])
	if takes.is_empty():
		return
	var take: int = OrganCueRules.next_take(takes.size(), _last_take.get(reaction, -1), randf())
	_last_take[reaction] = take
	for i: int in _VOICE_POOL_SIZE:
		if _voices[i].playing or _far_voices[i].playing:
			continue
		# Another take on the far side where there is one; the same take there
		# is still its own crowd, late and at its own pitch.
		var far_take: int = OrganCueRules.next_take(takes.size(), take, randf())
		var near_first: bool = randf() < 0.5
		_sound(_voices[i], takes[take], volume_db, 0.0 if near_first else _FAR_SIDE_LAG_S)
		_sound(_far_voices[i], takes[far_take], volume_db, _FAR_SIDE_LAG_S if near_first else 0.0)
		return


# `skip_s` into the take stands for starting it that much sooner than its pair.
func _sound(voice: AudioStreamPlayer, take: AudioStream, volume_db: float, skip_s: float) -> void:
	voice.stream = take
	voice.volume_db = volume_db - _PAIR_SUM_DB
	voice.pitch_scale = randf_range(0.95, 1.05)
	voice.play(skip_s)


func _duck_ambient() -> void:
	if _ambient_player == null:
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_ambient_player, "volume_db", duck_volume_db, 0.15)
	_tween.tween_property(_ambient_player, "volume_db", _bed_db(), duck_recover_time)


# Brief crowd murmur swell on a whistle stoppage, easing back to baseline. Rides
# the ambient bed (no one-shot) so it reads as the crowd reacting to the stop
# rather than celebrating. Shares _tween with the duck — last trigger wins,
# which is fine since a stoppage and a goal cheer never overlap.
func settle() -> void:
	if _ambient_player == null:
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_ambient_player, "volume_db",
			_bed_db() + settle_swell_db, settle_rise_time)
	_tween.tween_property(_ambient_player, "volume_db",
			_bed_db(), settle_recover_time)
