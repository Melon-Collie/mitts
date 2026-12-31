extends GutTest

# A peer joining a match under way is told everything its start told the others,
# the game id included: without it his replay and his stats belong to no game.

const _GAME_ID: String = "3f2504e0-4f89-41d3-9a0c-0305e82c3301"

var _was_id: String = ""
var _was_machine: GameStateMachine = null


func before_each() -> void:
	_was_id = GameManager.get("_game_id")
	_was_machine = GameManager.get("_state_machine")


func after_each() -> void:
	GameManager.set("_game_id", _was_id)
	GameManager.set("_state_machine", _was_machine)


func test_a_joiner_is_told_what_the_match_start_said() -> void:
	var start: Dictionary = MatchConfig.from_dict({
		"game_id": _GAME_ID, "team_size": 5, "rule_set": "nhl", "num_periods": 2,
		"period_duration": 90.0, "ot_enabled": false, "fighting": false,
	}).to_game_start()
	var machine := GameStateMachine.new()
	machine.apply_config(start.num_periods, start.period_duration, start.ot_enabled,
			start.ot_duration, start.rule_set, start.team_size, start.fighting)
	GameManager.set("_state_machine", machine)
	GameManager.set("_game_id", _GAME_ID)
	var told: Dictionary = GameManager.call("_join_config")
	for key: String in start:
		assert_true(told.has(key), "a joiner is told %s" % key)
		if key not in ["home_color_slot", "away_color_slot"]:
			assert_eq(told.get(key), start[key], key)
