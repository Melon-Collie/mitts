extends GutTest

const _SKATER: PackedScene = preload("res://Scenes/Skater.tscn")

# A body mesh is built and shaded on first use and kept for the process, so one
# nobody draws is paid for at a spawn and never freed.


func test_a_change_of_tuck_and_tongue_builds_one_mesh() -> void:
	var skeleton: Skeleton3D = SkaterBodySkeleton.new_body_skeleton()
	add_child_autofree(skeleton)
	var rig := SkaterConnectedRig.new()
	rig.build(skeleton, null, GearModelRegistry.TUCK_NONE, GearModelRegistry.TONGUE_TUCKED, false)
	var before: int = SkaterBodyMesh._cache.size()
	rig.set_gear(GearModelRegistry.TUCK_FULL, GearModelRegistry.TONGUE_OUT)
	assert_lte(SkaterBodyMesh._cache.size() - before, 1, "meshes built by one change of gear")
	assert_same(rig._mesh.mesh, SkaterBodyMesh.shared_mesh(GearModelRegistry.TUCK_FULL, false,
			GearModelRegistry.TONGUE_OUT), "wears the gear it was given, in his own gloves")


func test_a_right_handed_skater_is_built_in_his_own_gloves() -> void:
	var skater: Skater = _SKATER.instantiate()
	skater.is_left_handed = false
	add_child_autofree(skater)
	var top_right: bool = skater.shoulder.position.x >= 0.0
	assert_false(top_right, "his top hand is his left")
	assert_same(skater._connected._mesh.mesh, SkaterBodyMesh.shared_mesh(
			skater.gear_style.jersey_tuck, top_right, skater.gear_style.skate_tongue),
			"spawned in the mesh his first pose asks for")


# A display figure is built before its gear and its hand are known.
func test_a_figure_dressed_after_its_pose_builds_one_mesh() -> void:
	var host := Node3D.new()
	add_child_autofree(host)
	var kit := FigureKit.new()
	var before: int = SkaterBodyMesh._cache.size()
	kit.build(host, host)
	assert_eq(SkaterBodyMesh._cache.size(), before, "no mesh before it is dressed")
	# What its first pose settles; posing a skeleton nothing has posed is an engine error.
	kit._skin._top_right = false
	var gear := GearStyleConfig.new()
	gear.jersey_tuck = GearModelRegistry.TUCK_FULL
	gear.skate_tongue = GearModelRegistry.TONGUE_OUT
	kit._skin.set_gear(gear.jersey_tuck, gear.skate_tongue)
	assert_lte(SkaterBodyMesh._cache.size() - before, 1, "meshes built for one figure")
	assert_same(kit._skin._mesh.mesh, SkaterBodyMesh.shared_mesh(GearModelRegistry.TUCK_FULL,
			false, GearModelRegistry.TONGUE_OUT), "in the gloves its pose asked for")


func test_a_prebuilt_fight_body_is_the_one_the_gloves_come_off_to() -> void:
	var skater: Skater = _SKATER.instantiate()
	add_child_autofree(skater)
	skater.prebuild_fight_body()
	var built: int = SkaterBodyMesh._cache.size()
	skater.fight_role = FightRules.Role.FIGHTING
	skater._connected._bare = true
	skater._connected._remesh()
	assert_eq(SkaterBodyMesh._cache.size(), built, "the fight builds no mesh")
