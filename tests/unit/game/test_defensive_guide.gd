extends GutTest

# DefensiveGuide: the host tells each human his own job when it changes, and
# the player's machine turns it into a place on the ice. Peer 1 is the local
# player (the offline NetworkManager's own id), on team 0.

const SKATER_SCENE: PackedScene = preload("res://Scenes/Skater.tscn")
const ME: int = 1
const OPP: int = 2

var _registry: PlayerRegistry = null
var _guide: DefensiveGuide = null
var _duties: Dictionary[int, AIDefensiveDuty] = {}
var _revision: int = 0
var _live: bool = true
var _puck: Node3D = null
var _told: Array[AIDefensiveDuty] = []
var _was_host: bool = false
var _was_enabled: bool = true


func before_each() -> void:
	_was_host = NetworkManager.is_host
	_was_enabled = PlayerPrefs.defensive_guide_enabled
	NetworkManager.is_host = true
	PlayerPrefs.defensive_guide_enabled = true
	_registry = PlayerRegistry.new()
	_add(ME, 0, Vector3(0.0, 0.0, 10.0)).is_local = true
	_add(OPP, 1, Vector3(-5.0, 0.0, 0.0))
	_puck = Node3D.new()
	add_child_autofree(_puck)
	_duties = {}
	_revision = 0
	_live = true
	_told.clear()
	_guide = DefensiveGuide.new()
	_guide.setup(get_tree(), _registry,
			func(team_id: int) -> Dictionary: return _duties if team_id == 0 else {},
			func(_team_id: int) -> int: return _revision,
			func() -> Node3D: return _puck, func() -> bool: return _live)
	NetworkManager.defensive_duty_received.connect(_told.append)


func after_each() -> void:
	NetworkManager.defensive_duty_received.disconnect(_told.append)
	NetworkManager.is_host = _was_host
	PlayerPrefs.defensive_guide_enabled = _was_enabled


func _add(peer_id: int, team_id: int, at: Vector3) -> PlayerRecord:
	var skater: Skater = SKATER_SCENE.instantiate() as Skater
	add_child_autofree(skater)
	skater.set_physics_process(false)
	skater.set_process(false)
	skater.global_position = at
	var rec := PlayerRecord.new(peer_id, 0, false, null)
	rec.skater = skater
	_registry._players[peer_id] = rec
	_registry.team_id_by_peer[peer_id] = team_id
	return rec


func _give_me(duty: AIDefensiveDuty) -> void:
	_duties = {}
	if duty != null:
		_duties[ME] = duty
	_revision += 1
	_guide.tick_host()


func test_a_job_is_sent_once_and_again_when_it_changes() -> void:
	_give_me(AIDefensiveDuty.on_man(OPP))
	_give_me(AIDefensiveDuty.on_man(OPP))
	assert_eq(_told.size(), 1)
	_give_me(AIDefensiveDuty.at_post(Vector3(3.0, 0.0, 4.0)))
	_give_me(AIDefensiveDuty.at_post(Vector3(3.1, 0.0, 4.0)))
	assert_eq(_told.size(), 2, "a post that barely slid is not sent again")
	_give_me(null)
	assert_eq(_told.size(), 3, "and he is told when it is over")
	assert_eq(_told[2].kind, AIDefensiveDuty.Kind.NONE)


func test_a_man_is_followed_where_he_skates() -> void:
	_guide.on_received(AIDefensiveDuty.on_man(OPP))
	var before: Vector3 = _guide._spot()
	assert_true(before.is_finite())
	assert_gt(before.z, -5.0)
	_duties = {}
	_registry.get_record(OPP).skater.global_position = Vector3(8.0, 0.0, 12.0)
	_registry.get_record(OPP).skater.reset_physics_interpolation()
	_registry.get_record(OPP).skater._render_xform_frame = -1
	assert_gt(_guide._spot().x, before.x + 5.0)


func test_nothing_shows_with_the_setting_off_the_play_dead_or_no_job() -> void:
	assert_false(_guide._spot().is_finite(), "no job yet")
	_guide.on_received(AIDefensiveDuty.on_puck())
	assert_true(_guide._spot().is_finite())
	_live = false
	assert_false(_guide._spot().is_finite())
	_live = true
	PlayerPrefs.defensive_guide_enabled = false
	assert_false(_guide._spot().is_finite())


func test_the_arrow_grows_with_the_distance_and_goes_on_arrival() -> void:
	assert_eq(DefensiveArrow.strength(0.5), 0.0)
	assert_eq(DefensiveArrow.strength(DefensiveArrow.NEAR_M), 0.0)
	assert_between(DefensiveArrow.strength(4.0), 0.05, 0.6)
	assert_gt(DefensiveArrow.strength(7.0), DefensiveArrow.strength(4.0))
	assert_eq(DefensiveArrow.strength(30.0), 1.0)


func test_the_arrow_points_from_him_to_the_spot() -> void:
	var spot: Array[Vector3] = [Vector3(20.0, 0.0, 10.0)]
	var me: Skater = _registry.get_record(ME).skater
	var arrow := DefensiveArrow.new()
	arrow.setup(func() -> Skater: return me, func() -> Vector3: return spot[0])
	add_child_autofree(arrow)
	for i: int in 60:
		arrow._process(0.05)
	assert_true(arrow.visible)
	var points: Vector3 = -arrow.global_transform.basis.z.normalized()
	assert_almost_eq(points, Vector3(1.0, 0.0, 0.0), Vector3.ONE * 0.01)
	spot[0] = Vector3.INF
	for i: int in 60:
		arrow._process(0.05)
	assert_false(arrow.visible)


# The base is a chord of the ring: drift, and it floats off it or shows inside.
func test_the_arrows_base_sits_on_the_players_ring() -> void:
	assert_almost_eq(Vector2(DefensiveArrow._HALF_W, DefensiveArrow._BASE_M).length(),
			SkaterHUDCoordinator.RING_OUTER_R, 0.002)
