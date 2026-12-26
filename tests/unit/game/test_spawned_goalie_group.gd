extends GutTest

# The goal close-up finds the goalies it must frame round by their group.


func test_a_spawned_goalie_joins_the_goalies() -> void:
	var scene_root := Node3D.new()
	add_child_autofree(scene_root)
	var puck: Puck = (load("res://Scenes/Puck.tscn") as PackedScene).instantiate() as Puck
	scene_root.add_child(puck)
	var spawner := ActorSpawner.new()
	spawner.setup(scene_root)
	spawner.spawn_single_goalie(puck, GameRules.GOAL_LINE_Z, true)
	assert_eq(get_tree().get_node_count_in_group(ActorSpawner.GOALIE_GROUP), 1)
