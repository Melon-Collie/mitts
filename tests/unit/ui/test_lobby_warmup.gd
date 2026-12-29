extends GutTest

# The lobby's pregame skate, on the real Skater: everybody comes on at the bench,
# laps his own half spaced out, and a roster change moves only who it is about.

const _PhysicsConstants: GDScript = preload("res://Scripts/game/constants.gd")
const _DT: float = _PhysicsConstants.TICK_DURATION

var _warmup: LobbyWarmup = null


func before_each() -> void:
	_warmup = LobbyWarmup.new()
	add_child_autofree(_warmup)
	_warmup.set_physics_process(false)


func _look(player_name: String) -> PlayerLook:
	var look := PlayerLook.new()
	look.player_name = player_name
	return look


func _roster(home: Array, away: Array) -> Dictionary[int, PlayerLook]:
	var looks: Dictionary[int, PlayerLook] = {}
	for slot: int in home.size():
		looks[LobbySlotKey.encode(0, slot)] = _look(home[slot])
	for slot: int in away.size():
		looks[LobbySlotKey.encode(1, slot)] = _look(away[slot])
	return looks


# Everyone due, stepping on in turn as they do in the lobby, by hand.
func _all_on() -> void:
	while _warmup._players.size() < _warmup._roster.size():
		_warmup._step_on()
		for player: LobbyWarmup.Player in _warmup._players.values():
			player.controller.set_physics_process(false)
			player.skater.set_physics_process(false)
		_skate(LobbyWarmup._STEP_ON_EVERY_S)


func _skate(seconds: float, each_tick: Callable = Callable()) -> void:
	for _i: int in int(seconds / _DT):
		_warmup._time_s += _DT
		for player: LobbyWarmup.Player in _warmup._players.values():
			player.controller._physics_process(_DT)
			player.skater._physics_process(_DT)
		if each_tick.is_valid():
			each_tick.call()


func _named(player_name: String) -> LobbyWarmup.Player:
	for key: String in _warmup._players:
		if key.begins_with(player_name + "#"):
			return _warmup._players[key]
	return null


func test_both_teams_lap_their_own_half_spaced_out() -> void:
	_warmup.set_players(_roster(["A", "B", "C", "D", "E"], ["F", "G", "H", "I", "J"]), 0, 1)
	_all_on()
	_skate(1.0)
	var worst: Dictionary[String, float] = {"half": INF, "gap": INF, "slow": INF, "fast": 0.0,
			"boards": INF, "net": INF}
	_skate(16.0, func() -> void:
		var at: Array[Vector2] = []
		for p: LobbyWarmup.Player in _warmup._players.values():
			var pos: Vector3 = p.skater.global_position
			var own: float = 1.0 if p.controller.team_id == 0 else -1.0
			worst.half = minf(worst.half, pos.z * own)
			worst.boards = minf(worst.boards, GameRules.INNER_HALF_WIDTH - absf(pos.x))
			worst.slow = minf(worst.slow, p.skater.velocity.length())
			worst.fast = maxf(worst.fast, p.skater.velocity.length())
			worst.net = minf(worst.net, Vector2(pos.x, pos.z).distance_to(
					Vector2(0.0, own * GameRules.GOAL_LINE_Z)))
			for other: Vector2 in at:
				worst.gap = minf(worst.gap, other.distance_to(Vector2(pos.x, pos.z)))
			at.append(Vector2(pos.x, pos.z)))
	gut.p(str(worst))
	assert_gt(worst.half, 1.0, "his own side of center")
	assert_gt(worst.gap, 1.5, "nobody skates through anybody")
	assert_gt(worst.boards, 1.0, "off the boards")
	assert_gt(worst.net, 1.6, "clear of the net")
	assert_gt(worst.slow, 2.0, "nobody stalls")
	assert_lt(worst.fast, 9.0, "a warm-up, not a race")


func test_the_same_roster_again_keeps_every_skater() -> void:
	_warmup.set_players(_roster(["A", "B"], ["C"]), 0, 1)
	_all_on()
	var bo: Skater = _named("B").skater
	_warmup.set_players(_roster(["B", "D"], ["C"]), 0, 1)
	assert_same(_named("B").skater, bo)
	assert_null(_named("A"))
	assert_eq(_warmup._going_off.size(), 1)


func test_changing_sides_changes_the_sweater_and_the_half() -> void:
	_warmup.set_players(_roster(["A"], []), 0, 1)
	_all_on()
	_skate(8.0)
	var skater: Skater = _named("A").skater
	assert_gt(skater.global_position.z, 0.0)
	_warmup.set_players(_roster([], ["A"]), 0, 1)
	assert_same(_named("A").skater, skater)
	assert_eq(_named("A").club, 1)
	_skate(12.0)
	assert_lt(skater.global_position.z, 0.0)


func test_whoever_leaves_goes_off_at_the_bench() -> void:
	_warmup.set_players(_roster(["A"], ["B"]), 0, 1)
	_all_on()
	_skate(8.0)
	var gone: Array[LobbyWarmup.Player] = [_named("A"), _named("B")]
	_warmup.set_players(_roster([], []), 0, 1)
	for player: LobbyWarmup.Player in gone:
		var took: float = 0.0
		while not player.controller.is_off() and took < 20.0:
			player.controller._physics_process(_DT)
			player.skater._physics_process(_DT)
			took += _DT
		gut.p("off after %.1f s" % took)
		assert_lt(took, 12.0, "reaches the gate rather than circling it")
	for _i: int in 2:
		_warmup._physics_process(_DT)
	assert_eq(_warmup._going_off.size(), 0)
	await get_tree().process_frame
	assert_false(is_instance_valid(gone[0].skater))


func test_two_players_alike_are_two_skaters() -> void:
	_warmup.set_players(_roster(["A", "A"], []), 0, 1)
	_all_on()
	assert_eq(_warmup._players.size(), 2)
