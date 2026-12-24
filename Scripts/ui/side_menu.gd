class_name SideMenu
extends CanvasLayer

# The free-play menu, down the right edge over the rink: the player's banner, the
# activities, and a footer. Each activity opens its own popup over it.

signal opened
signal closed
# Raised by the footer's Report Bug button. The HUD owns the dialog (it's also
# reachable from the pause menu and the mouse-only HUD icon), so this is a
# request, not an open.
signal bug_report_requested

const _PANEL_WIDTH: float = 440.0
const _BG_ALPHA: float = 0.94
# The dimming of the ice beside the panel, fading out this far from it.
const _SHADE_WIDTH: float = 200.0
const _SHADE_ALPHA: float = 0.32
const _SLIDE_PX: float = 70.0
const _SLIDE_S: float = 0.2

var _root: Control = null
var _panel: PanelContainer = null
var _slide: Tween = null
var _player_card: SideMenuPlayerCard = null
var _callout: Control = null
var _play_row: SideMenuRow = null
var _tutorial_row: SideMenuRow = null
# The player card and the rows, top to bottom.
var _items: Array[SideMenuItem] = []
var _lit: SideMenuItem = null
# What the pad last had focus on, so closing a popup returns focus there rather
# than to the top of the list.
var _last_focus: Control = null
# Re-resolved to the active device (ESC ↔ back button) on a mid-session swap.
var _close_hint_label: Label = null

var _player_popup: PlayerSettingsPopup = null
var _play_popup: PlayPopup = null
var _practice: PracticePopup = null
var _tournament_setup: TournamentSetupPopup = null
var _tournament_replace_confirm: ConfirmDialog = null
# The setup popup's draft, held while the replace confirm is up.
var _pending_tournament: TournamentState = null
var _career_screen: CareerStatsScreen = null
var _trophy_case: TrophyCaseScreen = null
var _options_container: Control = null
var _options_panel: OptionsPanel = null
var _exit_confirm: ConfirmDialog = null
var _loading_screen: LoadingScreen = null


func _ready() -> void:
	layer = 20
	visible = false
	_build_panel()
	_build_popups()
	_wire_focus_wall()
	_maybe_offer_reconnect()


# Controller: while any popup is up, wall focus off from the panel so the D-pad
# can't step out of it and back onto a row behind the scrim. Driven off
# visibility_changed rather than the individual open/close sites so no close path
# — X button, Escape, a launched popup hiding itself — can forget to lift it.
func _wire_focus_wall() -> void:
	for screen: Control in _screens():
		screen.visibility_changed.connect(_sync_nav_focus_wall)
	for dialog: CanvasLayer in _dialogs():
		dialog.visibility_changed.connect(_sync_nav_focus_wall)
	_loading_screen.visibility_changed.connect(_sync_nav_focus_wall)


func _screens() -> Array[Control]:
	return [_options_container, _player_popup, _tournament_setup, _career_screen, _trophy_case]


func _dialogs() -> Array[CanvasLayer]:
	return [_play_popup, _practice, _tournament_replace_confirm, _exit_confirm]


func _is_covered() -> bool:
	for screen: Control in _screens():
		if screen.visible:
			return true
	for dialog: CanvasLayer in _dialogs():
		if dialog.visible:
			return true
	return false


# The loading screen is opaque and sits above everything (layer 100), so it walls
# off the screens as well as the panel.
func _sync_nav_focus_wall() -> void:
	var loading: bool = _loading_screen.visible
	for screen: Control in _screens():
		ControllerNav.set_subtree_focusable(screen, not loading)
	ControllerNav.set_subtree_focusable(_panel, not (loading or _is_covered()))


# A mid-match connection loss returns the player to free play (rebuilding this
# scene) and leaves a lobby id on NetworkManager. Surface a Reconnect prompt
# over the fresh scene so they can rejoin and reclaim their held slot. Consumed
# once — cleared here so a later host/join doesn't re-show it.
func _maybe_offer_reconnect() -> void:
	var lobby_id: int = NetworkManager.pending_reconnect_lobby_id
	if lobby_id == 0:
		return
	NetworkManager.pending_reconnect_lobby_id = 0
	_loading_screen.show_reconnect(tr(&"JOIN_CONNECTION_LOST"),
			func() -> void: _on_join_pressed(lobby_id))


# Every popup but Options closes itself on ui_cancel.
func _unhandled_input(event: InputEvent) -> void:
	if not visible or not event.is_action_pressed(&"ui_cancel"):
		return
	if _options_container.visible:
		_options_container.visible = false
	elif _is_covered():
		return
	else:
		close()
	get_viewport().set_input_as_handled()


func open() -> void:
	if visible:
		return
	visible = true
	_refresh_player_card()
	_refresh_notes()
	_slide_in()
	# The menu can be reopened with a launched popup still up (it owns its own
	# dismissal), and the rows must stay unreachable until it closes.
	_sync_nav_focus_wall()
	ControllerNav.grab_focus(_items[0])
	opened.emit()


func close() -> void:
	if not visible:
		return
	_options_container.visible = false
	_play_popup.close()
	_practice.close()
	_exit_confirm.visible = false
	_light(null)
	visible = false
	closed.emit()


func _slide_in() -> void:
	if _slide != null:
		_slide.kill()
	_panel.offset_left = -_PANEL_WIDTH + _SLIDE_PX
	_panel.offset_right = _SLIDE_PX
	_root.modulate.a = 0.0
	_slide = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_slide.tween_property(_panel, "offset_left", -_PANEL_WIDTH, _SLIDE_S)
	_slide.tween_property(_panel, "offset_right", 0.0, _SLIDE_S)
	_slide.tween_property(_root, "modulate:a", 1.0, _SLIDE_S)


func _return_focus_to_menu() -> void:
	ControllerNav.grab_focus(_last_focus if _last_focus != null else _items[0])


# When a launched popup hides, pull focus back to the menu list. Fires on show
# too — guarded on the popup being hidden.
func _on_child_popup_hidden(popup: CanvasItem) -> void:
	if visible and not popup.visible:
		_return_focus_to_menu()


# ── Panel ────────────────────────────────────────────────────────────────────

func _build_panel() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = MenuStyle.ui_theme()
	add_child(_root)
	_root.add_child(_build_shade())

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(MenuStyle.BROADCAST_BG, _BG_ALPHA)
	# Drawn past the screen's edge, for the slide.
	panel_style.expand_margin_right = _SLIDE_PX
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override(&"panel", panel_style)
	_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_panel.offset_left = -_PANEL_WIDTH
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 0)
	_panel.add_child(column)

	_player_card = SideMenuPlayerCard.new()
	_add_item(column, _player_card, _on_player_card_pressed)
	if not PlayerPrefs.has_opened_player_settings:
		_callout = _build_callout()
		column.add_child(_callout)

	column.add_child(_gap(22.0))
	_play_row = _add_row(column, tr(&"MENU_PLAY"), SideMenuRow.Rank.LEAD, _on_play_pressed)
	column.add_child(_gap(6.0))
	_tutorial_row = _add_row(column, tr(&"MENU_TUTORIAL"), SideMenuRow.Rank.MAIN,
			_on_tutorial_pressed)
	_add_row(column, tr(&"MENU_DRILLS"), SideMenuRow.Rank.MAIN, _on_drills_pressed)
	# Career hosts both the Supabase-backed stats tabs and the local Replays
	# tab, so the row is never gated — the stats tabs surface their own
	# stat-sharing notice, while replays always work.
	_add_row(column, tr(&"MENU_CAREER"), SideMenuRow.Rank.MAIN, _on_career_pressed)
	_add_row(column, tr(&"MENU_TROPHY_CASE"), SideMenuRow.Rank.MAIN, _on_trophy_case_pressed)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(spacer)
	_add_row(column, tr(&"MENU_OPTIONS"), SideMenuRow.Rank.SMALL, _on_options_pressed)
	_add_row(column, tr(&"GAME_OVER_EXIT"), SideMenuRow.Rank.SMALL, _on_exit_pressed)
	column.add_child(_gap(14.0))
	column.add_child(_build_footer())
	_refresh_player_card()


func _build_shade() -> TextureRect:
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(MenuStyle.SCRIM, 0.0),
			Color(MenuStyle.SCRIM, _SHADE_ALPHA)])
	var across := GradientTexture2D.new()
	across.gradient = ramp
	across.fill_to = Vector2(1.0, 0.0)
	var shade := TextureRect.new()
	shade.texture = across
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	shade.offset_left = -_PANEL_WIDTH - _SHADE_WIDTH
	shade.offset_right = -_PANEL_WIDTH
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return shade


func _add_row(parent: VBoxContainer, title: String, rank: SideMenuRow.Rank,
		handler: Callable) -> SideMenuRow:
	var row := SideMenuRow.new(title, rank)
	_add_item(parent, row, handler)
	return row


func _add_item(parent: VBoxContainer, item: SideMenuItem, handler: Callable) -> void:
	item.pressed.connect(handler)
	item.pointed.connect(_light)
	item.unpointed.connect(_on_item_unpointed)
	item.focus_entered.connect(func() -> void: _last_focus = item)
	_items.append(item)
	parent.add_child(item)


# Lights one item and puts out the one before it; null leaves none lit.
func _light(item: SideMenuItem) -> void:
	if item == _lit:
		return
	if _lit != null:
		_lit.set_lit(false)
	_lit = item
	if _lit != null:
		_lit.set_lit(true)


# The pad's place stays lit while the pointer it isn't using leaves the item.
func _on_item_unpointed(item: SideMenuItem) -> void:
	if item == _lit and not (item.has_focus() and ControllerNav.active()):
		_light(null)


# First run: points a new player at the card above it, until they open it.
func _build_callout() -> Control:
	var strip := PanelContainer.new()
	var fill := StyleBoxFlat.new()
	fill.bg_color = MenuStyle.TEAL
	fill.content_margin_left = SideMenuRow.LEFT_PX
	fill.content_margin_top = 8.0
	fill.content_margin_bottom = 8.0
	strip.add_theme_stylebox_override(&"panel", fill)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label: Label = LobbyRosterRow.label(15, MenuStyle.ON_TEAL, MenuStyle.NAME_FONT)
	label.text = "↑  " + tr(&"MENU_FIRST_RUN")
	strip.add_child(label)
	MenuStyle.pulse(label)
	return strip


func _dismiss_callout() -> void:
	if _callout == null:
		return
	PlayerPrefs.mark_player_settings_opened()
	_callout.queue_free()
	_callout = null


func _refresh_player_card() -> void:
	var draft: PlayerDraft = PlayerDraft.from_prefs()
	_player_card.show_player(draft)
	for item: SideMenuItem in _items:
		if item is SideMenuRow:
			(item as SideMenuRow).set_club(draft.color_slot)


# What there is to pick up again: the tournament's next game, the course's parts.
func _refresh_notes() -> void:
	var saved: TournamentState = GameManager.tournament.saved()
	var playing: bool = saved != null \
			and TournamentRules.status(saved) == TournamentRules.Status.IN_PROGRESS
	_play_row.set_note(TournamentCopy.status_line(saved) if playing else "")
	var done: int = 0
	for id: String in TutorialRegistry.ALL_IDS:
		if PlayerPrefs.is_tutorial_complete(id):
			done += 1
	_tutorial_row.set_note("%d / %d" % [done, TutorialRegistry.ALL_IDS.size()])


static func _gap(height: float) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size.y = height
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return gap


func _build_footer() -> Control:
	var strip := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(MenuStyle.SURFACE_INPUT, 0.6)
	style.border_color = MenuStyle.BROADCAST_BORDER_T
	style.border_width_top = 1
	style.expand_margin_right = _SLIDE_PX
	style.content_margin_left = SideMenuRow.LEFT_PX
	style.content_margin_right = 24.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	strip.add_theme_stylebox_override(&"panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	strip.add_child(row)

	var close_chip: PanelContainer = ControllerGlyphs.chip(_close_hint_text())
	_close_hint_label = close_chip.get_child(0) as Label
	row.add_child(close_chip)
	InputDeviceTracker.device_changed.connect(_refresh_device_prompt)
	var close_label: Label = LobbyRosterRow.label(13, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	close_label.text = tr(&"MENU_CLOSE")
	close_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(close_label)

	# The pad's ONLY route to the reporter — the HUD's bug icon is a mouse
	# affordance with a deliberately invisible focus ring.
	var bug_btn := Button.new()
	bug_btn.text = tr(&"REPORT_BUG")
	bug_btn.flat = true
	bug_btn.add_theme_font_size_override(&"font_size", 13)
	bug_btn.add_theme_color_override(&"font_color", MenuStyle.TEXT_DIM)
	bug_btn.add_theme_color_override(&"font_hover_color", MenuStyle.TEAL_HOVER)
	MenuStyle.apply_focus_ring(bug_btn)
	bug_btn.pressed.connect(func() -> void: bug_report_requested.emit())
	SoundManager.wire_button(bug_btn)
	row.add_child(bug_btn)

	var version_label: Label = LobbyRosterRow.label(13, MenuStyle.TEXT_MUTED, MenuStyle.UI_FONT)
	version_label.text = "v%s" % BuildInfo.VERSION
	row.add_child(version_label)
	return strip


# The nav panel, handed to a dialog that opens OVER this menu (the bug reporter)
# so it can wall focus off from the rows behind it.
func focus_root() -> Control:
	return _panel


# Close-hint label for the active device: keyboard ESC, else the pad's back button
# (brand-aware — B on Xbox, ○ on PlayStation).
func _close_hint_text() -> String:
	return ControllerGlyphs.prompt(tr(&"MENU_CLOSE_KEY"), ControllerGlyphs.joy_label(JOY_BUTTON_B))


func _refresh_device_prompt(_is_gamepad: bool) -> void:
	_close_hint_label.text = _close_hint_text()


# ── Popups ───────────────────────────────────────────────────────────────────

func _build_popups() -> void:
	_player_popup = PlayerSettingsPopup.new()
	_player_popup.visibility_changed.connect(_refresh_player_card)
	add_child(_player_popup)

	_play_popup = PlayPopup.new()
	_play_popup.start_pressed.connect(_on_start_game_pressed)
	_play_popup.join_pressed.connect(_on_join_pressed)
	_play_popup.tournament_continue_pressed.connect(_on_tournament_continue_pressed)
	_play_popup.tournament_new_pressed.connect(_on_tournament_new_pressed)
	add_child(_play_popup)

	_practice = PracticePopup.new()
	_practice.tutorial_picked.connect(_launch_tutorial)
	_practice.drill_picked.connect(_launch_drill)
	add_child(_practice)

	_tournament_setup = TournamentSetupPopup.new()
	_tournament_setup.start_pressed.connect(_on_tournament_setup_confirmed)
	add_child(_tournament_setup)
	_tournament_replace_confirm = ConfirmDialog.new()
	_tournament_replace_confirm.confirmed.connect(_start_pending_tournament)
	_tournament_replace_confirm.cancelled.connect(func() -> void: _pending_tournament = null)
	add_child(_tournament_replace_confirm)
	_exit_confirm = ConfirmDialog.new()
	_exit_confirm.confirmed.connect(func() -> void: get_tree().quit())
	add_child(_exit_confirm)

	# Steam overlay "Join Game" / accepted invite (and `+connect_lobby` launch)
	# routes straight into the join flow.
	SteamManager.lobby_invite_accepted.connect(_on_invite_accepted)

	_career_screen = CareerStatsScreen.new()
	add_child(_career_screen)
	_trophy_case = TrophyCaseScreen.new()
	add_child(_trophy_case)
	_build_options_overlay()

	# The dialogs hand focus back themselves.
	for screen: Control in _screens():
		screen.visibility_changed.connect(_on_child_popup_hidden.bind(screen))

	_loading_screen = LoadingScreen.new()
	_loading_screen.cancel_pressed.connect(_on_join_cancelled)
	add_child(_loading_screen)

	# An invite accepted while no SideMenu was alive to hear the signal —
	# cold launch via `+connect_lobby` (Boot title card) or an overlay accept
	# in the Lobby scene — was stashed by SteamManager. Deferred so the join
	# teardown doesn't run inside this scene's _ready.
	var stashed_invite: int = SteamManager.consume_pending_invite()
	if stashed_invite != 0:
		_on_join_pressed.call_deferred(stashed_invite)


# Live overlay accept: consume the stash SteamManager set alongside the emit
# so a later SideMenu rebuild can't replay this invite.
func _on_invite_accepted(lobby_id: int) -> void:
	SteamManager.consume_pending_invite()
	_on_join_pressed(lobby_id)


func _build_options_overlay() -> void:
	var overlay := ColorRect.new()
	overlay.color = MenuStyle.SCRIM
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			_options_container.visible = false)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH

	var options := OptionsPanel.new()
	options.close_requested.connect(func() -> void:
		_options_container.visible = false)
	panel.add_child(options)
	_options_panel = options

	_options_container = Control.new()
	_options_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_options_container.visible = false
	_options_container.add_child(overlay)
	_options_container.add_child(panel)
	add_child(_options_container)


# ── Action handlers ──────────────────────────────────────────────────────────

func _on_player_card_pressed() -> void:
	_dismiss_callout()
	_player_popup.open()


func _on_play_pressed() -> void:
	_play_popup.open(_panel)


func _on_start_game_pressed() -> void:
	# Reset clears the free-play flag and the offline session so the lobby
	# starts from a clean slate. Then start_offline re-arms host-side state
	# and we hand off to Lobby. The lobby starts offline (instant, no Steam
	# needed); its visibility selector attaches the Steam transport when the
	# host opens the game to friends or the public.
	_enter_offline_lobby()
	get_tree().change_scene_to_file(Constants.SCENE_LOBBY)


# Ends the current session and arms a fresh offline host for the lobby scene.
func _enter_offline_lobby() -> void:
	GameManager.on_scene_exit()
	NetworkSimManager.clear_pending()
	NetworkManager.reset()
	NetworkManager.start_offline()


func _on_tournament_continue_pressed() -> void:
	# With nothing to resume this opens an ordinary lobby.
	_enter_offline_lobby()
	GameManager.tournament.resume()
	get_tree().change_scene_to_file(Constants.SCENE_LOBBY)


func _on_tournament_new_pressed() -> void:
	_tournament_setup.open()


# A new tournament replaces the save, so one in progress is asked about first.
func _on_tournament_setup_confirmed(draft: TournamentState) -> void:
	_pending_tournament = draft
	var saved: TournamentState = GameManager.tournament.saved()
	if saved != null and TournamentRules.status(saved) == TournamentRules.Status.IN_PROGRESS:
		_tournament_replace_confirm.open(tr(&"TOURNAMENT_REPLACE_CONFIRM"))
		return
	_start_pending_tournament()


func _start_pending_tournament() -> void:
	var draft: TournamentState = _pending_tournament
	_pending_tournament = null
	if draft == null:
		return
	_enter_offline_lobby()
	GameManager.tournament.begin_new(draft, randi(), TeamColorRegistry.get_all_slots())
	get_tree().change_scene_to_file(Constants.SCENE_LOBBY)


func _on_tutorial_pressed() -> void:
	_practice.open_tutorials(_panel)


func _on_drills_pressed() -> void:
	_practice.open_drills(_panel)


func _launch_tutorial(id: String) -> void:
	GameManager.on_scene_exit()
	NetworkSimManager.clear_pending()
	NetworkManager.reset()
	NetworkManager.start_tutorial(id)
	get_tree().change_scene_to_file(Constants.SCENE_HOCKEY)


func _launch_drill(id: String) -> void:
	# Offline "score X of N" practice drill (see DrillRegistry). Same
	# teardown-then-launch shape as the tutorial; the drill's registered
	# manager takes over once Hockey.tscn loads.
	GameManager.on_scene_exit()
	NetworkSimManager.clear_pending()
	NetworkManager.reset()
	NetworkManager.start_drill(id)
	get_tree().change_scene_to_file(Constants.SCENE_HOCKEY)


func _on_career_pressed() -> void:
	_career_screen.open()


func _on_trophy_case_pressed() -> void:
	_trophy_case.open()


func _on_options_pressed() -> void:
	_options_container.visible = true
	# Land the pad on the active tab's first control (not the close button).
	_options_panel.focus_active_tab()


func _on_exit_pressed() -> void:
	_exit_confirm.open(tr(&"CONFIRM_EXIT_GAME"), _panel)


# `lobby_id` comes from the public lobby browser or a Steam friend invite.
func _on_join_pressed(lobby_id: int) -> void:
	if not SteamManager.is_available:
		_loading_screen.show_error(tr(&"JOIN_NEEDS_STEAM"))
		return
	GameManager.on_scene_exit()
	NetworkSimManager.clear_pending()
	_disconnect_join_signals()
	NetworkManager.reset()
	NetworkManager.start_client_lobby(lobby_id)
	_loading_screen.show_joining_lobby()
	# Lobby-join phase failure (Steam couldn't enter the lobby) surfaces here;
	# the four signals after it are the unchanged post-connect handshake waits.
	NetworkManager.client_lobby_failed.connect(_on_join_lobby_failed, CONNECT_ONE_SHOT)
	NetworkManager.join_rejected.connect(_on_join_rejected, CONNECT_ONE_SHOT)
	NetworkManager.client_connected.connect(_on_loading_connected, CONNECT_ONE_SHOT)
	NetworkManager.clock_ready.connect(_on_loading_clock_ready, CONNECT_ONE_SHOT)
	NetworkManager.lobby_roster_synced.connect(_on_join_got_lobby, CONNECT_ONE_SHOT)
	NetworkManager.join_in_progress.connect(_on_join_got_game, CONNECT_ONE_SHOT)


func _on_join_lobby_failed(reason: String) -> void:
	_disconnect_join_signals()
	NetworkManager.reset()
	_loading_screen.show_error(reason)


# Host refused our request_join (version mismatch, match full). Reset
# immediately — closing our peer now means the host's follow-up disconnect
# can't fire _on_server_disconnected and yank the error screen away.
func _on_join_rejected(reason: String) -> void:
	_disconnect_join_signals()
	NetworkManager.reset()
	_loading_screen.show_error(reason)


func _on_join_cancelled() -> void:
	# The join flow tears down the live world (GameManager.on_scene_exit in
	# _on_join_pressed) before the async lobby op, so the scene behind the
	# loading screen is half-dead — no phase coordinator, no host-side puck
	# logic. Rebuild free play instead of just hiding the spinner; the
	# spinner-only version stranded the player in that world.
	_disconnect_join_signals()
	_loading_screen.visible = false
	GameManager.return_to_free_play()


func _disconnect_join_signals() -> void:
	if NetworkManager.client_lobby_failed.is_connected(_on_join_lobby_failed):
		NetworkManager.client_lobby_failed.disconnect(_on_join_lobby_failed)
	if NetworkManager.join_rejected.is_connected(_on_join_rejected):
		NetworkManager.join_rejected.disconnect(_on_join_rejected)
	if NetworkManager.client_connected.is_connected(_on_loading_connected):
		NetworkManager.client_connected.disconnect(_on_loading_connected)
	if NetworkManager.clock_ready.is_connected(_on_loading_clock_ready):
		NetworkManager.clock_ready.disconnect(_on_loading_clock_ready)
	if NetworkManager.lobby_roster_synced.is_connected(_on_join_got_lobby):
		NetworkManager.lobby_roster_synced.disconnect(_on_join_got_lobby)
	if NetworkManager.join_in_progress.is_connected(_on_join_got_game):
		NetworkManager.join_in_progress.disconnect(_on_join_got_game)


func _on_loading_connected() -> void:
	_loading_screen.set_status(tr(&"JOIN_SYNCING_CLOCK"))


func _on_loading_clock_ready() -> void:
	_loading_screen.set_status(tr(&"JOIN_LOADING"))


func _on_join_got_lobby(_roster: Array) -> void:
	if NetworkManager.join_in_progress.is_connected(_on_join_got_game):
		NetworkManager.join_in_progress.disconnect(_on_join_got_game)
	_loading_screen.close_when_ready(func() -> void:
		get_tree().change_scene_to_file(Constants.SCENE_LOBBY))


func _on_join_got_game(config: Dictionary) -> void:
	if NetworkManager.lobby_roster_synced.is_connected(_on_join_got_lobby):
		NetworkManager.lobby_roster_synced.disconnect(_on_join_got_lobby)
	NetworkManager.pending_game_config = config
	_loading_screen.close_when_ready(func() -> void:
		get_tree().change_scene_to_file(Constants.SCENE_HOCKEY))
