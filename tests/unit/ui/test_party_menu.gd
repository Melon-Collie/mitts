extends GutTest

# The free-play menu while a party is open: the leader picks what everyone
# plays, and nothing anyone does alone leaves the others behind.

const _FIELDS: Array[String] = ["is_host", "is_offline_mode", "is_free_play_mode",
		"_peer_ids_cache", "_peer_ids_cache_valid"]

var _saved: Dictionary = {}
var _saved_peer: MultiplayerPeer = null
var _menu: SideMenu = null


func before_each() -> void:
	for field: String in _FIELDS:
		_saved[field] = NetworkManager.get(field)
	# connected_peer_ids answers nobody with no transport at all, which is how an
	# earlier test's session reset leaves it.
	_saved_peer = NetworkManager.multiplayer.multiplayer_peer
	NetworkManager.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_menu = SideMenu.new()
	add_child_autofree(_menu)


func after_each() -> void:
	NetworkManager.multiplayer.multiplayer_peer = _saved_peer
	for field: String in _saved:
		NetworkManager.set(field, _saved[field])


func _enter(host: bool, online: bool, others: Array[int]) -> void:
	NetworkManager.is_free_play_mode = true
	NetworkManager.is_host = host
	NetworkManager.is_offline_mode = not online
	NetworkManager.set("_peer_ids_cache", PackedInt32Array(others))
	NetworkManager.set("_peer_ids_cache_valid", true)
	_menu.open()


func _usable(row: String) -> bool:
	return not (_menu.get(row) as Button).disabled


func _expect(play: bool, alone: bool, card: bool, what: String) -> void:
	assert_eq(_usable("_play_row"), play, "%s: play" % what)
	assert_eq(_usable("_tutorial_row"), alone, "%s: tutorial" % what)
	assert_eq(_usable("_drills_row"), alone, "%s: drills" % what)
	assert_eq(_usable("_player_card"), card, "%s: the player screen" % what)
	assert_true(_usable("_party_row"), "%s: the party itself" % what)


func test_with_no_party_everything_is_open() -> void:
	_enter(true, false, [])
	assert_false(GameManager.party.is_open())
	_expect(true, true, true, "alone")


func test_a_party_nobody_has_joined_holds_nothing_back() -> void:
	_enter(true, true, [])
	assert_true(GameManager.party.is_leader())
	_expect(true, true, true, "an empty party")


func test_a_leader_still_picks_the_game() -> void:
	_enter(true, true, [77])
	assert_true(GameManager.party.leads_others())
	_expect(true, false, false, "leading")


func test_a_member_waits_for_the_leader() -> void:
	_enter(false, true, [1])
	assert_true(GameManager.party.is_member())
	assert_false(GameManager.party.leads_others())
	_expect(false, false, false, "following")


func test_the_browser_is_shut_while_others_are_here() -> void:
	_enter(true, true, [77])
	var popup: PlayPopup = _menu.get("_play_popup")
	popup.open(_menu.focus_root())
	assert_eq((popup.get("_status_label") as Label).text, tr(&"PLAY_PARTY_NOTE"))
	assert_false((popup.get("_refresh_btn") as Control).visible)


func test_escape_closes_the_party_before_the_menu() -> void:
	_enter(true, false, [])
	_menu.call("_on_party_pressed")
	var popup: PartyPopup = _menu.get("_party_popup")
	assert_true(popup.visible)
	var event := InputEventAction.new()
	event.action = &"ui_cancel"
	event.pressed = true
	get_viewport().push_input(event)
	assert_false(popup.visible)
	assert_true(_menu.visible)


func test_an_online_match_is_not_a_party() -> void:
	NetworkManager.is_free_play_mode = false
	NetworkManager.is_offline_mode = false
	assert_false(GameManager.party.is_open())
