extends GutTest

# The ice crew's route, measured: what it cleans, what it clears and when.

const _HALF_W: float = GameRules.INNER_HALF_WIDTH
const _HALF_L: float = GameRules.INNER_HALF_LENGTH
const _RADIUS: float = GameRules.CORNER_RADIUS - (GameRules.RINK_HALF_WIDTH - GameRules.INNER_HALF_WIDTH)
const _DOOR := Vector2(GameRules.RESURFACER_DOOR_X, -GameRules.RINK_HALF_LENGTH)
const _DURATION_S: float = 17.0
const _HULL_HALF_M: float = IceResurfacerModel.HULL_WIDTH_M * 0.5

var _crew: Array[ResurfacerRoute] = []


func before_all() -> void:
	_crew = ResurfacerRoute.build_crew(_HALF_W * 2.0, _HALF_L * 2.0, _RADIUS,
			_DOOR, _DURATION_S)


# Distance from (x, z) in to the boards; negative outside them.
func _inside_by(p: Vector2) -> float:
	var ax: float = absf(p.x)
	var az: float = absf(p.y)
	var cx: float = _HALF_W - _RADIUS
	var cz: float = _HALF_L - _RADIUS
	if ax > cx and az > cz:
		return _RADIUS - Vector2(ax - cx, az - cz).length()
	return minf(_HALF_W - ax, _HALF_L - az)


func _in_door_mouth(p: Vector2) -> bool:
	return absf(p.x - _DOOR.x) < GameRules.RESURFACER_DOOR_WIDTH * 0.5 \
			and p.y < -_HALF_L + ResurfacerRoute.DOOR_RUN_M + 1.0


func test_the_crew_cleans_the_whole_sheet() -> void:
	var cell: float = 0.25
	var nx: int = ceili(_HALF_W * 2.0 / cell)
	var nz: int = ceili(_HALF_L * 2.0 / cell)
	var cleaned := PackedByteArray()
	cleaned.resize(nx * nz)
	var reach: float = ResurfacerRoute.wipe_width(_HALF_W * 2.0) * 0.5
	var span: int = ceili(reach / cell)
	for route: ResurfacerRoute in _crew:
		for p: Vector2 in route.points:
			var ix: int = floori((p.x + _HALF_W) / cell)
			var iz: int = floori((p.y + _HALF_L) / cell)
			for dz: int in range(-span, span + 1):
				for dx: int in range(-span, span + 1):
					var x: int = ix + dx
					var z: int = iz + dz
					if x < 0 or z < 0 or x >= nx or z >= nz:
						continue
					var centre := Vector2((x + 0.5) * cell - _HALF_W, (z + 0.5) * cell - _HALF_L)
					if centre.distance_to(p) <= reach:
						cleaned[z * nx + x] = 1
	var ice: int = 0
	var missed: int = 0
	for z: int in nz:
		for x: int in nx:
			var centre := Vector2((x + 0.5) * cell - _HALF_W, (z + 0.5) * cell - _HALF_L)
			if _inside_by(centre) < 0.0:
				continue
			ice += 1
			if cleaned[z * nx + x] == 0:
				missed += 1
	var share: float = float(missed) / float(ice)
	gut.p("uncleaned: %.2f%% of %d cells" % [share * 100.0, ice])
	assert_lt(share, 0.01, "the rings leave ice uncleaned")


func test_no_hull_leaves_the_ice_but_through_the_door() -> void:
	for route: ResurfacerRoute in _crew:
		var worst: float = INF
		for p: Vector2 in route.points:
			if _in_door_mouth(p):
				continue
			worst = minf(worst, _inside_by(p))
		assert_gt(worst, _HULL_HALF_M, "a machine's side passes through the boards")


func test_each_machine_starts_and_ends_in_the_tunnel() -> void:
	for i: int in _crew.size():
		var route: ResurfacerRoute = _crew[i]
		var first: Vector2 = route.points[0]
		var last: Vector2 = route.points[route.points.size() - 1]
		assert_almost_eq(first.x, _DOOR.x, 0.001)
		assert_almost_eq(last.x, _DOOR.x, 0.001)
		assert_almost_eq(first.y, -_HALF_L - ResurfacerRoute.TUNNEL_START_M[i], 0.001)
		assert_almost_eq(last.y, -_HALF_L - ResurfacerRoute.TUNNEL_END_M[i], 0.001)
	assert_almost_eq(maxf(_crew[0].duration(), _crew[1].duration()), _DURATION_S, 0.001)


func test_the_machines_keep_clear_of_each_other() -> void:
	var closest: float = INF
	var fastest: float = 0.0
	var t: float = 0.0
	while t < _DURATION_S:
		var a: Vector2 = _crew[0].point_at(_crew[0].arc_at(t))
		var b: Vector2 = _crew[1].point_at(_crew[1].arc_at(t))
		closest = minf(closest, a.distance_to(b))
		fastest = maxf(fastest, (_crew[0].arc_at(t + 0.02) - _crew[0].arc_at(t)) / 0.02)
		t += 0.02
	gut.p("closest %.2f m, cruising %.1f m/s, drives %.0f m and %.0f m" % [
			closest, fastest, _crew[0].length(), _crew[1].length()])
	assert_gt(closest, 4.5, "the two machines come within a hull of each other")


func test_a_door_elsewhere_mirrors_the_route() -> void:
	var mirrored: Array[ResurfacerRoute] = ResurfacerRoute.build_crew(
			_HALF_W * 2.0, _HALF_L * 2.0, _RADIUS, Vector2(-_DOOR.x, -_DOOR.y), _DURATION_S)
	for i: int in [0, 40, 400]:
		assert_almost_eq(mirrored[0].points[i], -_crew[0].points[i], Vector2(0.001, 0.001))
