extends GutTest

# The HUD is a coordinator: every panel under Scripts/ui/hud/ is built in code
# and most session signals are connected straight to a panel method. Nothing but
# running _ready proves those connections exist, and nothing but emitting the
# signals proves their argument lists still line up — a renamed or re-signatured
# panel method connects without complaint and fails at the first emit, in a
# match nobody is running headlessly.

var _hud: HUD = null


func before_each() -> void:
	_hud = HUD.new()
	add_child_autofree(_hud)


func _panel(field: StringName) -> Object:
	return _hud.get(field) as Object


func test_ready_builds_every_panel() -> void:
	for field: StringName in [&"_scorebug", &"_chyron", &"_prompts", &"_ghost_banner",
			&"_icing_race", &"_penalties", &"_stat_feed", &"_votes", &"_pause_card",
			&"_ping_wheel"]:
		assert_not_null(_panel(field), "HUD._ready must build %s" % field)


func test_score_and_shots_reach_the_scorebug() -> void:
	var scorebug: HudScorebug = _panel(&"_scorebug") as HudScorebug
	GameManager.score_changed.emit(3, 1)
	assert_eq(scorebug.home_score(), 3, "score_changed must reach HudScorebug.set_score")
	assert_eq(scorebug.away_score(), 1, "score_changed must reach HudScorebug.set_score")
	# Shots and period have no readable mirror; emitting them proves the
	# connected method accepts the signal's arguments.
	GameManager.shots_on_goal_changed.emit(7, 4)
	GameManager.period_synced.emit(2)
	GameManager.clock_updated.emit(120.0)
	assert_true(true, "scorebug signal signatures accept their emits")


func test_countdown_holds_reach_the_chyron() -> void:
	GameManager.pregame_intro_started.emit(2.5)
	GameManager.faceoff_skate_in_started.emit(1.5)
	GameManager.period_intro_started.emit(2, 3.0)
	assert_true(true, "chyron countdown holds accept their emits")


func test_replay_prompts_follow_the_replay() -> void:
	var prompts: HudPrompts = _panel(&"_prompts") as HudPrompts
	GameManager.replay_started.emit()
	assert_true(prompts.skip_visible(), "the skip prompt is the skip bind's gate during a replay")
	GameManager.skip_replay_vote_updated.emit(1, 3)
	assert_string_contains(prompts.skip_text(), "(1/3)",
			"skip_replay_vote_updated must reach HudPrompts.set_skip_votes")
	GameManager.replay_stopped.emit()
	assert_false(prompts.skip_visible(), "the prompt retires with the replay")
	assert_string_contains(prompts.skip_text(), "SKIP",
			"a stopped replay clears the tally, not the prompt text")
	assert_false(prompts.skip_text().contains("("),
			"a stopped replay clears the tally")


func test_clip_prompt_state_reaches_the_prompts() -> void:
	GameManager.goal_clip_available_changed.emit(true)
	GameManager.goal_clip_state_changed.emit(HighlightClipExporter.State.IDLE)
	assert_true(true, "clip prompt signal signatures accept their emits")


func test_icing_race_reaches_its_banner() -> void:
	var banner: HudIcingRace = _panel(&"_icing_race") as HudIcingRace
	GameManager.icing_race_changed.emit(0, false)
	assert_true(banner.is_showing(), "an open race raises the banner")
	assert_eq(banner.title_text(), tr(&"ICING_RACE_TITLE"))
	GameManager.icing_race_changed.emit(-1, true)
	assert_eq(banner.title_text(), tr(&"ICING_WAVED_OFF"), "a waved-off race shows the washout")
	GameManager.icing_race_changed.emit(-1, false)
	assert_false(banner.is_showing(), "a race ended by the whistle hands over to the toast")


func test_penalty_signals_reach_the_hud() -> void:
	GameManager.penalty_called.emit(7, PenaltyRules.Foul.BOARDING)
	GameManager.penalty_called.emit(7, PenaltyRules.Foul.FIGHTING)
	GameManager.penalty_whistled.emit(false)
	GameManager.penalty_whistled.emit(true)
	GameManager.penalties_changed.emit()
	assert_eq((_panel(&"_penalties") as HudPenalties).banner_title(), "",
			"no ledger outside a match, so nothing is up")


func test_the_penalty_panel_shows_the_call_then_the_manpower() -> void:
	var panel: HudPenalties = _panel(&"_penalties") as HudPenalties
	var ledger := PenaltyLedger.new()
	ledger.call_foul(7, 1, PenaltyRules.Foul.BOARDING)
	var names: Callable = func(_peer_id: int) -> String: return "JENKINS"
	panel.show_ledger(ledger, 5, 3, 0, Vector2(8.0, 80.0), "", names)
	assert_eq(panel.banner_title(), tr(&"PENALTY_DELAYED_TITLE"), "the referee's arm is up")
	var call_line: String = tr(&"PENALTY_CALL_LINE") % ["JENKINS", tr(&"PENALTY_BOARDING")]
	assert_eq(panel._detail_label.text, call_line)
	assert_eq(panel.strip_text(), tr(&"PENALTY_DELAYED_TITLE"),
			"nobody is short until it is assessed; the strip holds the call")
	ledger.assess(24.0, 2)
	panel.show_ledger(ledger, 5, 3, 0, Vector2(8.0, 80.0), "", names)
	assert_eq(panel.banner_title(), tr(&"PENALTY_MINOR_SECONDS") % 24, "the call is in")
	assert_eq(panel._detail_label.text, call_line)
	panel._process(0.0)
	assert_ne(panel.banner_title(), "", "the clock's own refresh leaves the announcement up")
	assert_eq(panel.strip_text(), "%s   0:24" % (tr(&"PENALTY_STRENGTH") % [5, 4]))
	panel.show_ledger(ledger, 5, 7, 1, Vector2(8.0, 80.0))
	assert_eq(panel.banner_title(), tr(&"PENALTY_BOX_TITLE"), "the boxed player sees his own clock")


# A delayed call stands for as long as the fouled team keeps the puck, and its
# banner sits over the play.
func test_the_delayed_call_banner_gives_way_to_the_strip() -> void:
	var panel: HudPenalties = _panel(&"_penalties") as HudPenalties
	var ledger := PenaltyLedger.new()
	ledger.call_foul(7, 1, PenaltyRules.Foul.BOARDING)
	panel.show_ledger(ledger, 5, 3, 0, Vector2(8.0, 80.0))
	assert_not_null(panel._banner_fade, "the banner is on its way out from the start")
	panel._banner_fade.custom_step(HudPenalties._ANNOUNCE_HOLD_S + HudPenalties._ANNOUNCE_FADE_S + 0.1)
	assert_eq(panel.banner_title(), "")
	panel.show_ledger(ledger, 5, 3, 0, Vector2(8.0, 80.0))
	assert_eq(panel.banner_title(), "", "the same call is not announced twice")
	assert_eq(panel.strip_text(), tr(&"PENALTY_DELAYED_TITLE"))
	ledger.clear()
	panel.show_ledger(ledger, 5, 3, 0, Vector2(8.0, 80.0))
	ledger.call_foul(3, 0, PenaltyRules.Foul.BOARDING)
	panel.show_ledger(ledger, 5, 3, 0, Vector2(8.0, 80.0))
	assert_eq(panel.banner_title(), tr(&"PENALTY_DELAYED_TITLE"), "a new call is")


# From the box the camera looks across the ice, so the play crosses the band
# the banner holds for everyone else.
func test_the_boxed_players_banner_sits_above_the_one_everyone_else_reads() -> void:
	var panel: HudPenalties = _panel(&"_penalties") as HudPenalties
	var ledger := PenaltyLedger.new()
	ledger.call_foul(7, 1, PenaltyRules.Foul.BOARDING)
	panel.show_ledger(ledger, 5, 7, 1, Vector2(8.0, 80.0))
	var called_top: float = panel._banner_root.offset_top
	ledger.assess(24.0, 2)
	panel.show_ledger(ledger, 5, 7, 1, Vector2(8.0, 80.0))
	assert_lt(panel._banner_root.offset_bottom, called_top)
	ledger.clear()
	ledger.call_foul(3, 0, PenaltyRules.Foul.BOARDING)
	panel.show_ledger(ledger, 5, 7, 1, Vector2(8.0, 80.0))
	assert_eq(panel._banner_root.offset_top, called_top, "back in the game, back where it was")


func test_the_penalty_panel_names_the_shooter_through_a_penalty_shot() -> void:
	var panel: HudPenalties = _panel(&"_penalties") as HudPenalties
	var ledger := PenaltyLedger.new()
	ledger.call_foul(7, 1, PenaltyRules.Foul.BOARDING, 3)
	ledger.stage_shot()
	panel.show_ledger(ledger, 3, 3, 0, Vector2(8.0, 80.0), "JONES")
	assert_eq(panel.banner_title(), tr(&"PENALTY_SHOT_TITLE"))
	assert_eq(panel.strip_text(), "", "nobody is short for a penalty shot")
	ledger.end_shot()
	panel.show_ledger(ledger, 3, 3, 0, Vector2(8.0, 80.0))
	assert_eq(panel.banner_title(), "")


func test_roster_announcements_reach_the_toast_stack() -> void:
	GameManager.roster_announced.emit("JONES", &"TOAST_PLAYER_SWITCHED_TEAMS",
			TeamColorRegistry.get_ui_colors(0, 1))
	assert_eq((_panel(&"_toast_stack") as ToastStack).get_child_count(), 1,
			"a roster announcement raises one toast")


func test_game_pucks_reach_the_toast_stack() -> void:
	GameManager.game_puck_earned.emit("goals", 50)
	GameManager.game_puck_earned.emit("hat_trick", 0)
	GameManager.game_puck_earned.emit("power_forward", 0)
	assert_eq((_panel(&"_toast_stack") as ToastStack).get_child_count(), 3,
			"each puck, tier and combo raises one toast")


func test_rematch_votes_reach_the_tally() -> void:
	NetworkManager.rematch_voters_changed.emit(2)
	NetworkManager.rematch_vote_changed.emit(7, RematchVoteRules.Choice.REMATCH)
	NetworkManager.peer_disconnected.emit(7)
	assert_true(true, "vote signal signatures accept their emits")


# The acceptance bar for the split. A panel that the HUD also writes has no
# lifecycle of its own: whoever assigns a field has re-derived WHEN to assign it,
# and the panel's own method for that becomes dead code waiting to happen. The
# same rule, and the same evidence, as test_no_contested_collaborator_state.gd.
const _HUD_SRC: String = "res://Scripts/ui/hud.gd"


func _without_comments(src: String) -> String:
	var out := PackedStringArray()
	for line: String in src.split("\n"):
		var h: int = line.find("#")
		out.append(line if h < 0 else line.substr(0, h))
	return "\n".join(out)


func test_the_hud_never_writes_a_panel_field() -> void:
	var src: String = _without_comments(FileAccess.get_file_as_string(_HUD_SRC))
	assert_false(src.is_empty(), "could not read %s" % _HUD_SRC)
	var decl := RegEx.create_from_string("(?m)^var (_[a-z_0-9]+)\\s*:\\s*(Hud[A-Za-z0-9]+)\\b")
	var holders: Dictionary = {}
	for m: RegExMatch in decl.search_all(src):
		holders[m.get_string(1)] = m.get_string(2)
	assert_gt(holders.size(), 3, "expected the HUD to hold several panels")
	for holder: String in holders:
		var write := RegEx.create_from_string(
				"%s\\.([a-z_][a-z_0-9]*)\\s*(?:=(?!=)|\\+=|-=|\\*=)\\s" % holder)
		for m: RegExMatch in write.search_all(src):
			fail_test(("HUD writes `%s.%s`. A panel owns its own state — call a method " +
					"on %s instead, or the panel's lifecycle for that field is now split " +
					"across two files and its own updater rots.")
					% [holder, m.get_string(1), holders[holder]])


func test_a_pause_raises_the_card_and_a_resume_count_fills_it() -> void:
	var card: HudPauseCard = _panel(&"_pause_card") as HudPauseCard
	GameManager.match_pause_changed.emit(true)
	assert_true(card.is_showing())
	GameManager.match_resume_countdown.emit(3.0)
	assert_eq(card.detail_text(), tr(&"PAUSE_CARD_RESUMING") % 3)
	GameManager.match_pause_changed.emit(false)
	assert_false(card.is_showing())


func test_the_pause_card_opens_the_menu_the_frozen_hud_cannot() -> void:
	var card: HudPauseCard = _panel(&"_pause_card") as HudPauseCard
	var menu: PauseMenu = _panel(&"_pause_menu") as PauseMenu
	GameManager.match_pause_changed.emit(true)
	card.menu_requested.emit()
	assert_true(menu.visible)
	menu.close()
	GameManager.match_pause_changed.emit(false)
