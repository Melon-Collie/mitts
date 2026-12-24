extends GutTest

# CrowdAudioController: which reaction a moment draws from a home building,
# and a goal replay, which fades the live goal's reaction and so has to sound
# its own goal frame again, once.

const Reaction := CrowdReactionRules.Reaction
const HOME: int = CrowdReactionRules.HOME_TEAM
const AWAY: int = 1
const HARD_SHOT: float = GameRules.DEFAULT_SLAPPER_POWER_MAX_M_S
# Either net's mouth: the team shooting at it is CrowdEnergyRules' to say.
const A_NET := Vector3(0.0, 0.5, 26.0)


func _playing_cheers(crowd: CrowdAudioController) -> int:
	var n: int = 0
	for p: AudioStreamPlayer in crowd._voices:
		if p.playing:
			n += 1
	return n


func _replay_frame(crowd: CrowdAudioController, phase: int) -> void:
	crowd._on_goal_replay_frame({"phase": phase}, -1)


func _replaying_crowd() -> CrowdAudioController:
	var crowd := CrowdAudioController.new()
	add_child_autofree(crowd)
	crowd._on_goal_replay_started()
	return crowd


func test_the_play_before_the_goal_does_not_cheer() -> void:
	var crowd: CrowdAudioController = _replaying_crowd()
	_replay_frame(crowd, GamePhase.Phase.PLAYING)
	_replay_frame(crowd, GamePhase.Phase.PLAYING)
	assert_eq(_playing_cheers(crowd), 0)


func test_the_replayed_goal_cheers_once() -> void:
	var crowd: CrowdAudioController = _replaying_crowd()
	_replay_frame(crowd, GamePhase.Phase.PLAYING)
	_replay_frame(crowd, GamePhase.Phase.GOAL_CELEBRATION)
	assert_eq(_playing_cheers(crowd), 1)
	_replay_frame(crowd, GamePhase.Phase.GOAL_CELEBRATION)
	assert_eq(_playing_cheers(crowd), 1, "the post-goal tail is the same goal")


func _crowd() -> CrowdAudioController:
	var crowd := CrowdAudioController.new()
	add_child_autofree(crowd)
	return crowd


func _sounding(crowd: CrowdAudioController, reaction: CrowdReactionRules.Reaction) -> Array[AudioStreamPlayer]:
	var found: Array[AudioStreamPlayer] = []
	for p: AudioStreamPlayer in crowd._voices:
		if p.playing and (crowd._takes[reaction] as Array).has(p.stream):
			found.append(p)
	return found


func test_every_reaction_has_a_take_on_disk() -> void:
	var crowd: CrowdAudioController = _crowd()
	for reaction: int in Reaction.values():
		if reaction != Reaction.NONE:
			assert_gt((crowd._takes[reaction] as Array).size(), 0, Reaction.keys()[reaction])


func test_a_home_goal_is_cheered() -> void:
	var crowd: CrowdAudioController = _crowd()
	crowd.goal(HOME)
	assert_eq(_sounding(crowd, Reaction.CHEER).size(), 1)
	assert_eq(_sounding(crowd, Reaction.GROAN).size(), 0)
	assert_gt(crowd._mood, 0.0)


func test_a_reaction_comes_from_both_sides_of_the_building() -> void:
	var crowd: CrowdAudioController = _crowd()
	crowd.goal(HOME)
	var near: AudioStreamPlayer = _sounding(crowd, Reaction.CHEER)[0]
	var far: AudioStreamPlayer = crowd._far_voices[crowd._voices.find(near)]
	assert_true(far.playing)
	assert_ne(far.stream, near.stream, "another take, so the two sides are two crowds")
	assert_ne(far.bus, near.bus)
	for bus: StringName in [near.bus, far.bus]:
		var idx: int = AudioServer.get_bus_index(bus)
		assert_true(AudioServer.get_bus_effect(idx, 0) is AudioEffectPanner)
		assert_eq(AudioServer.get_bus_send(idx), SoundManager.CROWD_BUS)
	var room: int = AudioServer.get_bus_index(SoundManager.CROWD_BUS)
	assert_true(AudioServer.get_bus_effect(room, 0) is AudioEffectReverb)
	assert_eq(AudioServer.get_bus_send(room), &"Arena", "one slider is the building")


func test_an_away_goal_is_groaned_at_under_a_pocket_of_cheering() -> void:
	var crowd: CrowdAudioController = _crowd()
	crowd.goal(AWAY)
	assert_eq(_sounding(crowd, Reaction.GROAN).size(), 1)
	var pocket: Array[AudioStreamPlayer] = _sounding(crowd, Reaction.CHEER)
	assert_eq(pocket.size(), 1)
	assert_almost_eq(pocket[0].volume_db,
			CrowdReactionRules.AWAY_POCKET_DB - CrowdAudioController._PAIR_SUM_DB, 1e-4)
	assert_lt(crowd._mood, 0.0)


func test_a_scramble_draws_one_reaction() -> void:
	var crowd: CrowdAudioController = _crowd()
	var shooters: int = CrowdEnergyRules.threatening_team(A_NET.z)
	var expected: CrowdReactionRules.Reaction = CrowdReactionRules.save(shooters, HARD_SHOT)
	crowd._on_goalie_stopped_puck(A_NET, HARD_SHOT)
	crowd._on_goalie_stopped_puck(A_NET, HARD_SHOT)
	assert_eq(_sounding(crowd, expected).size(), 1)


func test_a_dribbler_into_the_pads_draws_nothing() -> void:
	var crowd: CrowdAudioController = _crowd()
	crowd._on_goalie_stopped_puck(A_NET, 2.0)
	assert_eq(_playing_cheers(crowd), 0)


func test_a_hit_by_nobody_known_draws_nothing() -> void:
	var crowd: CrowdAudioController = _crowd()
	crowd._on_body_check(-1, 100.0)
	assert_eq(_playing_cheers(crowd), 0)


func test_a_big_home_hit_is_roared_at() -> void:
	var crowd: CrowdAudioController = _crowd()
	crowd._on_body_check(HOME, 100.0)
	assert_eq(_sounding(crowd, Reaction.ROAR).size(), 1)


func test_the_bed_sits_higher_in_a_building_that_is_up() -> void:
	var crowd: CrowdAudioController = _crowd()
	var level: float = crowd._bed_db()
	crowd.goal(HOME)
	assert_gt(crowd._bed_db(), level)
	crowd.goal(AWAY)
	crowd.goal(AWAY)
	assert_lt(crowd._bed_db(), level)


func test_the_replayed_goal_sounds_as_the_goal_did() -> void:
	var crowd: CrowdAudioController = _crowd()
	crowd.goal(AWAY)
	crowd._on_goal_replay_started()
	crowd.stop_reactions()
	# A replay reaches its goal seconds after the live one, past the repeat gap.
	crowd._last_played_ms.clear()
	_replay_frame(crowd, GamePhase.Phase.GOAL_CELEBRATION)
	assert_eq(_sounding(crowd, Reaction.GROAN).size(), 1)
