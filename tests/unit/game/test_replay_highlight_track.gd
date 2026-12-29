extends GutTest

# ReplayHighlightTrack — the highlights of a whole recording: which plays, and
# how much of the match each one shows.

const _STEP: float = 0.1
const _ROSTER: Array = [{"peer_id": 2, "team_id": 0, "player_name": "Cobb"},
		{"peer_id": 3, "team_id": 1, "player_name": "Dahl"}]

var _frames: Array[PackedByteArray] = []
var _timestamps: Array[float] = []
var _events: Array[Dictionary] = []


func before_each() -> void:
	_frames.clear()
	_timestamps.clear()
	_events.clear()


func _record(from: float, to: float, phase: GamePhase.Phase) -> void:
	var b := PackedByteArray()
	b.resize(WorldStateCodec.WS_HEADER_SIZE + WorldStateCodec.PUCK_BLOCK_SIZE
			+ 1 + WorldStateCodec.GAME_STATE_BLOCK_SIZE)
	b.encode_u8(b.size() - WorldStateCodec.GAME_STATE_BLOCK_SIZE + 2, phase)
	for i: int in roundi((to - from) / _STEP):
		_timestamps.append(from + i * _STEP)
		_frames.append(b)


func _event(ts: float, data: Dictionary) -> void:
	_events.append({"host_ts": ts, "data": data})


func _spot(h: Highlight) -> void:
	var data: Dictionary = h.to_event(h.ts)
	data["kind"] = Highlight.EVENT_KIND
	_event(h.ts, data)


func _check(ts: float, speed: float) -> void:
	_event(ts, {"kind": "body_check", "checker_peer_id": 3, "victim_peer_id": 2, "speed": speed,
			"pos": [0.0, 0.0, 0.0]})


func _goal(ts: float) -> void:
	_event(ts, {"kind": "goal", "scoring_team_id": 1, "scorer": "Dahl"})


func _find() -> Array[Highlight]:
	return ReplayHighlightTrack.find(_frames, _timestamps, _events, _ROSTER)


func test_a_match_gives_its_goals_saves_and_hits_in_order() -> void:
	_record(0.0, 60.0, GamePhase.Phase.PLAYING)
	_record(60.0, 62.5, GamePhase.Phase.GOAL_CELEBRATION)
	_spot(Highlight.save(10.0, 0, 3, 0.4))
	_spot(Highlight.hit(30.0, 1, 3, 2, 9.0, true))
	_goal(60.0)
	var found: Array[Highlight] = _find()
	assert_eq(found.map(func(h: Highlight) -> int: return h.type),
			[Highlight.Type.SAVE, Highlight.Type.HIT, Highlight.Type.GOAL])
	assert_almost_eq(found[0].from_ts, 10.0 - HighlightRules.SAVE_BEFORE_S, 0.001)
	assert_almost_eq(found[2].to_ts, 62.4, 0.001, "the celebration is seen out")
	assert_lt(found[2].from_ts, 60.0)


func test_a_whistle_or_a_faceoff_bounds_a_stretch() -> void:
	_record(0.0, 9.0, GamePhase.Phase.PLAYING)
	_record(9.0, 10.0, GamePhase.Phase.FACEOFF_PREP)
	_record(10.0, 12.5, GamePhase.Phase.PLAYING)
	_record(12.5, 15.0, GamePhase.Phase.FACEOFF_PREP)
	_spot(Highlight.save(12.0, 0, 3, 0.4))
	var found: Array[Highlight] = _find()
	assert_almost_eq(found[0].from_ts, 9.0, 0.001)
	assert_almost_eq(found[0].to_ts, 12.4, 0.001)


func test_an_older_recording_shows_its_big_hits_and_its_goals() -> void:
	_record(0.0, 40.0, GamePhase.Phase.PLAYING)
	_check(10.0, HighlightRules.HIT_MIN_FORCE + 1.0)
	_check(20.0, HighlightRules.HIT_MIN_FORCE - 1.0)
	_goal(35.0)
	var found: Array[Highlight] = _find()
	assert_eq(found.size(), 2)
	assert_eq(found[0].type, Highlight.Type.HIT)
	assert_eq(found[0].team_id, 1, "the hitter's side, off the roster")
	assert_eq(found[1].type, Highlight.Type.GOAL)


func test_a_recordings_own_highlights_are_not_doubled_by_its_checks() -> void:
	_record(0.0, 40.0, GamePhase.Phase.PLAYING)
	_check(10.0, HighlightRules.HIT_TOP_FORCE)
	_spot(Highlight.save(30.0, 0, 3, 0.4))
	assert_eq(_find().size(), 1)


func test_no_highlight_starts_before_the_last_one_ends() -> void:
	_record(0.0, 40.0, GamePhase.Phase.PLAYING)
	_spot(Highlight.save(28.4, 0, 3, 0.4))
	_goal(31.0)
	var found: Array[Highlight] = _find()
	assert_eq(found.size(), 2)
	assert_gte(found[1].from_ts, found[0].to_ts)


func test_a_match_with_nothing_to_show_or_no_frames_has_none() -> void:
	assert_eq(_find().size(), 0)
	_goal(5.0)
	assert_eq(_find().size(), 1, "even a goal with no frames round it")


func test_the_names_are_everybodys_who_was_in_the_match() -> void:
	_event(5.0, {"kind": "player_joined", "peer_id": 7, "player_name": "Roux"})
	_event(9.0, {"kind": "player_left", "peer_id": 2})
	var names: Dictionary[int, String] = ReplayHighlightTrack.names(_ROSTER, _events,
			[{"name": "Falk", "number": 68}, {"name": "Doyle", "number": 32}] as Array[Dictionary])
	assert_eq(names, {-1: "Falk", -2: "Doyle", 2: "Cobb", 3: "Dahl", 7: "Roux"}
			as Dictionary[int, String])
	var save: Highlight = Highlight.save(5.0, 1, 2, 0.5)
	assert_eq(ReplayHighlightTrack.credit(save, names).by_name, "Doyle", "his own net's goalie")
