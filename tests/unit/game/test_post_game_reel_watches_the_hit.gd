extends GutTest

# PostGameReplayDriver's hard cam through a reel: each clip opens on its own
# subject, the man hit for a hit and the puck for a goal.

const _SKATER: PackedScene = preload("res://Scenes/Skater.tscn")
const _PUCK: PackedScene = preload("res://Scenes/Puck.tscn")
const _VICTIM: int = 7

var _driver: PostGameReplayDriver = null
var _victim: Skater = null
var _puck: Puck = null


func before_each() -> void:
	var registry := PlayerRegistry.new()
	var record := PlayerRecord.new(_VICTIM, 0, false, null)
	_victim = _SKATER.instantiate() as Skater
	add_child_autofree(_victim)
	record.skater = _victim
	registry._players[_VICTIM] = record
	_puck = _PUCK.instantiate() as Puck
	add_child_autofree(_puck)
	_driver = PostGameReplayDriver.new()
	add_child_autofree(_driver)
	_driver.setup(WorldStateCodec.new(), registry, _puck, [])


func after_each() -> void:
	_driver.stop()
	NetworkManager.set_replay_clock(0.0)


func _clip(highlight: Highlight) -> Dictionary:
	var frames: Array[PackedByteArray] = []
	var timestamps: Array[float] = []
	for i: int in 40:
		var b := PackedByteArray()
		b.resize(WorldStateCodec.WS_HEADER_SIZE + WorldStateCodec.PUCK_BLOCK_SIZE
				+ 1 + WorldStateCodec.GAME_STATE_BLOCK_SIZE)
		frames.append(b)
		timestamps.append(highlight.from_ts + i * 0.1)
	return {"frames": frames, "timestamps": timestamps, "highlight": highlight,
			"start_ts": timestamps[0], "end_ts": timestamps[-1]}


func _watched() -> Vector3:
	return (_driver.get("_cam") as SpectatorCamera).get("_target_getter").call()


func test_each_clip_is_on_its_own_subject() -> void:
	_victim.global_position = Vector3(8.0, 0.0, 12.0)
	_driver.start([_clip(Highlight.hit(10.0, 0, 1, _VICTIM, 12.0, true)),
			_clip(Highlight.goal(30.0, 0))] as Array[Dictionary])
	assert_eq(_watched(), _victim.global_position)
	_driver.call("_advance_clip")
	assert_eq(_watched(), _puck.global_position)
	assert_ne(_watched(), _victim.global_position)
