class_name DefensiveGuide
extends RefCounted

# Carries each human's defensive job (AIDefensiveDuty) from the host's brains to
# his own screen, and hangs the arrow that shows it. The host alone has brains,
# so it tells each player his job and nobody else's; where that is on the ice is
# worked out on his machine, against the play as he sees it.

# A post that slides with the puck is sent again once it has moved this far:
# well inside the reach at which the arrow fades out.
const _POST_STEP_M: float = 0.75

var _tree: SceneTree = null
var _registry: PlayerRegistry = null
# (team_id) -> Dictionary[int, AIDefensiveDuty], and (team_id) -> int, a count
# that moves when it does (AICoordinator).
var _duties: Callable = Callable()
var _revision: Callable = Callable()
var _get_puck: Callable = Callable()
# () -> bool: the puck is live and the local player is out there without it.
var _is_live: Callable = Callable()
var _arrow: DefensiveArrow = null
var _mine: AIDefensiveDuty = null
var _sent: Dictionary[int, AIDefensiveDuty] = {}
var _seen_revision: PackedInt32Array = PackedInt32Array([-1, -1])


func setup(tree: SceneTree, registry: PlayerRegistry, duties: Callable, revision: Callable,
		get_puck: Callable, is_live: Callable) -> void:
	_tree = tree
	_registry = registry
	_duties = duties
	_revision = revision
	_get_puck = get_puck
	_is_live = is_live


# Host, every tick: tells whoever's job has changed since he was last told.
func tick_host() -> void:
	var moved: bool = false
	for team_id: int in _seen_revision.size():
		var now: int = _revision.call(team_id)
		if now != _seen_revision[team_id]:
			_seen_revision[team_id] = now
			moved = true
	if not moved:
		return
	var players: Dictionary[int, PlayerRecord] = _registry.all()
	for pid: int in _sent.keys():
		if not players.has(pid):
			_sent.erase(pid)
	for pid: int in players:
		if players[pid].is_bot:
			continue
		var team_id: int = _registry.team_id_by_peer.get(pid, -1)
		var duty: AIDefensiveDuty = null
		if team_id != -1:
			duty = _duties.call(team_id).get(pid)
		if duty == null:
			duty = AIDefensiveDuty.new()
		if duty.differs(_sent.get(pid), _POST_STEP_M):
			_sent[pid] = duty
			NetworkManager.send_defensive_duty(pid, duty)


# The local player's job, on his own machine.
func on_received(duty: AIDefensiveDuty) -> void:
	_mine = duty
	var scene_root: Node = _tree.current_scene
	if is_instance_valid(_arrow) or scene_root == null:
		return
	_arrow = DefensiveArrow.new()
	_arrow.setup(_local_skater, _spot)
	scene_root.add_child(_arrow)


func _local_skater() -> Skater:
	var rec: PlayerRecord = _registry.get_local()
	if rec == null or not is_instance_valid(rec.skater) or rec.skater.in_box:
		return null
	return rec.skater


func _spot() -> Vector3:
	if not PlayerPrefs.defensive_guide_enabled or _mine == null or not _is_live.call():
		return Vector3.INF
	var man_pos: Vector3 = Vector3.ZERO
	if _mine.kind == AIDefensiveDuty.Kind.MAN:
		var man: PlayerRecord = _registry.get_record(_mine.man_peer)
		if man == null or not is_instance_valid(man.skater) or man.skater.in_box:
			return Vector3.INF
		man_pos = IceDecal.ground_of(man.skater)
	var puck: Node3D = _get_puck.call() as Node3D
	if puck == null:
		return Vector3.INF
	var team_id: int = _registry.team_id_by_peer.get(NetworkManager.local_peer_id(), -1)
	if team_id == -1:
		return Vector3.INF
	return _mine.spot(man_pos, IceDecal.ground_of(puck),
			PlayerRules.own_goal_dir(team_id) * GameRules.GOAL_LINE_Z)
