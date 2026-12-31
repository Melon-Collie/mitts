extends GutTest

# A dedicated server is a host with no player on it
# (docs/dedicated-server-plan.md). The whole-match check is
# .claude/hooks/probe-headless-host.sh --server; these hold the flag it rides on.

var _saved: Dictionary = {}


func before_each() -> void:
	for field: String in ["is_host", "game_initiated", "is_offline_mode", "is_dedicated_server"]:
		_saved[field] = NetworkManager.get(field)


func after_each() -> void:
	for field: String in _saved:
		NetworkManager.set(field, _saved[field])


func test_a_server_is_a_host_with_nobody_seated() -> void:
	NetworkManager.start_server()
	assert_true(NetworkManager.is_host, "a server simulates")
	assert_true(NetworkManager.is_dedicated_server, "and seats nobody")
	assert_true(NetworkManager.is_offline_mode, "it has no transport until one is attached")


func test_nobody_watching_sees_no_skater() -> void:
	var body := Node3D.new()
	add_child_autofree(body)
	var was: bool = SkaterCameraCull.nobody_watching
	SkaterCameraCull.nobody_watching = false
	assert_true(SkaterCameraCull.sees(body), "with no camera a tool sees every skater")
	SkaterCameraCull.nobody_watching = true
	assert_false(SkaterCameraCull.sees(body), "a server sees none")
	SkaterCameraCull.nobody_watching = was


func test_a_puck_nobody_watches_has_no_effects() -> void:
	var was: bool = SkaterCameraCull.nobody_watching
	for watched: bool in [true, false]:
		SkaterCameraCull.nobody_watching = not watched
		var puck: Puck = ActorSpawner.PUCK_SCENE.instantiate() as Puck
		add_child_autofree(puck)
		assert_eq(puck.has_node("VFX"), watched)
		puck.fire_board_impact_vfx(10.0)
	SkaterCameraCull.nobody_watching = was


func test_a_server_casts_no_skip_vote() -> void:
	NetworkManager.is_dedicated_server = false
	var with_a_player: int = GameManager.call("_total_skip_voters")
	NetworkManager.is_dedicated_server = true
	var as_a_server: int = GameManager.call("_total_skip_voters")
	assert_eq(with_a_player - as_a_server, 1,
			"the host's own vote is the one a server does not have")
