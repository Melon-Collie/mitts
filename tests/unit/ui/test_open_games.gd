extends GutTest

# The Open Games screen, and who may put a game on it.

var _popup: OpenGamesPopup = null


func before_each() -> void:
	_popup = OpenGamesPopup.new()
	add_child_autofree(_popup)
	_popup.open(null)


func _game(id: int, open: int, watch: int) -> OpenGame:
	var game := OpenGame.new()
	game.lobby_id = id
	game.name = "Rink"
	game.open_seats = open
	game.watch_seats = watch
	return game


func _show(games: Array[OpenGame], other_versions: int = 0) -> Array[Node]:
	_popup.call("_on_lobby_list", games, other_versions)
	return (_popup.get("_list_box") as MenuPlateList).get_children()


func _words(plate: Node) -> String:
	var said: PackedStringArray = []
	for label: Node in plate.find_children("*", "Label", true, false):
		said.append((label as Label).text)
	return " | ".join(said)


func test_pressing_a_game_closes_the_screen_and_says_which() -> void:
	watch_signals(_popup)
	var game: OpenGame = _game(77, 2, 4)
	(_show([game])[0] as Button).pressed.emit()
	assert_false(_popup.visible)
	assert_signal_emitted_with_parameters(_popup, "join_pressed", [game])


func test_a_row_says_what_pressing_it_does() -> void:
	var rows: Array[Node] = _show([_game(1, 2, 4), _game(2, 0, 1), _game(3, 0, 0)])
	assert_string_contains(_words(rows[0]), tr(&"OPEN_GAME_JOIN"))
	assert_string_contains(_words(rows[1]), tr(&"OPEN_GAME_WATCH"))
	assert_string_contains(_words(rows[2]), tr(&"OPEN_GAME_FULL"))
	assert_false((rows[1] as Button).disabled)
	assert_true((rows[2] as Button).disabled)


func test_a_row_says_how_the_game_stands_in_both_languages() -> void:
	var was: String = TranslationServer.get_locale()
	var game: OpenGame = _game(1, 2, 4)
	game.stage = OpenGame.Stage.PLAYING
	game.num_periods = 3
	game.period = 4
	game.home_score = 3
	game.away_score = 1
	game.humans = 2
	game.ping_ms = 45
	for locale: String in ["en", "es"]:
		TranslationServer.set_locale(locale)
		var words: String = _words(_show([game])[0])
		for part: String in [HudChrome.period_name(4, 3), "3–1", "45 ms",
				tr(&"OPEN_GAME_PLAYERS") % [2, 6]]:
			assert_string_contains(words, part)
		assert_eq(words.find("%"), -1, words)
	TranslationServer.set_locale(was)


func test_games_on_another_version_are_counted() -> void:
	var foot: Label = _popup.get("_others_label")
	_show([], 2)
	assert_eq(foot.text, tr(&"OPEN_GAMES_OTHER_VERSIONS") % 2)
	assert_eq((_popup.get("_status_label") as Label).text, tr(&"PLAY_NO_GAMES"))
	_show([_game(1, 1, 1)])
	assert_eq(foot.text, "")


func test_only_a_custom_lobby_can_be_public() -> void:
	for custom: bool in [true, false]:
		var bar := LobbyBar.new(true, custom)
		add_child_autofree(bar)
		var picker: OptionButton = bar.visibility_picker.get("_picker")
		var names: Array[String] = []
		for i: int in picker.item_count:
			names.append(picker.get_item_text(i))
		assert_eq(names.has(tr(&"LOBBY_PUBLIC")), custom)
		assert_true(names.has(tr(&"LOBBY_FRIENDS")))


func test_a_party_goes_only_where_all_of_it_can_play() -> void:
	for case: Array in [[3, 2, true, &"OPEN_GAME_JOIN"], [2, 2, true, &"OPEN_GAME_JOIN"],
			[1, 2, false, &"OPEN_GAME_NO_ROOM"], [0, 1, true, &"OPEN_GAME_WATCH"]]:
		var plate := OpenGamePlate.new(_game(1, case[0], 4), case[1])
		add_child_autofree(plate)
		assert_eq(not plate.disabled, case[2], str(case))
		assert_string_contains(_words(plate), tr(case[3]))
