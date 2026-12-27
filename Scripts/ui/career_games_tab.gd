class_name CareerGamesTab
extends VBoxContainer

# Every game there is anything left of, newest first: the backend's history and
# the replays on this machine, joined on game_id (a replay file is named
# `<game_id>.mreplay`). The replays are listed before the network answers.

const _HISTORY_LIMIT: int = 20
const _MAX_WIDTH: float = 1400.0

var _reporter: CareerStatsReporter = null
var _screen: Control = null
var _status: Label = null
var _list: VBoxContainer = null
# Made on first use.
var _analytics: PostGameAnalytics = null
var _scroll: ScrollContainer = null
# The replay whose card the list opens at, or empty.
var _watched: String = ""


# `screen` is what a game's analytics open over.
func _init(reporter: CareerStatsReporter, screen: Control) -> void:
	_reporter = reporter
	_screen = screen
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_status = LobbyRosterRow.label(18, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	scroll.custom_minimum_size.x = _MAX_WIDTH
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_scroll = scroll
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 10)
	scroll.add_child(_list)


func refresh(watched: String = "") -> void:
	_watched = watched
	_show_history([])
	if PlayerPrefs.share_gameplay_stats and SteamManager.steam_id != 0:
		_reporter.fetch_recent_games(SteamManager.steam_id, _HISTORY_LIMIT, _show_history)


func show_games(games: Array[CareerGame]) -> void:
	for card: Node in _list.get_children():
		_list.remove_child(card)
		card.queue_free()
	for game: CareerGame in games:
		var card := CareerGameCard.new(game)
		card.watch_pressed.connect(_open_replay.bind(false))
		card.highlights_pressed.connect(_open_replay.bind(true))
		card.analytics_pressed.connect(_on_analytics_pressed)
		_list.add_child(card)
		if not _watched.is_empty() and game.path == _watched:
			_go_to(card)
	_status.text = tr(&"CAREER_NO_GAMES")
	_status.visible = games.is_empty()
	(_list.get_parent() as Control).visible = not games.is_empty()


# Once the list has been laid out. The history rebuilds it, so this can come
# after its card has gone.
func _go_to(card: CareerGameCard) -> void:
	await get_tree().process_frame
	if not is_instance_valid(card) or card.is_queued_for_deletion():
		return
	_scroll.ensure_control_visible(card)
	card.focus_watch()


# `history` is the backend's rows; the replays they do not cover join them.
func _show_history(history: Array) -> void:
	var dated: Array[Dictionary] = []
	var covered: Dictionary[String, bool] = {}
	for entry: Variant in history:
		var row: Dictionary = entry as Dictionary
		var id: String = str(row.get("game_id", ""))
		covered[id] = true
		var file: String = ReplayFileIndex.path_of(id)
		var meta: Dictionary = {}
		if not id.is_empty() and FileAccess.file_exists(file):
			meta = ReplayFileReader.read_meta(file)
		var game: CareerGame = CareerGame.from_backend(row, meta)
		if bool(meta.get("ok", false)):
			game.path = file
		dated.append({"at": _unix_of(str(row.get("ended_at", ""))), "game": game})
	for file: String in ReplayFileIndex.list():
		if covered.has(file.get_file().get_basename()):
			continue
		var meta: Dictionary = ReplayFileReader.read_meta(file)
		# Unreadable, or from another version.
		if not bool(meta.get("ok", false)):
			continue
		dated.append({"at": FileAccess.get_modified_time(file),
				"game": CareerGame.from_replay(file, meta)})
	dated.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["at"]) > int(b["at"]))
	var games: Array[CareerGame] = []
	for entry: Dictionary in dated:
		games.append(entry["game"] as CareerGame)
	show_games(games)


# 0 when absent, which sinks the game to the bottom.
static func _unix_of(iso: String) -> int:
	return int(Time.get_unix_time_from_datetime_string(iso)) if not iso.is_empty() else 0


func _open_replay(game: CareerGame, on_highlights: bool) -> void:
	NetworkManager.pending_replay_path = game.path
	NetworkManager.pending_replay_highlights = on_highlights
	GameManager.on_scene_exit()
	get_tree().change_scene_to_file(Constants.SCENE_REPLAY_VIEWER)


# A replay carries its shot log; a backend game's is fetched. The backend has no
# box score to show with it: it holds humans only, so its team sums would leave
# every bot's hits and faceoffs out.
func _on_analytics_pressed(game: CareerGame) -> void:
	if game.is_local_only:
		_show_analytics(game, ShotEvent.decode_list(game.shot_rows))
		return
	_reporter.fetch_shot_events(game.game_id, func(rows: Array) -> void:
		_show_analytics(game, ShotEvent.decode_rows(rows)))


func _show_analytics(game: CareerGame, events: Array[ShotEvent]) -> void:
	if _analytics == null:
		_analytics = PostGameAnalytics.new()
		_analytics.set_focus_background(_screen)
		_screen.add_child(_analytics)
	_analytics.present_history(events, game.score[0], game.score[1],
			tr(&"CAREER_ANALYTICS_LABEL") % game.date, game.clubs, game.box_score)
