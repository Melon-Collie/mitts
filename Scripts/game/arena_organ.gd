class_name ArenaOrgan
extends Node

# The arena's organist: reads the match off GameManager's signals, asks
# OrganCueRules for the riff and plays it on the "Organ" bus (its own slider).
# Every peer runs its own and draws its own takes; nothing here is replicated.

# Against the horn and the cheer: he is heard under both.
var volume_db: float = -9.0

const _BUS: StringName = &"Organ"
# Two voices, so a riff coming in over one still fading has its own.
const _VOICES: int = 2
const _FADE_S: float = 0.35
const _SILENT_DB: float = -60.0
# The buzzer and the cheer have the final horn's first beat to themselves.
const _FINAL_DELAY_S: float = 1.5
const _BOX_EXIT_DELAY_S: float = 0.4

var _voices: Array[AudioStreamPlayer] = []
var _fades: Array[Tween] = []
var _next_voice: int = 0
var _streams: Dictionary[int, Array] = {}   # Cue -> Array[AudioStream]
var _last_take: Dictionary[int, int] = {}

var _phase: int = -1
var _period: int = 1
var _time_remaining: float = INF
var _score_margin: int = 0
var _after_goal: bool = false
var _goal_slot: int = 0
var _after_penalty: bool = false
# This faceoff prep already has its riff: the intro and skate-in signals land
# just ahead of the prep announcement they belong to.
var _prep_answered: bool = false


func _ready() -> void:
	for cue: int in OrganCueRules.TAKES:
		var takes: Array[AudioStream] = []
		for take: int in OrganCueRules.TAKES[cue]:
			var path: String = OrganCueRules.path(cue as OrganCueRules.Cue, take)
			takes.append(load(path) as AudioStream if ResourceLoader.exists(path) else null)
		_streams[cue] = takes
	for i: int in _VOICES:
		var voice := AudioStreamPlayer.new()
		voice.bus = _BUS
		add_child(voice)
		_voices.append(voice)
		_fades.append(null)
	GameManager.goal_scored.connect(_on_goal_scored)
	GameManager.score_changed.connect(func(a: int, b: int) -> void: _score_margin = a - b)
	GameManager.period_synced.connect(func(period: int) -> void: _period = period)
	GameManager.clock_updated.connect(func(left: float) -> void: _time_remaining = left)
	GameManager.penalty_whistled.connect(func(_shot_missed: bool) -> void: _after_penalty = true)
	GameManager.pregame_intro_started.connect(
			func(_s: float) -> void: _answer_prep(OrganCueRules.Cue.PREGAME))
	GameManager.period_intro_started.connect(
			func(_p: int, _s: float) -> void: _answer_prep(OrganCueRules.Cue.PERIOD))
	GameManager.faceoff_skate_in_started.connect(_on_skate_in_started)
	GameManager.faceoff_prep_announced.connect(_on_faceoff_prep_announced)
	GameManager.intermission_idle_started.connect(
			func(_s: float) -> void: play(OrganCueRules.Cue.INTERMISSION))
	GameManager.skater_left_box.connect(_on_skater_left_box)
	GameManager.phase_changed.connect(_on_phase_changed)
	GameManager.replay_started.connect(fade_out)
	GameManager.highlight_frame_changed.connect(
			func(_state: Dictionary, _team: int) -> void: fade_out())
	GameManager.match_pause_changed.connect(_on_pause_changed)
	GameManager.game_reset.connect(_on_game_reset)


func play(cue: OrganCueRules.Cue, take: int = -1) -> void:
	var takes: Array = _streams[cue]
	if take < 0:
		take = OrganCueRules.next_take(takes.size(), _last_take.get(cue, -1), randf())
		_last_take[cue] = take
	var stream: AudioStream = takes[take]
	if stream == null:
		return
	fade_out()
	var voice: AudioStreamPlayer = _voices[_next_voice]
	_kill_fade(_next_voice)
	_next_voice = (_next_voice + 1) % _VOICES
	voice.stream = stream
	voice.volume_db = volume_db
	voice.play()


func fade_out() -> void:
	for i: int in _VOICES:
		var voice: AudioStreamPlayer = _voices[i]
		if not voice.playing or _fades[i] != null:
			continue
		var fade: Tween = create_tween()
		fade.tween_property(voice, "volume_db", _SILENT_DB, _FADE_S)
		fade.tween_callback(_end_fade.bind(i))
		_fades[i] = fade


func is_playing() -> bool:
	for i: int in _VOICES:
		if _voices[i].playing and _fades[i] == null:
			return true
	return false


func _end_fade(index: int) -> void:
	_voices[index].stop()
	_fades[index] = null


func _kill_fade(index: int) -> void:
	if _fades[index] != null:
		_fades[index].kill()
		_fades[index] = null


# The organist is the home team's: a visitors' goal gets no song, and its
# faceoff is answered like any other stoppage.
func _on_goal_scored(scoring_team: Variant, _scorer: String, _a1: String, _a2: String) -> void:
	var team: Team = scoring_team as Team
	if team == null or not CrowdReactionRules.is_home(team.team_id):
		return
	_after_goal = true
	_goal_slot = team.color_slot


func _on_skate_in_started(delay: float) -> void:
	_answer_stoppage(delay + GameRules.FACEOFF_PREP_DURATION)


func _on_faceoff_prep_announced() -> void:
	if not _prep_answered:
		_answer_stoppage(GameRules.FACEOFF_PREP_DURATION)
	_prep_answered = false


func _answer_stoppage(window_s: float) -> void:
	var crunch: bool = OrganCueRules.is_crunch_time(
			_period, GameManager.get_num_periods(), _time_remaining, _score_margin)
	var cue: OrganCueRules.Cue = OrganCueRules.stoppage_cue(
			_after_goal, _after_penalty, crunch, _is_uneven_strength(), window_s)
	if cue == OrganCueRules.Cue.GOAL:
		_prep_answered = true
		play(cue, OrganCueRules.goal_take(_goal_slot))
	else:
		_answer_prep(cue)
	_after_goal = false
	_after_penalty = false


func _answer_prep(cue: OrganCueRules.Cue) -> void:
	_prep_answered = true
	play(cue)


# A man let out by a goal or the horn steps into a stoppage, which has its own
# riff; one whose time is served steps into the play. The stoppage that let him
# out is announced after his release, a link's reordering later on a client.
func _on_skater_left_box(team_id: int) -> void:
	if CrowdReactionRules.is_home(team_id):
		get_tree().create_timer(_BOX_EXIT_DELAY_S).timeout.connect(_on_box_exit_due)


func _on_box_exit_due() -> void:
	if PhaseRules.is_puck_live_phase(_phase as GamePhase.Phase):
		play(OrganCueRules.Cue.BOX_EXIT)


func _is_uneven_strength() -> bool:
	var ledger: PenaltyLedger = GameManager.get_penalty_ledger()
	if ledger == null:
		return false
	var size: int = GameManager.get_team_size()
	return ledger.strength(0, size) != ledger.strength(1, size)


func _on_phase_changed(new_phase: int) -> void:
	_phase = new_phase
	match new_phase:
		GamePhase.Phase.FIGHT:
			fade_out()
		GamePhase.Phase.GAME_OVER:
			get_tree().create_timer(_FINAL_DELAY_S).timeout.connect(_on_final_due)


func _on_final_due() -> void:
	if _phase == GamePhase.Phase.GAME_OVER:
		play(OrganCueRules.Cue.FINAL)


func _on_pause_changed(paused: bool) -> void:
	for voice: AudioStreamPlayer in _voices:
		voice.stream_paused = paused


func _on_game_reset() -> void:
	for i: int in _VOICES:
		_kill_fade(i)
		_voices[i].stop()
	_after_goal = false
	_after_penalty = false
	_prep_answered = false
	_phase = -1
	_time_remaining = INF
	_score_margin = 0
	_period = 1
