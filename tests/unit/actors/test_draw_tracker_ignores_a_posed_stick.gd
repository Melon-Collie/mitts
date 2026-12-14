extends GutTest

# The faceoff draw keeps the crest of a centre's swipe. The skate-in to the dot
# places his stick itself, a metre or two in one tick as it starts and as he
# squares up, and a crest taken from that outlives the countdown: the first
# contact at the drop then leaves at the contest's cap along a jump nobody swung.

const _DT: float = 1.0 / 90.0
const _DECAY: float = 12.0
const _POSE_JUMP := Vector3(150.0, 0.0, 60.0)
const _SWIPE := Vector3(6.0, 0.0, 0.0)


func _tracker() -> SkaterDrawTracker:
	var t := SkaterDrawTracker.new()
	t.begin(_DECAY, 1.0)
	return t


func test_a_posed_tick_leaves_no_crest() -> void:
	var t: SkaterDrawTracker = _tracker()
	t.ignore_tick()
	t.update(_DT, _POSE_JUMP)
	assert_eq(t.peak_velocity(), Vector3.ZERO)


func test_the_swipe_after_a_posed_tick_is_the_crest() -> void:
	var t: SkaterDrawTracker = _tracker()
	t.ignore_tick()
	t.update(_DT, _POSE_JUMP)
	t.update(_DT, _SWIPE)
	assert_almost_eq(t.peak_velocity().length(), _SWIPE.length(), 0.001,
			"ignoring is for one tick")


func test_a_posed_tick_still_fades_the_crest_it_found() -> void:
	var t: SkaterDrawTracker = _tracker()
	t.update(_DT, _SWIPE)
	t.ignore_tick()
	t.update(_DT, _POSE_JUMP)
	assert_almost_eq(t.peak_velocity().length(), _SWIPE.length() - _DECAY * _DT, 0.001)


func test_the_skate_in_ignores_every_tick_it_poses() -> void:
	var src: String = FileAccess.get_file_as_string(
			"res://Scripts/controllers/skater_controller.gd")
	var start: int = src.find("func apply_approach(")
	var body: String = src.substr(start, src.find("\nfunc ", start + 1) - start)
	var ignores: int = body.find("ignore_draw_swipe_this_tick()")
	assert_gt(ignores, -1, "the skate-in ignores its ticks")
	assert_lt(ignores, body.find("if t >= 1.0"),
			"before the arrival branch, whose snap onto the dot is the largest jump")
