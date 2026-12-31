extends GutTest

# A client's goalie drawn from his predictor is not dead-reckoned past the
# newest snapshot, whatever the fallback he was last drawn by was doing:
# `is_extrapolating` is what extrapolation_pct counts.


class Predictor extends KeeperPredictor:
	var answers: bool = true

	func advance(_render_t: float) -> bool:
		return answers


var _was_host: bool = false


func before_each() -> void:
	_was_host = NetworkManager.is_host
	# A host's clock is always ready.
	NetworkManager.is_host = true


func after_each() -> void:
	NetworkManager.is_host = _was_host


func _drawn_goalie() -> KeeperController:
	var goalie: Goalie = (load("res://Scenes/Goalie.tscn") as PackedScene).instantiate() as Goalie
	var puck: Puck = (load("res://Scenes/Puck.tscn") as PackedScene).instantiate() as Puck
	var ctrl := KeeperController.new()
	for n: Node in [goalie, puck, ctrl]:
		add_child_autofree(n)
		n.set_physics_process(false)
		n.set_process(false)
	ctrl.setup(goalie, puck, -GameRules.GOAL_LINE_Z, false)
	return ctrl


func test_the_predictor_taking_over_ends_the_fallback_s_guessing() -> void:
	var ctrl: KeeperController = _drawn_goalie()
	var predictor := Predictor.new()
	autofree(predictor)
	ctrl.set("_predictor", predictor)
	# One snapshot, long past: the fallback runs on beyond it.
	ctrl.get("_state_buffer").append(_snapshot(NetworkManager.estimated_host_time() - 5.0))
	predictor.answers = false
	ctrl._physics_process(0.01)
	assert_true(ctrl.is_extrapolating, "the fallback is past the newest snapshot")
	predictor.answers = true
	ctrl._physics_process(0.01)
	assert_false(ctrl.is_extrapolating)


func _snapshot(at: float) -> BufferedGoalieState:
	var entry := BufferedGoalieState.new()
	entry.timestamp = at
	entry.state = GoalieNetworkState.new()
	return entry
