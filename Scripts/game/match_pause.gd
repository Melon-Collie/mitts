class_name MatchPause
extends RefCounted

# The solo pause: the host freezes the whole scene tree and the sim clock with
# it. Allowed only while no other human is connected, since nothing tells a
# client the world stopped. The menus that must answer while it holds opt out
# with PROCESS_MODE_ALWAYS.

signal changed(paused: bool)

var _tree: SceneTree = null
var _paused: bool = false


func _init(tree: SceneTree) -> void:
	_tree = tree


static func allowed(is_host: bool, remote_peer_count: int) -> bool:
	return is_host and remote_peer_count == 0


func is_paused() -> bool:
	return _paused


func pause() -> void:
	if _paused:
		return
	_paused = true
	_tree.paused = true
	SimClock.hold()
	changed.emit(true)


func resume() -> void:
	if not _paused:
		return
	_paused = false
	_tree.paused = false
	SimClock.release()
	changed.emit(false)
