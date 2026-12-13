extends GutTest

# A stick swept across the outside of the net follows the cursor round it. It
# used to hang on the side panel's plane where that runs on behind the cage,
# then jump most of the cage's width once the blade's middle cleared the back.
#
# The real controller, standing behind the net, cursor swept through the cage:
# the blade never moves further in a tick than a dangle does, never trails its
# own target, and neither end goes through the twine.

const SKATER_SCENE: PackedScene = preload("res://Scenes/Skater.tscn")
const PUCK_SCENE: PackedScene = preload("res://Scenes/Puck.tscn")
const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const GL: float = GameRules.GOAL_LINE_Z
const SETTLE_TICKS: int = 20
# A 4 m sweep in 150 ticks moves the target under 3 cm a tick. The reach limit
# stops the heel at the twine with the toe a blade's length through it, so the
# blade is held most of that length off its target, and comes back by as much
# in a tick as the toe clears a corner. Hanging on the side panel's plane ended
# in a step of 1.6 m.
const MAX_STEP_M: float = 0.32
const MAX_LAG_M: float = 0.30
# The twine's give, plus the turn of the blade between the resolve and the
# rebuilt arm.
const MAX_INTRUSION_M: float = GameRules.NET_BLADE_MESH_GIVE + 0.03


class GameStateStub:
	extends Node

	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return false

	func get_goalie_boxes() -> PackedFloat32Array:
		return PackedFloat32Array()


# How far `p` is through the twine from outside: 0 when it is not.
func _intrusion(p: Vector3) -> float:
	if absf(p.z) <= GL or p.y > GameRules.NET_HEIGHT:
		return 0.0
	return maxf(minf(NetGeometry.cavity_half_width() - absf(p.x),
			-NetGeometry.back_plane_distance(p)), 0.0)


func _sweep(start: Vector3, cursor_from: Vector3, cursor_to: Vector3, ticks: int,
		native: bool) -> void:
	var skater: Skater = SKATER_SCENE.instantiate() as Skater
	add_child_autofree(skater)
	skater.set_process(false)
	skater.set_physics_process(false)
	var puck: Puck = PUCK_SCENE.instantiate() as Puck
	add_child_autofree(puck)
	puck.set_physics_process(false)
	puck.global_position = Vector3(20.0, 0.0, -20.0)
	var gs := GameStateStub.new()
	add_child_autofree(gs)
	var c := SkaterController.new()
	add_child_autofree(c)
	c.setup(skater, puck, gs)
	c.apply_attributes(PlayerAttributes.neutral())
	c._ik.native_pass_enabled = native
	skater.global_position = Vector3(start.x, GameRules.FACEOFF_SPAWN_HEIGHT, start.z)
	var input := InputState.new()
	var last := Vector3.ZERO
	var worst_step: float = 0.0
	var worst_lag: float = 0.0
	var worst_intrusion: float = 0.0
	for i: int in SETTLE_TICKS + ticks:
		input.delta = DT
		input.host_timestamp += DT
		input.move_vector = Vector2.ZERO
		input.mouse_world_pos = cursor_from.lerp(
				cursor_to, clampf(float(i - SETTLE_TICKS) / float(ticks - 1), 0.0, 1.0))
		skater.capture_prev_blade_contact()
		c._process_input(input, DT)
		skater._physics_process(DT)
		var heel: Vector3 = skater.blade.global_position
		if i > SETTLE_TICKS:
			var forward: Vector3 = -skater.blade.global_transform.basis.z
			forward.y = 0.0
			var toe: Vector3 = heel + forward.normalized() * skater.blade_length
			worst_step = maxf(worst_step, heel.distance_to(last))
			worst_lag = maxf(worst_lag,
					Vector2(heel.x, heel.z).distance_to(Vector2(
					c._ik.last_target_blade_world.x, c._ik.last_target_blade_world.z)))
			worst_intrusion = maxf(worst_intrusion, maxf(_intrusion(heel), _intrusion(toe)))
		last = heel
	skater.free()
	var where: String = "%s → %s%s" % [cursor_from, cursor_to, " (native)" if native else ""]
	assert_lt(worst_step, MAX_STEP_M, "no hop sweeping " + where)
	assert_lt(worst_lag, MAX_LAG_M, "never left hanging sweeping " + where)
	assert_lt(worst_intrusion, MAX_INTRUSION_M, "never through the twine sweeping " + where)


func _sweeps(native: bool) -> void:
	for end_sign: float in [1.0, -1.0]:
		var behind := Vector3(0.0, 0.0, end_sign * (GL + 2.2))
		var left := Vector3(-2.0, 0.0, end_sign * (GL + 0.5))
		var right := Vector3(2.0, 0.0, end_sign * (GL + 0.5))
		_sweep(behind, left, right, 150, native)
		_sweep(behind, right, left, 150, native)
		# Along the back twine itself, from off-centre.
		_sweep(Vector3(0.3, 0.0, end_sign * (GL + 2.0)),
				Vector3(-1.6, 0.0, end_sign * (GL + 0.9)),
				Vector3(1.6, 0.0, end_sign * (GL + 0.9)), 150, native)


func test_a_stick_swept_across_the_back_of_the_net_slides_round_it() -> void:
	_sweeps(false)


func test_the_native_pass_slides_round_it_too() -> void:
	if not ClassDB.class_exists(&"NativeBladePass"):
		NativeParityGuard.report_missing(self, "NativeBladePass")
		return
	_sweeps(true)
