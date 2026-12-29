class_name LobbySeasonMode
extends LobbyTournamentMode
## LobbyTournamentMode for a season: its schedule picks the two clubs until the
## playoffs, and from then on the bracket does as in any tournament. It opens on
## the season's home, and the lobby proper is where its lineup and guests are.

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


func _ready() -> void:
	super()
	_hub = SeasonHub.new()
	_hub.main_pressed.connect(main_pressed.emit)
	_hub.leave_pressed.connect(func() -> void: leave_pressed.emit(_hub.focus_root()))
	add_child(_hub)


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


# None beside the title: the lobby's way back is the way to the home.
func boards() -> Dictionary[StringName, Callable]:
	return {}


func open_first_board(background: Control) -> void:
	open_home(background)


func open_home(background: Control) -> void:
	_hub.open(_season, background)


func go_back(background: Control) -> bool:
	open_home(background)
	return true


func back_text() -> String:
	return tr(&"SEASON_HOME")


func show_main(text: String, pressable: bool, shown: bool) -> void:
	var note: String = ""
	if not NetworkManager.is_host:
		note = tr(&"SEASON_HOST_STARTS")
	elif not is_over():
		text = tr(&"SEASON_PLAY")
		if not pressable:
			note = tr(&"SEASON_WAITING")
	_hub.show_main(text, pressable, shown, note)


func _lobby_data_key() -> String:
	return SteamManager.LOBBY_KEY_SEASON


func _tag() -> String:
	return super() if _in_playoffs else SeasonCopy.browser_tag(_season, _season_game)
