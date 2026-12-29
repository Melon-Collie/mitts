class_name LobbySeasonMode
extends LobbyTournamentMode
## LobbyTournamentMode for a season: its schedule picks the two clubs until the
## playoffs, and from then on the bracket does as in any tournament. Its boards are
## the SeasonHub the lobby's rosters are a tab of.

var _season: SeasonState = null
# The regular-season game this lobby is for. A season that ended short of the
# playoffs keeps showing its last one.
var _season_game: int = SeasonRules.NO_GAME
var _in_playoffs: bool = false
var _hub: SeasonHub = null


static func for_season(season: SeasonState) -> LobbySeasonMode:
	var mode := LobbySeasonMode.new()
	mode._season = season
	mode._season_game = SeasonRules.player_game(season)
	if mode._season_game == SeasonRules.NO_GAME:
		mode._season_game = SeasonRules.last_player_game(season)
	mode._in_playoffs = SeasonRules.status(season) \
			not in [SeasonRules.Status.REGULAR, SeasonRules.Status.MISSED]
	mode._take_state(season.cup)
	return mode


func is_over() -> bool:
	return SeasonRules.is_over(_season)


func home_club() -> int:
	return super() if _in_playoffs else SeasonRules.home_club(_season, _season_game)


func away_club() -> int:
	return super() if _in_playoffs else SeasonRules.away_club(_season, _season_game)


func header_text() -> String:
	if is_over():
		return tr(&"SEASON_TITLE")
	return SeasonCopy.browser_note(_tag())


# The playoffs' games are numbered on from the regular season's.
func roster_key() -> int:
	return _season.game_count() + super() if _in_playoffs else _season_game


func club_label(club: int) -> String:
	return super(club) if _in_playoffs else SeasonCopy.placed_club(_season, club)


func settings_note() -> String:
	return tr(&"LOBBY_SETTINGS_SEASON")


func options_note() -> String:
	return tr(&"TEAM_OPTIONS_LAST_SEASON")


func boards() -> Dictionary[StringName, Callable]:
	return {}


# The season's home is up already, unless the lobby is reopened from a replay.
func open_first_board(_background: Control) -> void:
	var watched: String = NetworkManager.pending_watched_replay
	if watched.is_empty():
		return
	NetworkManager.pending_watched_replay = ""
	_hub.open_on_replay(watched)


func frame(rosters: Control) -> Control:
	_hub = SeasonHub.new(_season, SeasonBox.local_key(), rosters)
	_hub.watch_pressed.connect(watch_pressed.emit)
	return _hub


func show_ready(ready_count: int, guests: int) -> void:
	_hub.show_ready(ready_count, guests)


func offer_replays(offered: bool) -> void:
	_hub.offer_replays(offered)


func start_text() -> String:
	var next: SeasonGame = SeasonSchedule.next_game(_season)
	return super() if next == null else SeasonCopy.play_text(next)


func _lobby_data_key() -> String:
	return SteamManager.LOBBY_KEY_SEASON


func _tag() -> String:
	return super() if _in_playoffs else SeasonCopy.browser_tag(_season, _season_game)
