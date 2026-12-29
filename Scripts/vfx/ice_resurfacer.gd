class_name IceResurfacer
extends Node3D

# The intermission's ice crew: two resurfacers out of the tunnel behind the
# end boards, round the whole sheet on ResurfacerRoute and back in before the
# next faceoff. Cosmetic and local: each peer runs its own crew off its own
# signals, nothing is networked and the machines never touch the sim.
#
# The towel behind each machine erases skate scratches as it goes
# (IceScratchMap.queue_wipe_segment), so the wipe every period start gets
# begins on screen as resurfacing. HockeyRink builds and wires it.
#
# The break is far shorter than a real flood, so the lap is driven at several
# times a real machine's speed: a time lapse of the crew's pattern.

# The doors start to swing this long before the lead machine rolls, so its
# nose meets an open doorway.
const _DOOR_LEAD_S: float = 0.45
const _DOOR_SWING_S: float = 0.6
# The doors are shut this long before the window closes.
const _WINDOW_MARGIN_S: float = 0.4
# A break shorter than this is not driven at all.
const _SHORTEST_LAP_S: float = 8.0
# Rear axle to where the tail has cleared the doors' swing on the way in.
const _DOOR_CLEAR_M: float = IceResurfacerModel.NOSE_AHEAD_M + GameRules.RESURFACER_DOOR_WIDTH * 0.5
const _ABORT_FADE_S: float = 0.5
const _BEACON_PERIOD_S: float = 0.4
# How far ahead of the front axle the wheels are steered toward.
const _STEER_LOOKAHEAD_M: float = 1.5

var _scratch_map: IceScratchMap = null
var _set_door_open: Callable = Callable()
var _half_length: float = GameRules.RINK_HALF_LENGTH
var _wipe_width: float = 0.0

var _machines: Array[IceResurfacerModel] = []
var _routes: Array[ResurfacerRoute] = []
var _prev_towel := PackedVector3Array()
var _built_for_s: float = -1.0

var _active: bool = false
var _elapsed: float = 0.0
var _doors_shut_at: float = 0.0
var _abort_at: float = -1.0
var _beacon_clock: float = 0.0
var _beacon_lit: bool = false


# `set_door_open` takes how far the rink's resurfacer doors stand open, 0..1.
func setup(scratch_map: IceScratchMap, set_door_open: Callable) -> void:
	_scratch_map = scratch_map
	_set_door_open = set_door_open
	_wipe_width = ResurfacerRoute.wipe_width(GameRules.INNER_HALF_WIDTH * 2.0)
	_prev_towel.resize(ResurfacerRoute.FIRST_RING.size())
	for _i: int in ResurfacerRoute.FIRST_RING.size():
		var machine := IceResurfacerModel.new()
		add_child(machine)
		_machines.append(machine)
	visible = false
	set_process(false)


# The engine turns processing on as a node with a _process enters the tree,
# whatever setup() left it at before that.
func _ready() -> void:
	set_process(_active)


# Drive the lap inside `window_seconds`, the intermission band's window.
func start_lap(window_seconds: float) -> void:
	var lap_s: float = window_seconds - _DOOR_LEAD_S - _DOOR_SWING_S - _WINDOW_MARGIN_S
	if _active or lap_s < _SHORTEST_LAP_S:
		return
	_build_routes(lap_s)
	_active = true
	_elapsed = 0.0
	_abort_at = -1.0
	_beacon_clock = 0.0
	# Shut once the last machine's tail is through, each on its way back in.
	_doors_shut_at = 0.0
	for i: int in _routes.size():
		var route: ResurfacerRoute = _routes[i]
		_doors_shut_at = maxf(_doors_shut_at, _DOOR_LEAD_S + route.time_at(
				route.length() - ResurfacerRoute.TUNNEL_END_M[i] + _DOOR_CLEAR_M))
	for i: int in _machines.size():
		_machines[i].set_fade(0.0)
		_place(i, 0.0)
		_prev_towel[i] = _towel(i)
	visible = true
	set_process(true)


# The break ended early (skip vote, faceoff prep, scene reset): the machines
# fade where they are and the doors shut. Safe to call repeatedly or idle.
func abort() -> void:
	if not _active or _abort_at >= 0.0:
		return
	_abort_at = _elapsed


# Stands the crew `t` seconds into a lap of `window_seconds`, doors and all,
# without running it: what a still render draws.
func pose_at(window_seconds: float, t: float) -> void:
	_build_routes(window_seconds - _DOOR_LEAD_S - _DOOR_SWING_S - _WINDOW_MARGIN_S)
	visible = true
	for i: int in _machines.size():
		_place(i, t - _DOOR_LEAD_S)
	if _set_door_open.is_valid():
		_set_door_open.call(clampf(t / _DOOR_SWING_S, 0.0, 1.0))


func _process(delta: float) -> void:
	_elapsed += delta
	var drive_t: float = _elapsed - _DOOR_LEAD_S
	var faded: float = 0.0
	if _abort_at >= 0.0:
		faded = clampf((_elapsed - _abort_at) / _ABORT_FADE_S, 0.0, 1.0)
	for i: int in _machines.size():
		_place(i, drive_t)
		_machines[i].set_fade(faded)
		var towel: Vector3 = _towel(i)
		# Only on the ice: the tunnel and the bay are concrete.
		if absf(towel.z) < _half_length and absf(_prev_towel[i].z) < _half_length \
				and is_instance_valid(_scratch_map) \
				and towel.distance_squared_to(_prev_towel[i]) > 0.0:
			_scratch_map.queue_wipe_segment(_prev_towel[i], towel, _wipe_width)
		_prev_towel[i] = towel

	_beacon_clock += delta
	if _beacon_clock >= _BEACON_PERIOD_S:
		_beacon_clock = fmod(_beacon_clock, _BEACON_PERIOD_S)
		_beacon_lit = not _beacon_lit
		for i: int in _machines.size():
			_machines[i].set_beacon(_beacon_lit == (i % 2 == 0))

	var shut_from: float = _doors_shut_at if _abort_at < 0.0 else minf(_abort_at, _doors_shut_at)
	var open: float = minf(_elapsed / _DOOR_SWING_S, 1.0 - (_elapsed - shut_from) / _DOOR_SWING_S)
	if _set_door_open.is_valid():
		_set_door_open.call(clampf(open, 0.0, 1.0))
	if _elapsed >= shut_from + _DOOR_SWING_S:
		_active = false
		visible = false
		set_process(false)


func _build_routes(lap_s: float) -> void:
	if is_equal_approx(lap_s, _built_for_s):
		return
	_built_for_s = lap_s
	var lip: float = GameRules.RINK_HALF_WIDTH - GameRules.INNER_HALF_WIDTH
	_routes = ResurfacerRoute.build_crew(
			GameRules.INNER_HALF_WIDTH * 2.0, GameRules.INNER_HALF_LENGTH * 2.0,
			GameRules.CORNER_RADIUS - lip,
			Vector2(GameRules.RESURFACER_DOOR_X, -GameRules.RINK_HALF_LENGTH), lap_s)


# The rear axle rides the route and the front axle is a wheelbase further
# along it, which is how a front-steered machine tracks a line.
func _place(idx: int, drive_t: float) -> void:
	var route: ResurfacerRoute = _routes[idx]
	var arc: float = route.arc_at(drive_t)
	var rear: Vector2 = route.point_at(arc)
	var front: Vector2 = route.point_at(arc + ResurfacerRoute.WHEELBASE_M)
	var ahead: Vector2 = route.point_at(arc + ResurfacerRoute.WHEELBASE_M + _STEER_LOOKAHEAD_M)
	var heading: Vector2 = (front - rear).normalized()
	var machine: IceResurfacerModel = _machines[idx]
	machine.position = Vector3(rear.x, 0.0, rear.y)
	machine.basis = Basis.looking_at(Vector3(heading.x, 0.0, heading.y), Vector3.UP)
	# Vector2 here is (x, z), whose angles run the other way round from a yaw.
	machine.steer(-heading.angle_to(ahead - front))


func _towel(idx: int) -> Vector3:
	var machine: IceResurfacerModel = _machines[idx]
	return machine.position + machine.basis.z * IceResurfacerModel.TOWEL_BACK_M
