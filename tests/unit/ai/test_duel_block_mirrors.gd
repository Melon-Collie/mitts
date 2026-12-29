extends GutTest

# The duel harness strips a puck carried into a blocker by the game's own
# numbers: the block's body radius and the pace the puck leaves it at.

const Duel := preload("res://tests/unit/ai/duel_harness.gd")
const SKATER_SCENE: PackedScene = preload("res://Scenes/Skater.tscn")
const PUCK_SCENE: PackedScene = preload("res://Scenes/Puck.tscn")


func test_the_harness_blocks_with_the_games_body() -> void:
	var skater: Skater = SKATER_SCENE.instantiate() as Skater
	add_child_autofree(skater)
	skater.set_block_stance(true)
	assert_eq(Duel.BLOCK_BODY_RADIUS_M, skater.get_body_block_radius())


func test_the_harness_strips_at_the_games_pace() -> void:
	var puck: Puck = PUCK_SCENE.instantiate() as Puck
	add_child_autofree(puck)
	assert_eq(Duel.BLOCK_STRIP_M_S, puck.block_strip_speed)
