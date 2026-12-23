extends GutTest

# ArenaOrgan off GameManager's signals: which riff answers which moment, and
# that he is off the keys when the puck is live.

const Cue := OrganCueRules.Cue

var _organ: ArenaOrgan = null


func before_each() -> void:
	_organ = ArenaOrgan.new()
	add_child_autofree(_organ)


func _sounding() -> AudioStream:
	for i: int in _organ._voices.size():
		if _organ._voices[i].playing and _organ._fades[i] == null:
			return _organ._voices[i].stream
	return null


func _is_take_of(stream: AudioStream, cue: OrganCueRules.Cue) -> bool:
	return stream != null and (_organ._streams[cue] as Array).has(stream)


func test_a_whistle_with_a_skate_in_gets_a_riff() -> void:
	GameManager.faceoff_skate_in_started.emit(3.0)
	GameManager.faceoff_prep_announced.emit()
	assert_true(_is_take_of(_sounding(), Cue.STOPPAGE))


func test_a_bare_countdown_gets_a_stab() -> void:
	GameManager.faceoff_prep_announced.emit()
	assert_true(_is_take_of(_sounding(), Cue.STAB))


func test_the_prep_announcement_does_not_play_over_its_own_skate_in() -> void:
	GameManager.faceoff_skate_in_started.emit(3.0)
	var riff: AudioStream = _sounding()
	GameManager.faceoff_prep_announced.emit()
	assert_eq(_sounding(), riff)
	GameManager.faceoff_prep_announced.emit()
	assert_true(_is_take_of(_sounding(), Cue.STAB), "the next prep is its own")


func test_a_visitors_goal_gets_no_song() -> void:
	var team := Team.new()
	team.team_id = 1
	team.color_slot = 4
	GameManager.goal_scored.emit(team, "", "", "")
	GameManager.faceoff_skate_in_started.emit(3.0)
	assert_true(_is_take_of(_sounding(), Cue.STOPPAGE))


func test_the_faceoff_after_a_home_goal_plays_the_home_teams_song() -> void:
	var team := Team.new()
	team.team_id = CrowdReactionRules.HOME_TEAM
	team.color_slot = 4
	GameManager.goal_scored.emit(team, "", "", "")
	assert_null(_sounding(), "the horn and the cheer have the goal itself")
	GameManager.faceoff_skate_in_started.emit(3.0)
	assert_eq(_sounding(), _organ._streams[Cue.GOAL][OrganCueRules.goal_take(4)])
	GameManager.faceoff_skate_in_started.emit(3.0)
	assert_true(_is_take_of(_sounding(), Cue.STOPPAGE), "one song a goal")


func test_a_penalty_whistle_is_answered_at_its_faceoff() -> void:
	GameManager.penalty_whistled.emit(false)
	GameManager.faceoff_skate_in_started.emit(3.0)
	assert_true(_is_take_of(_sounding(), Cue.PENALTY))


func test_overtime_stoppages_rally() -> void:
	GameManager.period_synced.emit(GameManager.get_num_periods() + 1)
	GameManager.faceoff_skate_in_started.emit(3.0)
	assert_true(_is_take_of(_sounding(), Cue.RALLY))


func test_the_intros_have_their_own_music() -> void:
	GameManager.pregame_intro_started.emit(8.0)
	GameManager.faceoff_prep_announced.emit()
	assert_true(_is_take_of(_sounding(), Cue.PREGAME))
	GameManager.period_intro_started.emit(2, 4.0)
	GameManager.faceoff_prep_announced.emit()
	assert_true(_is_take_of(_sounding(), Cue.PERIOD))


func test_an_empty_intermission_gets_a_tune() -> void:
	GameManager.intermission_idle_started.emit(17.0)
	assert_true(_is_take_of(_sounding(), Cue.INTERMISSION))


func test_he_is_off_the_keys_at_the_drop() -> void:
	GameManager.faceoff_skate_in_started.emit(3.0)
	GameManager.phase_changed.emit(GamePhase.Phase.FACEOFF)
	assert_false(_organ.is_playing())


func test_a_replay_takes_the_room() -> void:
	GameManager.intermission_idle_started.emit(17.0)
	GameManager.replay_started.emit()
	assert_false(_organ.is_playing())


func test_a_riff_over_a_fading_one_is_heard() -> void:
	GameManager.intermission_idle_started.emit(17.0)
	GameManager.period_intro_started.emit(2, 4.0)
	assert_true(_is_take_of(_sounding(), Cue.PERIOD))


func test_a_pause_holds_the_riff() -> void:
	GameManager.faceoff_skate_in_started.emit(3.0)
	var voice: AudioStreamPlayer = _organ._voices[0]
	assert_true(voice.playing)
	GameManager.match_pause_changed.emit(true)
	assert_true(voice.stream_paused)
	GameManager.match_pause_changed.emit(false)
	assert_false(voice.stream_paused)


func test_the_organ_has_its_own_bus() -> void:
	assert_ne(AudioServer.get_bus_index("Organ"), -1)
	for voice: AudioStreamPlayer in _organ._voices:
		assert_eq(voice.bus, &"Organ")
