class_name SmartPingCoordinator
extends RefCounted

# The smart ping on one machine: the local key (HudPingWheel times it and picks
# off the wheel; what each call would say and the send are here), on the host
# whom a ping is addressed to, and what it draws and plays for the pinger's team.
#
# What a ping says and to whom is PingRules; what an order does to the brain is
# AIPingDirectives. An order leaves here as `ordered`, for the owner to hand to
# the bots.

# `addressee_peer_id` is the teammate who has it, a bot or a human, -1 for none.
signal ordered(team_id: int, ping_type: int, pinger_peer_id: int,
		target_peer_id: int, addressee_peer_id: int)

# What the key can come up on beside a slice of the wheel (PingRules.Wheel).
const TAP: int = -1
const CALLED_OFF: int = -2

# A marker on a skater or the puck stands as long as the words over the pinger.
const _MARKER_HOLD_S: float = 2.4
const _TAP_GAP_S: float = 0.11
# The obeying bot answers a beat after the call, as a man would.
const _ACK_DELAY_S: float = 0.35

var _tree: SceneTree = null
var _registry: PlayerRegistry = null
var _get_puck: Callable = Callable()
# Where the local player's cursor lies on the ice; Vector3.INF when he has
# none to ping with.
var _local_cursor: Callable = Callable()
# Who has the puck (-1 loose) as THIS machine draws it, which is what the
# local player's ping is about; and as the host has it, which is whom an
# order may not conscript.
var _viewed_carrier_peer: Callable = Callable()
var _host_carrier_peer: Callable = Callable()
# (peer_id) -> bool: whether a bot is playing a role its brain can change.
var _takes_orders: Callable = Callable()
var _held: bool = false
# The play as the key went down, which is what the call is about: a man skates
# out from under a cursor that waits for the wheel.
var _press_cursor: Vector3 = Vector3.INF
var _press_positions: Dictionary = {}
var _press_puck: Vector3 = Vector3.ZERO
var _preview: PingMarker = null


func setup(tree: SceneTree, registry: PlayerRegistry, get_puck: Callable,
		local_cursor: Callable, viewed_carrier_peer: Callable,
		host_carrier_peer: Callable, takes_orders: Callable) -> void:
	_tree = tree
	_registry = registry
	_get_puck = get_puck
	_local_cursor = local_cursor
	_viewed_carrier_peer = viewed_carrier_peer
	_host_carrier_peer = host_carrier_peer
	_takes_orders = takes_orders


# The ping key down. False when he has nothing to ping with.
func begin() -> bool:
	_press_cursor = _local_cursor.call()
	_held = _press_cursor.is_finite() and _registry.get_local() != null
	if _held:
		_press_positions = _skater_positions()
		_press_puck = _puck_position()
	return _held


# A press here has not been sent or called off, and the play is still on.
func is_held() -> bool:
	return _held and not NetworkManager.is_replay_mode()


func press_point() -> Vector3:
	return _press_cursor


# Rings what the call on `slice` would mark.
func preview(slice: int) -> void:
	var res: PingRules.Resolution = call_on(slice)
	var subject: Node3D = _subject(res.type, res.target_peer) if res != null else null
	if subject == null:
		_hide_preview()
		return
	if not is_instance_valid(_preview):
		_preview = PingMarker.held()
		_tree.current_scene.add_child(_preview)
	_preview.visible = true
	_preview.aim_at_node(subject)


func _hide_preview() -> void:
	if is_instance_valid(_preview):
		_preview.visible = false


# The ping key up on `slice`: TAP, one of the wheel's, or CALLED_OFF. A release
# that no press here began is not a ping.
func end(slice: int) -> void:
	var res: PingRules.Resolution = call_on(slice) if slice != CALLED_OFF else null
	_held = false
	_hide_preview()
	if res != null:
		NetworkManager.send_smart_ping(res.type, res.target_peer)


# What the held key would say on `slice`, null when it would say nothing. The
# puck changes hands under a held key, so who has it is read live.
func call_on(slice: int) -> PingRules.Resolution:
	var rec: PlayerRecord = _registry.get_local()
	if not is_held() or rec == null:
		return null
	var my_team: int = _registry.team_id_by_peer.get(rec.peer_id, -1)
	if my_team == -1:
		return null
	if slice == TAP:
		return PingRules.resolve(_press_cursor, rec.peer_id, my_team, _press_positions,
				_registry.team_id_by_peer, _viewed_carrier_peer.call(), _press_puck)
	return PingRules.wheel_call(slice, _press_cursor, rec.peer_id, my_team, _press_positions,
			_registry.team_id_by_peer, _viewed_carrier_peer.call(), _press_puck)


# Host: a ping a player has sent. Finds whom it is for, tells every peer, and
# hands the order on. Offline play runs this path too.
func on_requested(sender_peer_id: int, ping_type: int, target_peer_id: int) -> void:
	# The payload is the pinger's own: the relay checked its type and nothing else.
	var positions: Dictionary = _skater_positions()
	var team_id: int = _registry.team_id_by_peer.get(sender_peer_id, -1)
	if team_id == -1 or not PingRules.is_well_formed(ping_type, target_peer_id, positions):
		return
	var players: Dictionary[int, PlayerRecord] = _registry.all()
	var mates: Array[int] = []
	for pid: int in positions:
		if pid != sender_peer_id and _registry.team_id_by_peer.get(pid, -1) == team_id \
				and (not players[pid].is_bot or _takes_orders.call(pid)):
			mates.append(pid)
	var addressee: int = PingRules.choose_addressee(ping_type, target_peer_id, sender_peer_id,
			_host_carrier_peer.call(), _puck_position(), mates, positions)
	NetworkManager.broadcast_smart_ping(sender_peer_id, ping_type, target_peer_id, addressee)
	var is_bot: bool = addressee != -1 and players.has(addressee) and players[addressee].is_bot
	var to_free_human: bool = not is_bot and PingRules.leaves_bots_free(ping_type)
	ordered.emit(team_id, ping_type, sender_peer_id, target_peer_id,
			-1 if to_free_human else addressee)
	if is_bot and PingRules.acknowledges(ping_type, addressee):
		NetworkManager.send_smart_ping_ack(addressee, sender_peer_id)


# A ping off the relay, on every peer. Display is team-only: a ping is a team
# message, and hiding it from the opponents keeps "Pass to me!" from
# telegraphing the play.
func on_received(sender_peer_id: int, ping_type: int, target_peer_id: int,
		addressee_peer_id: int) -> void:
	if not PingRules.is_well_formed(ping_type, target_peer_id, _skater_positions()):
		return
	var sender_team: int = _registry.team_id_by_peer.get(sender_peer_id, -1)
	if sender_team == -1 or sender_team != _local_team() or NetworkManager.is_replay_mode() \
			or not _shows_pings_from(sender_peer_id):
		return
	_draw(sender_peer_id, ping_type, target_peer_id, addressee_peer_id)
	_play_taps()


# The host's word on which bot took a ping, on every peer.
func on_acknowledged(obeyer_peer_id: int, pinger_peer_id: int) -> void:
	if NetworkManager.is_replay_mode() or not _shows_pings_from(pinger_peer_id):
		return
	var local_team: int = _local_team()
	if local_team == -1 or _registry.team_id_by_peer.get(obeyer_peer_id, -1) != local_team:
		return
	_tree.create_timer(_ACK_DELAY_S, false).timeout.connect(_answer.bind(obeyer_peer_id))


# The skater or puck a ping marks, null when it marks nothing.
func _subject(ping_type: int, target_peer_id: int) -> Node3D:
	if ping_type == PingRules.Type.GET_PUCK:
		return _get_puck.call() as Node3D
	var target_rec: PlayerRecord = _registry.get_record(target_peer_id) \
			if target_peer_id != -1 else null
	if target_rec != null and target_rec.skater != null:
		return target_rec.skater
	return null


# Every skater a ping can name or order, by peer. One in the penalty box is
# neither: he is out of sight and can obey nothing.
func _skater_positions() -> Dictionary:
	var positions: Dictionary = {}
	var players: Dictionary[int, PlayerRecord] = _registry.all()
	for pid: int in players:
		var r: PlayerRecord = players[pid]
		if r.skater != null and not r.skater.in_box:
			positions[pid] = r.skater.global_position
	return positions


func _puck_position() -> Vector3:
	var puck: Node3D = _get_puck.call() as Node3D
	return puck.global_position if puck != null else Vector3.ZERO


func _local_team() -> int:
	return _registry.team_id_by_peer.get(NetworkManager.local_peer_id(), -1)


func _shows_pings_from(pinger_peer_id: int) -> bool:
	return PlayerPrefs.teammate_pings_enabled \
			or pinger_peer_id == NetworkManager.local_peer_id()


# The words over the pinger, a ring on what he means, and a line to it from the
# teammate it is for.
func _draw(sender_peer_id: int, ping_type: int, target_peer_id: int,
		addressee_peer_id: int) -> void:
	var scene_root: Node = _tree.current_scene
	var pinger: Skater = _skater_of(sender_peer_id)
	if scene_root == null or pinger == null:
		return
	var words: String = _translated(PingRules.message_key_for(ping_type))
	if addressee_peer_id == NetworkManager.local_peer_id() \
			and addressee_peer_id != sender_peer_id:
		words = _translated(PingRules.TO_YOU_KEY) % words
	pinger.show_ping_bubble(words)
	var subject: Node3D = _subject(ping_type, target_peer_id)
	if subject != null:
		scene_root.add_child(PingMarker.on_node(subject,
				_line_from(pinger, subject, addressee_peer_id), _MARKER_HOLD_S))


# Who the line to `subject` starts at: whoever the call is for, or the pinger
# when it marks that man himself. Null, no line, for an order nobody has.
func _line_from(pinger: Skater, subject: Node3D, addressee_peer_id: int) -> Skater:
	var told: Skater = _skater_of(addressee_peer_id)
	return pinger if told == subject else told


func _skater_of(peer_id: int) -> Skater:
	var rec: PlayerRecord = _registry.get_record(peer_id) if peer_id != -1 else null
	return rec.skater if rec != null else null


# A call is heard as a player makes one: two raps of the stick on the ice. On
# the UI pool, so a teammate the length of the rink away is heard as well.
func _play_taps() -> void:
	_tap()
	_tree.create_timer(_TAP_GAP_S, false).timeout.connect(_tap)


func _tap() -> void:
	SoundManager.play_ui(SoundManager.Sound.STICK_TAP)


# One rap to the call's two.
func _answer(obeyer_peer_id: int) -> void:
	var obeyer: PlayerRecord = _registry.get_record(obeyer_peer_id)
	if obeyer == null or obeyer.skater == null or NetworkManager.is_replay_mode():
		return
	obeyer.skater.show_ping_bubble(_translated(PingRules.ACK_MESSAGE_KEY))
	_tap()


static func _translated(key: String) -> String:
	return String(TranslationServer.translate(key))
