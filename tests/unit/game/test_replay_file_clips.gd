extends GutTest

# ReplayFileClips — a goal cut out of a recorded match, in the shape the goal
# cinematic airs.

const _STEP: float = 0.1
const _SEQ_BYTES: int = 2
const _TIME_BYTES: int = 4

var _frames: Array[PackedByteArray] = []
var _timestamps: Array[float] = []


func before_each() -> void:
	_frames.clear()
	_timestamps.clear()


func _frame(phase: int, skaters: int = 0, goalies: int = 0) -> PackedByteArray:
	var b := PackedByteArray()
	var goalies_at: int = WorldStateCodec.WS_HEADER_SIZE \
			+ skaters * WorldStateCodec.SKATER_BLOCK_SIZE + WorldStateCodec.PUCK_BLOCK_SIZE
	b.resize(goalies_at + 1 + goalies * WorldStateCodec.GOALIE_BLOCK_SIZE
			+ WorldStateCodec.GAME_STATE_BLOCK_SIZE)
	b.encode_u8(_SEQ_BYTES + _TIME_BYTES, skaters)
	b.encode_u8(goalies_at, goalies)
	b.encode_u8(b.size() - WorldStateCodec.GAME_STATE_BLOCK_SIZE + 2, phase)
	return b


# Frames of one phase, a step apart, up to but not including `to`.
func _record(from: float, to: float, phase: GamePhase.Phase) -> void:
	for i: int in roundi((to - from) / _STEP):
		_timestamps.append(from + i * _STEP)
		_frames.append(_frame(phase))


func _goal(ts: float, team: int = 0) -> Dictionary:
	return {"host_ts": ts, "data": {"kind": "goal", "scoring_team_id": team, "period": 2,
			"scorer": "Cobb", "assist1": "Dahl", "assist2": ""}}


func _cut(goal: Dictionary, others: Array[Dictionary] = []) -> Dictionary:
	return ReplayFileClips.goal(_frames, _timestamps, others, goal)


func test_the_phase_is_read_past_any_number_of_players() -> void:
	var codec := WorldStateCodec.new()
	for skaters: int in [0, 6, 10]:
		for goalies: int in [0, 2]:
			var frame: PackedByteArray = _frame(GamePhase.Phase.GOAL_CELEBRATION, skaters, goalies)
			assert_eq(WorldStateCodec.phase_of(frame), GamePhase.Phase.GOAL_CELEBRATION)
			assert_eq(int(codec.decode_for_replay(frame).game_state.phase),
					GamePhase.Phase.GOAL_CELEBRATION, "as the whole packet decodes")
			assert_eq(WorldStateCodec.phase_of(frame.slice(0, frame.size() - 1)), -1)
	assert_eq(WorldStateCodec.phase_of(PackedByteArray()), -1)


func test_the_goal_is_the_first_celebration_frame_not_the_events_stamp() -> void:
	_record(0.0, 20.0, GamePhase.Phase.PLAYING)
	_record(20.0, 22.0, GamePhase.Phase.GOAL_CELEBRATION)
	for stamp: float in [19.7, 20.0, 20.3]:
		assert_almost_eq(float(_cut(_goal(stamp)).goal_ts), 20.0, 0.001)


func test_the_clip_is_as_long_as_a_live_replays_and_ends_a_tail_past_the_goal() -> void:
	_record(0.0, 20.0, GamePhase.Phase.PLAYING)
	_record(20.0, 22.0, GamePhase.Phase.GOAL_CELEBRATION)
	var clip: Dictionary = _cut(_goal(20.0))
	assert_almost_eq(float(clip.end_ts), 20.0 + GoalReplayRules.POST_GOAL_TAIL, _STEP)
	assert_almost_eq(float(clip.end_ts) - float(clip.start_ts),
			GoalReplayDriver.CLIP_DURATION, 2.0 * _STEP)
	assert_eq((clip.frames as Array).size(), (clip.timestamps as Array).size())


func test_a_goal_soon_after_a_faceoff_starts_at_the_faceoff() -> void:
	_record(0.0, 15.0, GamePhase.Phase.PLAYING)
	_record(15.0, 17.0, GamePhase.Phase.FACEOFF_PREP)
	_record(17.0, 20.0, GamePhase.Phase.PLAYING)
	_record(20.0, 22.0, GamePhase.Phase.GOAL_CELEBRATION)
	assert_almost_eq(float(_cut(_goal(20.0)).start_ts), 15.0, 0.001)


func test_the_clip_does_not_cross_a_gap_in_the_recording() -> void:
	_record(0.0, 14.0, GamePhase.Phase.PLAYING)
	_record(16.0, 20.0, GamePhase.Phase.PLAYING)
	_record(20.0, 22.0, GamePhase.Phase.GOAL_CELEBRATION)
	assert_almost_eq(float(_cut(_goal(20.0)).start_ts), 16.0, 0.001)


func test_a_file_ending_on_the_goal_still_has_its_clip() -> void:
	_record(0.0, 20.0, GamePhase.Phase.PLAYING)
	_record(20.0, 20.1, GamePhase.Phase.GOAL_CELEBRATION)
	var clip: Dictionary = _cut(_goal(20.0))
	assert_almost_eq(float(clip.goal_ts), 20.0, 0.001)
	assert_almost_eq(float(clip.end_ts), 20.0, 0.001)
	assert_gt((clip.frames as Array).size(), 2)


func test_a_recording_with_no_frames_cuts_an_empty_clip() -> void:
	assert_eq((_cut(_goal(20.0)).frames as Array).size(), 0)


func test_the_net_is_the_one_the_other_team_defends() -> void:
	_record(0.0, 21.0, GamePhase.Phase.PLAYING)
	assert_eq(float(_cut(_goal(20.0, 0)).defending_goal_z), -GameRules.GOAL_LINE_Z)
	assert_eq(float(_cut(_goal(20.0, 1)).defending_goal_z), GameRules.GOAL_LINE_Z)


# The nets of the rink the viewer builds are where the clip says they are.
func test_the_nets_stand_where_the_clip_has_them() -> void:
	var found: Array[float] = []
	var rink: Node = (load("res://Scenes/RinkArena.tscn") as PackedScene).instantiate()
	add_child_autofree(rink)
	for goal: Node in rink.find_children("*", "HockeyGoal", true, false):
		found.append((goal as HockeyGoal).goal_line_z())
	found.sort()
	assert_eq(found.size(), 2)
	if found.size() == 2:
		assert_almost_eq(found[0], -GameRules.GOAL_LINE_Z, 0.001)
		assert_almost_eq(found[1], GameRules.GOAL_LINE_Z, 0.001)


func test_the_window_keeps_the_contacts_and_leaves_the_goal_itself_out() -> void:
	_record(0.0, 20.0, GamePhase.Phase.PLAYING)
	_record(20.0, 22.0, GamePhase.Phase.GOAL_CELEBRATION)
	var goal: Dictionary = _goal(20.0)
	var events: Array[Dictionary] = [
		{"host_ts": 2.0, "data": {"kind": "shot", "pos": [0, 0, 0]}},
		{"host_ts": 18.0, "data": {"kind": "shot", "pos": [1, 0, 2]}},
		{"host_ts": 19.0, "data": {"kind": "player_left", "peer_id": 3}},
		goal,
		{"host_ts": 21.5, "data": {"kind": "shot", "pos": [0, 0, 0]}},
	]
	var kept: Array = _cut(goal, events).events
	assert_eq(kept, [{"host_ts": 18.0, "event": {"kind": "shot", "pos": [1, 0, 2]}}])


func test_a_goals_credit_reads_as_the_matchs_own_clips_do() -> void:
	var credit: Dictionary = ReplayFileClips.credit(_goal(20.0, 1))
	assert_eq(credit, {"period": 2, "scoring_team_id": 1, "scorer_name": "Cobb",
			"assist1_name": "Dahl", "assist2_name": ""})
