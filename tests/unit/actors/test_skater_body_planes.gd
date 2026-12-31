extends GutTest

# The cloth's broad faces (SkaterBodyPlanes): runs of the skin's cells laid in one
# plane, so the grid its bends need does not show.

const _FLAT_M: float = 0.0005
# The body's columns, from the one a step off the back's middle round to the
# back's middle, as each face's first and last.
const _BODY_FACES: Array[Vector2i] = [
	Vector2i(17, 21), Vector2i(1, 3), Vector2i(3, 5), Vector2i(5, 7),
	Vector2i(7, 11), Vector2i(11, 13), Vector2i(13, 15), Vector2i(15, 17),
]


# From the belt to the hem, where nothing cuts the rings, each face is one plane.
func test_the_tails_faces_are_flat() -> void:
	var rings: Array[PackedVector3Array] = []
	for station: int in range(SkaterMeshBuilder.TORSO_BELT_STATION,
			SkaterMeshBuilder.TORSO_HEM_STATION + 1):
		rings.append(SkaterConnectedMesh.tail_ring(station, GearModelRegistry.TUCK_NONE))
	var n: int = SkaterConnectedMesh.TAIL_COLUMNS
	for face: Vector2i in _BODY_FACES:
		var a: Vector3 = rings[0][face.x % n]
		var b: Vector3 = rings[0][face.y % n]
		var c: Vector3 = rings[-1][face.x % n]
		var plane := Plane(a, b, c)
		for ring: PackedVector3Array in rings:
			for k: int in range(face.x, face.y + 1):
				assert_almost_eq(plane.distance_to(ring[k % n]), 0.0, _FLAT_M, "face %s" % face)


# The letters' texels are spread evenly over the columns, so the columns have to be
# about as wide as each other or a number is drawn stretched.
func test_the_columns_are_about_as_wide_as_each_other() -> void:
	var ring: PackedVector3Array = SkaterConnectedMesh.tail_ring(
			SkaterMeshBuilder.TORSO_BELT_STATION, GearModelRegistry.TUCK_NONE)
	var widths := PackedFloat32Array()
	var mean: float = 0.0
	for k: int in SkaterConnectedMesh.TAIL_COLUMNS:
		widths.append(ring[k].distance_to(ring[k + 1]))
		mean += widths[k] / SkaterConnectedMesh.TAIL_COLUMNS
	for w: float in widths:
		assert_almost_eq(w, mean, mean * 0.12)


func test_a_limbs_middles_lie_between_its_corners() -> void:
	var ring := PackedVector2Array()
	for i: int in SkaterConnectedMesh.LIMB_SIDES:
		ring.append(Vector2.from_angle(TAU * i / SkaterConnectedMesh.LIMB_SIDES))
	for first: int in 2:
		var out: PackedVector2Array = SkaterBodyPlanes.six_faces(ring, first)
		for i: int in range(1 - first, out.size(), 2):
			assert_almost_eq(out[i], (out[i - 1] + out[(i + 1) % out.size()]) * 0.5,
					Vector2.ONE * 1e-5)


# A bent elbow ends in a facet: at its middle the back of the ring is level across
# three points, and further back than the bare ring's.
func test_the_elbows_pad_is_flat() -> void:
	var ring := PackedVector2Array()
	for i: int in SkaterConnectedMesh.LIMB_SIDES:
		var phi: float = TAU * i / SkaterConnectedMesh.LIMB_SIDES
		ring.append(Vector2(sin(phi), cos(phi)) * 0.085)
	var out: PackedVector2Array = SkaterBodyPlanes.sleeve_ring(ring, 0.026, 1.0)
	assert_almost_eq(out[0].y, out[1].y, 1e-6)
	assert_almost_eq(out[0].y, out[-1].y, 1e-6)
	assert_gt(out[0].y, ring[0].y)
