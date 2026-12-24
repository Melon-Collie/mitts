extends GutTest

# The FigurePoses as a figure strikes them, over the builds and both shots:
# hands inside their arms' reach, the ones on the stick on its shaft, a planted
# blade on the ice, and one shot the mirror of the other.

const _ARMS: Array[Array] = [
	[SkaterMeshBuilder.UpperBone.TOP_UPPER_ARM, SkaterMeshBuilder.UpperBone.TOP_FOREARM,
			SkaterMeshBuilder.UpperBone.TOP_HAND],
	[SkaterMeshBuilder.UpperBone.BOTTOM_UPPER_ARM, SkaterMeshBuilder.UpperBone.BOTTOM_FOREARM,
			SkaterMeshBuilder.UpperBone.BOTTOM_HAND]]


func _builds() -> Array[PlayerAttributes]:
	return [PlayerAttributes.neutral(),
		PlayerAttributes.new(PlayerAttributes.HEIGHT_MIN, 170, 1, 1, 1, 0),
		PlayerAttributes.new(PlayerAttributes.HEIGHT_MAX, 260, 1, 1, 1, 2)]


func _figure(pose: int, attrs: PlayerAttributes, left: bool) -> LockerMannequin:
	var figure := LockerMannequin.new()
	figure.pose = pose
	add_child_autofree(figure)
	figure.apply(attrs, GearStyleConfig.new(), StickTapeConfig.new(),
			TeamColorRegistry.get_colors(0, 0), SkinToneRegistry.DEFAULT_INDEX, left)
	return figure


func _bone(figure: LockerMannequin, bone: int) -> Transform3D:
	return (figure.get("_kit") as FigureKit).skeleton.get_bone_global_pose(bone)


func test_the_hands_are_where_the_stance_puts_them() -> void:
	for pose: int in range(FigurePoses.Pose.READY + 1, FigurePoses.count()):
		var stance: FigureStance = FigureStance.of(pose)
		assert_not_null(stance, "pose %d has a stance" % pose)
		for attrs: PlayerAttributes in _builds():
			var figure: LockerMannequin = _figure(pose, attrs, false)
			var heel: Vector3 = figure.get("_shaft_heel")
			var up: Vector3 = figure.get("_shaft_up")
			assert_almost_eq(up.length(), 1.0, 0.001)
			for i: int in 2:
				var upper: Transform3D = _bone(figure, _ARMS[i][0])
				var hand: Vector3 = _bone(figure, _ARMS[i][2]).origin
				var reach: float = upper.basis.z.length() \
						+ _bone(figure, _ARMS[i][1]).basis.z.length()
				assert_lte((upper * Vector3(0.0, 0.0, 0.5)).distance_to(hand), reach + 0.001,
						"pose %d hand %d is inside its arm's reach" % [pose, i])
				var hold: FigureStance.Hand = stance.top if i == 0 else stance.bottom
				if hold.along >= 0.0:
					assert_lt((hand - heel).cross(up).length(), 0.002,
							"pose %d hand %d is on the shaft" % [pose, i])


func test_a_planted_blade_is_on_the_ice() -> void:
	for pose: int in FigurePoses.count():
		var stance: FigureStance = FigureStance.of(pose)
		if stance == null or not stance.planted:
			continue
		for attrs: PlayerAttributes in _builds():
			var figure: LockerMannequin = _figure(pose, attrs, true)
			var heel: Vector3 = figure.get("_shaft_heel")
			var rig: Node3D = figure.get("_rig")
			assert_almost_eq((rig.transform * heel).y, 0.042, 0.03, "pose %d heel" % pose)
			assert_almost_eq((figure.get("_stick_root") as Node3D).basis.z.y, 0.0, 0.03,
					"pose %d blade lies flat" % pose)


func test_a_left_shot_mirrors_a_right_one() -> void:
	for pose: int in FigurePoses.count():
		var right: LockerMannequin = _figure(pose, PlayerAttributes.neutral(), false)
		var left: LockerMannequin = _figure(pose, PlayerAttributes.neutral(), true)
		for i: int in 2:
			var r: Vector3 = _bone(right, _ARMS[i][2]).origin
			var l: Vector3 = _bone(left, _ARMS[i][2]).origin
			assert_lt(l.distance_to(Vector3(-r.x, r.y, r.z)), 0.002, "pose %d hand %d" % [pose, i])


# The lineup's stage ends at the panel's heading: a stick carried higher is cut.
func test_a_lineup_pose_keeps_its_stick_under_the_panels_heading() -> void:
	var room: float = (MatchupIntroOverlay._STAGE_HEIGHT - MatchupIntroOverlay._STAGE_GROUND) \
			/ MatchupIntroOverlay._STAGE_PX_PER_M
	for pose: int in FigurePoses.LINEUP:
		for attrs: PlayerAttributes in _builds():
			var figure: LockerMannequin = _figure(pose, attrs, false)
			for part: String in ["_blade", "_shaft", "_knob"]:
				var piece: MeshInstance3D = figure.get(part)
				var top: float = (piece.global_transform * piece.mesh.get_aabb()).end.y
				assert_lt(top, room, "pose %d %s at %d in" % [pose, part, attrs.height])
