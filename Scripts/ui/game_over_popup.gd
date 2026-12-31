class_name GameOverPopup
extends CanvasLayer

# End-of-game screen over the highlight reel, which loops the match's goals: the
# result across the top (GameOverBanner), the actions along the foot, and the
# stars standing over their cards between them (2nd, 1st, 3rd; landing 3rd → 2nd →
# 1st, arena order), under the lightest of dims so the reel plays in the open
# middle. Hide UI clears it all off the reel but a Show UI button. HUD owns the
# timing (it lets the final-horn beat play on the ice first) and fills a
# GameOverSummary; this class is pure presentation plus the action buttons.
#
# The box score is not embedded here: Tab still raises the Scoreboard over it,
# which the foot says.

signal rematch_toggled
signal lobby_vote_toggled
signal free_play_pressed
# The countdown to the next game has run out.
signal next_game_due
signal exit_pressed
signal analytics_pressed
signal save_gif_pressed
# Hide UI and back again, for whatever else is drawn over the reel.
signal ui_hidden(hidden: bool)

# Light enough that the reel in the open middle reads; the graphics carry the text.
const _REEL_DIM := Color(MenuStyle.SCRIM, 0.18)

const _FOOT_PX: float = 118.0
const _LEAD_BUTTON := Vector2(250.0, 58.0)
const _BUTTON_PX: float = 48.0
const _SHOW_GAP: float = 28.0
# How long it all takes to fade in, and to fade off the reel and back for Hide UI.
const _ENTER_TIME: float = 0.35
const _AWAY_TIME: float = 0.30
# Show UI fades off too once nothing has been touched for this long.
const _SHOW_REST_S: float = 2.0
# Reveal cadence: the banner settles first, then the stars land 3rd → 2nd → 1st
# so the first star is the climax beat.
const _STAR_REVEAL_DELAY: float = 0.45
const _STAR_REVEAL_GAP: float = 0.5
const _STAR_LAND_TIME: float = 0.35

const _MAX_STARS: int = 3
const _CUP_REVEAL_DELAY: float = 0.45
const _RANK_TAG_KEYS: Array[String] = ["STAR_FIRST", "STAR_SECOND", "STAR_THIRD"]
# The podium, left to right: 2nd, 1st, 3rd.
const _PODIUM_ORDER: Array[int] = [1, 0, 2]
const _STAR_CARD_WIDTHS: Array[float] = [400.0, 330.0, 330.0]
const _STAR_CARD_GAP: float = 16.0
const _CARDS_OVER_FOOT: float = 18.0
# The figures run this far down behind the cards.
const _BEHIND_CARDS: float = 12.0

# The stars' figures, cut below the knee by their cards, with room round them for
# a raised stick. The stage runs up behind the banner.
const _STAGE_SIZE := Vector2(1420.0, 640.0)
const _STAGE_PX_PER_M: float = 212.0
const _STAGE_GROUND: float = -100.0
const _FIRST_STAR_SIZE: float = 1.1

var _root: Control = null
var _scrim: ColorRect = null
var _banner: GameOverBanner = null
var _foot: PanelContainer = null
var _show_btn: Button = null
var _is_hidden: bool = false
var _hide_tween: Tween = null
var _rest_tween: Tween = null
var _cards: HBoxContainer = null
var _star_stage: FigureStage = null
var _star_cards: Array[StarCard] = []
var _save_gif_btn: Button = null
var _rematch_btn: Button = null
var _lobby_btn: Button = null
var _vote_label: Label = null
var _free_play_btn: Button = null
# Until the next game starts by itself; 0 with nothing to count.
var _next_game_s: float = 0.0
var _cup_club: int = TournamentRules.NO_CLUB
var _present_tween: Tween = null
var _is_spectator: bool = false
# A tournament game has no rematch, and its way on is the bracket.
var _in_tournament: bool = false
# The button the card leads with: Rematch, or Continue / Lobby without one.
var _primary: Button = null
# The local player's vote (RematchVoteRules.Choice), which the two vote buttons
# are worded from.
var _local_vote: int = RematchVoteRules.Choice.NONE


func _ready() -> void:
	layer = 5
	_build_ui()
	visible = false


# The popup's content root, handed to a screen that opens OVER this one (the
# analytics reader) so focus can be walled off from these buttons while it's up.
func focus_root() -> Control:
	return _root


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	_root = root

	# A light dim over the reel that still makes this modal.
	_scrim = ColorRect.new()
	_scrim.color = _REEL_DIM
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(_scrim)

	_star_stage = FigureStage.new(_STAGE_SIZE, _STAGE_PX_PER_M, _STAGE_GROUND)
	_star_stage.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_star_stage.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_star_stage.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var cards_bottom: float = _FOOT_PX + _CARDS_OVER_FOOT
	_star_stage.offset_bottom = -(cards_bottom + StarCard.HEIGHT - _BEHIND_CARDS)
	root.add_child(_star_stage)

	_cards = HBoxContainer.new()
	_cards.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards.add_theme_constant_override("separation", int(_STAR_CARD_GAP))
	_cards.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_cards.offset_top = -cards_bottom - StarCard.HEIGHT
	_cards.offset_bottom = -cards_bottom
	_cards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_cards)
	for rank: int in _MAX_STARS:
		_star_cards.append(StarCard.new(_STAR_CARD_WIDTHS[rank], tr(_RANK_TAG_KEYS[rank]), rank == 0))
	for rank: int in _PODIUM_ORDER:
		_cards.add_child(_star_cards[rank])

	_banner = GameOverBanner.new()
	root.add_child(_banner)
	_foot = _build_footer()
	root.add_child(_foot)

	# Filled, so it reads on the ice, and clear of the reel's captions at the
	# bottom centre.
	_show_btn = _action_button(tr(&"GAME_OVER_SHOW_UI"))
	MenuStyle.apply_primary_cta(_show_btn, 16)
	_show_btn.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_show_btn.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_show_btn.offset_left = _SHOW_GAP
	_show_btn.offset_bottom = -_SHOW_GAP
	_show_btn.pressed.connect(_show_ui)
	_show_btn.visible = false
	root.add_child(_show_btn)


# Everything Hide UI takes off the reel.
func _graphics() -> Array[Control]:
	return [_scrim, _banner, _star_stage, _cards, _foot]


# The actions along the foot: what's next on the left, the views of this game on
# the right, Exit set apart at the end; the vote tally and the box score hint
# under them.
func _build_footer() -> PanelContainer:
	var foot := PanelContainer.new()
	foot.add_theme_stylebox_override("panel", MenuStyle.broadcast_panel(PlayerBanner.SIDE_PX, 12))
	foot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	foot.offset_top = -_FOOT_PX
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	rows.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_child(rows)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	rows.add_child(actions)

	_rematch_btn = _action_button(tr(&"GAME_OVER_REMATCH"))
	_rematch_btn.pressed.connect(func() -> void: rematch_toggled.emit())
	actions.add_child(_rematch_btn)

	# "Return to Lobby" is the second flavor of the same play-again vote (see
	# RematchVoteRules): once the pool is unanimous, any lobby vote routes the
	# whole group to the shared lobby instead of an instant rematch (a standard
	# game's group to its party's free play). Offline the voter pool is just the host, so the vote
	# resolves on the click; a host who wants to force the lobby without
	# waiting on the vote still has the pause menu's instant Return to Lobby.
	_lobby_btn = _action_button(tr(&"GAME_OVER_RETURN_LOBBY"))
	_lobby_btn.pressed.connect(func() -> void: lobby_vote_toggled.emit())
	actions.add_child(_lobby_btn)

	# Always available: drop to solo free play. Offline this is the only leave
	# action; for an online client it disconnects just them; for an online host
	# it tears down the server (everyone drops out).
	_free_play_btn = _action_button(tr(&"GAME_OVER_RETURN_FREE_PLAY"))
	_free_play_btn.pressed.connect(func() -> void: free_play_pressed.emit())
	actions.add_child(_free_play_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(spacer)

	var hide_btn := _action_button(tr(&"GAME_OVER_HIDE_UI"))
	hide_btn.pressed.connect(_hide_ui)
	actions.add_child(hide_btn)

	var analytics_btn := _action_button(tr(&"GAME_OVER_ANALYTICS"))
	analytics_btn.pressed.connect(func() -> void: analytics_pressed.emit())
	actions.add_child(analytics_btn)

	# Hidden until set_gif_saving says there is a play to save.
	_save_gif_btn = _action_button(tr(&"GAME_OVER_SAVE_GIF"))
	_save_gif_btn.pressed.connect(func() -> void: save_gif_pressed.emit())
	_save_gif_btn.visible = false
	actions.add_child(_save_gif_btn)

	actions.add_child(_exit_button())

	var notes := HBoxContainer.new()
	rows.add_child(notes)
	_vote_label = LobbyRosterRow.label(14, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	notes.add_child(_vote_label)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	notes.add_child(gap)
	var hint: Label = LobbyRosterRow.label(14, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	hint.text = tr(&"HINT_TAB_BOX_SCORE")
	notes.add_child(hint)

	_set_primary(_rematch_btn)
	return foot


# Quits the whole game: quieter than the rest, red only when reached.
func _exit_button() -> Button:
	var btn := Button.new()
	btn.text = tr(&"GAME_OVER_EXIT")
	btn.flat = true
	btn.custom_minimum_size.y = _BUTTON_PX
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", 17)
	btn.add_theme_color_override("font_color", MenuStyle.TEXT_DIM)
	btn.add_theme_color_override("font_hover_color", MenuStyle.DANGER)
	btn.add_theme_color_override("font_focus_color", MenuStyle.DANGER)
	btn.pressed.connect(func() -> void: exit_pressed.emit())
	SoundManager.wire_button(btn)
	MenuStyle.apply_focus_ring(btn)
	return btn


# Shows this game and plays the reveal: the result, then the stars landing 3rd →
# 2nd → 1st. A summary without stars (a nothing game) stands none.
func present(summary: GameOverSummary) -> void:
	_banner.show_result(summary)
	var star_count: int = mini(summary.star_names.size(), _MAX_STARS)
	for rank: int in _MAX_STARS:
		_star_cards[rank].visible = rank < star_count
		if rank < star_count:
			_star_cards[rank].show_star(summary.star_names[rank], summary.star_lines[rank],
					summary.star_titles[rank], summary.star_clubs[rank])

	visible = true
	_set_hidden(false)
	for tween: Tween in [_hide_tween, _present_tween]:
		if tween != null:
			tween.kill()
	# Controller: focus the lead action so the pad can act at once.
	if _primary != null and _primary.visible:
		ControllerNav.grab_focus(_primary)
	elif NetworkManager.goes_on:
		ControllerNav.grab_focus(_free_play_btn)
	_next_game_s = GameRules.NEXT_GAME_COUNTDOWN_S if NetworkManager.goes_on else 0.0
	for graphic: Control in _graphics():
		graphic.visible = true
		graphic.modulate.a = 0.0
	for rank: int in star_count:
		_star_cards[rank].modulate.a = 0.0
	_stand_the_stars(summary, star_count)
	_present_tween = create_tween()
	_present_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	for graphic: Control in _graphics():
		_present_tween.parallel().tween_property(graphic, "modulate:a", 1.0, _ENTER_TIME)
	if _cup_club != TournamentRules.NO_CLUB:
		_banner.play_cup(_CUP_REVEAL_DELAY)
	else:
		_banner.stop_cup()
	if star_count > 0:
		_present_tween.tween_interval(_STAR_REVEAL_DELAY)
		# Arena order: lowest rank announced first, first star last.
		for rank: int in range(star_count - 1, -1, -1):
			_append_star_reveal(rank)
			if rank > 0:
				_present_tween.tween_interval(_STAR_REVEAL_GAP)


# Each star's figure rises over his card as the card lands. The podium is
# centred with the stars it has, so the places come from the filled cards.
func _stand_the_stars(summary: GameOverSummary, star_count: int) -> void:
	_star_stage.clear()
	var width: float = _STAR_CARD_GAP * (star_count - 1)
	for rank: int in star_count:
		width += _STAR_CARD_WIDTHS[rank]
	var x: float = (_STAGE_SIZE.x - width) * 0.5
	for rank: int in _PODIUM_ORDER:
		if rank >= star_count:
			continue
		var center: float = x + _STAR_CARD_WIDTHS[rank] * 0.5
		x += _STAR_CARD_WIDTHS[rank] + _STAR_CARD_GAP
		if rank >= summary.star_looks.size():
			continue
		var look: PlayerLook = summary.star_looks[rank]
		_star_stage.add_figure(look, summary.star_goalies[rank],
				TeamColorRegistry.get_colors(maxi(summary.star_clubs[rank], 0),
				summary.star_sides[rank]), FigurePoses.star_of(look.pose_code), center, signf(_STAGE_SIZE.x * 0.5 - center),
				_ENTER_TIME + _STAR_REVEAL_DELAY
				+ (star_count - 1 - rank) * (_STAR_REVEAL_GAP + _STAR_LAND_TIME),
				_FIRST_STAR_SIZE if rank == 0 else 1.0)


# One star card's landing: a quick fade with a spring settle from a slight
# overscale, a bigger one for the first star.
func _append_star_reveal(rank: int) -> void:
	var row: Control = _star_cards[rank]
	var overscale: float = 1.10 if rank == 0 else 1.05
	_present_tween.tween_callback(func() -> void:
		row.pivot_offset = row.size / 2.0
		row.scale = Vector2(overscale, overscale))
	_present_tween.tween_property(row, "modulate:a", 1.0, 0.18)
	_present_tween.parallel().tween_property(row, "scale", Vector2.ONE, _STAR_LAND_TIME) \
		.set_trans(Tween.TRANS_SPRING).set_ease(Tween.EASE_OUT)


func _hide_ui() -> void:
	if _is_hidden:
		return
	_set_hidden(true)
	_fade_graphics(0.0)
	_hide_tween.tween_callback(func() -> void:
		for graphic: Control in _graphics():
			graphic.visible = false)
	ControllerNav.grab_focus(_show_btn)


func _show_ui() -> void:
	if not _is_hidden:
		return
	_set_hidden(false)
	for graphic: Control in _graphics():
		graphic.visible = true
	_fade_graphics(1.0)
	if _primary != null and _primary.visible:
		ControllerNav.grab_focus(_primary)


func _fade_graphics(alpha: float) -> void:
	if _hide_tween != null:
		_hide_tween.kill()
	_hide_tween = create_tween()
	for graphic: Control in _graphics():
		_hide_tween.parallel().tween_property(graphic, "modulate:a", alpha, _AWAY_TIME)


func _set_hidden(on: bool) -> void:
	_show_btn.visible = on
	if _rest_tween != null:
		_rest_tween.kill()
	if on:
		_wake_show_button()
	if on != _is_hidden:
		_is_hidden = on
		ui_hidden.emit(on)


# Up while anything is being touched, off the reel once nothing is.
func _wake_show_button() -> void:
	if _rest_tween != null:
		_rest_tween.kill()
	_show_btn.modulate.a = 1.0
	_rest_tween = create_tween()
	_rest_tween.tween_interval(_SHOW_REST_S)
	_rest_tween.tween_property(_show_btn, "modulate:a", 0.0, _AWAY_TIME)


func _input(_event: InputEvent) -> void:
	if visible and _is_hidden:
		_wake_show_button()


# Escape brings the UI back before it opens a menu.
func _unhandled_input(event: InputEvent) -> void:
	if visible and _is_hidden and event.is_action_pressed(&"ui_cancel"):
		_show_ui()
		get_viewport().set_input_as_handled()


func set_spectator(is_spec: bool) -> void:
	_is_spectator = is_spec
	_refresh_actions()


# `outcome` is what the result did to the player's tournament ("Advance to the
# Semifinal"), empty while that is not known yet. `cup_club` is the player's
# club when this game won it the cup, which the line then celebrates.
func set_tournament(in_tournament: bool, outcome: String,
		cup_club: int = TournamentRules.NO_CLUB) -> void:
	var won_cup: bool = cup_club != TournamentRules.NO_CLUB
	var cup_just_arrived: bool = won_cup and _cup_club == TournamentRules.NO_CLUB
	_in_tournament = in_tournament
	_cup_club = cup_club
	_banner.set_outcome(outcome if in_tournament else "", won_cup)
	_local_vote = RematchVoteRules.Choice.NONE
	_refresh_actions()
	# On a client the result can land with the screen already up.
	if cup_just_arrived and visible:
		_banner.play_cup(0.0)


# Which actions exist, and which one leads: Rematch, or Continue / Lobby when a
# tournament or a spectator has no rematch.
func _refresh_actions() -> void:
	var is_voted_on: bool = not _is_spectator and not NetworkManager.goes_on
	_rematch_btn.visible = is_voted_on and not _in_tournament
	# A standard game's way on is the party's free play, so alone there is only the
	# button that goes there. A tournament's is its lobby, from a server too.
	_lobby_btn.visible = is_voted_on and (_in_tournament or not NetworkManager.is_standard_game
			or GameManager.party.other_players() > 0)
	_vote_label.visible = is_voted_on or NetworkManager.goes_on
	if _rematch_btn.visible:
		_set_primary(_rematch_btn)
	elif _lobby_btn.visible:
		_set_primary(_lobby_btn)
	else:
		_set_primary(null)


func _set_primary(btn: Button) -> void:
	for b: Button in [_rematch_btn, _lobby_btn]:
		var lead: bool = b == btn
		b.theme_type_variation = &"ButtonPrimary" if lead else &""
		b.custom_minimum_size = _LEAD_BUTTON if lead else Vector2(0.0, _BUTTON_PX)
		b.add_theme_font_size_override("font_size", 24 if lead else 17)
		if lead:
			b.add_theme_font_override("font", MenuStyle.display_font_spaced())
		else:
			b.remove_theme_font_override("font")
	_primary = btn
	_refresh_vote_texts()


# The two vote buttons' wording from the local vote. The lead one is lettered in
# capitals, as MenuStyle.apply_primary_cta letters every lead button.
func _refresh_vote_texts() -> void:
	var rematch: String = tr(&"GAME_OVER_UNVOTE") \
			if _local_vote == RematchVoteRules.Choice.REMATCH else tr(&"GAME_OVER_REMATCH")
	var lobby: String = _lobby_button_text(_local_vote)
	_rematch_btn.text = rematch.to_upper() if _rematch_btn == _primary else rematch
	_lobby_btn.text = lobby.to_upper() if _lobby_btn == _primary else lobby


func _lobby_button_text(local_vote: int) -> String:
	if local_vote == RematchVoteRules.Choice.LOBBY:
		return tr(&"GAME_OVER_UNVOTE")
	if _in_tournament:
		return tr(&"GAME_OVER_CONTINUE")
	return tr(&"GAME_OVER_BACK_TO_PARTY") if NetworkManager.is_standard_game \
			else tr(&"GAME_OVER_RETURN_LOBBY")


# Shown when the match has a play to save and GIF export is built in; disabled
# while a save is under way.
func set_gif_saving(available: bool, can_save: bool) -> void:
	_save_gif_btn.visible = available
	_save_gif_btn.disabled = not can_save


func _process(delta: float) -> void:
	if _next_game_s <= 0.0 or not visible:
		return
	_next_game_s = maxf(_next_game_s - delta, 0.0)
	_vote_label.text = tr(&"GAME_OVER_NEXT_GAME") % ceili(_next_game_s)
	if _next_game_s == 0.0:
		next_game_due.emit()


func hide_popup() -> void:
	_next_game_s = 0.0
	if _present_tween != null and _present_tween.is_running():
		_present_tween.kill()
	_banner.stop_cup()
	_set_hidden(false)
	_star_stage.clear()
	visible = false


# `votes` is peer_id -> RematchVoteRules.Choice; `local_vote` is the local
# player's current flavor. The button you voted flips to "Unvote" (pressing
# the other flavor switches the vote instead); the tally line flags when the
# pool is already headed to the lobby.
func update_votes(votes: Dictionary[int, int], total_voters: int, local_vote: int) -> void:
	if NetworkManager.goes_on:
		return
	_local_vote = local_vote
	_refresh_vote_texts()
	var count: int = RematchVoteRules.count_voted(votes)
	# One key per phrasing rather than a suffix appended to the tally: the
	# clause does not attach at the end in every language.
	var key: StringName = &"GAME_OVER_VOTE_TALLY"
	if RematchVoteRules.has_lobby_vote(votes):
		key = &"GAME_OVER_VOTE_TALLY_PARTY" \
				if NetworkManager.is_standard_game and not _in_tournament \
				else &"GAME_OVER_VOTE_TALLY_LOBBY"
	_vote_label.text = tr(key) % [count, total_voters]


func _action_button(label: String) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size.y = _BUTTON_PX
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", 17)
	MenuStyle.wire_hover_scale(btn)
	SoundManager.wire_button(btn)
	MenuStyle.apply_focus_ring(btn)
	return btn
