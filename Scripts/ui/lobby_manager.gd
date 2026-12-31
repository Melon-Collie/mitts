class_name LobbyManager
extends Node

# The rosters stand this far in from the edges of the screen.
const _EDGE_PX: int = 40

# key = LobbySlotKey.encode(team_id, slot)  →  { peer_id, player_name, is_left_handed, jersey_number }
# Players: team_id ∈ {0, 1}, slot ∈ {0,1,2}. Spectators: team_id = -1, slot = spectator_idx.
var _lobby_slots: Dictionary = {}

# By team id.
var _rosters: Array[LobbyRosterColumn] = []
var _bar: LobbyBar = null
var _backdrop: LobbyArenaBackdrop = null
# Everything drawn over the ice. Held so a modal opened over it can wall
# controller focus off from it — see ControllerNav.open_modal.
var _board: Control = null
# Latches once a teardown starts — leaving for free play, or the match starting.
# Both end this scene, and the node stays alive until the deferred scene change
# lands, so without this a second B press (or Back click) in that window kicks
# off an overlapping teardown. One-way, matching PauseMenu._leaving.
var _leaving: bool = false
var _leave_confirm: ConfirmDialog = null
var _kick_confirm: ConfirmDialog = null
var _kick_pending_peer: int = -1
var _settings_panel: LobbySettingsPanel = null
var _settings_popup: LobbySettingsPopup = null
var _club_picker: ClubPickerPopup = null
var _team_options: LobbyTeamOptions = null
# The side whose club is being picked.
var _picking_for: int = -1
# Non-null while the session is a tournament or a season; see LobbyTournamentMode.
var _tournament: LobbyTournamentMode = null
# key = peer_id → bool; tracks non-host peers only (host uses Start instead)
var _ready_states: Dictionary = {}
var _looks := LobbyLooks.new()
var _local_is_ready: bool = false

# Settings (host only editable; all players see them). The two AI difficulty
# values are the host's PlayerPrefs, synced to clients for display only —
# clients never persist them (see LobbySettingsPanel's class doc).
var _num_periods: int = GameRules.NUM_PERIODS
var _period_duration: float = GameRules.PERIOD_DURATION
var _ot_enabled: bool = GameRules.OT_ENABLED
var _rule_set: int = GameRules.DEFAULT_RULE_SET
var _team_size: int = GameRules.DEFAULT_TEAM_SIZE
var _bot_difficulty: int = BotSkillProfile.Difficulty.NORMAL
var _goalie_difficulty: int = GoalieSkillProfile.Difficulty.NORMAL
var _fighting: bool = GameRules.FIGHTING_ENABLED
var _drop_in: bool = true

# Team color presets used as placeholders in the lobby.
# Real per-team colors are resolved from votes at game start.
var _home_color_slot: int = TeamColorRegistry.DEFAULT_HOME_SLOT
var _away_color_slot: int = TeamColorRegistry.DEFAULT_AWAY_SLOT

# Local player's current color vote + a mirror of every player's vote so
# everyone in the lobby can see who voted for what. Host is authoritative;
# clients receive updates via NetworkManager.color_vote_changed.
var _my_color_slot: int = TeamColorRegistry.DEFAULT_HOME_SLOT
var _color_votes: Dictionary = {}  # peer_id → color_slot (int)

func _ready() -> void:
	_tournament = LobbyTournamentMode.for_session()
	if _tournament != null:
		add_child(_tournament)
		_tournament.watch_pressed.connect(_watch_replay)
	_home_color_slot = NetworkManager.pending_home_color_slot
	_away_color_slot = NetworkManager.pending_away_color_slot
	_num_periods = NetworkManager.pending_num_periods
	_period_duration = NetworkManager.pending_period_duration
	_ot_enabled = NetworkManager.pending_ot_enabled
	_rule_set = NetworkManager.pending_rule_set
	_team_size = NetworkManager.pending_team_size
	_fighting = NetworkManager.pending_fighting
	_drop_in = NetworkManager.pending_drop_in
	# Host: the difficulty dropdowns show (and edit) the host's own prefs.
	# Client: show whatever the host last synced.
	if NetworkManager.is_host:
		_bot_difficulty = PlayerPrefs.bot_difficulty
		_goalie_difficulty = PlayerPrefs.goalie_difficulty
	else:
		_bot_difficulty = NetworkManager.pending_bot_difficulty
		_goalie_difficulty = NetworkManager.pending_goalie_difficulty
	if _tournament != null:
		_adopt_tournament_settings()
	_my_color_slot = _initial_color_preference()
	_color_votes = NetworkManager.pending_color_votes.duplicate()
	_build_ui()
	_kick_confirm = ConfirmDialog.new()
	_kick_confirm.confirmed.connect(_on_kick_confirmed)
	_kick_confirm.cancelled.connect(func() -> void: _kick_pending_peer = -1)
	add_child(_kick_confirm)
	_leave_confirm = ConfirmDialog.new()
	_leave_confirm.confirmed.connect(_leave_to_free_play)
	add_child(_leave_confirm)
	NetworkManager.host_lobby_ready.connect(_refresh_board)
	NetworkManager.peer_joined.connect(_on_peer_joined)
	NetworkManager.peer_disconnected.connect(_on_peer_disconnected)
	NetworkManager.slot_swap_requested.connect(_on_slot_swap_requested)
	NetworkManager.slot_swap_confirmed.connect(_on_slot_swap_confirmed)
	NetworkManager.lobby_roster_synced.connect(_on_lobby_roster_synced)
	NetworkManager.game_started.connect(_on_game_started)
	NetworkManager.color_vote_changed.connect(_on_color_vote_changed)
	NetworkManager.color_votes_synced.connect(_on_color_votes_synced)
	NetworkManager.team_colors_changed.connect(_on_team_colors_changed)
	NetworkManager.bot_slot_changed.connect(_on_bot_slot_changed)
	NetworkManager.bot_slots_synced.connect(_on_bot_slots_synced)
	NetworkManager.lobby_settings_synced.connect(_on_lobby_settings_synced)
	NetworkManager.player_ready_changed.connect(_on_player_ready_changed)

	# Submit our own vote into the shared map so the host (and other peers)
	# count it. send_color_vote handles both host-local and client-RPC paths
	# and works offline too (no peers → local emit only): the host's vote is
	# what colors their own team while the humanless team keeps the host's
	# direct dropdown pick.
	NetworkManager.send_color_vote(_my_color_slot)

	if not NetworkManager.pending_lobby_roster.is_empty():
		_on_lobby_roster_synced(NetworkManager.pending_lobby_roster)
		NetworkManager.pending_lobby_roster = []
	elif NetworkManager.is_host:
		# The host seats itself at its preferred position (an empty lobby, so
		# the seat is always free).
		var host_slot: int = PlayerRules.preferred_slot(
				NetworkManager.get_peer_position(1), _team_size)
		var host_side: int = _tournament.club_side() if _tournament != null else 0
		_assign_slot(1, host_side, host_slot, NetworkManager.local_player_name,
				NetworkManager.local_is_left_handed, NetworkManager.local_jersey_number)
		_broadcast_confirm(1, host_side, host_slot)
	if _tournament != null and NetworkManager.is_host:
		_seat_for_tournament()
	_keep_full()
	_update_main_btn()

	# The pad's first press does what the player came here to do; the rosters are
	# one D-pad move away. A disabled Start still takes focus, so a host alone in a
	# fresh lobby lands there too.
	ControllerNav.grab_focus(_bar.main_button())
	if _tournament != null:
		_tournament.open_first_board.call_deferred(_board)


# The bracket decides the kits and the match settings; the lobby only shows them.
func _adopt_tournament_settings() -> void:
	var state: TournamentState = _tournament.state()
	_home_color_slot = _tournament.home_club()
	_away_color_slot = _tournament.away_club()
	_num_periods = state.num_periods
	_period_duration = state.period_duration
	_ot_enabled = true
	_rule_set = state.rule_set
	_team_size = state.team_size
	_fighting = state.fighting
	_bot_difficulty = state.bot_difficulty
	_goalie_difficulty = state.goalie_difficulty
	if NetworkManager.is_host:
		NetworkManager.send_team_colors(_home_color_slot, _away_color_slot)
		NetworkManager.send_lobby_settings(_num_periods, _period_duration, _ot_enabled, _rule_set,
				_team_size, _bot_difficulty, _goalie_difficulty, _fighting, _drop_in)


# Host. The player's club changes sides between games, so every seated human is
# moved to the side it has now (the same position where that is free), and both
# rosters are filled out with bots.
func _seat_for_tournament() -> void:
	var side: int = _tournament.club_side()
	_tournament.carry_bot_teammates()
	for k: int in _lobby_slots.keys():
		if LobbySlotKey.is_spectator(k) or LobbySlotKey.team_id(k) == side:
			continue
		var entry: Dictionary = _lobby_slots[k]
		var seat: Array = [side, LobbySlotKey.slot(k)]
		if _lobby_slots.has(LobbySlotKey.encode(side, LobbySlotKey.slot(k))):
			seat = _find_balanced_slot(entry.peer_id)
		if seat.is_empty():
			var spec_slot: int = _find_open_spectator_slot()
			if spec_slot == -1:
				continue
			seat = [GameRules.SPECTATOR_TEAM_ID, spec_slot]
		_assign_slot(entry.peer_id, seat[0], seat[1],
				entry.player_name, entry.is_left_handed, entry.get("jersey_number", 10))
		_broadcast_confirm(entry.peer_id, seat[0], seat[1])
	_fill_open_slots_with_bots()
	# The whole picture, not the moves that made it: a client still loading
	# this scene keeps what NetworkManager holds for it and misses the rest.
	var roster: Array = _build_roster_array()
	for peer_id: int in NetworkManager.connected_peer_ids():
		NetworkManager.send_bot_slots_to(peer_id, NetworkManager.pending_bot_slots,
				NetworkManager.pending_bot_identities)
		NetworkManager.send_lobby_roster(peer_id, roster)


# The tournament is over. Ends tournament mode and reopens this lobby as an
# ordinary one, on every machine, for whoever is in it.
func _finish_tournament() -> void:
	_leaving = true
	GameManager.tournament.end_session()
	NetworkManager.pending_bot_slots = {}
	NetworkManager.pending_bot_identities = {}
	NetworkManager.pending_team_options = []
	for peer_id: int in NetworkManager.connected_peer_ids():
		NetworkManager.send_bot_slots_to(peer_id, {}, {})
	NetworkManager.send_return_to_lobby_to_all(_build_roster_array())


# Controller / keyboard: back out of the lobby on ui_cancel (B / Escape). A
# sub-popup open over the lobby consumes ui_cancel first (child-first
# _unhandled_input), so this only fires on the bare lobby. Leaving is the same
# path as the Back button — including its confirmation — so a stray B press can
# never silently drop an online player out of the session.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		# Mark handled BEFORE acting: the offline back-out changes scene
		# synchronously, which pulls this node from the tree mid-call and
		# nulls get_viewport().
		get_viewport().set_input_as_handled()
		_on_back_pressed()

func _initial_color_preference() -> int:
	var saved: int = PlayerPrefs.preferred_color_slot
	if saved < 0:
		return TeamColorRegistry.DEFAULT_HOME_SLOT
	if not TeamColorRegistry.get_all_slots().has(saved):
		return TeamColorRegistry.DEFAULT_HOME_SLOT
	return saved

# ── UI ────────────────────────────────────────────────────────────────────────

# The rosters down the sides, matching the halves their players skate behind them
# (LobbyArenaBackdrop), the bar along the bottom, and the ice left open between.
func _build_ui() -> void:
	_backdrop = LobbyArenaBackdrop.new()
	add_child(_backdrop)

	var canvas := CanvasLayer.new()
	canvas.layer = 10
	add_child(canvas)
	_board = Control.new()
	_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_board)

	var stack := VBoxContainer.new()
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack.add_theme_constant_override(&"separation", 0)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board.add_child(stack)

	var ice := MarginContainer.new()
	ice.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: StringName in [&"margin_left", &"margin_right", &"margin_top", &"margin_bottom"]:
		ice.add_theme_constant_override(side, _EDGE_PX)
	stack.add_child(ice if _tournament == null else _tournament.frame(ice))
	ice.add_child(_build_heading())
	var sides := HBoxContainer.new()
	sides.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ice.add_child(sides)
	for team_id: int in 2:
		var roster := LobbyRosterColumn.new(team_id)
		roster.club_pressed.connect(_on_club_pressed.bind(team_id))
		roster.seat_pressed.connect(_on_seat_pressed.bind(team_id))
		roster.seat_acted.connect(_on_seat_acted.bind(team_id))
		roster.seat_pointed.connect(_on_seat_pointed.bind(team_id))
		roster.options_pressed.connect(func() -> void: _team_options.open(team_id, _board))
		_rosters.append(roster)
	sides.add_child(_rosters[0])
	var open_ice := Control.new()
	open_ice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	open_ice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sides.add_child(open_ice)
	sides.add_child(_rosters[1])

	_bar = LobbyBar.new(NetworkManager.is_host, _tournament == null)
	_bar.back_pressed.connect(_on_back_pressed)
	_bar.invite_pressed.connect(_on_invite_pressed)
	_bar.settings_pressed.connect(func() -> void: _settings_popup.open(_board))
	_bar.spectate_pressed.connect(_on_spectate_pressed)
	_bar.fill_pressed.connect(_fill_open_slots_with_bots)
	_bar.main_pressed.connect(_on_start_pressed if NetworkManager.is_host else _on_ready_pressed)
	if _bar.visibility_picker != null:
		_bar.visibility_picker.changed.connect(func() -> void:
			_keep_full()
			_refresh_board())
	stack.add_child(_bar)

	# Why a game on a server came to nothing, back in the lobby it was started from.
	if not NetworkManager.pending_error.is_empty():
		var toasts := ToastStack.new()
		_board.add_child(toasts)
		toasts.push(NetworkManager.pending_error, MenuStyle.DANGER)
		NetworkManager.pending_error = ""

	_build_settings_popup()
	_club_picker = ClubPickerPopup.new()
	_club_picker.picked.connect(_on_club_picked)
	add_child(_club_picker)
	_team_options = LobbyTeamOptions.new(_tournament)
	add_child(_team_options)
	_team_options.changed.connect(_refresh_board)
	_refresh_board()


# What this lobby is for, at the top of the open ice, and a tournament's boards.
func _build_heading() -> HBoxContainer:
	var heading := HBoxContainer.new()
	heading.alignment = BoxContainer.ALIGNMENT_CENTER
	heading.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	heading.add_theme_constant_override(&"separation", 16)
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title := Label.new()
	title.text = tr(&"LOBBY_TITLE") if _tournament == null else _tournament.header_text()
	MenuStyle.apply_heading(title, 30)
	title.add_theme_color_override(&"font_outline_color", MenuStyle.BROADCAST_BG)
	title.add_theme_constant_override(&"outline_size", 10)
	heading.add_child(title)
	var boards: Dictionary[StringName, Callable] = {}
	if _tournament != null:
		boards = _tournament.boards()
	for board_key: StringName in boards:
		var button := MenuStyle.popup_button(tr(board_key))
		button.custom_minimum_size = Vector2(130, 40)
		var plate := StyleBoxFlat.new()
		plate.bg_color = MenuStyle.BROADCAST_BG
		plate.border_color = MenuStyle.TEXT_SEP
		plate.set_border_width_all(1)
		plate.set_corner_radius_all(4)
		button.add_theme_stylebox_override(&"normal", plate)
		button.pressed.connect(func() -> void: boards[board_key].call(_board))
		heading.add_child(button)
	return heading


# A tournament latched its settings when it was created: shown, not edited.
func _build_settings_popup() -> void:
	_settings_panel = LobbySettingsPanel.new(_num_periods, _period_duration, _ot_enabled, _rule_set,
			NetworkManager.is_host and _tournament == null, _team_size, _bot_difficulty,
			_goalie_difficulty, _fighting, _tournament != null, _drop_in)
	_settings_panel.settings_changed.connect(_on_settings_panel_changed)
	var note: String = ""
	if _tournament != null:
		note = _tournament.settings_note()
	elif not NetworkManager.is_host:
		note = tr(&"LOBBY_SETTINGS_HOST_ONLY")
	_settings_popup = LobbySettingsPopup.new(_settings_panel, note)
	add_child(_settings_popup)


# A fielded seat nobody has, human or bot.
func _has_open_seat() -> bool:
	for team_id: int in 2:
		for slot: int in _team_size:
			var key: int = LobbySlotKey.encode(team_id, slot)
			if not _lobby_slots.has(key) and not NetworkManager.pending_bot_slots.get(key, false):
				return true
	return false


# Top up every open player slot with a bot. Each send_bot_slot broadcasts and
# re-fires _refresh_board via bot_slot_changed.
func _fill_open_slots_with_bots() -> void:
	if not NetworkManager.is_host:
		return
	for team_id: int in 2:
		for s: int in _team_size:
			var key: int = LobbySlotKey.encode(team_id, s)
			if _lobby_slots.has(key):
				continue
			if NetworkManager.pending_bot_slots.get(key, false):
				continue
			NetworkManager.send_bot_slot(key, true)


# Host, after anything that can empty a seat: bots into it, in a tournament or a
# game open to anyone.
func _keep_full() -> void:
	if _tournament != null or _is_public():
		_fill_open_slots_with_bots()


func _is_public() -> bool:
	return NetworkManager.is_host and not NetworkManager.is_offline_mode \
			and SteamManager.is_lobby_public


# ── The board ─────────────────────────────────────────────────────────────────

func _refresh_board() -> void:
	if _bar == null:
		return
	_recompute_resolved_colors()
	NetworkManager.cast_bots(_home_color_slot, _away_color_slot, _team_size)
	_team_options.settle(_home_color_slot, _away_color_slot, _team_size)
	_backdrop.set_players(_looks.looks_by_slot(_lobby_slots, _team_size),
			_home_color_slot, _away_color_slot)
	for team_id: int in 2:
		var club: int = _home_color_slot if team_id == 0 else _away_color_slot
		_rosters[team_id].show_club(club, TournamentCopy.club_name(club) if _tournament == null
				else _tournament.club_label(club), _club_offer(team_id))
		var seats: Dictionary[int, LobbySeat] = {}
		for slot: int in _team_size:
			seats[slot] = _seat_at(team_id, slot)
		_rosters[team_id].show_seats(seats, _team_size)
		_rosters[team_id].show_options(_team_options.is_changed(team_id))
	if _tournament != null:
		_tournament.offer_replays(NetworkManager.is_offline_mode)
	if _bar.visibility_picker != null:
		_bar.visibility_picker.refresh()
	if _bar.host_picker != null:
		_bar.host_picker.refresh()
	_bar.show_summary(LobbySettingsPanel.summary(_team_size, _num_periods, _period_duration,
			_rule_set, _bot_difficulty))
	_bar.show_can_fill(_has_open_seat())
	_refresh_spectators()
	_update_main_btn()
	if NetworkManager.is_host and _tournament == null:
		SteamManager.publish_game(_listing())


# Host: this lobby on the Open Games screen. A bot's seat is a joiner's to take.
func _listing() -> OpenGame:
	var game := OpenGame.new()
	game.team_size = _team_size
	game.rule_set = _rule_set
	game.num_periods = _num_periods
	game.period_duration = _period_duration
	game.bot_difficulty = _bot_difficulty
	game.watch_seats = GameRules.MAX_SPECTATORS
	for key: int in _lobby_slots:
		if LobbySlotKey.is_spectator(key):
			game.watch_seats -= 1
		else:
			game.humans += 1
	game.open_seats = game.seats() - game.humans
	return game


func _seat_at(team_id: int, slot: int) -> LobbySeat:
	var key: int = LobbySlotKey.encode(team_id, slot)
	var seat := LobbySeat.new()
	var edits_bots: bool = NetworkManager.is_host and _tournament == null and not _is_public()
	if _lobby_slots.has(key):
		var entry: Dictionary = _lobby_slots[key]
		seat.kind = LobbySeat.Kind.HUMAN
		seat.peer_id = entry.peer_id
		seat.player_name = entry.player_name
		if seat.player_name.is_empty():
			seat.player_name = tr(&"SLOT_PLAYER")
		seat.number = entry.get("jersey_number", 10)
		seat.hand = 0 if entry.is_left_handed else 1
		seat.title_id = _looks.look_for(entry).title_id
		seat.is_local = seat.peer_id == NetworkManager.local_peer_id()
		# The host (peer 1) starts the match rather than readying up.
		if seat.peer_id != 1:
			seat.ready = LobbySeat.Ready.READY if _ready_states.get(seat.peer_id, false) \
					else LobbySeat.Ready.WAITING
		if NetworkManager.is_host and not seat.is_local \
				and seat.peer_id in NetworkManager.connected_peer_ids():
			seat.action = LobbySeat.Action.KICK
		return seat
	seat.can_take = _tournament == null or _tournament.may_seat(team_id)
	if NetworkManager.pending_bot_slots.get(key, false):
		var identity: Dictionary = NetworkManager.pending_bot_identities.get(key, {})
		seat.kind = LobbySeat.Kind.BOT
		seat.player_name = identity.get("name", tr(&"SLOT_BOT"))
		seat.number = identity.get("number", 0)
		if identity.has("is_left_handed"):
			seat.hand = 0 if bool(identity.is_left_handed) else 1
	if edits_bots:
		seat.action = LobbySeat.Action.REMOVE_BOT if seat.kind == LobbySeat.Kind.BOT \
				else LobbySeat.Action.ADD_BOT
	return seat


# ── Clubs ─────────────────────────────────────────────────────────────────────
# A side with a human on it wears what its humans vote for; the local player
# votes on their own. A side with none wears what the host picks. A tournament's
# bracket decides both.

func _may_vote(team_id: int) -> bool:
	return _tournament == null and _team_of(NetworkManager.local_peer_id()) == team_id


func _may_pick(team_id: int) -> bool:
	if _tournament != null or not NetworkManager.is_host:
		return false
	for k: int in _lobby_slots:
		if LobbySlotKey.team_id(k) == team_id:
			return false
	return true


func _club_offer(team_id: int) -> String:
	if _may_vote(team_id):
		return tr(&"LOBBY_VOTE_TEAM")
	return tr(&"LOBBY_PICK_TEAM") if _may_pick(team_id) else ""


# A peer's side, or the spectators' when they have none.
func _team_of(peer_id: int) -> int:
	for k: int in _lobby_slots:
		if _lobby_slots[k].peer_id == peer_id:
			return LobbySlotKey.team_id(k)
	return GameRules.SPECTATOR_TEAM_ID


func _on_club_pressed(team_id: int) -> void:
	_picking_for = team_id
	if _may_vote(team_id):
		_club_picker.open(tr(&"LOBBY_VOTE_TEAM"), tr(&"LOBBY_VOTE_NOTE"), _my_color_slot, _board)
	elif _may_pick(team_id):
		_club_picker.open(tr(&"LOBBY_PICK_TEAM"), tr(&"LOBBY_PICK_NOTE"),
				_home_color_slot if team_id == 0 else _away_color_slot, _board)


# The roster may have changed while the picker was up, so what the pick means is
# read now. A vote is this session's alone: the favorite in the player's own
# settings only seeds it.
func _on_club_picked(club: int) -> void:
	if _may_vote(_picking_for):
		_my_color_slot = club
		NetworkManager.send_color_vote(club)
	elif _may_pick(_picking_for):
		if _picking_for == 0:
			_home_color_slot = club
		else:
			_away_color_slot = club
		NetworkManager.send_team_colors(_home_color_slot, _away_color_slot)
		_refresh_board()


# Client side of the host's direct picks (notify_team_colors RPC).
func _on_team_colors_changed(home_slot: int, away_slot: int) -> void:
	_home_color_slot = home_slot
	_away_color_slot = away_slot
	_refresh_board()


# ── Spectators ────────────────────────────────────────────────────────────────

func _refresh_spectators() -> void:
	var names: Array[String] = []
	for slot: int in GameRules.MAX_SPECTATORS:
		var key: int = LobbySlotKey.encode(GameRules.SPECTATOR_TEAM_ID, slot)
		if _lobby_slots.has(key):
			names.append(_lobby_slots[key].player_name)
	# A spectator gets back on the ice by pressing a seat. A tournament's host
	# stays on it: with the host watching, the club's game could start with no
	# human in it.
	var may_join: bool = not _is_watching(NetworkManager.local_peer_id()) \
			and (_tournament == null or not NetworkManager.is_host)
	_bar.show_spectators(names, may_join, _find_open_spectator_slot() >= 0)


func _is_watching(peer_id: int) -> bool:
	for k: int in _lobby_slots:
		if _lobby_slots[k].peer_id == peer_id:
			return LobbySlotKey.is_spectator(k)
	return false


func _on_spectate_pressed() -> void:
	var open: int = _find_open_spectator_slot()
	if open < 0:
		return
	NetworkManager.send_request_slot_swap(GameRules.SPECTATOR_TEAM_ID, open)


# ── Slot management ───────────────────────────────────────────────────────────

func _assign_slot(peer_id: int, team_id: int, slot: int, player_name: String, is_left_handed: bool, jersey_number: int = 10) -> void:
	# Clear any existing slot for this peer first.
	for k: int in _lobby_slots.keys():
		if _lobby_slots[k].peer_id == peer_id:
			_lobby_slots.erase(k)
			break
	_lobby_slots[LobbySlotKey.encode(team_id, slot)] = {
		"peer_id": peer_id,
		"player_name": player_name,
		"is_left_handed": is_left_handed,
		"jersey_number": jersey_number,
	}
	# If a player takes over a bot slot, retire the bot — otherwise it would
	# respawn the moment the player moved away. send_bot_slot is host-only;
	# clients pick up the change via the broadcast RPC.
	if team_id != GameRules.SPECTATOR_TEAM_ID:
		var bot_key: int = LobbySlotKey.encode(team_id, slot)
		if NetworkManager.pending_bot_slots.get(bot_key, false):
			NetworkManager.send_bot_slot(bot_key, false)

# Seat a peer: team by balance first (fairness beats position), then their
# preferred position's slot for the current mode (PlayerRules.preferred_slot —
# 3v3 merges the wing/defense pairs onto their side), then any open slot.
func _find_balanced_slot(peer_id: int) -> Array:
	var team0: int = 0
	var team1: int = 0
	for k: int in _lobby_slots:
		if LobbySlotKey.is_spectator(k):
			continue
		if LobbySlotKey.team_id(k) == 0: team0 += 1
		else: team1 += 1
	var preferred_team: int = 0 if team0 <= team1 else 1
	var want: int = PlayerRules.preferred_slot(
			NetworkManager.get_peer_position(peer_id), _team_size)
	var teams: Array[int] = [preferred_team, 1 - preferred_team]
	if _tournament != null:
		teams = [_tournament.club_side()]
	for attempt_team: int in teams:
		if want < _team_size and not _lobby_slots.has(LobbySlotKey.encode(attempt_team, want)):
			return [attempt_team, want]
		for s: int in _team_size:
			if not _lobby_slots.has(LobbySlotKey.encode(attempt_team, s)):
				return [attempt_team, s]
	return []

func _find_open_spectator_slot() -> int:
	for s: int in GameRules.MAX_SPECTATORS:
		if not _lobby_slots.has(LobbySlotKey.encode(GameRules.SPECTATOR_TEAM_ID, s)):
			return s
	return -1

func _build_roster_array() -> Array:
	var result: Array = []
	for k: int in _lobby_slots:
		var team_id: int = LobbySlotKey.team_id(k)
		var slot: int = LobbySlotKey.slot(k)
		var entry: Dictionary = _lobby_slots[k]
		var is_ready: bool = _ready_states.get(entry.peer_id, false)
		result.append([entry.peer_id, team_id, slot, entry.player_name, entry.is_left_handed,
				entry.get("jersey_number", 10), is_ready] + _looks.look_for(entry).cosmetics_to_wire())
	return result

# Live vote resolution. Walks the current roster, buckets each player's vote
# onto their currently assigned team, then asks ColorVoteRules for the new
# (home, away) pair — passing the previous winners as sticky hints so an
# already-tied lead doesn't re-roll on every unrelated vote change. A team
# with no human voters has an empty pool, and its current slot rides through
# as the fallback default — which is exactly how the host's direct pick for
# a humanless team survives resolution.
func _recompute_resolved_colors() -> void:
	if _tournament != null:
		return
	var home_votes: Array[int] = []
	var away_votes: Array[int] = []
	for k: int in _lobby_slots:
		if LobbySlotKey.is_spectator(k):
			continue
		var entry: Dictionary = _lobby_slots[k]
		var peer_id: int = entry.peer_id
		if not _color_votes.has(peer_id):
			continue
		var team_id: int = LobbySlotKey.team_id(k)
		var vote: int = int(_color_votes[peer_id])
		if team_id == 0:
			home_votes.append(vote)
		else:
			away_votes.append(vote)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var resolved: Array[int] = ColorVoteRules.resolve_team_colors(
			home_votes, away_votes,
			TeamColorRegistry.get_all_slots(),
			_home_color_slot,
			_away_color_slot,
			rng,
			_home_color_slot,
			_away_color_slot)
	_home_color_slot = resolved[0]
	_away_color_slot = resolved[1]

func _broadcast_confirm(peer_id: int, team_id: int, slot: int) -> void:
	var entry: Dictionary = _lobby_slots.get(LobbySlotKey.encode(team_id, slot), {})
	if entry.is_empty():
		return
	if team_id == GameRules.SPECTATOR_TEAM_ID:
		# Spectators don't carry a jersey palette; pass zero colors so the receiving
		# side knows to take the spectator path rather than spawn a skater.
		NetworkManager.send_confirm_slot_swap(peer_id, -1, -1, team_id, slot,
				Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0))
		return
	var color_slot: int = _home_color_slot if team_id == 0 else _away_color_slot
	var colors: Dictionary = TeamColorRegistry.get_colors(color_slot, team_id)
	NetworkManager.send_confirm_slot_swap(peer_id, -1, -1, team_id, slot,
			colors.jersey, colors.helmet, colors.pants)


# Start for the host, once every guest on the ice is ready; Ready for a guest.
# Spectators neither ready up nor hold the start.
func _update_main_btn() -> void:
	if _bar == null:
		return
	if _tournament != null:
		_show_who_is_ready()
	if not NetworkManager.is_host:
		_bar.show_main(tr(&"LOBBY_UNREADY") if _local_is_ready else tr(&"LOBBY_READY"), true,
				not _is_watching(NetworkManager.local_peer_id()))
		return
	_bar.show_main(tr(&"LOBBY_START") if _tournament == null else _tournament.start_text(),
			_all_ready())


func _show_who_is_ready() -> void:
	var guests: Array[int] = []
	guests.assign(_ready_states.keys().filter(func(peer_id: int) -> bool:
		return not _is_watching(peer_id)))
	_tournament.show_ready(guests.filter(func(peer_id: int) -> bool:
		return _ready_states[peer_id]).size(), guests.size())


func _all_ready() -> bool:
	for peer_id: int in _ready_states:
		if not _ready_states[peer_id] and not _is_watching(peer_id):
			return false
	return true


# ── Signal handlers ───────────────────────────────────────────────────────────

func _on_peer_joined(peer_id: int) -> void:
	if not NetworkManager.is_host:
		return
	var target: Array = _find_balanced_slot(peer_id)
	if target.is_empty():
		# Player roster full — fall back to a spectator slot. If those are also
		# full, drop the assignment (peer stays connected but in limbo).
		var spec_slot: int = _find_open_spectator_slot()
		if spec_slot < 0:
			return
		target = [GameRules.SPECTATOR_TEAM_ID, spec_slot]
	var name_val: String = NetworkManager.get_peer_name(peer_id)
	var is_left: bool = NetworkManager.get_peer_handedness(peer_id)
	var num: int = NetworkManager.get_peer_number(peer_id)
	_assign_slot(peer_id, target[0], target[1], name_val, is_left, num)
	_ready_states[peer_id] = false
	var roster: Array = _build_roster_array()
	for existing_peer: int in NetworkManager.connected_peer_ids():
		NetworkManager.send_lobby_roster(existing_peer, roster)
	NetworkManager.send_color_votes_to(peer_id, _color_votes)
	NetworkManager.send_team_colors_to(peer_id, _home_color_slot, _away_color_slot)
	NetworkManager.send_team_options_to(peer_id)
	NetworkManager.send_lobby_settings_to(peer_id, _num_periods, _period_duration, _ot_enabled,
			_rule_set, _team_size, _bot_difficulty, _goalie_difficulty, _fighting, _drop_in)
	NetworkManager.send_bot_slots_to(peer_id, NetworkManager.pending_bot_slots, NetworkManager.pending_bot_identities)
	_broadcast_confirm(peer_id, target[0], target[1])
	_refresh_board()

func _on_peer_disconnected(peer_id: int) -> void:
	for k: int in _lobby_slots.keys():
		if _lobby_slots[k].peer_id == peer_id:
			_lobby_slots.erase(k)
			break
	_ready_states.erase(peer_id)
	_color_votes.erase(peer_id)
	_keep_full()
	_refresh_board()

func _on_seat_pressed(slot: int, team_id: int) -> void:
	if _seat_at(team_id, slot).can_take:
		NetworkManager.send_request_slot_swap(team_id, slot)


func _on_seat_pointed(slot: int, pointed: bool, team_id: int) -> void:
	var key: int = LobbySlotKey.encode(team_id, slot)
	if pointed:
		_backdrop.point_at(key)
	else:
		_backdrop.point_away(key)


# The host's button on a row.
func _on_seat_acted(slot: int, team_id: int) -> void:
	var seat: LobbySeat = _seat_at(team_id, slot)
	match seat.action:
		LobbySeat.Action.ADD_BOT, LobbySeat.Action.REMOVE_BOT:
			NetworkManager.send_bot_slot(LobbySlotKey.encode(team_id, slot),
					seat.action == LobbySeat.Action.ADD_BOT)
		LobbySeat.Action.KICK:
			_kick_pending_peer = seat.peer_id
			_kick_confirm.open(tr(&"LOBBY_KICK_CONFIRM") % seat.player_name,
					tr(&"LOBBY_REMOVE"), _board)

func _find_peer_identity(peer_id: int) -> Dictionary:
	for k: int in _lobby_slots:
		if _lobby_slots[k].peer_id == peer_id:
			var entry: Dictionary = _lobby_slots[k]
			return {
				"player_name": entry.player_name,
				"is_left_handed": entry.is_left_handed,
				"jersey_number": entry.get("jersey_number", 10),
			}
	return { "player_name": "", "is_left_handed": true, "jersey_number": 10 }

func _on_slot_swap_requested(peer_id: int, new_team_id: int, new_slot: int) -> void:
	if not NetworkManager.is_host:
		return
	if not LobbySlotKey.is_seat(new_team_id, new_slot, _team_size):
		return
	if _lobby_slots.has(LobbySlotKey.encode(new_team_id, new_slot)):
		return
	if _tournament != null and not _tournament.may_seat(new_team_id):
		return
	if new_team_id != GameRules.SPECTATOR_TEAM_ID:
		var count: int = 0
		for k: int in _lobby_slots:
			if LobbySlotKey.is_spectator(k):
				continue
			if LobbySlotKey.team_id(k) == new_team_id:
				count += 1
		if count >= _team_size:
			return
	var identity: Dictionary = _find_peer_identity(peer_id)
	_assign_slot(peer_id, new_team_id, new_slot,
			identity.player_name, identity.is_left_handed, identity.jersey_number)
	_broadcast_confirm(peer_id, new_team_id, new_slot)
	_keep_full()
	_refresh_board()

func _on_slot_swap_confirmed(peer_id: int, _old_team_id: int, _old_slot: int,
		new_team_id: int, new_slot: int,
		_jersey: Color, _helmet: Color, _pants: Color) -> void:
	var identity: Dictionary = _find_peer_identity(peer_id)
	_assign_slot(peer_id, new_team_id, new_slot,
			identity.player_name, identity.is_left_handed, identity.jersey_number)
	_refresh_board()

func _on_lobby_roster_synced(roster: Array) -> void:
	_lobby_slots.clear()
	_ready_states.clear()
	for entry: Array in roster:
		var peer_id: int = entry[0]
		var team_id: int = entry[1]
		var slot: int    = entry[2]
		var p_name: String = entry[3] if entry.size() > 3 else "Player"
		var is_left: bool = entry[4] if entry.size() > 4 else true
		var p_number: int = entry[5] if entry.size() > 5 else 10
		var is_ready: bool = entry[6] if entry.size() > 6 else false
		_looks.remember(entry)
		_lobby_slots[LobbySlotKey.encode(team_id, slot)] = {
			"peer_id": peer_id,
			"player_name": p_name,
			"is_left_handed": is_left,
			"jersey_number": p_number,
		}
		# Host (peer_id 1) doesn't participate in the ready-check.
		if peer_id != 1:
			_ready_states[peer_id] = is_ready
	_refresh_board()

func _on_player_ready_changed(peer_id: int, is_ready: bool) -> void:
	# Host doesn't need to be ready — only track non-host peers.
	if peer_id == 1:
		return
	_ready_states[peer_id] = is_ready
	if peer_id == NetworkManager.local_peer_id():
		_local_is_ready = is_ready
		_update_main_btn()
	_refresh_board()

func _on_color_vote_changed(peer_id: int, color_slot: int) -> void:
	_color_votes[peer_id] = color_slot
	_refresh_board()

func _on_color_votes_synced(votes: Dictionary) -> void:
	_color_votes = votes.duplicate()
	# Make sure our own vote is still recorded after a full sync.
	_color_votes[NetworkManager.local_peer_id()] = _my_color_slot
	_refresh_board()

func _on_kick_confirmed() -> void:
	if _kick_pending_peer > 0:
		NetworkManager.kick_peer(_kick_pending_peer,
				"You were removed from the lobby by the host.")
	_kick_pending_peer = -1

func _on_bot_slot_changed(_key: int, _is_bot: bool) -> void:
	_refresh_board()

func _on_bot_slots_synced(_bot_slots: Dictionary) -> void:
	_refresh_board()

func _on_lobby_settings_synced(num_periods: int, period_duration: float, ot_enabled: bool, rule_set: int,
		team_size: int, bot_difficulty: int, goalie_difficulty: int, fighting: bool,
		drop_in: bool) -> void:
	_num_periods = num_periods
	_period_duration = period_duration
	_ot_enabled = ot_enabled
	_rule_set = rule_set
	_bot_difficulty = bot_difficulty
	_goalie_difficulty = goalie_difficulty
	_fighting = fighting
	_drop_in = drop_in
	_apply_team_size(team_size)
	if _settings_panel != null:
		_settings_panel.apply_settings(num_periods, period_duration, ot_enabled, rule_set, team_size,
				bot_difficulty, goalie_difficulty, fighting, drop_in)

func _on_settings_panel_changed(num_periods: int, period_duration: float, ot_enabled: bool, rule_set: int,
		team_size: int, bot_difficulty: int, goalie_difficulty: int, fighting: bool,
		drop_in: bool) -> void:
	_num_periods = num_periods
	_period_duration = period_duration
	_ot_enabled = ot_enabled
	_rule_set = rule_set
	_bot_difficulty = bot_difficulty
	_goalie_difficulty = goalie_difficulty
	_fighting = fighting
	_drop_in = drop_in
	_apply_team_size(team_size)
	# Remember the mode and rule set across sessions — an authored HOST pick
	# only, which this local-panel path is (the synced receive path
	# deliberately doesn't save: a joined lobby's settings are the host's
	# choice, not yours). Gated on an actual change so period/OT tweaks don't
	# rewrite the prefs file.
	if NetworkManager.is_host and (team_size != PlayerPrefs.preferred_team_size
			or rule_set != PlayerPrefs.preferred_rule_set):
		PlayerPrefs.preferred_team_size = team_size
		PlayerPrefs.preferred_rule_set = rule_set
		PlayerPrefs.save()
	NetworkManager.send_lobby_settings(num_periods, period_duration, ot_enabled, rule_set, team_size,
			bot_difficulty, goalie_difficulty, fighting, drop_in)

# Applies a mode (team size) change to the live lobby: resizes the visible
# grid and — host only — evicts anything seated in a slot the new size no
# longer fields (a 5v5 → 3v3 flip with players/bots on LD/RD). Bots retire;
# humans re-seat into the first open slot (spectator gallery as the overflow
# valve so nobody is ever silently dropped).
func _apply_team_size(team_size: int) -> void:
	var changed: bool = team_size != _team_size
	_team_size = team_size
	if not changed or not NetworkManager.is_host:
		_refresh_board()
		return
	# Retire bots parked beyond the new size.
	for bot_key: int in NetworkManager.pending_bot_slots.keys():
		if NetworkManager.pending_bot_slots[bot_key] \
				and not LobbySlotKey.is_spectator(bot_key) \
				and LobbySlotKey.slot(bot_key) >= team_size:
			NetworkManager.send_bot_slot(bot_key, false)
	# Re-seat humans stranded on now-invalid slots.
	for k: int in _lobby_slots.keys():
		if LobbySlotKey.is_spectator(k) or LobbySlotKey.slot(k) < team_size:
			continue
		var entry: Dictionary = _lobby_slots[k]
		var seat: Array = _find_balanced_slot(entry.peer_id)
		if seat.is_empty():
			var spec_slot: int = _find_open_spectator_slot()
			if spec_slot == -1:
				continue  # nowhere to go
			seat = [GameRules.SPECTATOR_TEAM_ID, spec_slot]
		_assign_slot(entry.peer_id, seat[0], seat[1],
				entry.player_name, entry.is_left_handed, entry.jersey_number)
		_broadcast_confirm(entry.peer_id, seat[0], seat[1])
	_keep_full()
	_refresh_board()

func _on_game_started(config: Dictionary) -> void:
	# A server's match, which PartyTrip brings up.
	if GameManager.party.trip.is_at_a_server():
		return
	NetworkManager.pending_game_config = config
	NetworkManager.pending_lobby_slots = _build_pending_slots()
	# The match is on its way in: a Back press during the scene-change window
	# must not tear the session down out from under it.
	_leaving = true
	get_tree().change_scene_to_file(Constants.SCENE_HOCKEY)

func _build_pending_slots() -> Dictionary:
	var result: Dictionary = {}
	for k: int in _lobby_slots:
		var team_id: int = LobbySlotKey.team_id(k)
		var slot: int = LobbySlotKey.slot(k)
		var entry: Dictionary = _lobby_slots[k]
		result[entry.peer_id] = {
			"team_id": team_id,
			"team_slot": slot,
			"player_name": entry.player_name,
			"is_left_handed": entry.is_left_handed,
			"jersey_number": entry.get("jersey_number", 10),
		}
	return result

func _on_ready_pressed() -> void:
	_local_is_ready = not _local_is_ready
	_update_main_btn()
	NetworkManager.send_player_ready(_local_is_ready)

func _on_start_pressed() -> void:
	if _tournament != null and _tournament.is_over():
		_finish_tournament()
		return
	if GameManager.party.trip.stage != PartyTrip.Stage.HOME:
		return
	if _goes_to_a_server():
		if await GameManager.party.go_to_a_server(_server_config()):
			return
		# Whoever was here may have gone while it was asked for.
		if _leaving or not NetworkManager.is_host:
			return
	NetworkManager.send_game_start(_match_settings())


func _goes_to_a_server() -> bool:
	return _bar.host_picker.wants_server()


# This lobby's match, for a server: the same settings, and everyone by SteamID.
func _server_config() -> MatchConfig:
	var config := MatchConfig.new()
	config.take_settings(_match_settings())
	config.bot_difficulty = _bot_difficulty
	config.goalie_difficulty = _goalie_difficulty
	config.open = _is_public()
	if not config.open:
		config.invite_code = Crypto.new().generate_random_bytes(16).hex_encode()
	config.late_joiners = _drop_in
	config.cup = _tournament != null
	config.team_options = NetworkManager.pending_team_options
	config.leader = SteamManager.steam_id
	for key: int in _lobby_slots:
		var peer_id: int = _lobby_slots[key].peer_id
		var steam_id: int = SteamManager.steam_id if peer_id == NetworkManager.local_peer_id() \
				else NetworkManager.get_peer_steam_id(peer_id)
		if LobbySlotKey.is_spectator(key):
			config.add_watcher(steam_id)
		else:
			config.seat_player(LobbySlotKey.team_id(key), LobbySlotKey.slot(key), steam_id)
	for key: int in NetworkManager.pending_bot_slots:
		if NetworkManager.pending_bot_slots[key] and not _lobby_slots.has(key):
			config.seat_bot(LobbySlotKey.team_id(key), LobbySlotKey.slot(key))
	return config


func _match_settings() -> Dictionary:
	# _home_color_slot / _away_color_slot already reflect the live vote tally —
	# every vote and slot change has been folded in by _refresh_board →
	# _recompute_resolved_colors. Just ship the current values.
	var config: Dictionary = {
		"num_periods": _num_periods,
		"period_duration": _period_duration,
		"ot_enabled": _ot_enabled,
		"ot_duration": GameRules.OT_DURATION,
		"home_color_slot": _home_color_slot,
		"away_color_slot": _away_color_slot,
		"rule_set": _rule_set,
		"team_size": _team_size,
		"fighting": _fighting,
		# Minted on the host and broadcast via game_start so every peer shares
		# the same id. Used as the .mreplay filename and (Feature C) stored on
		# career_stats rows so a game can be reconstructed across players.
		"game_id": PlayerPrefs.generate_uuid(),
	}
	if _tournament != null:
		_fill_open_slots_with_bots()
		_tournament.apply_to_config(config)
		GameManager.tournament.begin_match()
	return config

# Back / B / Escape. Offline the lobby is the local player's own, so leaving is
# instant. Online it disconnects them — and a host takes everyone along to free
# play — so it goes through a confirm first, the same bar PauseMenu holds
# "Return to Free Play" to. That's what keeps a stray B press in the lobby from
# reading as "the game exited".
func _on_back_pressed() -> void:
	if _leaving or _leave_confirm.visible:
		return
	if NetworkManager.is_offline_mode:
		_leave_to_free_play()
		return
	_leave_confirm.open(tr(&"LOBBY_LEAVE"), tr(&"LOBBY_LEAVE_YES"), _board,
			tr(&"LOBBY_LEAVE_HOST_NOTE") if GameManager.party.leads_others() else "")


# The host's first one takes an offline lobby online for it.
func _on_invite_pressed() -> void:
	var why: String = await GameManager.party.invite()
	if not why.is_empty() and is_inside_tree() and _bar.visibility_picker != null:
		_bar.visibility_picker.say(why)


# The session stays as it is, and the replay viewer comes back to it
# (GameManager.return_to_replays).
func _watch_replay(path: String) -> void:
	if _leaving or not NetworkManager.is_offline_mode:
		return
	_leaving = true
	# Drops a Steam lobby still being made, which would open with nobody in it.
	NetworkManager.detach_online()
	NetworkManager.pending_replay_path = path
	GameManager.on_scene_exit()
	get_tree().change_scene_to_file(Constants.SCENE_REPLAY_VIEWER)


func _leave_to_free_play() -> void:
	if _leaving:
		return
	_leaving = true
	GameManager.leave_for_free_play()
