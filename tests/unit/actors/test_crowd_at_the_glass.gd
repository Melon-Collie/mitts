extends GutTest

# The front row sits an arm's length from the glass, and crowd.gdshader reaches
# its hands for the pane rather than through it. The pose is the shader's, so
# whether an arm passes the glass is measured by a renderer
# (ARENA_PREVIEW_WALL_AUDIT=1 .claude/hooks/render-arena.sh); what a
# display-less run can hold is that the shader is told where the rink's wall
# really is, and that the reach it solves lands where it is aimed.


func _crowd(spec: ArenaBowlSpec) -> ArenaCrowd:
	var path := ArenaBowlPath.new(spec)
	return ArenaCrowd.new(spec, path, ArenaBowlRake.new(spec, path))


# A float constant of crowd.gdshader, read from its source.
func _shader_const(constant: String) -> float:
	var source: String = FileAccess.get_file_as_string(ArenaFigureMesh.SHADER_PATH)
	var found: RegExMatch = RegEx.create_from_string(
			"const float %s = ([0-9.]+);" % constant).search(source)
	assert_not_null(found, "crowd.gdshader should declare %s" % constant)
	return found.get_string(1).to_float() if found != null else 0.0


# ── The wall is the rink's ───────────────────────────────────────────────────

func test_the_wall_is_where_the_rink_builds_it() -> void:
	var rink := HockeyRink.new()
	assert_almost_eq(ArenaBowlSpec.GLASS_OUTER, rink.glass_thickness * 0.5, 1e-6,
			"the glass's outer face")
	assert_almost_eq(ArenaBowlSpec.BOARD_OUTER,
			rink.wall_thickness * 0.5 + HockeyRink.CAP_RAIL_PROTRUSION, 1e-6,
			"the cap rail's lip")
	assert_almost_eq(ArenaBowlSpec.BOARD_TOP_Y, rink.wall_height, 1e-6,
			"where the boards end and the glass begins")
	var spec := ArenaBowlSpec.new()
	assert_almost_eq(spec.rink_width, rink.rink_width, 1e-6)
	assert_almost_eq(spec.rink_length, rink.rink_length, 1e-6)
	assert_almost_eq(spec.corner_radius, rink.corner_radius, 1e-6)
	rink.free()


func test_the_crowd_is_told_where_the_wall_is() -> void:
	var spec := ArenaBowlSpec.new()
	spec.rink_width = 20.0
	spec.rink_length = 50.0
	spec.corner_radius = 6.0
	_crowd(spec)
	var mat: ShaderMaterial = ArenaCrowd.shared_material()
	var half: Vector2 = mat.get_shader_parameter("wall_half")
	assert_almost_eq(half.x, 10.0 + ArenaBowlSpec.GLASS_OUTER, 1e-5)
	assert_almost_eq(half.y, 25.0 + ArenaBowlSpec.GLASS_OUTER, 1e-5)
	assert_almost_eq(float(mat.get_shader_parameter("wall_corner_radius")),
			6.0 + ArenaBowlSpec.GLASS_OUTER, 1e-5)
	assert_almost_eq(float(mat.get_shader_parameter("wall_board_top_y")),
			ArenaBowlSpec.BOARD_TOP_Y, 1e-5)
	assert_almost_eq(float(mat.get_shader_parameter("wall_board_out")),
			ArenaBowlSpec.BOARD_OUTER - ArenaBowlSpec.GLASS_OUTER, 1e-5)
	_crowd(ArenaBowlSpec.new())


func test_the_front_row_can_reach_the_glass_and_the_second_cannot() -> void:
	# Who pounds on the glass and who throws their arms up behind them.
	var wall_reach: float = _shader_const("WALL_REACH")
	var spec := ArenaBowlSpec.new()
	var rake := ArenaBowlRake.new(spec, ArenaBowlPath.new(spec))
	for stature: float in [ArenaFigureMesh.SEATED_STATURE_MIN, ArenaFigureMesh.SEATED_STATURE_MAX]:
		var scale: float = ArenaFigureMesh.seated_scale(stature)
		var front: float = rake.lower_row_offset(0) + rake.seat_inset() - ArenaBowlSpec.GLASS_OUTER
		var second: float = rake.lower_row_offset(1) + rake.seat_inset() - ArenaBowlSpec.GLASS_OUTER
		assert_lt(front / scale, wall_reach, "a front-row fan is at the glass")
		assert_gt(second / scale, wall_reach, "a second-row fan is not")


func test_staff_have_no_wall() -> void:
	# The rinkside staff stand inside the boards' line at the benches; a wall
	# written to their material would fold their arms against it.
	var mat: ShaderMaterial = ArenaFigureMesh.new_material()
	assert_null(mat.get_shader_parameter("wall_half"),
			"a figure material starts with the shader's own zero: no wall")


func test_a_bang_carries_its_startle() -> void:
	var crowd: ArenaCrowd = _crowd(ArenaBowlSpec.new())
	crowd.set_bang(Vector3(13.0, 1.35, 4.0), 0.8, 0.6)
	var mat: ShaderMaterial = ArenaCrowd.shared_material()
	assert_eq(mat.get_shader_parameter("bang_pos"), Vector3(13.0, 1.35, 4.0))
	assert_almost_eq(float(mat.get_shader_parameter("bang")), 0.8, 1e-6)
	assert_almost_eq(float(mat.get_shader_parameter("bang_startle")), 0.6, 1e-6)
	crowd.set_bang(Vector3.ZERO, 0.0, 0.0)


# ── The reach ────────────────────────────────────────────────────────────────
# crowd.gdshader's bearing, reach_turns and turn_x, copied, in the figure's
# (y, z) plane.

func _bearing(v: Vector2) -> float:
	return atan2(-v.y, -v.x)


func _yz(v: Vector3) -> Vector2:
	return Vector2(v.y, v.z)


func _reach_turns(target: Vector2) -> Vector2:
	var shoulder: Vector2 = _yz(ArenaFigureMesh.SHOULDER)
	var elbow: Vector2 = _yz(ArenaFigureMesh.ELBOW)
	var hand: Vector2 = _yz(ArenaFigureMesh.HAND)
	var upper: float = elbow.distance_to(shoulder)
	var fore: float = hand.distance_to(elbow)
	var to: Vector2 = target - shoulder
	var d: float = clampf(to.length(), absf(upper - fore) + 0.001, (upper + fore) * 0.999)
	var aim: float = _bearing(to)
	var upper_at: float = aim - acos(clampf(
			(upper * upper + d * d - fore * fore) / (2.0 * upper * d), -1.0, 1.0))
	var fore_at: float = aim + acos(clampf(
			(fore * fore + d * d - upper * upper) / (2.0 * fore * d), -1.0, 1.0))
	var at_shoulder: float = upper_at - _bearing(elbow - shoulder)
	return Vector2(at_shoulder, fore_at - _bearing(hand - elbow) - at_shoulder)


func _turn_x(v: Vector2, pivot: Vector2, a: float) -> Vector2:
	var d: Vector2 = v - pivot
	return pivot + Vector2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a))


# Where the hand ends up, turned as the shader turns a forearm vertex: about
# the elbow first, then about the shoulder with the rest of the arm.
func _hand_after(turns: Vector2) -> Vector2:
	var at_elbow: Vector2 = _turn_x(_yz(ArenaFigureMesh.HAND), _yz(ArenaFigureMesh.ELBOW), turns.y)
	return _turn_x(at_elbow, _yz(ArenaFigureMesh.SHOULDER), turns.x)


func test_reaching_for_where_the_hand_rests_moves_nothing() -> void:
	var turns: Vector2 = _reach_turns(_yz(ArenaFigureMesh.HAND))
	assert_almost_eq(turns.x, 0.0, 1e-4, "the shoulder stays")
	assert_almost_eq(turns.y, 0.0, 1e-4, "the elbow stays")


func test_the_hand_lands_where_it_reaches() -> void:
	var shoulder: Vector2 = _yz(ArenaFigureMesh.SHOULDER)
	for rise: float in [-0.2, -0.05, 0.07, 0.2]:
		for forward: float in [0.11, 0.18, 0.25]:
			var target := Vector2(shoulder.x + rise, -forward)
			var landed: Vector2 = _hand_after(_reach_turns(target))
			assert_almost_eq(landed.distance_to(target), 0.0, 1e-4,
					"a palm reached for %v should land there" % target)


func test_a_reach_past_the_arm_points_at_it_and_stops_short() -> void:
	var shoulder: Vector2 = _yz(ArenaFigureMesh.SHOULDER)
	var target := Vector2(shoulder.x + 0.3, -0.6)
	var landed: Vector2 = _hand_after(_reach_turns(target))
	assert_lt(-landed.y, 0.6, "the hand stops short of a wall it cannot reach")
	assert_almost_eq((landed - shoulder).normalized().dot((target - shoulder).normalized()),
			1.0, 1e-3, "pointing at it")


# ── Cull bounds ──────────────────────────────────────────────────────────────

func test_pose_bounds_hold_a_startled_fan() -> void:
	# Arms anywhere, leaning back about the hips by any share of the lean: the
	# shader eases it in up the trunk.
	var bounds: AABB = ArenaFigureMesh.crowd_pose_bounds().grow(0.0001)
	var hips: Vector3 = ArenaFigureMesh.HIP * Vector3(0.0, 1.0, 1.0)
	var points := PackedVector3Array()
	points.append_array(ArenaFigureMesh.head_mesh().surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	var arrays: Array = ArenaFigureMesh.seated_body_mesh().surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	for i: int in verts.size():
		var part: float = uvs[i].x
		if part == ArenaFigureMesh.PART_LEG:
			continue
		var v: Vector3 = verts[i]
		if part != ArenaFigureMesh.PART_BODY:
			var shoulder: Vector3 = ArenaFigureMesh.SHOULDER * Vector3(signf(v.x), 1.0, 1.0)
			for raise: float in [0.0, 1.6, 2.9, -1.2]:
				points.append(shoulder + Basis(Vector3.RIGHT, raise) * (v - shoulder))
		else:
			points.append(v)
	for v: Vector3 in points:
		for share: float in [0.3, 0.7, 1.0]:
			var lean := Basis(Vector3.RIGHT, ArenaFigureMesh.STARTLE_LEAN * share)
			assert_true(bounds.has_point(hips + lean * (v - hips)),
					"a startled fan's %v should stay in bounds" % v)
