extends GutTest

# GoalReplayDriver airing a hit: which man the hard cam is on, and how closely.

const _SKATER: PackedScene = preload("res://Scenes/Skater.tscn")
const _PUCK: PackedScene = preload("res://Scenes/Puck.tscn")
const _HIT_TS: float = 5.0
const _VICTIM: int = 7

var _driver: GoalReplayDriver = null
var _puck: Puck = null
var _records: Dictionary = {}


func before_each() -> void:
	_records = {}
	_puck = _PUCK.instantiate() as Puck
	add_child_autofree(_puck)
	_driver = GoalReplayDriver.new()
	_driver.use_shared_replay_mode = false
	add_child_autofree(_driver)


func after_each() -> void:
	_driver.stop()
	NetworkManager.stop_replay_mode()
	NetworkManager.set_replay_clock(0.0)


func _start() -> void:
	var frames: Array[PackedByteArray] = []
	var timestamps: Array[float] = []
	for i: int in 100:
		var b := PackedByteArray()
		b.resize(WorldStateCodec.WS_HEADER_SIZE + WorldStateCodec.PUCK_BLOCK_SIZE
				+ 1 + WorldStateCodec.GAME_STATE_BLOCK_SIZE)
		frames.append(b)
		timestamps.append(i * 0.1)
	_driver.replay_clip({"frames": frames, "timestamps": timestamps,
			"highlight": Highlight.hit(_HIT_TS, 0, 1, _VICTIM, 6.0, true)},
			WorldStateCodec.new(), _records, _puck, [])


func _stand_up_the_victim() -> void:
	var record := PlayerRecord.new(_VICTIM, 0, false, null)
	record.skater = _SKATER.instantiate() as Skater
	add_child_autofree(record.skater)
	record.skater.global_position = Vector3(8.0, 0.0, 12.0)
	_records[_VICTIM] = record


func _watched() -> Vector3:
	return (_driver.get("_hard_cam") as SpectatorCamera).get("_target_getter").call()


func test_the_hard_cam_goes_to_the_man_stood_up_at_the_takeover() -> void:
	_driver.taking_over.connect(_stand_up_the_victim)
	_start()
	(_driver.get("_stinger") as ReplayStinger).covered.emit()
	var victim: Skater = (_records[_VICTIM] as PlayerRecord).skater
	assert_eq(_watched(), victim.global_position, "from the start, not the puck")
	_driver.set("_virtual_clock", _HIT_TS)
	assert_eq(_watched(), victim.global_position)
	assert_null(_driver.get("_net_cam"))


func test_a_closed_in_camera_frames_the_height_it_was_given() -> void:
	var cam := SpectatorCamera.new()
	add_child_autofree(cam)
	var wide: float = cam._broadcast_fov(22.0)
	cam.close_in(6.0, func() -> float: return 1.0)
	assert_almost_eq(2.0 * 22.0 * tan(deg_to_rad(cam._broadcast_fov(22.0)) / 2.0), 6.0, 0.001)
	cam.close_in(6.0, func() -> float: return 0.0)
	assert_eq(cam._broadcast_fov(22.0), wide)


func test_a_hit_on_somebody_who_has_left_stays_on_the_puck() -> void:
	_start()
	(_driver.get("_stinger") as ReplayStinger).covered.emit()
	_driver.set("_virtual_clock", _HIT_TS)
	assert_eq(_watched(), _puck.global_position)
