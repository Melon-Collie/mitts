extends GutTest

# The jersey's tail below the belt (SkaterHemFlaps) on a real skater: it hangs
# out of the thighs and pants it drapes over, swings back when the skater
# accelerates and comes to rest when he stops, keeps time off camera without
# writing bones, and holds a tucked corner where the waistband has it; and the
# lathe's tail stations are the cloth's (HemFlaps and its port fix them).

const _DT: float = 1.0 / 60.0


func _skater(tuck: int = GearModelRegistry.TUCK_NONE) -> Skater:
	var skater: Skater = (load("res://Scenes/Skater.tscn") as PackedScene).instantiate() as Skater
	add_child_autofree(skater)
	skater.set_process(false)
	skater.set_physics_process(false)
	var gear := GearStyleConfig.new()
	gear.jersey_tuck = tuck
	skater.set_gear_style(gear)
	return skater


func _rig(skater: Skater) -> Skeleton3D:
	return skater.mesh_root.get_node("BodyRig") as Skeleton3D


func _steps(skater: Skater, n: int, on_camera: bool = true) -> void:
	for i: int in n:
		skater._arms.update_hem(_DT, on_camera)


# Mean of the hem points of the columns behind the body (+Z) — the back of the
# sweater, which hangs free; the front rests against the thighs.
func _hem_centre(flaps: SkaterHemFlaps) -> Vector3:
	var points: PackedVector3Array = flaps.hem_points()
	var sum := Vector3.ZERO
	var n: int = 0
	for k: int in flaps.columns:
		if flaps.rest[SkaterHemFlaps.HEM][k].z > 0.05:
			sum += points[k * SkaterHemFlaps.POINTS_PER_COLUMN + 1]
			n += 1
	return sum / float(n)


# Settled at rest with a thigh lifted into the hem, the flaps hang outside every
# collider (to within the fabric margin the solver keeps).
func test_the_flaps_stay_out_of_the_legs_and_pants() -> void:
	var skater: Skater = _skater()
	var rig: Skeleton3D = _rig(skater)
	var leg: int = SkaterBodySkeleton.LEG_BONE_OFFSET + SkaterMeshBuilder.LegBone.LEG_L
	var hip: Transform3D = rig.get_bone_pose(leg)
	rig.set_bone_pose(leg, Transform3D(Basis(Vector3.RIGHT, -1.3), hip.origin))
	var flaps: SkaterHemFlaps = skater._arms._hem
	_steps(skater, 120)
	flaps.colliders().update(rig)
	var tail: Transform3D = rig.get_bone_global_pose(SkaterBodySkeleton.TAIL_BONE)
	var hung: float = 0.0
	for k: int in flaps.columns:
		for station: int in [SkaterHemFlaps.BEND, SkaterHemFlaps.HEM]:
			hung = maxf(hung, flaps.colliders().depth(tail * flaps.rest[station][k]))
	assert_gt(hung, 0.02, "the raised thigh is in the rest drape's way")
	var worst: float = 0.0
	for p: Vector3 in flaps.hem_points():
		worst = maxf(worst, flaps.colliders().depth(p))
	assert_lt(worst, 0.005, "the hem is pushed out of the raised thigh")


# Accelerating along the skater's forward (−Z) leans him forward and throws the
# back of the hem back (+Z is the back); once he stops accelerating it comes
# back to rest.
func test_a_start_throws_the_hem_back_and_it_settles() -> void:
	var skater: Skater = _skater()
	var flaps: SkaterHemFlaps = skater._arms._hem
	_steps(skater, 60)
	var rest: Vector3 = _hem_centre(flaps)
	var forward: Vector3 = skater.upper_body.global_basis * Vector3.FORWARD
	skater.set_balance_tilt(Vector2(forward.x, forward.z) * deg_to_rad(15.0))
	_steps(skater, 30)
	assert_gt(_hem_centre(flaps).z - rest.z, 0.005, "the hem swings back behind its rest")
	skater.set_balance_tilt(Vector2.ZERO)
	_steps(skater, 300)
	assert_almost_eq(_hem_centre(flaps), rest, Vector3.ONE * 2e-3, "and comes back to rest")


# Off camera the drape keeps time but the bones are not written.
func test_off_camera_the_bones_are_left_alone() -> void:
	var skater: Skater = _skater()
	var rig: Skeleton3D = _rig(skater)
	var bone: int = SkaterBodySkeleton.column_bone(0, 1)
	_steps(skater, 10, false)
	assert_eq(rig.get_bone_pose(bone), Transform3D.IDENTITY)
	assert_false(skater._arms._hem.hem_points().is_empty(), "the drape still ran")
	_steps(skater, 1, true)
	assert_ne(rig.get_bone_pose(bone), Transform3D.IDENTITY, "and drawn, it is written")


# A fully tucked tail is held at its tucked rest, inside the pants, whatever
# the skater does.
func test_a_full_tuck_holds_still() -> void:
	var skater: Skater = _skater(GearModelRegistry.TUCK_FULL)
	var flaps: SkaterHemFlaps = skater._arms._hem
	_steps(skater, 30)
	var held: Vector3 = _hem_centre(flaps)
	var forward: Vector3 = skater.upper_body.global_basis * Vector3.FORWARD
	skater.set_balance_tilt(Vector2(forward.x, forward.z) * deg_to_rad(15.0))
	_steps(skater, 30)
	assert_almost_eq(_hem_centre(flaps), held, Vector3.ONE * 1e-4)


func test_the_lathe_tail_stations_are_the_cloths() -> void:
	var belt: int = SkaterMeshBuilder.TORSO_BELT_STATION
	assert_eq(SkaterMeshBuilder.TORSO_HEM_STATION - belt + 1, HemFlaps.STATIONS)
	assert_eq(SkaterMeshBuilder.TORSO_BEND_STATION - belt, HemFlaps.BEND)
	assert_eq(SkaterMeshBuilder.TORSO_HEM_STATION - belt, HemFlaps.HEM)


# A thigh lifted well into the tail, short of through the belt it hangs from,
# and the drape settled on it.
func _thigh_lifted(skater: Skater) -> SkaterHemFlaps:
	var rig: Skeleton3D = _rig(skater)
	var leg: int = SkaterBodySkeleton.LEG_BONE_OFFSET + SkaterMeshBuilder.LegBone.LEG_L
	rig.set_bone_pose(leg, Transform3D(Basis(Vector3.RIGHT, -1.1), rig.get_bone_pose(leg).origin))
	_steps(skater, 120)
	return skater._arms._hem


# A column's (anchor, bend, hem) out of hem_points.
func _column(points: PackedVector3Array, k: int) -> Array[Vector3]:
	var at: int = k * SkaterHemFlaps.POINTS_PER_COLUMN
	return [points[at + 2] * 2.0 - points[at], points[at], points[at + 1]]


# Down a line through the pants at any share of their girth, from over the
# waistband to under the crotch, a point is pushed out by an amount that never
# jumps: an open end is a step of the whole depth there, and a drape lying
# across one snaps back and forth over it.
func test_the_pants_push_a_point_out_without_a_jump() -> void:
	var skater: Skater = _skater()
	var over := SkaterHemColliders.new()
	over.update(_rig(skater))
	var worst: float = 0.0
	for dir: Vector3 in [Vector3.BACK, Vector3.RIGHT, Vector3(0.7, 0.0, -0.7)]:
		for share: float in [0.2, 0.5, 0.8, 0.95]:
			var was: float = -1.0
			var y: float = 0.25
			while y > -0.35:
				var p: Vector3 = over.pelvis * (dir * share * 0.18 + Vector3(0.0, y, 0.0))
				# The thighs are round all over; this is the lathe's own push.
				var pushed: float = 0.0
				if over.depth(p) > 0.0 and p.distance_to(over._closest_on_thigh(0, p)) > 0.2 \
						and p.distance_to(over._closest_on_thigh(1, p)) > 0.2:
					pushed = over.push_out(p, 0.0).distance_to(p)
				if was >= 0.0 and pushed > 0.0:
					worst = maxf(worst, absf(pushed - was))
				was = pushed if pushed > 0.0 else -1.0
				y -= 0.0001
	assert_lt(worst, 0.003, "a tenth of a millimetre down moves the push by millimetres at most")


# The tail's faces are lit by the facing their columns' bones carry, so a bone
# has to turn with the cloth round it: over a lifted thigh every face between
# two columns is drawn within a slant of where its bones say it faces. A bone
# that only points down its own segment keeps facing where it did at rest
# while its neighbours swing the face round.
func test_the_bones_carry_the_cloths_facing() -> void:
	var skater: Skater = _skater()
	var flaps: SkaterHemFlaps = _thigh_lifted(skater)
	var rig: Skeleton3D = _rig(skater)
	var points: PackedVector3Array = flaps.hem_points()
	var widest: float = 0.0
	for k: int in flaps.columns:
		var n: int = (k + 1) % flaps.columns
		var here: Array[Vector3] = _column(points, k)
		var next: Array[Vector3] = _column(points, n)
		for joint: int in 2:
			var upper: int = 0 if joint == 0 else SkaterHemFlaps.BEND
			var lower: int = SkaterHemFlaps.BEND if joint == 0 else SkaterHemFlaps.HEM
			var drawn: Vector3 = (next[joint + 1] - here[joint]).cross(next[joint] - here[joint + 1])
			var bind: Vector3 = (flaps.rest[lower][n] - flaps.rest[upper][k]).cross(
					flaps.rest[upper][n] - flaps.rest[lower][k])
			var carried: Vector3 = \
					rig.get_bone_pose(SkaterBodySkeleton.column_bone(k, joint)).basis * bind \
					+ rig.get_bone_pose(SkaterBodySkeleton.column_bone(n, joint)).basis * bind
			widest = maxf(widest, rad_to_deg(drawn.angle_to(carried)))
	assert_lt(widest, 60.0, "no face is lit from far off where it is drawn")


# However a thigh folds the tail up, the hem stays the far side of square from
# its anchor: folded past it, it tucks under the upper half and stays there.
func test_the_hem_never_folds_back_under() -> void:
	var skater: Skater = _skater()
	var flaps: SkaterHemFlaps = _thigh_lifted(skater)
	var points: PackedVector3Array = flaps.hem_points()
	var tightest: float = INF
	for k: int in flaps.columns:
		var c: Array[Vector3] = _column(points, k)
		var square: float = sqrt(c[0].distance_squared_to(c[1]) + c[1].distance_squared_to(c[2]))
		tightest = minf(tightest, c[0].distance_to(c[2]) - square)
	assert_gt(tightest, -0.01)


# The whole tail thrown up over the trunk, as a hit or a fall throws it, hangs
# again within a second, at a frame rate where the fabric's spring moves it
# least a frame against the ring's spacing.
func test_a_tail_thrown_up_comes_back_down() -> void:
	var skater: Skater = _skater()
	var flaps: SkaterHemFlaps = skater._arms._hem
	_steps(skater, 2)
	var points: PackedVector3Array = flaps.hem_points()
	var bend := PackedVector3Array()
	var hem := PackedVector3Array()
	for k: int in flaps.columns:
		var c: Array[Vector3] = _column(points, k)
		bend.append(c[0] + Vector3.UP * c[0].distance_to(c[1]))
		hem.append(bend[k] + Vector3.UP * c[1].distance_to(c[2]))
	var thrown := PackedVector3Array(bend)
	thrown.append_array(hem)
	thrown.append_array(bend)
	thrown.append_array(hem)
	var dt: float = 1.0 / 300.0
	flaps.set_state(thrown, dt)
	for i: int in 300:
		skater._arms.update_hem(dt, true)
	points = flaps.hem_points()
	var highest: float = -INF
	for k: int in flaps.columns:
		var c: Array[Vector3] = _column(points, k)
		highest = maxf(highest, maxf(c[1].y, c[2].y) - c[0].y)
	assert_lt(highest, 0.0, "every bend and hem hangs below its anchor")


# Off camera the bones are not posed, so the body the cloth swings against is
# the one last drawn; back on camera it must hang on the body as it now is.
func test_drawn_again_after_a_gap_it_hangs_on_the_body_as_posed() -> void:
	var folded := Basis(Vector3.RIGHT, -0.6)
	var torso: int = SkaterMeshBuilder.UpperBone.TORSO
	var seen: Skater = _skater()
	_steps(seen, 120)
	var undrawn_frames: int = int(SkaterHemFlaps.STALE_AFTER_S / _DT) + 2
	_steps(seen, undrawn_frames, false)
	var rig: Skeleton3D = _rig(seen)
	rig.set_bone_pose(torso, Transform3D(folded, rig.get_bone_pose(torso).origin))
	_steps(seen, 1)
	var fresh: Skater = _skater()
	var fresh_rig: Skeleton3D = _rig(fresh)
	fresh_rig.set_bone_pose(torso, Transform3D(folded, fresh_rig.get_bone_pose(torso).origin))
	fresh._arms._hem.restart()
	_steps(fresh, 1)
	var got: PackedVector3Array = seen._arms._hem.hem_points()
	var want: PackedVector3Array = fresh._arms._hem.hem_points()
	var worst: float = 0.0
	for i: int in got.size():
		worst = maxf(worst, got[i].distance_to(want[i]))
	assert_lt(worst, 0.001, "furthest point from a fresh drape on that pose, %.3f m" % worst)
