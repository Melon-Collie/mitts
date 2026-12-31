class_name HighlightShot
extends RefCounted

# What a hard cam is on while a highlight airs: the man hit for a hit, closing in
# on him (HighlightCinematicRules), and the puck for anything else, or once he has
# left the match.

# peer_id -> PlayerRecord, looked up at each read: a seek or a takeover can stand
# up another roster.
var _records: Dictionary = {}
var _puck: Puck = null
# () -> Highlight, the play on now, or null.
var _play: Callable = Callable()
# () -> float, the replay's clock.
var _clock: Callable = Callable()


func _init(records: Dictionary, puck: Puck, play: Callable, clock: Callable) -> void:
	_records = records
	_puck = puck
	_play = play
	_clock = clock


func aim(camera: SpectatorCamera) -> void:
	camera.setup(target)
	camera.close_in(HighlightCinematicRules.HIT_FRAME_M, zoom)


func target() -> Vector3:
	var man: Skater = _man_hit()
	if man != null:
		return man.global_position
	return _puck.global_position if is_instance_valid(_puck) else Vector3.ZERO


# How far the camera has closed in, 0 to 1.
func zoom() -> float:
	if _man_hit() == null:
		return 0.0
	return HighlightCinematicRules.hit_zoom((_play.call() as Highlight).ts, _clock.call())


func _man_hit() -> Skater:
	var play: Highlight = _play.call()
	if play == null or play.type != Highlight.Type.HIT:
		return null
	var record: PlayerRecord = _records.get(play.on_peer)
	if record == null or not is_instance_valid(record.skater):
		return null
	return record.skater
