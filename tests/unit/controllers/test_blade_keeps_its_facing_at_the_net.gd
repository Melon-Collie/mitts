extends GutTest

# A carrier skating in on the side of the cage, cursor in the net, keeps his
# blade facing the way it was. His hands come nearer the twine than the blade
# is long, and the whole of the net's push carries the heel back under them,
# which faces the blade, lying along the shaft, about.
#
# The real controller, as test_carried_puck_stays_out_of_the_cage.gd stages it.

const SKATER_SCENE: PackedScene = preload("res://Scenes/Skater.tscn")
const PUCK_SCENE: PackedScene = preload("res://Scenes/Puck.tscn")
const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const G: float = GameRules.GOAL_LINE_Z
# The most the blade may turn in a tick (radians). Closing on the net it comes
# round to lie along the twine, a few degrees a tick; facing about is π.
const MAX_TURN: float = 0.5
# How far past the side twine's stop either end may be.
const MAX_INTRUSION_M: float = 0.03
# The approach speed (m/s) above which the jammed carrier's hand creeps in over
# the side twine within the run, and the blade is pushed out of the cage's back.
const JAMMED_HAND_CREEPS_ABOVE: float = 4.0


class GameStateStub:
	extends Node

	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return false


func _skate_at_the_side(speed: float, native: bool) -> void:
	var skater: Skater = SKATER_SCENE.instantiate() as Skater
	add_child_autofree(skater)
	skater.set_process(false)
	skater.set_physics_process(false)
	var puck: Puck = PUCK_SCENE.instantiate() as Puck
	add_child_autofree(puck)
	puck.set_physics_process(false)
	var gs := GameStateStub.new()
	add_child_autofree(gs)
	var c := SkaterController.new()
	add_child_autofree(c)
	c.setup(skater, puck, gs)
	c.apply_attributes(PlayerAttributes.neutral())
	c._ik.native_pass_enabled = native
	var depth: float = 0.75
	skater.global_position = Vector3(3.2, GameRules.FACEOFF_SPAWN_HEIGHT, G + depth)
	skater.set_facing(Vector2(-1.0, 0.0))
	puck.global_position = Vector3(2.0, 0.0, G + depth)
	puck.set_carrier(skater)
	c.has_puck = true
	c._sm.set_state(SkaterStateMachine.State.SKATING_WITH_PUCK)
	var stop: float = NetGeometry.cavity_half_width() - GameRules.NET_BLADE_MESH_GIVE
	var input := InputState.new()
	var last := Vector3.ZERO
	var worst_turn: float = 0.0
	var worst_intrusion: float = 0.0
	var deepest: float = 0.0
	var ticks: int = 0
	for i: int in 120:
		input.delta = DT
		input.host_timestamp += DT
		input.move_vector = Vector2(-1.0, 0.0)
		input.mouse_world_pos = Vector3(0.4, 0.0, G + depth)
		skater.capture_prev_blade_contact()
		c._process_input(input, DT)
		if not c.has_puck:
			break
		ticks += 1
		var forward: Vector3 = -skater.blade.global_transform.basis.z
		forward.y = 0.0
		forward = forward.normalized()
		if i > 0:
			worst_turn = maxf(worst_turn, forward.angle_to(last))
		last = forward
		var heel: Vector3 = skater.blade.global_position
		if skater.global_position.x < 2.0:
			deepest = maxf(deepest, heel.z - G)
		for end: Vector3 in [heel, heel + forward * skater.blade_length]:
			if end.z - G < GameRules.NET_DEPTH - 2.0 * GameRules.NET_BLADE_MESH_GIVE:
				worst_intrusion = maxf(worst_intrusion, stop - end.x)
		# Measured where the pass left the stick, before the body's step carries it.
		if skater.velocity.length() > 0.1:
			skater.velocity = Vector3(-speed, 0.0, 0.0)
		skater._physics_process(DT)
	var who: String = "at %.1f m/s%s" % [speed, " (native)" if native else ""]
	assert_gt(ticks, 60, "he carries it in " + who)
	assert_lt(worst_turn, MAX_TURN, "the blade never faces about " + who)
	assert_lt(worst_intrusion, MAX_INTRUSION_M, "neither end goes through the side twine " + who)
	if speed > JAMMED_HAND_CREEPS_ABOVE:
		pending("the blade goes round behind the cage %s: Melon-Collie/mitts#1023" % who)
	else:
		assert_lt(deepest, depth + 0.1, "and the blade is not carried round behind the cage " + who)


func test_a_carrier_closing_on_the_side_of_the_cage_keeps_his_blade_facing() -> void:
	for speed: float in [2.0, 4.7]:
		_skate_at_the_side(speed, false)


func test_the_native_pass_keeps_it_too() -> void:
	if not ClassDB.class_exists(&"NativeBladePass"):
		NativeParityGuard.report_missing(self, "NativeBladePass")
		return
	for speed: float in [2.0, 4.7]:
		_skate_at_the_side(speed, true)
