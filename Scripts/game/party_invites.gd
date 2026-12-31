class_name PartyInvites
extends RefCounted

# A friend's invite, once it is accepted in Steam: straight into his lobby, or a
# question first if there is something to leave (PartyInviteRules).

var _dialog: InviteDialog = null


func _init() -> void:
	SteamManager.lobby_invite_accepted.connect(_on_accepted)
	NetworkManager.host_ready.connect(_on_scene_ready)


# One that launched the game waits for the first ice.
func _on_scene_ready() -> void:
	var lobby_id: int = SteamManager.consume_pending_invite()
	if lobby_id != 0:
		# host_ready is part way through building the world this would take down.
		_answer.call_deferred(lobby_id)


func _on_accepted(lobby_id: int) -> void:
	if not NetworkManager.game_initiated and GameManager.party.trip.stage == PartyTrip.Stage.HOME:
		# Boot's title card, which leaves it for the first ice.
		return
	SteamManager.consume_pending_invite()
	_answer(lobby_id)


func _answer(lobby_id: int) -> void:
	var trip: PartyTrip = GameManager.party.trip
	if lobby_id == trip.transport.party_id():
		return
	var asks: PartyInviteRules.Question = PartyInviteRules.question(
			trip.is_away() or not (NetworkManager.is_free_play_mode or NetworkManager.is_drill_mode()),
			trip.transport.members(), trip.transport.is_leader())
	if asks == PartyInviteRules.Question.NONE:
		trip.join(lobby_id)
		return
	if _dialog == null:
		_dialog = InviteDialog.new()
		(Engine.get_main_loop() as SceneTree).root.add_child(_dialog)
	_dialog.ask(asks, NetworkManager.is_host and not NetworkManager.is_free_play_mode
			and not NetworkManager.connected_peer_ids().is_empty(),
			trip.join.bind(lobby_id), trip.take_party_to.bind(lobby_id))
