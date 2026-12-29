extends GutTest

# A body mesh is built and shaded on first use and kept for the process, so one
# nobody draws is paid for at a spawn and never freed.


func test_a_change_of_tuck_and_tongue_builds_one_mesh() -> void:
	var skeleton: Skeleton3D = SkaterBodySkeleton.new_body_skeleton()
	add_child_autofree(skeleton)
	var rig := SkaterConnectedRig.new()
	rig.build(skeleton, null, GearModelRegistry.TUCK_NONE, GearModelRegistry.TONGUE_STANDARD, false)
	var before: int = SkaterBodyMesh._cache.size()
	rig.set_gear(GearModelRegistry.TUCK_FULL, GearModelRegistry.TONGUE_FLOPPED)
	assert_lte(SkaterBodyMesh._cache.size() - before, 1, "meshes built by one change of gear")
	assert_same(rig._mesh.mesh, SkaterBodyMesh.shared_mesh(GearModelRegistry.TUCK_FULL, false,
			GearModelRegistry.TONGUE_FLOPPED), "wears the gear it was given, in his own gloves")


func test_a_right_handed_skater_is_built_in_his_own_gloves() -> void:
	var skater: Skater = (load("res://Scenes/Skater.tscn") as PackedScene).instantiate()
	skater.is_left_handed = false
	add_child_autofree(skater)
	var top_right: bool = skater.shoulder.position.x >= 0.0
	assert_false(top_right, "his top hand is his left")
	assert_same(skater._connected._mesh.mesh, SkaterBodyMesh.shared_mesh(
			skater.gear_style.jersey_tuck, top_right, skater.gear_style.skate_tongue),
			"spawned in the mesh his first pose asks for")
