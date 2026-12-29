class_name MatchPause
extends RefCounted

# The pause on one machine: the whole scene tree frozen and the sim clock held
# with it. The host takes it and tells every client to take the same one
# (docs/online-pause-plan.md); the menus that must answer while it holds opt
# out with PROCESS_MODE_ALWAYS.

enum State { RUNNING, PAUSED, RESUMING }

signal changed(paused: bool)
# Still frozen: the count the host runs down before it lets play go.
signal resuming(seconds: float)

var _tree: SceneTree = null
var _state: State = State.RUNNING


func _init(tree: SceneTree) -> void:
	_tree = tree


static func allowed(is_host: bool, game_over: bool) -> bool:
	return is_host and not game_over


func state() -> State:
	return _state


func is_paused() -> bool:
	return _state != State.RUNNING


func pause() -> void:
	if _state != State.RUNNING:
		return
	_state = State.PAUSED
	_tree.paused = true
	SimClock.hold()
	changed.emit(true)


func begin_countdown(seconds: float) -> void:
	if _state != State.PAUSED:
		return
	_state = State.RESUMING
	resuming.emit(seconds)


func resume() -> void:
	if _state == State.RUNNING:
		return
	_state = State.RUNNING
	_tree.paused = false
	SimClock.release()
	changed.emit(false)
