extends GutTest

# The press is laid by both bodies of a pair, on the host and again on a client
# in its live step and its reconcile replay, so every one of them must read the
# other body at one instant (Scripts/networking/CLAUDE.md, the body-contact
# rule):
# - the host's controllers run in scene order, and which runs first must not
#   change the press;
# - a client's live step reads the other body from the forecast its replay
#   does, not from the node drawn on screen.

const SKATER_SCENE: PackedScene = preload("res://Scenes/Skater.tscn")


func _carry_spec() -> PressHarness.Spec:
	var s := PressHarness.Spec.new()
	s.man_brake = true
	s.attacker = "skate commit"
	return s


func test_the_host_presses_the_same_whichever_controller_runs_first() -> void:
	var first := PressHarness.new(self)
	var a: PressHarness.Result = first.run(_carry_spec(), 0.5)
	var second := PressHarness.new(self)
	second.attacker_first = true
	var b: PressHarness.Result = second.run(_carry_spec(), 0.5)
	assert_gt(a.gave, 0.01, "the braking man gave ground, so the press ran")
	for k: int in a.man_at.size():
		if not a.man_at[k].is_equal_approx(b.man_at[k]):
			fail_test("tick %d: the man at %s or %s by controller order" % [k, a.man_at[k],
					b.man_at[k]])
			return
	pass_test("one trajectory")


# A client's live step, not replaying: the man's forecast is touching, while his
# node is drawn 30 cm off.
func test_a_clients_live_step_reads_the_forecast_partner() -> void:
	var me: Skater = _still_skater()
	var man: Skater = _still_skater()
	man.press_cfg = SkaterMovementRules.league_config()
	var reach: float = me.collision_radius() + man.collision_radius()
	man.global_position = Vector3(0.0, 0.0, reach + 0.3)
	var remote := RemoteController.new()
	autofree(remote)
	remote.skater = man
	var buffered := BufferedSkaterState.new()
	buffered.state = SkaterNetworkState.new()
	buffered.state.position = Vector3(0.0, 0.0, reach)
	buffered.state.brake_intent = true
	remote._state_buffer.append(buffered)
	var forecast := ContactForecast.new(remote)
	forecast.begin()
	var ctrl := LocalController.new()
	autofree(ctrl)
	ctrl.skater = me
	ctrl._is_host = false
	var forecasts: Array[ContactForecast] = [forecast]
	ctrl.set_forecasts_provider(func() -> Array[ContactForecast]: return forecasts)
	ctrl._collect_forecasts()
	var out := PressBody.new()
	assert_true(ctrl._find_press_partner(1.0, out), "touching where the forecast has him")
	assert_eq(out.position, buffered.state.position)
	assert_true(out.braking, "and as the snapshot has him: dug in")


func _still_skater() -> Skater:
	var skater: Skater = SKATER_SCENE.instantiate() as Skater
	add_child_autofree(skater)
	skater.set_physics_process(false)
	skater.set_process(false)
	return skater
