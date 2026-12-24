class_name CareerGame
extends RefCounted

# One past game as the Games tab lists it, read from a backend history row, a
# local .mreplay's header and footer, or both. The replay fills in what the
# backend does not keep: the clubs, the bots and which row was yours.

# The two sides of a game whose clubs nothing recorded. Matches
# PostGameAnalytics' own defaults.
const NEUTRAL: Array[Color] = [Color(0.85, 0.35, 0.15), Color(0.22, 0.53, 0.90)]

# "YYYY-MM-DD HH:MM", or empty.
var date: String = ""
var score: Array[int] = [0, 0]
# Goals a period for each side; empty when not recorded.
var periods: Array = []
var team_size: int = 0
# "win", "loss", "draw", or empty when your side is not known.
var outcome: String = ""
# The replay on this machine, or empty.
var path: String = ""
var is_local_only: bool = false
var game_id: String = ""
# Each side's club, -1 when not recorded.
var clubs: Array[int] = [-1, -1]
var rosters: Array[PackedStringArray] = [PackedStringArray(), PackedStringArray()]
var you: String = ""
# Shots logged: none means there are no analytics to open.
var shots: int = 0
var shot_rows: Array = []
var box_score: Array = []


static func from_backend(row: Dictionary, meta: Dictionary) -> CareerGame:
	var game := CareerGame.new()
	game._read_header(meta)
	game.game_id = str(row.get("game_id", ""))
	game.date = _iso_date(str(row.get("ended_at", "")))
	game.periods = _array(row, &"period_scores")
	# Totalled from the periods shown beside it, so the two cannot disagree.
	if game.periods.size() >= 2:
		game.score = [_sum(game.periods[0]), _sum(game.periods[1])]
	else:
		game.score = [StatValue.whole(row.get("home_score")), StatValue.whole(row.get("away_score"))]
	game.team_size = StatValue.whole(row.get("team_size"))
	game.outcome = str(row.get("outcome", ""))
	# career_stats holds humans only, so the replay's roster is the fuller one.
	if _header_roster(meta).is_empty():
		game.rosters = _names(_array(row, &"players"))
	game.shots = StatValue.whole(row.get("shot_count"))
	return game


static func from_replay(file: String, meta: Dictionary) -> CareerGame:
	var footer: Dictionary = meta.get("footer", {})
	var game := CareerGame.new()
	game._read_header(meta)
	game.path = file
	game.is_local_only = true
	var ended: int = StatValue.whole(footer.get("ended_at"))
	if ended > 0:
		game.date = Time.get_datetime_string_from_unix_time(ended).replace("T", " ").left(16)
	game.score = [StatValue.whole(footer.get("final_score_home")),
			StatValue.whole(footer.get("final_score_away"))]
	game.periods = _array(footer, &"period_scores")
	game.team_size = StatValue.whole(footer.get("team_size"))
	game.outcome = outcome_of(meta)
	game.shot_rows = _array(footer, &"shot_events")
	game.shots = game.shot_rows.size()
	game.box_score = _array(footer, &"players")
	return game


# Win, loss or draw by the header's is_local flag; empty with nobody flagged, as
# in a spectator's recording.
static func outcome_of(meta: Dictionary) -> String:
	var me: Dictionary = _local_entry(meta)
	if me.is_empty():
		return ""
	var footer: Dictionary = meta.get("footer", {})
	var lead: int = StatValue.whole(footer.get("final_score_home")) \
			- StatValue.whole(footer.get("final_score_away"))
	if StatValue.whole(me.get("team_id")) != 0:
		lead = -lead
	if lead == 0:
		return &"draw"
	return &"win" if lead > 0 else &"loss"


static func rosters_of(meta: Dictionary) -> Array[PackedStringArray]:
	return _names(_header_roster(meta))


# Your own stat line, the footer's box score joined to the header's is_local
# flag by peer_id.
static func you_line_of(meta: Dictionary) -> String:
	var me: Dictionary = _local_entry(meta)
	if me.is_empty():
		return ""
	var peer: int = StatValue.whole(me.get("peer_id"))
	for entry: Variant in _array(meta.get("footer", {}), &"players"):
		var line: Dictionary = entry as Dictionary
		if line.has("peer_id") and StatValue.whole(line["peer_id"]) == peer:
			return TrophyCopy.t(&"CAREER_YOU_LINE") % [StatValue.whole(line.get("goals")),
					StatValue.whole(line.get("assists")), StatValue.whole(line.get("shots_on_goal"))]
	return ""


func knows_clubs() -> bool:
	return clubs[0] >= 0 and clubs[1] >= 0


# Each side's color as a fill beside white lettering.
func stripes() -> Array[Color]:
	if not knows_clubs():
		return NEUTRAL
	var pair: Dictionary = TeamColorRegistry.get_score_stripe_pair(clubs[0], clubs[1])
	return [pair["home"], pair["away"]]


# Each side's color as lettering on a dark panel.
func inks() -> Array[Color]:
	if not knows_clubs():
		return NEUTRAL
	var pair: Dictionary = TeamColorRegistry.get_score_ink_pair(clubs[0], clubs[1],
			MenuStyle.BROADCAST_BG)
	return [pair["home"], pair["away"]]


func _read_header(meta: Dictionary) -> void:
	var header: Dictionary = meta.get("header", {})
	if header.has("home_color_slot"):
		clubs = [StatValue.whole(header["home_color_slot"]),
				StatValue.whole(header.get("away_color_slot", 1))]
	rosters = rosters_of(meta)
	you = you_line_of(meta)


# The header lists its players under `roster`; the footer's `players` is the box
# score, and reading the wrong one comes back empty rather than failing.
static func _header_roster(meta: Dictionary) -> Array:
	return _array(meta.get("header", {}), &"roster")


static func _local_entry(meta: Dictionary) -> Dictionary:
	for entry: Variant in _header_roster(meta):
		if bool((entry as Dictionary).get("is_local", false)):
			return entry as Dictionary
	return {}


static func _names(players: Array) -> Array[PackedStringArray]:
	var out: Array[PackedStringArray] = [PackedStringArray(), PackedStringArray()]
	for entry: Variant in players:
		var player: Dictionary = entry as Dictionary
		var shown: String = str(player.get("player_name", ""))
		if not shown.is_empty():
			out[clampi(StatValue.whole(player.get("team_id")), 0, 1)].append(shown)
	return out


static func _array(from: Dictionary, key: StringName) -> Array:
	var value: Variant = from.get(key)
	return value as Array if value is Array else []


static func _sum(goals: Variant) -> int:
	var total: int = 0
	if goals is Array:
		for period: Variant in goals as Array:
			total += StatValue.whole(period)
	return total


static func _iso_date(iso: String) -> String:
	return iso.replace("T", " ").left(16)
