extends GutTest

# Leaving a match in the middle of a replay. The replay drivers outlive the scene
# and their cameras are freed at the end of the frame, so for the rest of it the
# scene's own camera is gone, theirs is the one left, and the puck they watched is
# out of the tree.

const _PUCK: PackedScene = preload("res://Scenes/Puck.tscn")

var _match: Node3D = null
var _puck: Puck = null


func before_each() -> void:
	_match = Node3D.new()
	add_child_autofree(_match)
	var own := Camera3D.new()
	_match.add_child(own)
	own.make_current()
	_puck = _PUCK.instantiate() as Puck
	_match.add_child(_puck)


func after_each() -> void:
	NetworkManager.stop_replay_mode()
	NetworkManager.set_replay_clock(0.0)


func _clip() -> Dictionary:
	var frames: Array[PackedByteArray] = []
	var timestamps: Array[float] = []
	for i: int in 100:
		var b := PackedByteArray()
		b.resize(WorldStateCodec.WS_HEADER_SIZE + WorldStateCodec.PUCK_BLOCK_SIZE
				+ 1 + WorldStateCodec.GAME_STATE_BLOCK_SIZE)
		frames.append(b)
		timestamps.append(i * 0.1)
	return {"frames": frames, "timestamps": timestamps, "start_ts": 0.0, "end_ts": 9.9,
			"goal_ts": 5.0, "defending_goal_z": 26.0, "events": []}


# The rest of the frame a match is left in, for `cameras` a stopped replay leaves.
func _leave(cameras: Array[SpectatorCamera]) -> void:
	remove_child(_match)
	for cam: SpectatorCamera in cameras:
		assert_true(is_instance_valid(cam), "the control: still here until the frame ends")
		cam.make_current()
	await get_tree().process_frame
	add_child(_match)


func test_a_goal_replay() -> void:
	var driver := GoalReplayDriver.new()
	driver.use_shared_replay_mode = false
	add_child_autofree(driver)
	driver.replay_clip(_clip(), WorldStateCodec.new(), {}, _puck, [])
	(driver.get("_stinger") as ReplayStinger).covered.emit()
	var cameras: Array[SpectatorCamera] = [driver.get("_hard_cam"), driver.get("_net_cam")]
	for cam: SpectatorCamera in cameras:
		assert_true(cam.is_processing())
	driver.stop()
	for cam: SpectatorCamera in cameras:
		assert_false(cam.is_processing(), "reads nothing more")
	await _leave(cameras)


func test_a_reel() -> void:
	var driver := PostGameReplayDriver.new()
	add_child_autofree(driver)
	driver.setup(WorldStateCodec.new(), PlayerRegistry.new(), _puck, [])
	var clips: Array[Dictionary] = [_clip()]
	driver.start(clips)
	var cameras: Array[SpectatorCamera] = [driver.get("_cam")]
	assert_true(cameras[0].is_processing())
	driver.stop()
	assert_false(cameras[0].is_processing(), "reads nothing more")
	await _leave(cameras)
