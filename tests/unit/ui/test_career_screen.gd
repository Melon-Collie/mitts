extends GutTest

# The career screen's three tabs: which one it opens on, that the bumpers and the
# tabs reach each, and that every tab fills from a career with something in it.

var _screen: CareerStatsScreen = null
var _shared: bool = false


func before_each() -> void:
	_shared = PlayerPrefs.share_gameplay_stats
	_screen = CareerStatsScreen.new()
	add_child_autofree(_screen)


func after_each() -> void:
	PlayerPrefs.share_gameplay_stats = _shared


func _shown() -> Array[bool]:
	var shown: Array[bool] = []
	for page: Control in _screen.get("_pages"):
		shown.append(page.visible)
	return shown


func _games_list() -> VBoxContainer:
	return (_screen.get("_games") as CareerGamesTab).get("_list") as VBoxContainer


func test_it_opens_on_the_totals_when_stats_are_shared() -> void:
	PlayerPrefs.share_gameplay_stats = true
	_screen.open()
	assert_eq(_shown(), [true, false, false] as Array[bool])


func test_it_opens_on_the_games_when_they_are_not() -> void:
	PlayerPrefs.share_gameplay_stats = false
	_screen.open()
	assert_eq(_shown(), [false, true, false] as Array[bool])


func test_the_third_tab_is_the_trophy_case() -> void:
	_screen.open()
	((_screen.get("_tabs") as Array)[2] as Button).pressed.emit()
	assert_eq(_shown(), [false, false, true] as Array[bool])


func test_a_career_fills_every_tab() -> void:
	_screen.open()
	CareerSample.fill(_screen)
	var totals: CareerTotalsTab = _screen.get("_totals") as CareerTotalsTab
	assert_eq((totals.get("_hero") as HBoxContainer).get_child_count(), 5)
	assert_true((totals.get("_page") as Control).visible)
	assert_eq(_games_list().get_child_count(), 4)
	var trophies: TrophyCaseTab = _screen.get("_trophies") as TrophyCaseTab
	assert_eq((trophies.get("_cards") as HFlowContainer).get_child_count(), GamePucks.ALL.size())
	assert_ne(trophies.tally().left(1), "0")


func test_a_mode_shows_only_its_own_goals() -> void:
	var totals: CareerTotalsTab = _screen.get("_totals") as CareerTotalsTab
	var map: CareerHeatMap = totals.get("_map") as CareerHeatMap
	var rows: Array = [{"bucket_x": 1, "bucket_z": -20, "goals": 2, "team_size": 5},
			{"bucket_x": 1, "bucket_z": -20, "goals": 1, "team_size": 3}]
	totals.show_goals(rows)
	assert_eq((map.get("_buckets") as Array).size(), 1, "one square, pooled")
	assert_eq(int(((map.get("_buckets") as Array)[0] as Dictionary)["goals"]), 3)
	totals.set("_mode", 3)
	totals.show_goals(rows)
	assert_eq(int(((map.get("_buckets") as Array)[0] as Dictionary)["goals"]), 1)


func test_a_game_card_only_offers_what_there_is() -> void:
	var game := CareerGame.new()
	var card := CareerGameCard.new(game)
	add_child_autofree(card)
	for button: Node in card.find_children("*", "Button", true, false):
		assert_true((button as Button).disabled)
	game.path = "user://replays/x.mreplay"
	game.shots = 4
	card = CareerGameCard.new(game)
	add_child_autofree(card)
	for button: Node in card.find_children("*", "Button", true, false):
		assert_false((button as Button).disabled)
