extends GutTest

# SmartPingCoordinator on real Skater scenes, never ticked: what the local
# player's key says, whom the host finds a ping is for and what it orders, and
# whose pings a machine shows. Peer 1 is the local player (the
# offline NetworkManager's own id), on team 0 with two bots; peer 2 is the
# opponent.

const SKATER_SCENE: PackedScene = preload("res://Scenes/Skater.tscn")
const ME: int = 1
const OPP: int = 2
const BOT_NEAR: int = 10000
const BOT_FAR: int = 10001
const OPEN_ICE := Vector3(6.0, 0.0, 6.0)

var _registry: PlayerRegistry = null
var _pings: SmartPingCoordinator = null
var _cursor: Vector3 = Vector3.INF
var _viewed_carrier: int = -1
var _host_carrier: int = -1
var _out_of_shape: Dictionary[int, bool] = {}
var _orders: Array = []
var _acks: Array = []
# [sender, type, target, addressee] of every ping broadcast.
var _told: Array = []
var _was_host: bool = false
var _showed_teammate_pings: bool = true


func before_each() -> void:
	_was_host = NetworkManager.is_host
	_showed_teammate_pings = PlayerPrefs.teammate_pings_enabled
	NetworkManager.is_host = true
	_registry = PlayerRegistry.new()
	_add(ME, 0, Vector3(0.0, 0.0, 10.0), false).is_local = true
	_add(OPP, 1, Vector3(-5.0, 0.0, 0.0), false)
	_add(BOT_NEAR, 0, Vector3(5.0, 0.0, -5.0), true)
	_add(BOT_FAR, 0, Vector3(-12.0, 0.0, 12.0), true)
	_cursor = Vector3.INF
	_viewed_carrier = -1
	_host_carrier = -1
	_out_of_shape.clear()
	_orders.clear()
	_acks.clear()
	_told.clear()
	_pings = SmartPingCoordinator.new()
	_pings.setup(get_tree(), _registry, func() -> Node3D: return null,
			func() -> Vector3: return _cursor,
			func() -> int: return _viewed_carrier,
			func() -> int: return _host_carrier,
			func(peer_id: int) -> bool: return not _out_of_shape.has(peer_id))
	_pings.ordered.connect(
			func(team: int, type: int, _pinger: int, _target: int, addressee: int) -> void:
				_orders.append([team, type, addressee]))
	NetworkManager.smart_ping_received.connect(_on_told)
	NetworkManager.smart_ping_acknowledged.connect(_on_ack)


func after_each() -> void:
	NetworkManager.smart_ping_acknowledged.disconnect(_on_ack)
	NetworkManager.smart_ping_received.disconnect(_on_told)
	NetworkManager.is_host = _was_host
	PlayerPrefs.teammate_pings_enabled = _showed_teammate_pings


func _on_ack(obeyer: int, pinger: int) -> void:
	_acks.append([obeyer, pinger])


func _on_told(sender: int, type: int, target: int, addressee: int) -> void:
	_told.append([sender, type, target, addressee])


func _add(peer_id: int, team_id: int, at: Vector3, is_bot: bool) -> PlayerRecord:
	var skater: Skater = SKATER_SCENE.instantiate() as Skater
	add_child_autofree(skater)
	skater.set_physics_process(false)
	skater.set_process(false)
	skater.global_position = at
	var rec := PlayerRecord.new(peer_id, 0, false, null)
	rec.skater = skater
	rec.is_bot = is_bot
	_registry._players[peer_id] = rec
	_registry.team_id_by_peer[peer_id] = team_id
	return rec


# ── The local player's key ───────────────────────────────────────────────────

func _tap_says(at: Vector3) -> int:
	_cursor = at
	_pings.begin()
	return _pings.call_on(SmartPingCoordinator.TAP).type


func _pos(peer_id: int) -> Vector3:
	return _registry.get_record(peer_id).skater.global_position


func test_the_ping_is_about_the_carrier_this_machine_sees() -> void:
	# A client: the host's carrier reads loose here for the whole match.
	_viewed_carrier = BOT_NEAR
	_host_carrier = -1
	assert_eq(_tap_says(_pos(ME)), PingRules.Type.PASS_TO_ME)
	assert_eq(_tap_says(_pos(BOT_NEAR)), PingRules.Type.SHOOT)
	_viewed_carrier = OPP
	assert_eq(_tap_says(_pos(OPP)), PingRules.Type.PRESSURE_CARRIER)


func test_the_call_is_about_the_man_under_the_cursor_at_the_press() -> void:
	_viewed_carrier = OPP
	_add(3, 1, Vector3(9.0, 0.0, -12.0), false)
	_cursor = _pos(3)
	_pings.begin()
	_registry.get_record(3).skater.global_position = Vector3(-9.0, 0.0, 20.0)
	_registry.get_record(OPP).skater.global_position = _cursor
	assert_eq(_pings.call_on(PingRules.Wheel.COVER).target_peer, 3,
			"he skated on while the wheel came up")


func test_no_cursor_is_no_ping() -> void:
	_cursor = Vector3.INF
	assert_false(_pings.begin())
	assert_null(_pings.call_on(SmartPingCoordinator.TAP))


func test_a_release_no_press_began_sends_nothing() -> void:
	_cursor = OPEN_ICE
	watch_signals(NetworkManager)
	_pings.end(SmartPingCoordinator.TAP)
	assert_signal_not_emitted(NetworkManager, "smart_ping_requested")


func test_a_held_ping_called_off_is_not_sent_by_its_release() -> void:
	_cursor = OPEN_ICE
	watch_signals(NetworkManager)
	assert_true(_pings.begin())
	assert_true(_pings.is_held())
	_pings.end(SmartPingCoordinator.CALLED_OFF)
	assert_false(_pings.is_held())
	_pings.end(SmartPingCoordinator.TAP)
	assert_signal_not_emitted(NetworkManager, "smart_ping_requested")


func test_the_release_sends_the_call_it_lands_on() -> void:
	NetworkManager._last_smart_ping_ms.clear()
	_cursor = OPEN_ICE
	watch_signals(NetworkManager)
	_pings.begin()
	_pings.end(PingRules.Wheel.CLAIM)
	assert_signal_emitted_with_parameters(NetworkManager, "smart_ping_requested",
			[NetworkManager.local_peer_id(), PingRules.Type.CLAIM_HIM, OPP])


# ── Whom the host finds it is for ────────────────────────────────────────────

func test_the_nearest_bot_is_told_ordered_and_says_so() -> void:
	_pings.on_requested(ME, PingRules.Type.GET_PUCK, -1)
	assert_eq(_told, [[ME, PingRules.Type.GET_PUCK, -1, BOT_NEAR]])
	assert_eq(_orders, [[0, PingRules.Type.GET_PUCK, BOT_NEAR]])
	assert_eq(_acks, [[BOT_NEAR, ME]])


func test_a_bot_in_the_box_is_not_conscripted() -> void:
	_registry.get_record(BOT_NEAR).skater.in_box = true
	_pings.on_requested(ME, PingRules.Type.GET_PUCK, -1)
	assert_eq(_orders, [[0, PingRules.Type.GET_PUCK, BOT_FAR]])


func test_the_bot_with_the_puck_is_not_conscripted() -> void:
	_host_carrier = BOT_NEAR
	_pings.on_requested(ME, PingRules.Type.COVER_HIM, OPP)
	assert_eq(_orders, [[0, PingRules.Type.COVER_HIM, BOT_FAR]])


func test_a_bot_out_of_its_teams_shape_is_passed_over() -> void:
	# Hunting a man for a fight, or a scripted puppet: the brain gives him no
	# role, so an order to him is one nobody carries out.
	_out_of_shape[BOT_NEAR] = true
	_pings.on_requested(ME, PingRules.Type.COVER_HIM, OPP)
	assert_eq(_orders, [[0, PingRules.Type.COVER_HIM, BOT_FAR]])
	assert_eq(_acks, [[BOT_FAR, ME]])


func test_an_order_no_bot_can_take_is_answered_by_nobody() -> void:
	_out_of_shape[BOT_NEAR] = true
	_out_of_shape[BOT_FAR] = true
	_pings.on_requested(ME, PingRules.Type.COVER_HIM, OPP)
	assert_eq(_orders, [[0, PingRules.Type.COVER_HIM, -1]])
	assert_eq(_acks, [])
	_pings.on_requested(ME, PingRules.Type.GET_OPEN, BOT_NEAR)
	assert_eq(_acks, [], "named outright, he still cannot take it")


func test_a_human_teammate_is_told_and_no_bot_answers_for_him() -> void:
	const MATE: int = 7
	_add(MATE, 0, _pos(OPP) + Vector3(1.0, 0.0, 0.0), false)
	_pings.on_requested(ME, PingRules.Type.COVER_HIM, OPP)
	assert_eq(_told, [[ME, PingRules.Type.COVER_HIM, OPP, MATE]])
	assert_eq(_orders, [[0, PingRules.Type.COVER_HIM, MATE]], "the bots cover round him")
	assert_eq(_acks, [])


func test_a_human_sent_to_the_puck_does_not_stand_the_bots_down() -> void:
	const MATE: int = 7
	_add(MATE, 0, Vector3(0.5, 0.0, 0.0), false)
	_pings.on_requested(ME, PingRules.Type.GET_PUCK, -1)
	assert_eq(_told[0][3], MATE)
	assert_eq(_orders, [[0, PingRules.Type.GET_PUCK, -1]])


func test_a_shot_call_is_ordered_but_not_answered() -> void:
	_host_carrier = BOT_NEAR
	_pings.on_requested(ME, PingRules.Type.SHOOT, BOT_NEAR)
	assert_eq(_orders, [[0, PingRules.Type.SHOOT, BOT_NEAR]])
	assert_eq(_acks, [], "his own read can still refuse it")


func test_a_payload_naming_nobody_real_is_dropped() -> void:
	_pings.on_requested(ME, PingRules.Type.COVER_HIM, 999)
	_pings.on_requested(77, PingRules.Type.GET_PUCK, -1)
	assert_eq(_orders, [], "a missing target, a sender on no team")
	assert_eq(_told, [])


# ── The line ─────────────────────────────────────────────────────────────────

func test_the_line_runs_from_whoever_is_told_to_the_man() -> void:
	var me: Skater = _registry.get_record(ME).skater
	var bot: Skater = _registry.get_record(BOT_NEAR).skater
	var opp: Skater = _registry.get_record(OPP).skater
	assert_same(_pings._line_from(me, opp, BOT_NEAR), bot, "cover him")
	assert_same(_pings._line_from(me, opp, ME), me, "I've got him")
	assert_same(_pings._line_from(me, bot, BOT_NEAR), me, "a call at a teammate himself")
	assert_null(_pings._line_from(me, opp, -1), "nobody has it")


# ── Whose pings this machine shows ───────────────────────────────────────────

func test_the_toggle_hides_other_players_pings_and_never_ones_own() -> void:
	assert_true(_pings._shows_pings_from(OPP))
	PlayerPrefs.teammate_pings_enabled = false
	assert_false(_pings._shows_pings_from(BOT_NEAR))
	assert_true(_pings._shows_pings_from(ME))
