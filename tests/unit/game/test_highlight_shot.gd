extends GutTest

# HighlightShot — what the reels' hard cam is on as a play airs, and that the man
# hit stays in its frame at the reel's own speed, with no slow motion to let the
# camera catch up.

const _SKATER: PackedScene = preload("res://Scenes/Skater.tscn")
const _PUCK: PackedScene = preload("res://Scenes/Puck.tscn")
const _VICTIM: int = 7
const _HIT_TS: float = 5.0
const _DT: float = 1.0 / 60.0

var _records: Dictionary = {}
var _victim: Skater = null
var _puck: Puck = null
var _play: Highlight = null
var _clock: float = 0.0
var _shot: HighlightShot = null


func before_each() -> void:
	_victim = _SKATER.instantiate() as Skater
	add_child_autofree(_victim)
	_victim.global_position = Vector3(6.0, 0.0, -10.0)
	var record := PlayerRecord.new(_VICTIM, 0, false, null)
	record.skater = _victim
	_records = {_VICTIM: record}
	_puck = _PUCK.instantiate() as Puck
	add_child_autofree(_puck)
	_puck.global_position = Vector3(-9.0, 0.0, 20.0)
	_play = Highlight.hit(_HIT_TS, 0, 1, _VICTIM, 12.0, true)
	_clock = _play.from_ts
	_shot = HighlightShot.new(_records, _puck,
			func() -> Highlight: return _play, func() -> float: return _clock)


func test_a_hit_is_on_the_man_hit_from_its_first_frame() -> void:
	assert_eq(_shot.target(), _victim.global_position)
	assert_eq(_shot.zoom(), 0.0)
	_clock = _HIT_TS
	assert_eq(_shot.zoom(), 1.0)


func test_anything_else_is_on_the_puck() -> void:
	for play: Highlight in [null, Highlight.goal(_HIT_TS, 0), Highlight.save(_HIT_TS, 0, _VICTIM, 0.4)]:
		_play = play
		_clock = _HIT_TS
		assert_eq(_shot.target(), _puck.global_position)
		assert_eq(_shot.zoom(), 0.0)


func test_a_man_who_has_left_leaves_it_on_the_puck() -> void:
	_records.erase(_VICTIM)
	_clock = _HIT_TS
	assert_eq(_shot.target(), _puck.global_position)
	assert_eq(_shot.zoom(), 0.0)


func test_a_man_hit_at_speed_stays_in_the_frame() -> void:
	var cam := SpectatorCamera.new()
	add_child_autofree(cam)
	_shot.aim(cam)
	cam.make_current()
	cam.snap_to_position()
	var worst: float = 0.0
	while _clock < _play.to_ts:
		_clock += _DT
		# Up the ice at a good pace, then driven across it.
		var velocity := Vector3(0.0, 0.0, 8.0) if _clock < _HIT_TS else Vector3(-5.0, 0.0, 2.0)
		_victim.global_position += velocity * _DT
		cam._process(_DT)
		var at: Vector3 = cam.global_transform.affine_inverse() \
				* (_victim.global_position + Vector3.UP)
		var half: float = tan(deg_to_rad(cam.fov) / 2.0) * -at.z
		worst = maxf(worst, maxf(absf(at.y) / half, absf(at.x) / (half * 16.0 / 9.0)))
	assert_lt(worst, 0.8, "the share of the way out to the frame's edge he got")
	gut.p("worst share %.2f" % worst)
