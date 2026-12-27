extends GutTest

# What opens over the game-over screen: the plays to save and the analytics.

const _HOME: int = 2
const _AWAY: int = 5


func _clips() -> Array[Dictionary]:
	return [
		{"period": 1, "scorer_name": "Ferro", "scoring_team_id": 1, "assist1_name": "Vasko"},
		{"period": 3, "scorer_name": "Player", "scoring_team_id": 0},
	]


func _plates(picker: HighlightGifPicker) -> Array[Node]:
	return (picker.get("_plates") as MenuPlateList).get_children()


func test_a_picked_goal_hands_up_its_place_in_the_list() -> void:
	var picker := HighlightGifPicker.new()
	add_child_autofree(picker)
	watch_signals(picker)
	picker.present(_clips(), true, [_HOME, _AWAY], "", null)
	assert_true(picker.visible)
	(_plates(picker)[1] as Button).pressed.emit()
	assert_signal_emitted_with_parameters(picker, "picked", [1])


func test_no_goal_can_be_picked_while_one_is_saving() -> void:
	var picker := HighlightGifPicker.new()
	add_child_autofree(picker)
	picker.present(_clips(), false, [_HOME, _AWAY], "", null)
	assert_eq(_plates(picker).size(), 2)
	for plate: Node in _plates(picker):
		assert_true((plate as Button).disabled)


func test_a_plate_says_who_did_what_to_whom() -> void:
	var picker := HighlightGifPicker.new()
	add_child_autofree(picker)
	var clips: Array[Dictionary] = [
		{"period": 1, "highlight": Highlight.save(1.0, 0, 7, 0.4), "by_name": "Wall",
				"on_name": "Ferro"},
		{"period": 2, "highlight": Highlight.hit(2.0, 1, 5, 6, 6.0, true), "by_name": "Vasko",
				"on_name": "Cobb"},
	]
	picker.present(clips, true, [_HOME, _AWAY], "", null)
	assert_eq(_lettering(_plates(picker)[0]), ["Wall", tr(&"GIF_PICKER_ON") % [tr(&"REPLAY_SAVE"), "Ferro"]])
	assert_eq(_lettering(_plates(picker)[1]), ["Vasko", tr(&"GIF_PICKER_ON") % [tr(&"REPLAY_HIT"), "Cobb"]])


# A plate's name and the line under it.
func _lettering(plate: Node) -> Array[String]:
	var shown: Array[String] = []
	for label: Node in plate.find_children("*", "Label", true, false):
		shown.append((label as Label).text)
	return shown.slice(1, 3)


func _goals_shown(clubs: Array[int]) -> Array[String]:
	var screen := PostGameAnalytics.new()
	add_child_autofree(screen)
	var events: Array[ShotEvent] = []
	screen.present_history(events, 4, 1, "a past game", clubs)
	var shown: Array[String] = []
	for side: AnalyticsSide in screen.get("_sides"):
		shown.append((side.get("_name") as Label).text)
		shown.append((side.get("_goals") as Label).text)
	return shown


func test_the_map_is_flanked_by_the_clubs_and_their_goals() -> void:
	var clubs: Array[int] = [_HOME, _AWAY]
	assert_eq(_goals_shown(clubs), [TeamColorRegistry.get_preset_abbr(_HOME), "4",
			TeamColorRegistry.get_preset_abbr(_AWAY), "1"] as Array[String])


func test_a_game_without_its_clubs_goes_by_side() -> void:
	var unknown: Array[int] = [-1, -1]
	assert_eq(_goals_shown(unknown),
			[tr(&"TEAM_HOME"), "4", tr(&"TEAM_AWAY"), "1"] as Array[String])
