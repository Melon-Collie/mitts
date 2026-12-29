extends GutTest

# The stick-check and stick-lift steps count a rep off Puck.puck_stripped. Godot
# refuses a handler whose arguments do not match the signal's, with an error and
# no call, so each is driven here through the real signal.


class CountingTutorial extends "res://Scripts/game/tutorial_manager.gd":
	var reps: int = 0

	func _complete_rep() -> void:
		reps += 1


var _tutorial: CountingTutorial = null
var _puck: Puck = null
var _player: Skater = null
var _puppet: Skater = null


func before_each() -> void:
	# None in the tree: their _ready wants a match to teach in.
	_tutorial = autofree(CountingTutorial.new(TutorialRegistry.DEFENSE_ID))
	_puck = autofree(Puck.new())
	_player = autofree(Skater.new())
	_puppet = autofree(Skater.new())
	_tutorial.set("_skater", _player)


func test_the_players_strip_counts_a_stick_check() -> void:
	_puck.puck_stripped.connect(_tutorial._on_stickcheck_step_strip)
	_puck.puck_stripped.emit(_puppet, _player)
	assert_eq(_tutorial.reps, 1)


func test_a_strip_by_nobody_counts_neither_step() -> void:
	# The boards and a goalie's poke strip with no checker.
	_player.stick_check_phase = StickCheckRules.Phase.HOOK
	_puck.puck_stripped.connect(_tutorial._on_stickcheck_step_strip)
	_puck.puck_stripped.connect(_tutorial._on_stick_lift_step_strip)
	_puck.puck_stripped.emit(_puppet, null)
	assert_eq(_tutorial.reps, 0)


func test_only_a_strip_while_hooking_counts_a_stick_lift() -> void:
	_puck.puck_stripped.connect(_tutorial._on_stick_lift_step_strip)
	_puck.puck_stripped.emit(_puppet, _player)
	assert_eq(_tutorial.reps, 0, "a poke is not a lift")
	_player.stick_check_phase = StickCheckRules.Phase.HOOK
	_puck.puck_stripped.emit(_puppet, _player)
	assert_eq(_tutorial.reps, 1)
