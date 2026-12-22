extends GutTest

# The body's baked occlusion (BodyAmbientOcclusion): open faces stay unshaded,
# a face under a near cover darkens, an arm never shades the body, and a zone
# named unshaded stays open.

const _ARM_ZONE: int = 1
const _LID_ZONE: int = 2



# A floor quad at y = 0 facing up, zone 0, with a lid of `lid_zone` facing down
# `gap` above it (no lid where `gap` is negative).
func _floor_alpha(gap: float, lid_zone: int = 0) -> float:
	var mesh := BodyZoneMesh.new()
	mesh.add(_quad(0.0, Vector3.UP, 0.1), 0)
	if gap >= 0.0:
		mesh.add(_quad(gap, Vector3.DOWN, 1.0), lid_zone)
	var arrays: Array = mesh.commit().surface_get_arrays(0)
	BodyAmbientOcclusion.bake(arrays, func(zone: int) -> bool: return zone == _ARM_ZONE,
			func(zone: int) -> bool: return zone == _LID_ZONE)
	return (arrays[Mesh.ARRAY_COLOR] as PackedColorArray)[0].a


# A small quad of the unshaded zone between a floor and a lid 4 cm apart.
func _between_lids_alpha() -> float:
	var mesh := BodyZoneMesh.new()
	mesh.add(_quad(0.02, Vector3.UP, 0.1), _LID_ZONE)
	mesh.add(_quad(0.0, Vector3.UP, 1.0), 0)
	mesh.add(_quad(0.04, Vector3.DOWN, 1.0), 0)
	var arrays: Array = mesh.commit().surface_get_arrays(0)
	BodyAmbientOcclusion.bake(arrays, func(zone: int) -> bool: return zone == _ARM_ZONE,
			func(zone: int) -> bool: return zone == _LID_ZONE)
	return (arrays[Mesh.ARRAY_COLOR] as PackedColorArray)[0].a


func _quad(y: float, normal: Vector3, half: float) -> Array:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(-half, y, -half), Vector3(half, y, -half), Vector3(half, y, half),
		Vector3(-half, y, -half), Vector3(half, y, half), Vector3(-half, y, half)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([normal, normal, normal, normal, normal, normal])
	return arrays


func test_an_open_face_is_unshaded() -> void:
	assert_almost_eq(_floor_alpha(-1.0), 1.0, 1e-4)


func test_a_near_cover_darkens_and_a_far_one_does_not() -> void:
	assert_lt(_floor_alpha(0.02), 0.6)
	assert_almost_eq(_floor_alpha(BodyAmbientOcclusion.REACH_M * 1.5), 1.0, 1e-4)
	assert_gte(_floor_alpha(0.0), BodyAmbientOcclusion.FLOOR - 0.01)


func test_an_arm_does_not_shade_the_body() -> void:
	assert_almost_eq(_floor_alpha(0.02, _ARM_ZONE), 1.0, 1e-4)


func test_an_unshaded_zone_stays_open_and_still_covers() -> void:
	assert_lt(_floor_alpha(0.02, _LID_ZONE), 0.6)
	# Shut in between two lids, the zone still reads open.
	assert_almost_eq(_between_lids_alpha(), 1.0, 1e-4)


func test_the_skater_is_shaded_under_his_hem_and_open_across_his_jersey() -> void:
	var arrays: Array = SkaterBodyMesh.shared_mesh(GearModelRegistry.TUCK_NONE).surface_get_arrays(0)
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var zones: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var torso: int = SkaterConnectedMesh.zone(SkaterMeshBuilder.UpperSurface.TORSO)
	var torso_sum: float = 0.0
	var torso_count: int = 0
	var darkest: float = 1.0
	for i: int in colors.size():
		darkest = minf(darkest, colors[i].a)
		if int(round(zones[i].x)) == torso:
			torso_sum += colors[i].a
			torso_count += 1
	assert_lt(darkest, 0.6)
	assert_gt(torso_sum / float(torso_count), 0.9)
