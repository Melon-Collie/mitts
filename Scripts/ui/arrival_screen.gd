class_name ArrivalScreen
extends LoadingScreen

# Covers the rink on a client from the moment its scene loads until there is a
# game to show. The scene is up before the host has seated anyone, and his own
# skater is spawned on the dot before the opening faceoff sends him to the bench,
# so neither is seen.

# What it waits once the world is up, when nothing says how play stands: the
# host sends no snapshots through a goal replay.
const LONGEST_S: float = 3.0
# Building the world is one long frame, and is not time spent waiting.
const _LONGEST_FRAME_S: float = 0.1

var _waited_s: float = 0.0


func _ready() -> void:
	super()
	# A joiner can arrive in a paused game, whose tree is frozen.
	process_mode = Node.PROCESS_MODE_ALWAYS
	show_travel(tr(&"PARTY_TRIP_GAME"), tr(&"JOIN_LOADING"))
	cancel_pressed.connect(GameManager.leave_for_free_play)
	GameManager.faceoff_prep_announced.connect(_lift)
	GameManager.match_pause_changed.connect(func(_paused: bool) -> void: _lift())
	# After GameManager's own handler, which reads the phase out of the snapshot.
	NetworkManager.world_state_received.connect(_on_snapshot)
	# Whoever ends the session puts up a screen of his own.
	NetworkManager.session_reset.connect(_lift)
	NetworkManager.disconnected_from_server.connect(_lift)


func _process(delta: float) -> void:
	super(delta)
	if not GameManager.is_world_up():
		return
	_waited_s += minf(delta, _LONGEST_FRAME_S)
	if _waited_s >= LONGEST_S:
		_lift()


# A faceoff prep is announced on its own message, which also places his skater.
func _on_snapshot(_data: PackedByteArray) -> void:
	if GameManager.is_world_up() and not GameManager.is_faceoff_prep():
		_lift()


func _lift() -> void:
	visible = false
	queue_free()
