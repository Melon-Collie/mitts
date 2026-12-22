extends GutTest

# The ice crew's door, bay, tunnel and lap are built by four classes off
# shared numbers. These hold the places where they have to agree, and drive
# the crew through a break.

const _WINDOW_S: float = GameRules.INTERMISSION_DURATION - GameRules.INTERMISSION_SETTLE

var _door_open: float = -1.0
var _door_widest: float = 0.0


func _note_door(share: float) -> void:
	_door_open = share
	_door_widest = maxf(_door_widest, share)


func _crew() -> IceResurfacer:
	var crew: IceResurfacer = add_child_autofree(IceResurfacer.new())
	crew.setup(null, _note_door)
	_door_open = -1.0
	_door_widest = 0.0
	return crew


func test_the_wall_is_left_open_exactly_at_the_doorway() -> void:
	var rink: HockeyRink = autofree(HockeyRink.new())
	var stations: Array = rink._stations_with_door(rink._build_perimeter_stations(48))
	var gaps: int = 0
	for i: int in stations.size():
		if not stations[i].get("gap", false):
			continue
		gaps += 1
		var from: Vector2 = stations[i].pos
		var to: Vector2 = stations[(i + 1) % stations.size()].pos
		assert_almost_eq(from.distance_to(to), GameRules.RESURFACER_DOOR_WIDTH, 0.0001)
		assert_almost_eq((from + to) * 0.5,
				Vector2(GameRules.RESURFACER_DOOR_X, -GameRules.RINK_HALF_LENGTH),
				Vector2(0.0001, 0.0001))
	assert_eq(gaps, 1, "one doorway")


func test_no_sponsor_panel_is_laid_over_the_doorway() -> void:
	var rink: HockeyRink = autofree(HockeyRink.new())
	var half_door: float = GameRules.RESURFACER_DOOR_WIDTH * 0.5
	for x: float in [-half_door, 0.0, half_door]:
		assert_true(rink._ad_arc_is_reserved(Vector2(
				GameRules.RESURFACER_DOOR_X + x, -GameRules.RINK_HALF_LENGTH)))


func test_the_open_leaves_stand_inside_the_bay() -> void:
	var rink: HockeyRink = autofree(HockeyRink.new())
	var leaf_reach: float = GameRules.RESURFACER_DOOR_WIDTH * 0.5 + rink.wall_thickness * 0.5
	assert_lt(leaf_reach, ArenaRinksideLayout.RESURFACER_BAY_HALF_WIDTH,
			"a leaf swung open stands in the bay's wall")
	assert_lt(absf(ArenaRinksideLayout.RESURFACER_BAY_CENTER_X)
			+ ArenaRinksideLayout.RESURFACER_BAY_HALF_WIDTH,
			GameRules.RINK_HALF_WIDTH - GameRules.CORNER_RADIUS,
			"the bay runs off the end boards' straight into the corner")
	assert_gt(ArenaRinksideLayout.RESURFACER_BAY_HALF_WIDTH,
			IceResurfacerModel.HULL_WIDTH_M * 0.5 + 0.2)


func test_the_parked_machines_fit_in_the_tunnel() -> void:
	var stands: ArenaStands = autofree(ArenaStands.new())
	var mouth: float = stands.base_outward_offset \
			+ ArenaRinksideLayout.RESURFACER_BAY_ROWS * stands.tread_depth
	var back: float = mouth + ArenaRinksideLayout.RESURFACER_TUNNEL_DEPTH
	# The route measures from the inner face of the boards, the bowl from
	# their centreline.
	var lip: float = GameRules.RINK_HALF_LENGTH - GameRules.INNER_HALF_LENGTH
	for depth: float in ResurfacerRoute.TUNNEL_START_M:
		assert_gt(depth - lip - IceResurfacerModel.NOSE_AHEAD_M, mouth,
				"a waiting machine's nose shows out of the tunnel's mouth")
		assert_lt(depth - lip + IceResurfacerModel.TAIL_BACK_M, back,
				"a waiting machine's tail is through the tunnel's back wall")
	var row_above: float = stands.stands_base_y \
			+ ArenaRinksideLayout.RESURFACER_BAY_ROWS * stands.riser_height
	assert_gt(row_above, ArenaRinksideLayout.RESURFACER_BAY_FLOOR_Y
			+ ArenaRinksideLayout.RESURFACER_TUNNEL_HEIGHT,
			"the tunnel's head is above the row it runs under")


func test_the_bay_is_cut_to_the_ice_and_its_back_row_carries_the_tunnel() -> void:
	var in_bay := Vector2(ArenaRinksideLayout.RESURFACER_BAY_CENTER_X, -33.0)
	var beside := Vector2(ArenaRinksideLayout.RESURFACER_BAY_CENTER_X
			+ ArenaRinksideLayout.RESURFACER_BAY_HALF_WIDTH + 0.5, -33.0)
	var rows: int = ArenaRinksideLayout.RESURFACER_BAY_ROWS
	assert_true(ArenaRinksideLayout.in_resurfacer_bay(rows - 1, in_bay))
	assert_false(ArenaRinksideLayout.in_resurfacer_bay(rows, in_bay), "the row over the tunnel")
	assert_false(ArenaRinksideLayout.in_resurfacer_bay(0, beside))
	assert_false(ArenaRinksideLayout.in_resurfacer_bay(0, Vector2(in_bay.x, 33.0)),
			"only the door's end has one")
	assert_true(ArenaRinksideLayout.in_resurfacer_bay(0, beside,
			ArenaRinksideLayout.RESURFACER_BAY_SEAT_MARGIN + 0.5))


func test_the_crew_is_out_and_back_inside_the_break() -> void:
	var crew: IceResurfacer = _crew()
	crew.start_lap(_WINDOW_S)
	assert_true(crew.visible)
	var out_on_the_ice: bool = false
	var t: float = 0.0
	while crew.visible and t < _WINDOW_S + 5.0:
		crew._process(1.0 / 60.0)
		t += 1.0 / 60.0
		for machine: Node3D in crew.get_children():
			if absf(machine.position.z) < GameRules.INNER_HALF_LENGTH:
				out_on_the_ice = true
				assert_gt(_door_open, 0.99, "a machine is on the ice behind shut doors")
	assert_true(out_on_the_ice)
	assert_lt(t, _WINDOW_S, "the crew is still out when the break ends")
	assert_almost_eq(_door_open, 0.0, 0.0001, "the doors are left open")
	for machine: Node3D in crew.get_children():
		assert_lt(machine.position.z, -GameRules.RINK_HALF_LENGTH - 4.0,
				"a machine is left short of the tunnel")


func test_a_break_cut_short_shuts_the_doors() -> void:
	var crew: IceResurfacer = _crew()
	crew.start_lap(_WINDOW_S)
	for _i: int in 240:
		crew._process(1.0 / 60.0)
	crew.abort()
	var t: float = 0.0
	while crew.visible and t < 5.0:
		crew._process(1.0 / 60.0)
		t += 1.0 / 60.0
	assert_lt(t, 1.0)
	assert_almost_eq(_door_open, 0.0, 0.0001)
	assert_almost_eq(_door_widest, 1.0, 0.0001)


func test_a_break_too_short_to_drive_is_left_alone() -> void:
	var crew: IceResurfacer = _crew()
	crew.start_lap(4.0)
	assert_false(crew.visible)
