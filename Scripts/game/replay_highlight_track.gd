class_name ReplayHighlightTrack
extends RefCounted

# The highlights of a recorded match, for the replay viewer to mark and to play
# on their own. Frames and events are FileReplayDriver's lists.

# The recording runs through the celebration, so a goal here is seen out.
const _GOAL_AFTER_S: float = GameRules.GOAL_CELEBRATION_DURATION


# One to a play, in order, none starting before the one ahead of it ends. `roster`
# is the file header's.
static func find(frames: Array[PackedByteArray], timestamps: Array[float],
		events: Array[Dictionary], roster: Array) -> Array[Highlight]:
	var plays: Array[Highlight] = _saves_and_hits(events, roster)
	for h: Highlight in plays:
		_keep_between_cuts(h, frames, timestamps)
	for event: Dictionary in ReplayFileClips.goals(events):
		plays.append(_goal(frames, timestamps, events, event))
	var shown: Array[Highlight] = HighlightRules.one_a_play(plays)
	for i: int in range(1, shown.size()):
		shown[i].from_ts = maxf(shown[i].from_ts, shown[i - 1].to_ts)
	return shown


# Everybody who was in the match, by peer id: the header's roster, whoever joined
# later, and the two goalies (BotIdentityRegistry.goalie_peer_id). The viewer's own records hold only who is on the ice at the clock.
static func names(roster: Array, events: Array[Dictionary],
		goalies: Array[Dictionary]) -> Dictionary[int, String]:
	var found: Dictionary[int, String] = {}
	for team_id: int in goalies.size():
		found[BotIdentityRegistry.goalie_peer_id(team_id)] = goalies[team_id].name
	for entry: Variant in roster:
		_add_name(found, entry as Dictionary)
	for event: Dictionary in events:
		if (event.data as Dictionary).get("kind", "") == "player_joined":
			_add_name(found, event.data as Dictionary)
	return found


# Who made a save or a hit and on whom, under the keys a HighlightStore entry has.
static func credit(h: Highlight, everybody: Dictionary[int, String]) -> Dictionary:
	return {
		"by_name": everybody.get(BotIdentityRegistry.goalie_peer_id(h.team_id)
				if h.type == Highlight.Type.SAVE else h.by_peer, ""),
		"on_name": everybody.get(h.on_peer, ""),
	}


static func _add_name(found: Dictionary[int, String], entry: Dictionary) -> void:
	var shown: String = str(entry.get("player_name", ""))
	if not shown.is_empty():
		found[int(entry.get("peer_id", 0))] = shown


# A recording with no highlight events was made before they were written, or its
# match had none; the checks in it answer for both, held to the same bar.
static func _saves_and_hits(events: Array[Dictionary], roster: Array) -> Array[Highlight]:
	var recorded: Array[Highlight] = []
	var checks: Array[Highlight] = []
	var teams: Dictionary[int, int] = {}
	for entry: Variant in roster:
		_add_team(teams, entry as Dictionary)
	for event: Dictionary in events:
		var data: Dictionary = event.data
		var h: Highlight = Highlight.from_event(data, event.host_ts)
		if h != null:
			recorded.append(h)
		elif data.get("kind", "") == "player_joined":
			_add_team(teams, data)
		elif data.get("kind", "") == "body_check":
			var checker: int = int(data.get("checker_peer_id", -1))
			checks.append(Highlight.hit(event.host_ts, teams.get(checker, -1), checker,
					int(data.get("victim_peer_id", -1)), float(data.get("speed", 0.0)), false))
	return recorded if not recorded.is_empty() else checks


static func _add_team(teams: Dictionary[int, int], entry: Dictionary) -> void:
	teams[int(entry.get("peer_id", 0))] = int(entry.get("team_id", 0))


static func _goal(frames: Array[PackedByteArray], timestamps: Array[float],
		events: Array[Dictionary], event: Dictionary) -> Highlight:
	var clip: Dictionary = ReplayFileClips.goal(frames, timestamps, events, event)
	var h: Highlight = Highlight.goal(clip.goal_ts, clip.scoring_team_id)
	h.to_ts = h.ts + _GOAL_AFTER_S
	_keep_between_cuts(h, frames, timestamps)
	h.from_ts = maxf(float(clip.get("start_ts", h.from_ts)), GoalReplayRules.play_start_ts(
			clip.events, h.ts, h.team_id, clip.defending_goal_z))
	return h


# A stretch shows one run of play: nothing from before the faceoff that led to
# it, nor from after the whistle that ended it.
static func _keep_between_cuts(h: Highlight, frames: Array[PackedByteArray],
		timestamps: Array[float]) -> void:
	if timestamps.is_empty():
		return
	var at: int = maxi(timestamps.bsearch(h.ts, false) - 1, 0)
	var first: int = at
	while first > 0 and timestamps[first] > h.from_ts \
			and not ReplayFileClips.is_cut(frames, timestamps, first):
		first -= 1
	var last: int = at
	while last < timestamps.size() - 1 and timestamps[last] < h.to_ts \
			and not ReplayFileClips.is_cut(frames, timestamps, last + 1):
		last += 1
	h.from_ts = maxf(h.from_ts, timestamps[first])
	h.to_ts = minf(h.to_ts, timestamps[last])
