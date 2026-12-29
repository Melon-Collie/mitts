extends GutTest

# NativeBodyAO (native/src/native_body_ao.cpp) against the ray loop it ports,
# BodyAmbientOcclusion's own, on the meshes the game bakes.


func _alphas(bare: bool, native: bool) -> PackedFloat32Array:
	var arrays: Array = SkaterBodyMesh.shared_mesh(GearModelRegistry.TUCK_NONE, true,
			GearModelRegistry.TONGUE_FLOPPED, bare).surface_get_arrays(0)
	BodyAmbientOcclusion.bake(arrays, Callable(SkaterBodyMesh, "_is_arm_zone"),
			Callable(SkaterBodyMesh, "_is_unshaded_zone"), native)
	var out := PackedFloat32Array()
	for c: Color in arrays[Mesh.ARRAY_COLOR] as PackedColorArray:
		out.append(c.a)
	return out


func _assert_parity(bare: bool) -> void:
	if not ClassDB.class_exists(&"NativeBodyAO"):
		NativeParityGuard.report_missing(self, "NativeBodyAO")
		return
	var ref: PackedFloat32Array = _alphas(bare, false)
	var port: PackedFloat32Array = _alphas(bare, true)
	assert_eq(port.size(), ref.size())
	var worst: float = 0.0
	var shaded: int = 0
	for i: int in ref.size():
		worst = maxf(worst, absf(port[i] - ref[i]))
		if ref[i] < 0.999:
			shaded += 1
	assert_gt(shaded, ref.size() / 10, "the reference shades the mesh at all")
	# Half a step of an 8-bit colour: a ray grazing an edge may hit in one and
	# miss in the other, a ray missed outright would move a vertex ten times this.
	assert_lt(worst, 0.002, "worst vertex's difference in shade")


func test_the_native_bake_matches_on_a_gloved_body() -> void:
	_assert_parity(false)


func test_the_native_bake_matches_on_a_bare_handed_body() -> void:
	_assert_parity(true)
