extends Node

# The work behind tools/ui_preview.gd. Each shot names the stage it needs and
# the runner method that opens it; shots run in table order, a stage loads once
# for its run of shots, and every overlay is dismissed with Escape afterwards —
# so a popup that ignores ui_cancel fails the run instead of bleeding into the
# next shot.
#
# Openers call the same handler the on-screen button calls, by name. A renamed
# handler is reported as a failure naming it, never a silently wrong picture.

const _STAGE_BOOT: String = "boot"
const _BUG_TEXT: String = "The puck went through the side of the net and the goal counted. I expected it to bounce off. "
const _STAGE_FREE_PLAY: String = "free_play"
const _STAGE_TUTORIAL: String = "tutorial"
const _STAGE_DRILL: String = "drill"
const _STAGE_LOBBY: String = "lobby"
const _STAGE_TOURNAMENT: String = "tournament"
const _STAGE_TOURNAMENT_FINAL: String = "tournament_final"
const _STAGE_SEASON: String = "season"
const _STAGE_MATCH: String = "match"
const _STAGE_REPLAY: String = "replay"

const _SHOTS: Array[Dictionary] = [
	{"name": "boot", "stage": _STAGE_BOOT, "open": "_open_nothing"},
	{"name": "stat_sharing", "stage": _STAGE_BOOT, "open": "_open_stat_sharing"},
	{"name": "options_gameplay", "stage": _STAGE_BOOT, "open": "_open_boot_options", "arg": 0},
	{"name": "options_camera", "stage": _STAGE_BOOT, "open": "_open_boot_options", "arg": 1},
	{"name": "options_video", "stage": _STAGE_BOOT, "open": "_open_boot_options", "arg": 2},
	{"name": "options_video_performance", "stage": _STAGE_BOOT, "open": "_open_video_performance"},
	{"name": "options_audio", "stage": _STAGE_BOOT, "open": "_open_boot_options", "arg": 3},
	{"name": "options_controls", "stage": _STAGE_BOOT, "open": "_open_boot_options", "arg": 4},
	{"name": "options_controls_conflict", "stage": _STAGE_BOOT, "open": "_open_binding_conflict"},
	{"name": "options_accessibility", "stage": _STAGE_BOOT, "open": "_open_boot_options", "arg": 5},
	{"name": "display_revert", "stage": _STAGE_BOOT, "open": "_ask_to_keep_display"},
	# Free play lands with the side menu open; this is that landing, so it runs
	# before side_player dismisses the first-run callout on the player card.
	{"name": "side_menu", "stage": _STAGE_FREE_PLAY, "open": "_open_side_menu", "arg": ""},
	{"name": "side_menu_lit", "stage": _STAGE_FREE_PLAY, "open": "_light_side_menu_row", "arg": 2},
	{"name": "side_play", "stage": _STAGE_FREE_PLAY, "open": "_open_side_menu", "arg": "_on_play_pressed"},
	{"name": "side_quick_play", "stage": _STAGE_FREE_PLAY, "open": "_open_side_menu", "arg": "_on_quick_play_pressed"},
	{"name": "side_play_games", "stage": _STAGE_FREE_PLAY, "open": "_open_play_with_games"},
	{"name": "side_open_games", "stage": _STAGE_FREE_PLAY, "open": "_open_games", "arg": true},
	{"name": "side_open_games_none", "stage": _STAGE_FREE_PLAY, "open": "_open_games", "arg": false},
	{"name": "side_replace_cup", "stage": _STAGE_FREE_PLAY, "open": "_ask_to_replace_cup"},
	{"name": "side_player", "stage": _STAGE_FREE_PLAY, "open": "_open_side_menu", "arg": "_on_player_card_pressed"},
	{"name": "side_player_body", "stage": _STAGE_FREE_PLAY, "open": "_open_player_region", "arg": PlayerSettingsPopup.Region.BODY},
	{"name": "side_player_head", "stage": _STAGE_FREE_PLAY, "open": "_open_player_region", "arg": PlayerSettingsPopup.Region.HEAD},
	{"name": "side_player_stick", "stage": _STAGE_FREE_PLAY, "open": "_open_player_region", "arg": PlayerSettingsPopup.Region.STICK},
	{"name": "side_player_skates", "stage": _STAGE_FREE_PLAY, "open": "_open_player_region", "arg": PlayerSettingsPopup.Region.SKATES},
	{"name": "side_player_edited", "stage": _STAGE_FREE_PLAY, "open": "_open_player_edited"},
	{"name": "side_player_club", "stage": _STAGE_FREE_PLAY, "open": "_open_player_club"},
	{"name": "side_player_pose", "stage": _STAGE_FREE_PLAY, "open": "_open_player_pose", "arg": PlayerPoseRows.Moment.STAR},
	{"name": "side_tournament_setup", "stage": _STAGE_FREE_PLAY, "open": "_open_side_menu", "arg": "_on_tournament_new_pressed"},
	{"name": "side_season_setup", "stage": _STAGE_FREE_PLAY, "open": "_open_side_menu", "arg": "_on_season_new_pressed"},
	{"name": "side_career", "stage": _STAGE_FREE_PLAY, "open": "_open_side_menu", "arg": "_on_career_pressed"},
	{"name": "side_career_totals", "stage": _STAGE_FREE_PLAY, "open": "_open_career", "arg": 0},
	{"name": "side_career_games", "stage": _STAGE_FREE_PLAY, "open": "_open_career", "arg": 1},
	{"name": "side_career_trophies", "stage": _STAGE_FREE_PLAY, "open": "_open_career", "arg": 2},
	{"name": "side_tutorials", "stage": _STAGE_FREE_PLAY, "open": "_open_side_menu", "arg": "_on_tutorial_pressed"},
	{"name": "side_drills", "stage": _STAGE_FREE_PLAY, "open": "_open_side_menu", "arg": "_on_drills_pressed"},
	{"name": "side_party", "stage": _STAGE_FREE_PLAY, "open": "_open_side_menu", "arg": "_on_party_pressed"},
	{"name": "side_party_menu", "stage": _STAGE_FREE_PLAY, "open": "_open_with_party", "arg": ""},
	{"name": "side_party_leading", "stage": _STAGE_FREE_PLAY, "open": "_open_with_party", "arg": "_on_party_pressed"},
	{"name": "invite_question", "stage": _STAGE_FREE_PLAY, "open": "_open_invite_question"},
	{"name": "side_party_play", "stage": _STAGE_FREE_PLAY, "open": "_open_with_party", "arg": "_on_play_pressed"},
	{"name": "side_options", "stage": _STAGE_FREE_PLAY, "open": "_open_side_menu", "arg": "_on_options_pressed"},
	{"name": "side_exit", "stage": _STAGE_FREE_PLAY, "open": "_open_side_menu", "arg": "_on_exit_pressed"},
	{"name": "bug_report", "stage": _STAGE_FREE_PLAY, "open": "_open_bug_report", "arg": ""},
	{"name": "bug_report_written", "stage": _STAGE_FREE_PLAY, "open": "_open_bug_report", "arg": _BUG_TEXT},
	{"name": "keyboard_report", "stage": _STAGE_FREE_PLAY, "open": "_open_keyboard", "arg": true},
	{"name": "keyboard_name", "stage": _STAGE_FREE_PLAY, "open": "_open_keyboard", "arg": false},
	{"name": "hud_free_play", "stage": _STAGE_FREE_PLAY, "open": "_close_side_menu"},
	{"name": "hud_penalty_delayed", "stage": _STAGE_FREE_PLAY, "open": "_show_penalty_hud", "arg": false},
	{"name": "hud_penalty_box", "stage": _STAGE_FREE_PLAY, "open": "_show_penalty_hud", "arg": true},
	{"name": "penalty_box_view_home", "stage": _STAGE_FREE_PLAY, "open": "_show_penalty_box_view", "arg": 0},
	{"name": "penalty_box_view_away", "stage": _STAGE_FREE_PLAY, "open": "_show_penalty_box_view", "arg": 1},
	{"name": "post_game_analytics", "stage": _STAGE_FREE_PLAY, "open": "_open_post_game_analytics"},
	# Last in their stage: their puppets stay on the ice.
	{"name": "hud_ping_wheel", "stage": _STAGE_FREE_PLAY, "open": "_show_ping_wheel"},
	{"name": "hud_ping_target", "stage": _STAGE_FREE_PLAY, "open": "_show_ping", "arg": false},
	{"name": "hud_ping_answered", "stage": _STAGE_FREE_PLAY, "open": "_show_ping", "arg": true},
	{"name": "hud_defensive_arrow", "stage": _STAGE_FREE_PLAY, "open": "_show_defensive_arrow"},
	# Last of all: he has no skater of his own after it.
	{"name": "hud_waiting_for_seat", "stage": _STAGE_FREE_PLAY, "open": "_show_waiting_for_seat"},
	{"name": "hud_tutorial", "stage": _STAGE_TUTORIAL, "open": "_open_nothing"},
	{"name": "hud_tutorial_step", "stage": _STAGE_TUTORIAL, "open": "_open_tutorial_step"},
	{"name": "hud_tutorial_done", "stage": _STAGE_TUTORIAL, "open": "_open_tutorial_done"},
	{"name": "hud_tutorial_pause", "stage": _STAGE_TUTORIAL, "open": "_open_practice_pause"},
	{"name": "hud_tutorial_exit", "stage": _STAGE_TUTORIAL, "open": "_ask_to_exit_tutorial"},
	{"name": "hud_tutorial_complete", "stage": _STAGE_TUTORIAL, "open": "_complete_tutorial"},
	{"name": "drill_make", "stage": _STAGE_DRILL, "open": "_open_drill_call", "arg": true},
	{"name": "drill_miss", "stage": _STAGE_DRILL, "open": "_open_drill_call", "arg": false},
	{"name": "drill_results", "stage": _STAGE_DRILL, "open": "_open_drill_results"},
	{"name": "lobby", "stage": _STAGE_LOBBY, "open": "_open_nothing"},
	{"name": "lobby_full", "stage": _STAGE_LOBBY, "open": "_open_full_lobby"},
	{"name": "lobby_public", "stage": _STAGE_LOBBY, "open": "_open_public_lobby"},
	{"name": "lobby_row", "stage": _STAGE_LOBBY, "open": "_point_at_lobby_row"},
	{"name": "lobby_settings", "stage": _STAGE_LOBBY, "open": "_open_lobby_settings"},
	{"name": "lobby_clubs", "stage": _STAGE_LOBBY, "open": "_open_lobby_clubs"},
	{"name": "lobby_team_options", "stage": _STAGE_LOBBY, "open": "_open_lobby_team_options"},
	# A tournament lobby opens on its bracket; these run in bracket order, each
	# playing the tournament on from where the last left it.
	{"name": "tournament_draw", "stage": _STAGE_TOURNAMENT, "open": "_open_nothing"},
	{"name": "tournament_lobby", "stage": _STAGE_TOURNAMENT, "open": "_close_tournament_bracket"},
	{"name": "tournament_after_a_win", "stage": _STAGE_TOURNAMENT, "open": "_open_tournament_bracket_after", "arg": 1},
	{"name": "tournament_won", "stage": _STAGE_TOURNAMENT, "open": "_open_tournament_bracket_after", "arg": 2},
	# A season's lobby, tab by tab, on its first day, nine games in and in the
	# playoffs; in order, as each plays on from the last.
	{"name": "season_start", "stage": _STAGE_SEASON, "open": "_open_season_tab", "arg": SeasonHub.Page.HOME},
	{"name": "season_lobby", "stage": _STAGE_SEASON, "open": "_open_season_tab", "arg": SeasonHub.Page.LINEUP},
	{"name": "season_home", "stage": _STAGE_SEASON, "open": "_open_season_after", "arg": 9},
	{"name": "season_standings", "stage": _STAGE_SEASON, "open": "_open_season_tab", "arg": SeasonHub.Page.STANDINGS},
	{"name": "season_stats", "stage": _STAGE_SEASON, "open": "_open_season_stats", "arg": SeasonStatsPage.View.SKATERS},
	{"name": "season_stats_goalies", "stage": _STAGE_SEASON, "open": "_open_season_stats", "arg": SeasonStatsPage.View.GOALIES},
	{"name": "season_stats_teams", "stage": _STAGE_SEASON, "open": "_open_season_stats", "arg": SeasonStatsPage.View.TEAMS},
	{"name": "season_schedule", "stage": _STAGE_SEASON, "open": "_open_season_tab", "arg": SeasonHub.Page.SCHEDULE},
	{"name": "season_playoffs", "stage": _STAGE_SEASON, "open": "_open_season_after", "arg": 3},
	{"name": "season_bracket", "stage": _STAGE_SEASON, "open": "_open_season_tab", "arg": SeasonHub.Page.BRACKET},
	# A tournament's final, from its matchup intro to the screen that wins the cup.
	{"name": "tournament_intro", "stage": _STAGE_TOURNAMENT_FINAL, "open": "_open_nothing"},
	{"name": "tournament_champion", "stage": _STAGE_TOURNAMENT_FINAL, "open": "_open_tournament_champion"},
	{"name": "hud_match", "stage": _STAGE_MATCH, "open": "_open_nothing"},
	{"name": "pause_menu_paused", "stage": _STAGE_MATCH, "open": "_open_paused_menu"},
	{"name": "pause_menu_position", "stage": _STAGE_MATCH, "open": "_open_pause_position"},
	{"name": "pause_menu_position_asked", "stage": _STAGE_MATCH, "open": "_open_pause_position_asked"},
	{"name": "pause_menu_leave", "stage": _STAGE_MATCH, "open": "_open_pause_leave"},
	{"name": "pause_menu_rematch", "stage": _STAGE_MATCH, "open": "_open_pause_rematch"},
	{"name": "pause_menu_options", "stage": _STAGE_MATCH, "open": "_open_pause_options"},
	# Last: the box score closes on Tab, not Escape, so it stays up after its shot.
	{"name": "scoreboard_match", "stage": _STAGE_MATCH, "open": "_open_scoreboard"},
	{"name": "game_over_match", "stage": _STAGE_MATCH, "open": "_open_game_over"},
	{"name": "game_over_gif_picker", "stage": _STAGE_MATCH, "open": "_open_gif_picker"},
	{"name": "game_over_ui_hidden", "stage": _STAGE_MATCH, "open": "_open_ui_hidden"},
	{"name": "matchup_intro_match", "stage": _STAGE_MATCH, "open": "_open_matchup_intro"},
	{"name": "intermission_save", "stage": _STAGE_MATCH, "open": "_open_intermission", "arg": Highlight.Type.SAVE},
	{"name": "intermission_hit", "stage": _STAGE_MATCH, "open": "_open_intermission", "arg": Highlight.Type.HIT},
	{"name": "replay_viewer", "stage": _STAGE_REPLAY, "open": "_open_replay_middle"},
	{"name": "replay_goal", "stage": _STAGE_REPLAY, "open": "_open_replay_goal"},
	{"name": "replay_follow", "stage": _STAGE_REPLAY, "open": "_open_replay_follow"},
	{"name": "replay_highlights", "stage": _STAGE_REPLAY, "open": "_open_replay_highlights"},
	{"name": "replay_menu", "stage": _STAGE_REPLAY, "open": "_open_replay_menu"},
	{"name": "replay_gif_picker", "stage": _STAGE_REPLAY, "open": "_open_replay_gif_picker"},
	{"name": "replay_goal_airing", "stage": _STAGE_REPLAY, "open": "_open_replay_airing", "arg": Highlight.Type.GOAL},
	{"name": "replay_save_airing", "stage": _STAGE_REPLAY, "open": "_open_replay_airing", "arg": Highlight.Type.SAVE},
	{"name": "replay_hit_airing", "stage": _STAGE_REPLAY, "open": "_open_replay_airing", "arg": Highlight.Type.HIT},
	{"name": "replay_goal_saved", "stage": _STAGE_REPLAY, "open": "_open_replay_saved", "arg": Highlight.Type.GOAL},
	{"name": "replay_save_saved", "stage": _STAGE_REPLAY, "open": "_open_replay_saved", "arg": Highlight.Type.SAVE},
	{"name": "replay_hit_saved", "stage": _STAGE_REPLAY, "open": "_open_replay_saved", "arg": Highlight.Type.HIT},
	# Leaves the viewer, so it is last.
	{"name": "replay_back_to_games", "stage": _STAGE_REPLAY, "open": "_open_replay_exit"},
]

# Long enough for a match scene's first-frame setup (camera ease-in, HUD
# fade-ins) to finish. Both bounds hold because the software rasterizer runs a
# match at about one frame a second: frames alone would be minutes of game time
# on a fast machine, seconds alone a handful of frames here.
const _STAGE_SETTLE_FRAMES: int = 10
const _STAGE_SETTLE_SEC: float = 3.0
# Covers the menu open tweens, which run on real time.
const _SHOT_SETTLE_FRAMES: int = 4
const _SHOT_SETTLE_SEC: float = 0.8
# Game time a match runs past the opening faceoff before its shots, so the
# skaters have spread out of the faceoff formation.
const _MATCH_PLAY_SEC: float = 6.0
# Physics ticks allowed per rendered frame while that time elapses. At the
# software rasterizer's ~1 fps the default 8 would take minutes of wall clock.
const _MATCH_STEPS_PER_FRAME: int = 60
const _MATCH_START_TIMEOUT_FRAMES: int = 600
# Deepest overlay stack a shot opens (player settings over the side menu), plus
# slack.
const _MAX_DISMISS_PRESSES: int = 6
# The tournament stage's draw, fixed so its shots repeat.
const _TOURNAMENT_SEED: int = 7

var _box_seat: PenaltyBoxCamera = null
# The ping shots' puppets, spawned by the first of them.
var _ping_opponent: PlayerRecord = null
var _ping_teammate: PlayerRecord = null
var _out_dir: String = ""
var _stage: String = ""
var _shot_ok: bool = true
var _failed: bool = false


func begin(only: String, out_dir: String, list_only: bool) -> void:
	if list_only:
		for shot: Dictionary in _SHOTS:
			print("%-24s %s" % [shot.name, shot.stage])
		get_tree().quit()
		return
	var shots: Array[Dictionary] = _select(only)
	if shots.is_empty():
		get_tree().quit(1)
		return
	_out_dir = out_dir
	var locale: String = OS.get_environment("UI_PREVIEW_LOCALE")
	if not locale.is_empty():
		LocaleManager.apply(locale)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	# Answered, or a first run's question covers the title card in every shot.
	PlayerPrefs.answer_stat_sharing(true)
	for shot: Dictionary in shots:
		if shot.stage != _stage:
			await _enter_stage(shot.stage)
		_shot_ok = true
		if has_method(shot.open):
			var args: Array = [shot.arg] if shot.has("arg") else []
			await Callable(self, shot.open).callv(args)
		else:
			_fail("no opener %s for shot %s" % [shot.open, shot.name])
		if _shot_ok:
			await _settle(_SHOT_SETTLE_FRAMES, _SHOT_SETTLE_SEC)
			await _snap(shot.name)
		await _dismiss(shot.name)
	get_tree().quit(1 if _failed else 0)


# Shot names, or group prefixes: "options" selects every options_* shot.
func _select(only: String) -> Array[Dictionary]:
	var picked: Array[Dictionary] = []
	if only.is_empty():
		picked.assign(_SHOTS)
		return picked
	var tokens: PackedStringArray = only.split(",", false)
	for token: String in tokens:
		var hit: bool = false
		for shot: Dictionary in _SHOTS:
			var shot_name: String = shot.name
			if shot_name == token or shot_name.begins_with(token + "_"):
				hit = true
				if not picked.has(shot):
					picked.append(shot)
		if not hit:
			var names: PackedStringArray = []
			for shot: Dictionary in _SHOTS:
				names.append(shot.name)
			push_error("[ui-preview] no shot matches '%s'; shots: %s" % [token, ", ".join(names)])
			return []
	# Table order, not argument order: it is what keeps a stage to one load.
	picked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _SHOTS.find(a) < _SHOTS.find(b))
	return picked


func _enter_stage(stage: String) -> void:
	var replay: String = ""
	if stage == _STAGE_REPLAY:
		replay = await _pick_replay()
	var tree: SceneTree = get_tree()
	# The side menu's own teardown before it launches a scene.
	if _stage != "" and _stage != _STAGE_BOOT:
		GameManager.on_scene_exit()
		NetworkSimManager.clear_pending()
		NetworkManager.reset()
	var path: String = Constants.SCENE_HOCKEY
	if stage == _STAGE_REPLAY:
		NetworkManager.pending_replay_path = replay
		path = Constants.SCENE_REPLAY_VIEWER
	match stage:
		_STAGE_BOOT:
			path = Constants.SCENE_BOOT
		_STAGE_FREE_PLAY:
			NetworkManager.start_free_play()
		_STAGE_TUTORIAL:
			NetworkManager.start_tutorial(TutorialRegistry.MOVEMENT_ID)
		_STAGE_DRILL:
			NetworkManager.start_drill(DrillRegistry.SHOT_ACCURACY_ID)
		_STAGE_LOBBY, _STAGE_MATCH:
			NetworkManager.start_offline()
			path = Constants.SCENE_LOBBY
		_STAGE_TOURNAMENT, _STAGE_TOURNAMENT_FINAL:
			NetworkManager.start_offline()
			var draft := TournamentState.new()
			draft.player_club = TeamColorRegistry.DEFAULT_HOME_SLOT
			if not GameManager.tournament.begin_new(draft, _TOURNAMENT_SEED,
					TeamColorRegistry.get_all_slots()):
				_fail("could not draw the preview tournament")
			if stage == _STAGE_TOURNAMENT_FINAL:
				_win_tournament_games(2)
			path = Constants.SCENE_LOBBY
	if stage == _STAGE_SEASON:
		NetworkManager.start_offline()
		var draft := TournamentState.new()
		draft.player_club = TeamColorRegistry.DEFAULT_HOME_SLOT
		if not GameManager.tournament.begin_new_season(draft, SeasonRules.DEFAULT_LENGTH,
				_TOURNAMENT_SEED, TeamColorRegistry.get_all_slots()):
			_fail("could not draw the preview season")
		path = Constants.SCENE_LOBBY
	_stage = stage
	tree.change_scene_to_file(path)
	while tree.current_scene == null or tree.current_scene.scene_file_path != path:
		await tree.process_frame
	if stage == _STAGE_BOOT:
		await _title_uncovered()
	elif stage == _STAGE_MATCH:
		await _start_match()
	elif stage == _STAGE_TOURNAMENT_FINAL:
		await _start_tournament_final()
	# Bottom centre is below every menu column and dialog, so no shot catches a
	# button in its hover state.
	var view: Vector2 = get_viewport().get_visible_rect().size
	# The lobby's bar is there; its middle is open ice.
	var idle := Vector2(0.5, 0.45) if stage in [_STAGE_LOBBY, _STAGE_TOURNAMENT, _STAGE_SEASON] \
			else Vector2(0.5, 0.97)
	Input.warp_mouse(view * idle)
	await _settle(_STAGE_SETTLE_FRAMES, _STAGE_SETTLE_SEC)


# The title card's arena is up and the cover over it has lifted.
func _title_uncovered() -> void:
	var waited: int = 0
	while (_boot().get("_cover") as Control).visible:
		await get_tree().process_frame
		waited += 1
		if waited > _MATCH_START_TIMEOUT_FRAMES:
			_fail("the title card never showed its arena")
			return


# From the offline lobby: the host's Fill with Bots and Start Game, then play
# until the opening faceoff is well behind.
func _start_match() -> void:
	var tree: SceneTree = get_tree()
	var lobby: LobbyManager = _find(tree.current_scene, LobbyManager) as LobbyManager
	_invoke(lobby, "_fill_open_slots_with_bots")
	_invoke(lobby, "_on_start_pressed")
	var waited: int = 0
	while tree.current_scene == null \
			or tree.current_scene.scene_file_path != Constants.SCENE_HOCKEY \
			or GameManager.is_movement_locked():
		await tree.process_frame
		waited += 1
		if waited > _MATCH_START_TIMEOUT_FRAMES:
			_fail("the match never left the opening faceoff")
			return
	var default_steps: int = Engine.max_physics_steps_per_frame
	Engine.max_physics_steps_per_frame = _MATCH_STEPS_PER_FRAME
	var target: int = Engine.get_physics_frames() \
			+ int(_MATCH_PLAY_SEC * Engine.physics_ticks_per_second)
	while Engine.get_physics_frames() < target:
		await tree.process_frame
	Engine.max_physics_steps_per_frame = default_steps


# From the final's lobby to its matchup intro on the ice.
func _start_tournament_final() -> void:
	var tree: SceneTree = get_tree()
	_invoke(_find(tree.current_scene, LobbyManager), "_on_start_pressed")
	var waited: int = 0
	while tree.current_scene == null \
			or tree.current_scene.scene_file_path != Constants.SCENE_HOCKEY \
			or not _matchup_intro_showing():
		await tree.process_frame
		waited += 1
		if waited > _MATCH_START_TIMEOUT_FRAMES:
			_fail("the final never showed its matchup intro")
			return


func _matchup_intro_showing() -> bool:
	var intro: MatchupIntroOverlay = _find(get_tree().current_scene,
			MatchupIntroOverlay) as MatchupIntroOverlay
	return intro != null and intro.visible


# Records `wins` games for the player's club, whichever side it is on.
func _win_tournament_games(wins: int) -> void:
	var coordinator: TournamentCoordinator = GameManager.tournament
	for i: int in wins:
		var state: TournamentState = coordinator.active
		var at_home: bool = TournamentRules.home_club(state,
				TournamentRules.player_game(state)) == state.player_club
		coordinator.begin_match()
		var recorded: bool = coordinator.record_result(3, 2, i == 0) if at_home \
				else coordinator.record_result(2, 3, i == 0)
		if not recorded:
			_fail("the preview tournament had no game to win")
			return


# UI_PREVIEW_REPLAY plays that .mreplay; without it, one recorded here from the
# match stage's few seconds, with a goal for each side written into it.
func _pick_replay() -> String:
	var given: String = OS.get_environment("UI_PREVIEW_REPLAY")
	if not given.is_empty():
		DirAccess.make_dir_recursive_absolute(ReplayFileIndex.REPLAY_DIR)
		var copy: String = ReplayFileIndex.REPLAY_DIR.path_join(given.get_file())
		if DirAccess.copy_absolute(given, copy) != OK:
			_fail("could not read %s" % given)
		return copy
	await _enter_stage(_STAGE_MATCH)
	var names: Array[String] = ["COBB", "DAHL"]
	for side: int in 2:
		GameManager.call("_on_goal_for_replay_event", GameManager.teams[side], names[side], "", "")
		await _settle(_STAGE_SETTLE_FRAMES, _STAGE_SETTLE_SEC)
	GameManager.on_scene_exit()
	await _settle(_STAGE_SETTLE_FRAMES, _STAGE_SETTLE_SEC)
	return ReplayFileIndex.list()[0]


func _settle(frames: int, seconds: float) -> void:
	var start_ms: int = Time.get_ticks_msec()
	var n: int = 0
	while n < frames or Time.get_ticks_msec() - start_ms < int(seconds * 1000.0):
		await get_tree().process_frame
		n += 1


func _snap(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var path: String = _out_dir.path_join(shot_name + ".png")
	if img.save_png(path) != OK:
		_fail("could not write %s" % path)
		return
	print("[ui-preview] %s %dx%d -> %s" % [shot_name, img.get_width(), img.get_height(),
			ProjectSettings.globalize_path(path)])


# Escape until the stage is back at rest — the player's own way out.
func _dismiss(shot_name: String) -> void:
	GameManager.set_match_paused(false)
	for i: int in _MAX_DISMISS_PRESSES:
		if not _overlay_open():
			return
		for pressed: bool in [true, false]:
			var ev := InputEventAction.new()
			ev.action = &"ui_cancel"
			ev.pressed = pressed
			Input.parse_input_event(ev)
		await get_tree().process_frame
		await get_tree().process_frame
	if _overlay_open():
		_fail("Escape did not close what %s opened; reloading the stage" % shot_name)
		var stage: String = _stage
		_stage = ""
		await _enter_stage(stage)


func _overlay_open() -> bool:
	match _stage:
		_STAGE_BOOT:
			var options: Control = _boot().get("_settings_panel") as Control
			var question: ConfirmDialog = _boot().get("_sharing_question") as ConfirmDialog
			return (options != null and options.visible) or (question != null and question.visible)
		_STAGE_FREE_PLAY:
			var side: SideMenu = _find(get_tree().current_scene, SideMenu) as SideMenu
			var analytics: PostGameAnalytics = _find(get_tree().current_scene,
					PostGameAnalytics) as PostGameAnalytics
			var bug: BugReportDialog = _find(get_tree().current_scene, BugReportDialog) as BugReportDialog
			return (side != null and side.visible) or (bug != null and bug.visible) \
					or (analytics != null and analytics.visible)
		_STAGE_LOBBY:
			for node: Node in get_tree().current_scene.find_children("*", "CanvasLayer", true, false):
				if node is MenuModal and (node as MenuModal).visible:
					return true
		_STAGE_MATCH:
			# The game-over screen under it stays: Escape does not close that one.
			var picker: HighlightGifPicker = _find(get_tree().current_scene,
					HighlightGifPicker) as HighlightGifPicker
			var pause: PauseMenu = _find(get_tree().current_scene, PauseMenu) as PauseMenu
			return (picker != null and picker.visible) or (pause != null and pause.visible)
		_STAGE_TUTORIAL:
			return (_tutorial_hud().get("_exit_confirm") as ConfirmDialog).visible \
					or (_find(get_tree().current_scene, PauseMenu) as PauseMenu).visible
		_STAGE_REPLAY:
			var viewer: ReplayViewerHUD = _replay_hud()
			if viewer == null:
				return false
			var goals: HighlightGifPicker = viewer.get("_gif_picker") as HighlightGifPicker
			var airing: Control = viewer.get("_airing_note") as Control
			return (viewer.get("_menu") as ReplayMenu).visible \
					or (goals != null and goals.visible) or (airing != null and airing.visible)
		_STAGE_TOURNAMENT:
			var bracket: BracketOverlay = _find(get_tree().current_scene,
					BracketOverlay) as BracketOverlay
			return bracket != null and bracket.visible
		_STAGE_SEASON:
			var hub: SeasonHub = _season_hub()
			return hub != null and hub.get("_page") != SeasonHub.Page.HOME
	return false


func _fail(message: String) -> void:
	push_error("[ui-preview] " + message)
	_shot_ok = false
	_failed = true


func _invoke(target: Object, method: String) -> void:
	if target == null:
		_fail("nothing to call %s on" % method)
	elif not target.has_method(method):
		_fail("%s no longer has %s" % [target.get_class(), method])
	else:
		target.call(method)


func _find(node: Node, cls: Script) -> Node:
	if node == null:
		return null
	if is_instance_of(node, cls):
		return node
	for child: Node in node.get_children():
		var hit: Node = _find(child, cls)
		if hit != null:
			return hit
	return null


func _boot() -> Boot:
	return get_tree().current_scene as Boot


# --- Openers ----------------------------------------------------------------

func _open_nothing() -> void:
	pass


# 5v5 with a bot in every open slot, once each portrait has come on.
# As with a Steam lobby attached, in a build that has a server.
func _open_public_lobby() -> void:
	OS.set_environment(MatchServers.VERSION_ENV, "0.1.1")
	NetworkManager.is_offline_mode = false
	SteamManager.is_lobby_public = true
	var picker: LobbyVisibilityPicker = _find(get_tree().current_scene,
			LobbyVisibilityPicker) as LobbyVisibilityPicker
	(picker.get("_picker") as OptionButton).select(LobbyVisibilityPicker.Access.PUBLIC)
	picker.changed.emit()


func _open_full_lobby() -> void:
	var lobby: LobbyManager = _find(get_tree().current_scene, LobbyManager) as LobbyManager
	var settings: LobbySettingsPanel = _find(lobby, LobbySettingsPanel) as LobbySettingsPanel
	var mode: PickStrip = settings.get("_mode") as PickStrip
	mode.segment(GameRules.TEAM_SIZE_OPTIONS.find(5)).pressed.emit()
	_invoke(lobby, "_fill_open_slots_with_bots")
	await _settle(40, 3.0)


# The host's button on a bot's row, as pointing at it shows it.
func _point_at_lobby_row() -> void:
	for node: Node in get_tree().current_scene.find_children("*", "Button", true, false):
		var row := node as LobbyRosterRow
		if row != null and (row.get("_seat") as LobbySeat).action != LobbySeat.Action.NONE:
			var hover := InputEventMouseMotion.new()
			hover.position = row.get_global_rect().get_center()
			get_viewport().push_input(hover)
			await _settle(8, 1.5)
			return
	_fail("no lobby row has a button for the host")


func _open_lobby_settings() -> void:
	var bar: LobbyBar = _find(get_tree().current_scene, LobbyBar) as LobbyBar
	bar.settings_pressed.emit()


# The local player's vote, on the side they are seated.
func _open_lobby_clubs() -> void:
	var home: LobbyRosterColumn = _find(get_tree().current_scene, LobbyRosterColumn) \
			as LobbyRosterColumn
	home.club_pressed.emit()


# The away club's options, its zone play changed.
func _open_lobby_team_options() -> void:
	var lobby: LobbyManager = _find(get_tree().current_scene, LobbyManager) as LobbyManager
	(lobby.get("_club_picker") as ClubPickerPopup).close()
	await _open_full_lobby()
	((lobby.get("_rosters") as Array)[1] as LobbyRosterColumn).options_pressed.emit()
	var tactics: TacticsPanel = _find(lobby, TacticsPanel) as TacticsPanel
	var strip: PickStrip = (tactics.get("_strips") as Dictionary)["defensive_zone"] as PickStrip
	strip.segment(AITeamTactics.DZone.BOX_PLUS_ONE).pressed.emit()


# Stat lines for the game-over shot's stars, by side: away's three goals, home's
# two. Seconds into a match nobody has a line, and the stars block stays hidden.
const _GAME_OVER_LINES: Array = [
	[[2, 1, 6, 1], [1, 1, 3, 2], [0, 1, 2, 4]],
	[[1, 1, 4, 0], [1, 0, 3, 3], [0, 1, 1, 2]],
]


# The end of an ordinary match, through the HUD's own final-horn path: away wins
# 3–2. Closes the box score the shot before left up.
func _open_game_over() -> void:
	var tree: SceneTree = get_tree()
	var board: Scoreboard = _find(tree.current_scene, Scoreboard) as Scoreboard
	if board != null:
		board.hide_board()
	var hud: HUD = _find(tree.current_scene, HUD) as HUD
	if hud == null:
		_fail("the match has no HUD")
		return
	_stage_star_lines()
	GameManager.score_changed.emit(2, 3)
	_invoke(hud, "_on_game_over")
	var popup: GameOverPopup = _find(tree.current_scene, GameOverPopup) as GameOverPopup
	# The horn's beat and the reveal run on game time, which crawls here.
	var waited: int = 0
	while _tween_running(hud, "_game_over_present_tween") \
			or (popup != null and _tween_running(popup, "_present_tween")):
		await tree.process_frame
		waited += 1
		if waited > _MATCH_START_TIMEOUT_FRAMES:
			_fail("the game-over screen never finished presenting")
			return


# Goals, assists, shots on goal and hits for each skater, by side then slot.
func _stage_star_lines() -> void:
	for record: PlayerRecord in GameManager.get_players().values():
		if record.team == null or record.is_goalie:
			continue
		var lines: Array = _GAME_OVER_LINES[record.team.team_id]
		if record.team_slot >= lines.size():
			continue
		var line: Array = lines[record.team_slot]
		record.stats.goals = line[0]
		record.stats.assists = line[1]
		record.stats.shots_on_goal = line[2]
		record.stats.hits = line[3]


# Save a GIF over the game-over screen game_over_match put up, with made-up plays.
func _open_gif_picker() -> void:
	var scene: Node = get_tree().current_scene
	var popup: GameOverPopup = _find(scene, GameOverPopup) as GameOverPopup
	var picker: HighlightGifPicker = _find(scene, HighlightGifPicker) as HighlightGifPicker
	if popup == null or picker == null:
		_fail("no game-over screen to pick a play over")
		return
	var clips: Array[Dictionary] = [
		{"period": 1, "scorer_name": "Ferro", "scoring_team_id": 1, "assist1_name": "Vasko",
				"assist2_name": "Lindqvist"},
		{"period": 2, "highlight": Highlight.save(0.0, 0, 1, 0.4), "by_name": "Wall",
				"on_name": "Ferro"},
		{"period": 2, "scorer_name": "Player", "scoring_team_id": 0},
		{"period": 3, "highlight": Highlight.hit(0.0, 0, 1, 2, 6.0, true), "by_name": "Player",
				"on_name": "Vasko"},
		{"period": 3, "scorer_name": "Vasko", "scoring_team_id": 1, "assist1_name": "Ferro"},
	]
	picker.present(clips, true, [HudChrome.team_club(0), HudChrome.team_club(1)],
			tr(&"GIF_PICKER_HINT"), popup.focus_root())


# The game-over screen after Hide UI. Follows game_over_match, which put the screen up.
func _open_ui_hidden() -> void:
	var tree: SceneTree = get_tree()
	var popup: GameOverPopup = _find(tree.current_scene, GameOverPopup) as GameOverPopup
	if popup == null or not popup.visible:
		_fail("no game-over screen up to hide")
		return
	_invoke(popup, "_hide_ui")
	var waited: int = 0
	while _tween_running(popup, "_hide_tween"):
		await tree.process_frame
		waited += 1
		if waited > _MATCH_START_TIMEOUT_FRAMES:
			_fail("the UI never faded off")
			return


# The pause menu over a match its Pause button has frozen. Escape, which the
# runner dismisses with, has to close it through the pause.
func _open_paused_menu() -> void:
	var menu: PauseMenu = _find(get_tree().current_scene, PauseMenu) as PauseMenu
	if menu == null:
		_fail("the match has no pause menu")
		return
	menu.open()
	GameManager.set_match_paused(true)
	if not get_tree().paused:
		_fail("a solo match against bots refused to pause")


# Changing position, the match running.
func _open_pause_position() -> void:
	_open_pause_popup(false, "_position_popup")


# A bot's seat picked, and his until the next whistle.
func _open_pause_position_asked() -> void:
	_open_pause_position()
	var menu: PauseMenu = _find(get_tree().current_scene, PauseMenu) as PauseMenu
	if menu != null:
		(menu.get("_position_popup") as PositionPopup).call("_on_seat_pressed", 1, 1)


func _open_pause_leave() -> void:
	_open_pause_popup(true, "_leave_popup")


func _open_pause_popup(paused: bool, popup: String) -> void:
	_open_paused_menu()
	GameManager.set_match_paused(paused)
	var menu: PauseMenu = _find(get_tree().current_scene, PauseMenu) as PauseMenu
	if menu != null:
		(menu.get(popup) as MenuModal).call("open", menu.focus_root())


func _open_pause_rematch() -> void:
	_open_paused_menu()
	var menu: PauseMenu = _find(get_tree().current_scene, PauseMenu) as PauseMenu
	if menu != null:
		menu.call("_on_rematch_pressed")


func _replay_hud() -> ReplayViewerHUD:
	return _find(get_tree().current_scene, ReplayViewerHUD) as ReplayViewerHUD


func _open_replay_middle() -> void:
	var driver: FileReplayDriver = _replay_hud().get("_driver") as FileReplayDriver
	driver.seek(driver.get_start_ts() + driver.get_duration() * 0.55)
	driver.pause()


# A moment after the first goal, played across so its banner comes up.
func _open_replay_goal() -> void:
	var hud: ReplayViewerHUD = _replay_hud()
	var driver: FileReplayDriver = hud.get("_driver") as FileReplayDriver
	var goals: Array[float] = (hud.get("_transport") as ReplayTransport).timeline().goal_times()
	if goals.is_empty():
		_fail("the replay has no goal in it")
		return
	driver.seek(goals[0] - 0.05)
	driver.play()
	while driver.get_virtual_clock() < goals[0]:
		await get_tree().process_frame
	driver.pause()


# The camera behind a player, the pointer on the first goal's crest.
func _open_replay_follow() -> void:
	var hud: ReplayViewerHUD = _replay_hud()
	(hud.get("_director") as CameraDirector).show_mode(CameraDirector.Mode.CHASE)
	var timeline: ReplayTimeline = (hud.get("_transport") as ReplayTransport).timeline()
	Input.warp_mouse(timeline.global_position + Vector2(float(timeline.call("_x_of",
			timeline.goal_times()[0])), 12.0))


# Only the highlights playing, a wipe on its way to the last of them, the pointer
# on the first save or hit.
func _open_replay_highlights() -> void:
	var hud: ReplayViewerHUD = _replay_hud()
	var reel: ReplayHighlightReel = hud.get("_reel") as ReplayHighlightReel
	if reel == null:
		_fail("the replay has no highlights in it")
		return
	reel.open()
	var plays: Array[Highlight] = reel.highlights()
	var driver: FileReplayDriver = hud.get("_driver") as FileReplayDriver
	if plays.size() > 1:
		driver.seek(plays[-2].to_ts - 0.05)
		driver.play()
		await driver.seeked
	driver.pause()
	var timeline: ReplayTimeline = (hud.get("_transport") as ReplayTransport).timeline()
	for play: Highlight in plays:
		if play.type != Highlight.Type.GOAL:
			Input.warp_mouse(timeline.global_position
					+ Vector2(float(timeline.call("_x_of", play.ts)), 22.0))
			return


func _open_replay_menu() -> void:
	_invoke(_replay_hud(), "_open_menu")


# The replay shots of a goal's GIF need the native encoder (native/README.md).
func _open_replay_gif_picker() -> void:
	if not GifExporter.is_available():
		_fail("no GIF encoder built, so the viewer offers nothing to save")
		return
	_invoke(_replay_hud(), "_open_gif_picker")


# Partway into the cinematic of the recording's last play of `type`. The recording
# made here is too sparse to air one from: a match runs at a frame a second.
func _open_replay_airing(type: Highlight.Type) -> void:
	_open_replay_gif_picker()
	var picker: HighlightGifPicker = _replay_hud().get("_gif_picker") as HighlightGifPicker
	var saver: ReplayHighlightSaver = _replay_hud().get("_saver") as ReplayHighlightSaver
	if picker == null or saver == null:
		return
	var credits: Array[Dictionary] = saver.credits()
	for i: int in range(credits.size() - 1, -1, -1):
		if (credits[i].highlight as Highlight).type == type:
			picker.picked.emit(i)
			break
	if not _play_airing():
		_fail("no such play would air; give UI_PREVIEW_REPLAY a replay recorded at full rate")
		return
	await _settle(_STAGE_SETTLE_FRAMES, _STAGE_SETTLE_SEC)


func _play_airing() -> bool:
	var note: Control = _replay_hud().get("_airing_note") as Control
	return note != null and note.visible


# The same aired to its end, its GIF written and the playback back.
func _open_replay_saved(type: Highlight.Type) -> void:
	await _open_replay_airing(type)
	if not _play_airing():
		return
	var saver: ReplayHighlightSaver = _replay_hud().get("_saver") as ReplayHighlightSaver
	var result: Array = await saver.export_finished
	print("[ui-preview] GIF saved: %s" % ProjectSettings.globalize_path(str(result[0])))
	if not bool(result[1]):
		_fail("the GIF did not save")


# Back to Replays: the career screen, on the game just watched.
func _open_replay_exit() -> void:
	_replay_hud().replays_requested.emit()
	var tree: SceneTree = get_tree()
	while tree.current_scene == null \
			or tree.current_scene.scene_file_path != Constants.SCENE_HOCKEY:
		await tree.process_frame
	await _settle(_STAGE_SETTLE_FRAMES, _STAGE_SETTLE_SEC)


# Options over a paused match, its window onto the ice.
func _open_pause_options() -> void:
	_open_paused_menu()
	var menu: PauseMenu = _find(get_tree().current_scene, PauseMenu) as PauseMenu
	if menu != null:
		(menu.get("_options_panel") as OptionsPanel).open()


# An ordinary match's opening matchup card. Closes the box score and the
# game-over screen the shots before it left up.
func _open_matchup_intro() -> void:
	var tree: SceneTree = get_tree()
	var board: Scoreboard = _find(tree.current_scene, Scoreboard) as Scoreboard
	if board != null:
		board.hide_board()
	var popup: GameOverPopup = _find(tree.current_scene, GameOverPopup) as GameOverPopup
	if popup != null:
		popup.hide_popup()
	var hud: HUD = _find(tree.current_scene, HUD) as HUD
	if hud == null:
		_fail("the match has no HUD")
		return
	_invoke(hud, "_show_matchup_overlay")
	var overlay: MatchupIntroOverlay = _find(tree.current_scene, MatchupIntroOverlay) \
			as MatchupIntroOverlay
	var waited: int = 0
	while overlay != null and _tween_running(overlay, "_present_tween"):
		await tree.process_frame
		waited += 1
		if waited > _MATCH_START_TIMEOUT_FRAMES:
			_fail("the matchup card never finished presenting")
			return


func _open_intermission(type: Highlight.Type) -> void:
	var hud: HUD = _find(get_tree().current_scene, HUD) as HUD
	var play: Highlight = Highlight.save(0.0, 0, 2, 0.5) if type == Highlight.Type.SAVE \
			else Highlight.hit(0.0, 1, 2, 3, 8.0, true)
	hud.call("_on_intermission_started", 1, 43.0)
	hud.call("_on_intermission_clip_started", {"highlight": play,
			"by_name": "WALL" if type == Highlight.Type.SAVE else "KOWALSKI",
			"on_name": "BERGSTROM"})


func _open_scoreboard() -> void:
	var board: Scoreboard = _find(get_tree().current_scene, Scoreboard) as Scoreboard
	if board == null:
		_fail("the match has no Scoreboard")
		return
	board.show_board()


func _open_stat_sharing() -> void:
	PlayerPrefs.stat_sharing_answered = false
	_invoke(_boot(), "_ask_about_sharing")


func _open_boot_options(tab: int) -> void:
	var boot: Boot = _boot()
	_invoke(boot, "_on_settings_pressed")
	var panel: OptionsPanel = _find(boot, OptionsPanel) as OptionsPanel
	if panel == null:
		_fail("Boot has no OptionsPanel")
		return
	panel.call("_activate_tab", tab)


# The Video tab down in its Performance section, with Shadow Quality lit.
func _open_video_performance() -> void:
	_open_boot_options(2)
	await _settle(2, 0.0)
	var tab: OptionsVideoTab = _find(_boot(), OptionsVideoTab) as OptionsVideoTab
	for row: OptionsRow in tab.rows():
		if row.title != tr(&"OPTIONS_SHADOW_QUALITY"):
			continue
		var scroll: ScrollContainer = tab.get_parent().get_parent() as ScrollContainer
		scroll.scroll_vertical = int(row.position.y - scroll.size.y * 0.5)
		row.reached.emit(row)
		return
	_fail("the Video tab has no Shadow Quality row")


# The Controls tab down at its bindings, with two actions on one key.
func _open_binding_conflict() -> void:
	_open_boot_options(4)
	await _settle(2, 0.0)
	var tab: OptionsControlsTab = _find(_boot(), OptionsControlsTab) as OptionsControlsTab
	var bindings: Dictionary = tab.get("_pending_bindings")
	bindings["block"] = bindings["quick_pass"]
	tab.call("_update_binding_btns")
	tab.changed.emit()
	(tab.get_parent().get_parent() as ScrollContainer).scroll_vertical = 1000


func _close_tournament_bracket() -> void:
	var bracket: BracketOverlay = _find(get_tree().current_scene, BracketOverlay) as BracketOverlay
	if bracket == null:
		_fail("the tournament lobby has no BracketOverlay")
		return
	bracket.close()


func _season_hub() -> SeasonHub:
	return _find(get_tree().current_scene, SeasonHub) as SeasonHub


func _open_season_tab(page: int) -> void:
	_season_hub().open(page as SeasonHub.Page)


func _open_season_stats(view: int) -> void:
	_open_season_tab(SeasonHub.Page.STATS)
	(_find(_season_hub(), SeasonStatsPage) as SeasonStatsPage).show_view(
			view as SeasonStatsPage.View)


# The season's home after `games` more, two in three of them won, back in the
# lobby they lead to.
func _open_season_after(games: int) -> void:
	var coordinator: TournamentCoordinator = GameManager.tournament
	for i: int in games:
		var next: SeasonGame = SeasonSchedule.next_game(coordinator.season)
		var score := Vector2i(2, 3) if (next.home == coordinator.active.player_club) == (i % 3 == 1) \
				else Vector2i(4, 2)
		coordinator.begin_match()
		if not coordinator.record_result(score.x, score.y, i % 4 == 1, _season_box(next, score, i),
				_stand_in_replay(i)):
			_fail("the preview season had no game to play")
			return
	var tree: SceneTree = get_tree()
	tree.change_scene_to_file(Constants.SCENE_LOBBY)
	await tree.process_frame
	while _season_hub() == null:
		await tree.process_frame
	await _settle(_STAGE_SETTLE_FRAMES, _STAGE_SETTLE_SEC)


# Enough of a replay file for the schedule to offer it, for all but every fourth
# game. The game's id.
func _stand_in_replay(played: int) -> String:
	var id: String = PlayerPrefs.generate_uuid()
	if played % 4 != 3:
		DirAccess.make_dir_recursive_absolute(ReplayFileIndex.REPLAY_DIR)
		var file: FileAccess = FileAccess.open(ReplayFileIndex.path_of(id), FileAccess.WRITE)
		file.store_buffer(ReplayFileWriter.MAGIC)
		file.store_8(ReplayFileWriter.FORMAT_VERSION)
		file.close()
	return id


# A game's box with the player at center for their club.
func _season_box(game: SeasonGame, score: Vector2i, game_seed: int) -> Array[SeasonStatLine]:
	var season: SeasonState = GameManager.tournament.season
	var box: Array[SeasonStatLine] = SimulatedBox.lines(game_seed, season.rng_seed, season.cup,
			game.home, game.away, score, game_seed % 4 == 1)
	for line: SeasonStatLine in box:
		if line.club == season.cup.player_club and line.position == PlayerRules.position_name(0):
			line.key = SeasonStatLine.OWNER_KEY
			line.player_name = NetworkManager.local_player_name
			line.is_human = true
	return box


# The bracket after the player's club has won `wins` more games.
func _open_tournament_bracket_after(wins: int) -> void:
	_win_tournament_games(wins)
	var mode: LobbyTournamentMode = _find(get_tree().current_scene,
			LobbyTournamentMode) as LobbyTournamentMode
	if mode == null:
		_fail("the lobby is not in tournament mode")
		return
	mode.open_bracket(null)


# The screen that wins the cup, without playing the final to get there: the
# result is recorded as the host records one, the score put on the scorebug as
# a goal would put it, and the HUD's own presenter called. Playing it out costs
# the software renderer many minutes, and stepping the match faster through its
# movement-locked phases breaks the bots' stick aim and the skater rig.
func _open_tournament_champion() -> void:
	var tree: SceneTree = get_tree()
	var hud: HUD = _find(tree.current_scene, HUD) as HUD
	var side: int = GameManager.tournament.roster_side
	var home_score: int = 3 if side == 0 else 2
	var away_score: int = 5 - home_score
	if hud == null or not GameManager.tournament.record_result(home_score, away_score, false):
		_fail("the final had no HUD, or no result to record")
		return
	GameManager.score_changed.emit(home_score, away_score)
	# The shot is staged during the matchup intro, which a played final would
	# have long since dismissed.
	_invoke(hud, "_hide_matchup_overlay")
	await _settle(_SHOT_SETTLE_FRAMES, _SHOT_SETTLE_SEC)
	if not hud.has_method("_present_game_over_screen") or not hud.has_method("_team_name"):
		_fail("HUD no longer has _present_game_over_screen or _team_name")
		return
	var result: String = tr(&"RESULT_TEAM_WINS") % hud.call("_team_name", side)
	hud.call("_present_game_over_screen", result, HudChrome.team_ink(side))
	var popup: GameOverPopup = _find(tree.current_scene, GameOverPopup) as GameOverPopup
	# The reveal runs on game time, which crawls here: wait for it by its tweens.
	var waited: int = 0
	while _tween_running(popup, "_present_tween") or _tween_running(popup.get("_banner") as GameOverBanner, "_cup_tween"):
		await tree.process_frame
		waited += 1
		if waited > _MATCH_START_TIMEOUT_FRAMES:
			_fail("the game-over screen's reveal never finished")
			return


func _tween_running(holder: Object, field: String) -> bool:
	var tween: Tween = holder.get(field) as Tween
	return tween != null and tween.is_running()


func _open_side_menu(handler: String) -> void:
	var side: SideMenu = _find(get_tree().current_scene, SideMenu) as SideMenu
	if side == null:
		_fail("free play has no SideMenu")
		return
	side.open()
	if not handler.is_empty():
		_invoke(side, handler)


# The Play popup with a cup under way and four open games.
func _open_play_with_games() -> void:
	_save_a_tournament()
	_open_side_menu("_on_play_pressed")
	var popup: PlayPopup = _find(get_tree().current_scene, PlayPopup) as PlayPopup
	popup.call("_offer_games", true, tr(&"PLAY_OPEN_GAMES_NOTE"))
	popup.call("_on_lobby_list", _some_games(), 0)


# The Open Games screen, the second game pointed at, or with only a game on
# another version.
func _open_games(any: bool) -> void:
	_open_side_menu("_on_play_pressed")
	_invoke(_find(get_tree().current_scene, SideMenu), "_on_games_pressed")
	var popup: OpenGamesPopup = _find(get_tree().current_scene, OpenGamesPopup) as OpenGamesPopup
	var none: Array[OpenGame] = []
	popup.call("_on_lobby_list", _some_games() if any else none, 1)
	if any:
		var list: MenuPlateList = popup.get("_list_box") as MenuPlateList
		list.call("_light", list.get_child(1))


func _some_games() -> Array[OpenGame]:
	var games: Array[OpenGame] = []
	for row: Array in [
			["Jack's game", 3, GameRules.RuleSet.NHL, OpenGame.Stage.PLAYING, 2, 3, 1, 2, 4, 4, 45],
			["Friday Night Shinny's game", 5, GameRules.RuleSet.ARCADE, OpenGame.Stage.LOBBY,
					1, 0, 0, 7, 3, 4, 112],
			["Mango's game", 3, GameRules.RuleSet.OFF, OpenGame.Stage.PLAYING, 4, 2, 2, 6, 0, 3, 28],
			["Beer League's game", 3, GameRules.RuleSet.NHL, OpenGame.Stage.OVER, 3, 6, 5, 6, 0, 0,
					OpenGame.UNKNOWN_PING]]:
		var game := OpenGame.new()
		game.name = row[0]
		game.team_size = row[1]
		game.rule_set = row[2]
		game.stage = row[3]
		game.period = row[4]
		game.home_score = row[5]
		game.away_score = row[6]
		game.humans = row[7]
		game.open_seats = row[8]
		game.watch_seats = row[9]
		game.ping_ms = row[10]
		games.append(game)
	return games


# The menu as a leader with two friends in has it. Nobody is connected, so what
# says otherwise is put back once the menu has read it.
func _open_with_party(handler: String) -> void:
	var party: PartySession = GameManager.party
	var roster: Callable = party.get("_roster")
	party.set("_roster", func() -> Array: return [
			[1, 0, 0, "Mango", true, 19], [77, 1, 0, "Dangles", false, 9],
			[78, 0, 1, "Snipes", true, 88]])
	NetworkManager.is_offline_mode = false
	NetworkManager.set("_peer_ids_cache", PackedInt32Array([77, 78]))
	NetworkManager.set("_peer_ids_cache_valid", true)
	SteamManager.is_available = true
	_open_side_menu(handler)
	(_find(get_tree().current_scene, SideMenu) as SideMenu).call("_refresh_party")
	SteamManager.is_available = false
	NetworkManager.is_offline_mode = true
	NetworkManager.call("_invalidate_peer_cache")
	party.set("_roster", roster)


# A leader who has accepted a friend's invite. It hangs off the scene here, and goes
# with it; in the game it outlives one.
func _open_invite_question() -> void:
	var dialog := InviteDialog.new()
	get_tree().current_scene.add_child(dialog)
	dialog.ask(PartyInviteRules.Question.BRING_PARTY, false, Callable(), Callable())


func _ask_to_replace_cup() -> void:
	_save_a_tournament()
	_open_side_menu("_on_tournament_new_pressed")
	var setup: TournamentSetupPopup = _find(get_tree().current_scene, TournamentSetupPopup) \
			as TournamentSetupPopup
	(setup.get("_start_btn") as Button).pressed.emit()


func _save_a_tournament() -> void:
	var draft := TournamentState.new()
	draft.player_club = TeamColorRegistry.DEFAULT_AWAY_SLOT
	if not GameManager.tournament.begin_new(draft, _TOURNAMENT_SEED,
			TeamColorRegistry.get_all_slots()):
		_fail("could not draw the preview tournament")
	GameManager.tournament.end_session()


func _ask_to_keep_display() -> void:
	_open_boot_options(2)
	var panel: OptionsPanel = _find(_boot(), OptionsPanel) as OptionsPanel
	var dialog := DisplayRevertDialog.new()
	panel.add_child(dialog)
	dialog.open(600.0, func() -> void: pass, panel)


func _tutorial_hud() -> TutorialHUD:
	return _find(get_tree().root, TutorialHUD) as TutorialHUD


# The stance step with everything the card can hold on it.
func _open_tutorial_step() -> void:
	(_find(get_tree().root, TutorialHUD).get_parent()).call("_begin_step", 1)
	_tutorial_hud().show_hint()
	_tutorial_hud().set_objective(tr(&"TUT_COUNT") % [tr(&"TUT_COUNT_REPS"), 1, 3])
	_tutorial_hud().set_alert(tr(&"TUT_ALERT_FOREHAND"))


func _open_tutorial_done() -> void:
	_tutorial_hud().flash_complete(2, 3)


func _open_practice_pause() -> void:
	(_find(get_tree().current_scene, PauseMenu) as PauseMenu).open()


func _complete_tutorial() -> void:
	_tutorial_hud().show_tutorial_complete()


# The score after a few attempts, the last one going `made`'s way.
func _open_drill_call(made: bool) -> void:
	var hud: DrillHUD = _find(get_tree().root, DrillHUD) as DrillHUD
	hud.set_progress(1, 10, 0)
	var makes: int = 0
	for result: bool in [true, false, true, true, made]:
		makes += int(result)
		hud.flash_result(result, makes, 10)


func _open_drill_results() -> void:
	var hud: DrillHUD = _find(get_tree().root, DrillHUD) as DrillHUD
	hud.set_progress(1, 10, 0)
	var makes: int = 0
	for attempt: int in 10:
		var made: bool = attempt % 4 != 1
		makes += int(made)
		hud.flash_result(made, makes, 10)
	hud.show_results(makes, 10)


func _ask_to_exit_tutorial() -> void:
	_invoke(_find(get_tree().root, TutorialHUD), "_show_exit_confirm")


# The menu with a tournament's note on Play and one of its items lit.
func _light_side_menu_row(index: int) -> void:
	_open_side_menu("")
	var side: SideMenu = _find(get_tree().current_scene, SideMenu) as SideMenu
	(side.get("_play_row") as SideMenuRow).set_note("Semifinal vs Pineapples")
	side.call("_light", (side.get("_items") as Array)[index])


func _close_side_menu() -> void:
	var side: SideMenu = _find(get_tree().current_scene, SideMenu) as SideMenu
	if side == null:
		_fail("free play has no SideMenu")
		return
	side.close()


# The career screen on one tab, with a made-up career in it.
func _open_career(tab: int) -> void:
	_open_side_menu("_on_career_pressed")
	var screen: CareerStatsScreen = _find(get_tree().current_scene, CareerStatsScreen) \
			as CareerStatsScreen
	if screen == null:
		_fail("the side menu has no CareerStatsScreen")
		return
	CareerSample.fill(screen)
	screen.call("_activate", tab)


func _open_player_region(region: int) -> void:
	_open_side_menu("_on_player_card_pressed")
	var popup: PlayerSettingsPopup = _find(get_tree().current_scene, PlayerSettingsPopup) \
			as PlayerSettingsPopup
	if popup == null:
		_fail("the side menu has no PlayerSettingsPopup")
		return
	popup.call("_show_region", region)


# Another club, a big build and the stick with the most rows, not yet applied.
func _open_bug_report(text: String) -> void:
	_open_side_menu("")
	var side: SideMenu = _find(get_tree().current_scene, SideMenu) as SideMenu
	side.bug_report_requested.emit()
	var dialog: BugReportDialog = _find(get_tree().current_scene, BugReportDialog) as BugReportDialog
	(dialog.get("_description") as TextEdit).text = text
	dialog.call("_refresh")


# The pad's way in is a button press on the field, so its keyboard is opened by hand,
# and lit by hand where the pad would be.
func _open_keyboard(for_report: bool) -> void:
	var keyboard: ControllerKeyboard = null
	if for_report:
		_open_bug_report(_BUG_TEXT)
		var dialog: BugReportDialog = _find(get_tree().current_scene, BugReportDialog) as BugReportDialog
		keyboard = dialog.get("_keyboard") as ControllerKeyboard
		keyboard.open(tr(&"REPORT_BUG"), _BUG_TEXT.repeat(3), 500, dialog.focus_root(), true)
	else:
		_open_side_menu("_on_player_card_pressed")
		var popup: PlayerSettingsPopup = _find(get_tree().current_scene, PlayerSettingsPopup) \
				as PlayerSettingsPopup
		keyboard = popup.get("_keyboard") as ControllerKeyboard
		keyboard.open(tr(&"PLAYER_NAME_LABEL"), "HAMMER", NameFilter.MAX_LENGTH, popup)
	(keyboard.get("_keys") as Array[Button])[14].grab_focus()


func _open_player_edited() -> void:
	_open_player_region(PlayerSettingsPopup.Region.STICK)
	var popup: PlayerSettingsPopup = _find(get_tree().current_scene, PlayerSettingsPopup) \
			as PlayerSettingsPopup
	if popup == null:
		return
	var draft: PlayerDraft = popup.get("_draft") as PlayerDraft
	draft.player_name = "Hammersmith"
	draft.jersey_number = 44
	draft.color_slot = 3
	draft.set_height(PlayerAttributes.HEIGHT_MAX)
	draft.flex = 2
	draft.set_stick_pattern(StickModelRegistry.PATTERN_SPLIT)
	popup.call("_edited")


func _open_player_club() -> void:
	_open_player_region(PlayerSettingsPopup.Region.YOU)
	var popup: PlayerSettingsPopup = _find(get_tree().current_scene, PlayerSettingsPopup) \
			as PlayerSettingsPopup
	if popup != null:
		(popup.get("_club_row") as PlayerClubRow).button().pressed.emit()


# The player screen with a pose row reached: its pose on the case figure.
func _open_player_pose(moment: int) -> void:
	_open_player_region(PlayerSettingsPopup.Region.YOU)
	var popup: PlayerSettingsPopup = _find(get_tree().current_scene, PlayerSettingsPopup) \
			as PlayerSettingsPopup
	if popup != null:
		(popup.get("_pose_rows") as PlayerPoseRows).call("_show", moment)


# A past game's analytics, as the career screen opens a local replay: a fixed
# made-up game, so the picture changes only when the screen does.
# Free play calls no fouls, so the match's ledger is written by hand and the
# HUD told it changed: a delayed call against the local player's team, or
# (`boxed`) him sitting out a minor beside a strip that reads five on four.
func _show_penalty_hud(boxed: bool) -> void:
	_close_side_menu()
	var ledger: PenaltyLedger = GameManager.get_penalty_ledger()
	if ledger == null:
		_fail("free play has no penalty ledger")
		return
	ledger.clear()
	ledger.call_foul(NetworkManager.local_peer_id(), 0, PenaltyRules.Foul.BOARDING)
	if boxed:
		ledger.assess(PenaltyRules.minor_seconds(GameRules.PERIOD_DURATION), 2)
	GameManager.penalties_changed.emit()


# The seat's own view, which the box HUD shot does not mount: looking at
# centre ice from `team_id`'s box.
func _show_penalty_box_view(team_id: int) -> void:
	_show_penalty_hud(true)
	_leave_the_box_seat()
	_box_seat = PenaltyBoxCamera.new()
	get_tree().current_scene.add_child(_box_seat)
	_box_seat.setup(team_id, func() -> Vector3: return Vector3.ZERO)
	_box_seat.activate()


func _leave_the_box_seat() -> void:
	if _box_seat != null:
		_box_seat.deactivate()
		_box_seat.queue_free()
		_box_seat = null


# Somebody who joined a match full of bots, before the whistle that seats him.
func _show_waiting_for_seat() -> void:
	_close_side_menu()
	_leave_the_box_seat()
	NetworkManager.is_waiting_for_seat = true
	GameManager.call("_demote_player_to_spectator", NetworkManager.local_peer_id())


# The ping key held down: the wheel of calls.
func _show_ping_wheel() -> void:
	_close_side_menu()
	_leave_the_box_seat()
	var hud: HUD = _find(get_tree().current_scene, HUD) as HUD
	if hud == null or not GameManager.begin_smart_ping():
		_fail("free play has no HUD or no cursor to ping with")
		return
	hud._ping_wheel.press()


# The defensive arrow at three distances from where he belongs, one a bearing.
func _show_defensive_arrow() -> void:
	_close_side_menu()
	_leave_the_box_seat()
	var me: PlayerRecord = GameManager.get_local_player()
	if me == null or me.skater == null:
		_fail("free play has no local skater")
		return
	var skater: Skater = me.skater
	for to_spot: Vector3 in [Vector3(9.0, 0.0, -7.0), Vector3(-4.6, 0.0, -3.6),
			Vector3(-2.8, 0.0, 2.2)]:
		var arrow := DefensiveArrow.new()
		arrow.setup(func() -> Skater: return skater,
				func() -> Vector3: return skater.global_position + to_spot)
		get_tree().current_scene.add_child(arrow)
	await _settle(_SHOT_SETTLE_FRAMES, 1.0)


# The player's smart ping as his team's screens draw it, emitted as
# NetworkManager hands it over so nothing here waits on a cooldown: a call on
# an opponent, with (`answered`) the bot it is for answering it.
func _show_ping(answered: bool) -> void:
	_close_side_menu()
	_leave_the_box_seat()
	GameManager.end_smart_ping(SmartPingCoordinator.CALLED_OFF)
	var me: PlayerRecord = GameManager.get_local_player()
	if me == null or me.skater == null:
		_fail("free play has no local skater")
		return
	var at: Vector3 = me.skater.global_position
	if _ping_opponent == null:
		_ping_opponent = GameManager.spawn_tutorial_bot(at + Vector3(3.5, 0.0, -2.5), 0, 1)
		_ping_teammate = GameManager.spawn_tutorial_bot(at + Vector3(-4.0, 0.0, -1.0), 1, 0)
		await _settle(_SHOT_SETTLE_FRAMES, 0.3)
	if _ping_opponent == null or _ping_teammate == null:
		_fail("could not spawn the ping shots' puppets")
		return
	for node: Node in get_tree().current_scene.get_children():
		if node is PingMarker:
			node.queue_free()
	NetworkManager.smart_ping_received.emit(me.peer_id, PingRules.Type.COVER_HIM,
			_ping_opponent.peer_id, _ping_teammate.peer_id)
	if answered:
		NetworkManager.smart_ping_acknowledged.emit(_ping_teammate.peer_id, me.peer_id)
		# The answer comes a beat late and pops in: let it land.
		await _settle(_SHOT_SETTLE_FRAMES, 1.0)


func _open_post_game_analytics() -> void:
	_close_side_menu()
	_leave_the_box_seat()
	var screen: PostGameAnalytics = _find(get_tree().current_scene, PostGameAnalytics) \
			as PostGameAnalytics
	if screen == null:
		_fail("free play has no PostGameAnalytics")
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var events: Array[ShotEvent] = []
	for i: int in 46:
		var team: int = 0 if rng.randf() < 0.55 else 1
		var goal_z: float = -GameRules.GOAL_LINE_Z if team == 0 else GameRules.GOAL_LINE_Z
		var along: float = rng.randf_range(1.5, GameRules.GOAL_LINE_Z - GameRules.BLUE_LINE_Z)
		var pos := Vector3(rng.randf_range(-9.0, 9.0), 0.0, goal_z - signf(goal_z) * along)
		var xg: float = clampf(0.7 * exp(-pos.distance_to(Vector3(0.0, 0.0, goal_z)) / 4.5),
				0.02, 0.6)
		var roll: float = rng.randf()
		var outcome: int = ShotEvent.Outcome.GOAL if roll < xg * 0.9 \
				else ShotEvent.Outcome.SAVED if roll < 0.55 \
				else ShotEvent.Outcome.MISSED if roll < 0.8 else ShotEvent.Outcome.BLOCKED
		events.append(ShotEvent.make(-1, team, pos, xg, outcome, ShotEvent.ShotType.SHOT,
				outcome <= ShotEvent.Outcome.SAVED, 1 + i % 3, rng.randf_range(0.0, 300.0)))
	var box: Array = [
		{"team_id": 0, "hits": 9, "takeaways": 6, "giveaways": 5,
				"faceoff_wins": 11, "faceoff_losses": 8},
		{"team_id": 1, "hits": 13, "takeaways": 3, "giveaways": 8,
				"faceoff_wins": 8, "faceoff_losses": 11},
	]
	screen.present_history(events, -1, -1, "preview game", _hardest_clubs(), box)


# The two teams whose primaries read worst on the panel: the case the screen's
# contrast has to survive.
func _hardest_clubs() -> Array[int]:
	var surface: Color = MenuStyle.BROADCAST_BG
	var slots: Array[int] = TeamColorRegistry.get_all_slots()
	slots.sort_custom(func(a: int, b: int) -> bool:
		return TeamColorRegistry.contrast_ratio(TeamColorRegistry.get_preset(a).primary, surface) \
				< TeamColorRegistry.contrast_ratio(TeamColorRegistry.get_preset(b).primary, surface))
	return [slots[0], slots[1]]
