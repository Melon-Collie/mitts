class_name ReplayViewer
extends Node

# Root script for the offline .mreplay viewer. The hosting scene
# (Scenes/ReplayViewer.tscn) just needs a rink + lighting; this script
# instantiates puck / goalies / skaters at runtime from the file's roster
# header and drives them via FileReplayDriver.
#
# File path is provided by the launching screen via
# NetworkManager.pending_replay_path. Empty path = bail back to free play.
#
# Required scene nodes (the user wires these in the editor):
#   - This script on the root Node
#   - The rink visuals + goals (HockeyGoal nodes for the net meshes)
#   - WorldEnvironment + DirectionalLight3D for lighting
#   - No Camera3D (CameraDirector mounts broadcast / chase / POV / free cams at runtime)
#   - No HUD (ReplayViewerHUD is mounted at runtime)

var _spawner: ActorSpawner = null
var _puck: Puck = null
var _puck_controller: PuckController = null
var _goalie_controllers: Array[GoalieController] = []
var _records: Dictionary = {}  # peer_id → PlayerRecord
var _codec: WorldStateCodec = null
var _driver: FileReplayDriver = null
var _camera_director: CameraDirector = null
var _hud: ReplayViewerHUD = null
var _highlight_saver: ReplayHighlightSaver = null
var _reel: ReplayHighlightReel = null
var _crowd: CrowdAudioController = null
# The arena's center-hung scoreboard (inside the instanced RinkArena scene).
# Fed the recorded game state / goal events directly — its live GameManager
# signals never fire during offline playback.
var _jumbotron: Jumbotron = null
# The arena's bowl, which reacts to the recorded play and runs on the playback
# clock (_sync_clock_rate).
var _stands: ArenaStands = null
# Whether the file has a fight's start and end as events, which then turn the
# bowl to it; an older file's fights are read off its frames' phase.
var _fights_recorded: bool = false
# Recorded game phase of the currently-applied frame (GamePhase.Phase; −1
# before the first frame lands). Backs the is_faceoff_prep() stub.
var _replay_phase: int = -1
# What the file's playback last showed, for after a play aired for its GIF has
# fed the board states of its own.
var _playback_game_state: Dictionary = {}
# Cached so the player_joined event handler can spawn mid-game arrivals
# without re-deriving them from header.
var _home_color_slot: int = TeamColorRegistry.DEFAULT_HOME_SLOT
var _away_color_slot: int = TeamColorRegistry.DEFAULT_AWAY_SLOT
# Home then away, { name, number }.
var _goalies: Array[Dictionary] = []
var _home_colors: Dictionary = {}
var _away_colors: Dictionary = {}
# Regulation period count from the replay header — sizes the Tab scoreboard's
# per-period grid and the OT-label threshold. Set in _mount_hud.
var _num_periods: int = GameRules.NUM_PERIODS
# Header roster cached for backward-seek rebuilds — the driver sends us the
# events stream up through the new clock, but we have to re-spawn the
# initial roster ourselves first.
var _header_roster: Array = []
# Peer that recorded the file (header `recorded_by_peer_id`) and their skater
# once it spawns. This is "you" in the replay: the camera director opens its
# chase / POV modes on them. 0 for a legacy header without the field, which
# matches no peer, so the director keeps its own default.
var _recording_peer_id: int = 0
var _recording_skater: Skater = null
# The ledger as of the playback clock, refilled from the file's snapshots
# (ReplayPenaltyTrack); the HUD holds this same object.
var _penalty_ledger := PenaltyLedger.new()
var _penalty_snaps: Array[Dictionary] = []
var _team_size: int = GameRules.DEFAULT_TEAM_SIZE
var _replay_period: int = 1
var _replay_time_remaining: float = 0.0


func _ready() -> void:
	PlayerPrefs.apply_video()
	var path: String = NetworkManager.pending_replay_path
	NetworkManager.pending_replay_path = ""
	var opens_on_highlights: bool = NetworkManager.pending_replay_highlights
	NetworkManager.pending_replay_highlights = false
	if path.is_empty():
		push_error("ReplayViewer: no replay path; returning to main menu")
		GameManager.return_to_free_play()
		return

	var read_result: Dictionary = ReplayFileReader.read(path)
	if not read_result.ok:
		push_error("ReplayViewer: failed to read %s — %s" % [path, read_result.error])
		GameManager.return_to_replays(path)
		return

	# Replay mode silences RemoteController._physics_process (no buffer to
	# interpolate from offline) and the codec's own host-state apply paths.
	# The driver writes positions via apply_replay_state directly.
	NetworkManager.start_replay_mode(0.0)

	_spawner = ActorSpawner.new()
	_spawner.setup(self)
	_spawn_actors_from_header(read_result.header)
	_mount_camera()
	_mount_crowd_audio()
	_start_playback(read_result.frames)
	_mount_highlights()
	_mount_hud(read_result.header)
	_hud.replays_requested.connect(GameManager.return_to_replays.bind(path))
	if opens_on_highlights and not _reel.open():
		_hud.say_no_highlights()


func _exit_tree() -> void:
	# Restore the global flag so a subsequent live game / lobby session works.
	NetworkManager.stop_replay_mode()
	RenderClock.rate = 1.0
	# The pools are the autoload's and outlive this scene: left held, the next
	# session's cues would never sound.
	SoundManager.stop_playback()
	SoundManager.set_playback_paused(false)
	# Restore mouse mode if the user left free-cam with RMB captured — the
	# next scene's UI needs a visible cursor. Director.teardown() handles
	# this via FreeCamera.deactivate() when free is the active mode.
	if _camera_director != null:
		_camera_director.teardown()
		_camera_director = null


# ── Setup ────────────────────────────────────────────────────────────────────

func _spawn_actors_from_header(header: Dictionary) -> void:
	var puck_result: Dictionary = _spawner.spawn_puck_with_controller(false)
	_puck = puck_result.puck
	_puck_controller = puck_result.controller
	# PuckController would otherwise run client-side prediction every tick, and
	# the puck's own drive would pull a paused puck in the air down onto the
	# ice; with both parked, nothing moves it between FileReplayDriver writes.
	_puck_controller.set_physics_process(false)
	_puck.set_replay_hold(true)
	_draw_as_posed(_puck)

	var goalie_result: Dictionary = _spawner.spawn_goalie_pair(_puck, false)
	# Order must match GameManager._spawn_goalies —
	# WorldStateCodec encodes per-goalie state by goalie_controllers index, so
	# a different order here would apply top-goalie state to the bottom goalie
	# (visible as goalies appearing in each other's net wearing the wrong
	# team's colors).
	_goalie_controllers = [goalie_result.top_controller, goalie_result.bottom_controller]
	_goalie_controllers[0].team_id = 1
	_goalie_controllers[1].team_id = 0
	for gc: GoalieController in _goalie_controllers:
		gc.set_physics_process(false)
		_draw_as_posed(gc.goalie)

	# Replay headers carry int slot indices, but JSON.parse_string decodes
	# every number as float — so accept both. Legacy fruit-name strings in
	# old .mreplay files fall back to defaults rather than crash.
	var raw_home: Variant = header.get("home_color_slot", TeamColorRegistry.DEFAULT_HOME_SLOT)
	var raw_away: Variant = header.get("away_color_slot", TeamColorRegistry.DEFAULT_AWAY_SLOT)
	if raw_home is int or raw_home is float:
		_home_color_slot = int(raw_home)
	else:
		push_warning("ReplayViewer: legacy color id in header, using default home")
		_home_color_slot = TeamColorRegistry.DEFAULT_HOME_SLOT
	if raw_away is int or raw_away is float:
		_away_color_slot = int(raw_away)
	else:
		push_warning("ReplayViewer: legacy color id in header, using default away")
		_away_color_slot = TeamColorRegistry.DEFAULT_AWAY_SLOT
	_home_colors = TeamColorRegistry.get_colors(_home_color_slot, 0)
	_away_colors = TeamColorRegistry.get_colors(_away_color_slot, 1)
	goalie_result.bottom_goalie.apply_uniform(_home_colors)
	goalie_result.top_goalie.apply_uniform(_away_colors)
	_goalies = _goalies_from(header)
	goalie_result.bottom_goalie.apply_jersey_info(_goalies[0].name, _goalies[0].number)
	goalie_result.top_goalie.apply_jersey_info(_goalies[1].name, _goalies[1].number)
	_apply_crowd_colors()

	_recording_peer_id = _entry_int(header, "recorded_by_peer_id", 0)
	_team_size = _entry_int(header, "team_size", GameRules.DEFAULT_TEAM_SIZE)
	_header_roster = header.get("roster", []) as Array
	for entry: Variant in _header_roster:
		_spawn_skater_from_roster(entry as Dictionary)


# The home and away goalies the match was played with; a recording made before
# the header had them gets the ones its clubs have now.
func _goalies_from(header: Dictionary) -> Array[Dictionary]:
	var recorded: Array = header.get("goalies", []) as Array
	var found: Array[Dictionary] = []
	for color_slot: int in [_home_color_slot, _away_color_slot]:
		var own: Dictionary = BotIdentityRegistry.club_goalie(
				TeamColorRegistry.get_preset_name(color_slot))
		found.append(own if found.size() >= recorded.size()
				else BotIdentityRegistry.normalize_goalie(recorded[found.size()], own))
	return found


func _spawn_skater_from_roster(entry: Dictionary) -> void:
	var peer_id: int = int(entry.get("peer_id", 0))
	# Idempotent — header roster + event-replay re-fires on seek-forward
	# could otherwise spawn the same actor twice.
	if _records.has(peer_id):
		return
	var team_id: int = int(entry.get("team_id", 0))
	var team_slot: int = int(entry.get("team_slot", 0))
	var is_left: bool = bool(entry.get("is_left_handed", true))
	var p_name: String = entry.get("player_name", "Player")
	var jersey_number: int = int(entry.get("jersey_number", 10))
	var team_obj := Team.new()
	team_obj.team_id = team_id
	team_obj.color_slot = _home_color_slot if team_id == 0 else _away_color_slot
	var team_colors: Dictionary = _home_colors if team_id == 0 else _away_colors
	# Re-apply the recorded build (height / weight / gear) so the skater's mesh,
	# reach, and lean placement match the host's — without it the replay skater
	# sits at the neutral frame and the host's lean-compensated blade positions
	# leave the stick floating off the ice. Missing "build" (a .mreplay recorded
	# before builds were written into the header) → the neutral build.
	var attrs: PlayerAttributes = PlayerAttributes.from_dict(entry.get("build", {}) as Dictionary)
	var spawned: Dictionary = _spawner.spawn_remote_player(
			PlayerRules.faceoff_position(team_id, team_slot),
			is_left, _puck, self, attrs)
	var skater: Skater = spawned.skater
	var controller: RemoteController = spawned.controller
	# Skater._physics_process integrates position from whatever velocity
	# apply_replay_state set last. When the viewer is paused, the replay engine
	# isn't running so velocity isn't refreshed — the skater coasts on its stale
	# velocity until unpause snaps it back. Disable physics processing entirely;
	# apply_replay_state covers all visual updates (position, blade, IK) itself.
	skater.set_physics_process(false)
	_draw_as_posed(skater)
	skater.set_team_id_resolver(func() -> int: return team_id)
	# Latch off the flat-on-ice slot rings, name labels, and
	# slapper indicators — they're designed for the local player's top-down
	# gameplay camera and look wrong (or misleading, in the top-down POV cam)
	# from the director's camera angles.
	skater.set_world_hud_hidden(true)
	skater.set_player_name(p_name)
	# Tape and gear style before the uniform paint — the same ordering contract
	# PlayerRegistry.spawn() follows, because the paint resolves their palette
	# picks (team tape, team laces) and must find the configs already installed.
	var cosmetics: Dictionary = cosmetics_from_entry(entry)
	var tape: StickTapeConfig = cosmetics.tape
	var gear: GearStyleConfig = cosmetics.gear
	var face: int = cosmetics.face
	skater.set_tape_config(tape)
	skater.set_gear_style(gear)
	skater.set_face(face)
	skater.set_uniform(team_colors)
	skater.set_jersey_info(p_name, jersey_number)

	var record := PlayerRecord.new(peer_id, team_slot, false, team_obj)
	record.tape_code = tape.to_code()
	record.gear_style_code = gear.to_code()
	record.title_id = Titles.coerce(str(entry.get("title_id", "")))
	record.face_code = face
	record.skater = skater
	record.controller = controller
	record.player_name = p_name
	record.jersey_number = jersey_number
	record.is_left_handed = is_left
	record.jersey_color = team_colors.jersey
	record.text_color = team_colors.text
	record.text_outline_color = team_colors.text_outline
	_records[record.peer_id] = record

	# "You" in this replay. Also re-points the director after a backward seek,
	# which frees and respawns the whole roster.
	if peer_id == _recording_peer_id:
		_recording_skater = skater
		if _camera_director != null:
			_camera_director.set_preferred_target(skater)


# The look a roster entry describes, as { tape, gear, face } — a StickTapeConfig,
# a GearStyleConfig, and a packed FaceConfig (written as `skin_tone`, the bare
# tone older files hold there being a valid code). Both the header roster and the
# mid-game player_joined event carry the same three packed fields (see
# GameManager.replay_roster_entry), so one decode serves both.
#
# Every field is optional and coerced: a .mreplay recorded before cosmetics were
# written into the header has none of them and decodes to the stock kit, and a
# hand-edited file can't produce an out-of-range pick — from_code / clamp_index
# land it on a legal look, exactly as the join wire does.
# FileReplayDriver poses the actors at render time, so they draw that pose as
# set rather than interpolating it toward their last tick's (Scripts/game/
# CLAUDE.md, "Replays are posed on the render clock").
static func _draw_as_posed(actor: Node3D) -> void:
	actor.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


static func cosmetics_from_entry(entry: Dictionary) -> Dictionary:
	return {
		"tape": StickTapeConfig.from_code(
				_entry_int(entry, "tape_code", StickTapeConfig.DEFAULT_CODE)),
		"gear": GearStyleConfig.from_code(
				_entry_int(entry, "gear_style_code", GearStyleConfig.DEFAULT_CODE)),
		"face": FaceConfig.coerce(
				_entry_int(entry, "skin_tone", FaceConfig.DEFAULT_CODE)),
	}


# JSON decodes every number as float, so accept both — and fall back rather than
# crash when a field is absent (legacy file) or the wrong type (hand-edited).
static func _entry_int(entry: Dictionary, key: String, fallback: int) -> int:
	var raw: Variant = entry.get(key, fallback)
	if raw is int or raw is float:
		return int(raw)
	return fallback


# The crowd (ArenaStands) and scoreboard (Jumbotron) live inside the instanced
# RinkArena scene. In the live game they recolor themselves off
# GameManager.team_colors_ready, which never fires for replay colors offline —
# so push the replay palette to them directly here, reusing the same setup /
# set_team_colors the live signal would call. find_child returns Node, so type
# the results for member access.
func _apply_crowd_colors() -> void:
	_stands = find_child("ArenaStands", true, false) as ArenaStands
	if _stands == null:
		push_warning("ReplayViewer: ArenaStands not found; crowd keeps default colors")
		return
	_stands.setup(
		_home_colors.primary, _home_colors.secondary,
		_away_colors.primary, _away_colors.secondary)
	_stands.reactions().set_fight_focus(_fight_focus)
	_jumbotron = find_child("Jumbotron", true, false) as Jumbotron
	if _jumbotron == null:
		push_warning("ReplayViewer: Jumbotron not found; board stays on attract")
		return
	_jumbotron.set_team_colors(
		_home_colors.primary, _home_colors.secondary,
		_away_colors.primary, _away_colors.secondary)


func _mount_camera() -> void:
	_camera_director = CameraDirector.new()
	add_child(_camera_director)
	_camera_director.setup(
		func() -> Vector3:
			return _puck.global_position if _puck != null else Vector3.ZERO,
		func() -> Array[Skater]:
			var out: Array[Skater] = []
			for record: PlayerRecord in _records.values():
				if record != null and record.skater != null and is_instance_valid(record.skater):
					out.append(record.skater)
			return out)
	# The header roster spawned before this node existed, so hand the recording
	# peer's skater over now (mid-game arrivals set it as they spawn). Chase and
	# POV then open on you, wherever you sit in the roster order. The opening
	# shot stays BROADCAST — a replay wants its establishing wide.
	if _recording_skater != null:
		_camera_director.set_preferred_target(_recording_skater)
	_camera_director.activate_initial()


func _mount_crowd_audio() -> void:
	_crowd = CrowdAudioController.new()
	add_child(_crowd)


func _start_playback(frames: Array) -> void:
	_codec = WorldStateCodec.new()
	# decode_for_replay only walks the packet bytes — it doesn't reach into
	# the codec's other collaborators, so the no-setup() codec is fine here.
	_driver = FileReplayDriver.new()
	add_child(_driver)
	_driver.setup(_codec, _records, _puck, _goalie_controllers, frames)
	_penalty_snaps = ReplayPenaltyTrack.snapshots(_driver.get_events())
	_fights_recorded = ReplayCrowdTrack.records_fights(_driver.get_events())
	_driver.event_emitted.connect(_on_replay_event)
	_driver.roster_rebuild_requested.connect(_on_roster_rebuild)
	# Track the recorded phase for the is_faceoff_prep() stub below — the
	# skater gait's faceoff ready-stance reads it through the game_state
	# interface, so replayed faceoffs crouch at the dot like live ones.
	_driver.game_state_changed.connect(_on_replay_game_state)
	# Cut the tracking cameras on seeks / gap skips / faceoff resets, so the
	# broadcast cam frames the faceoff the moment the reset frame is up
	# instead of panning across the rink from wherever play stopped.
	_driver.playback_discontinuity.connect(
			func() -> void: _camera_director.on_playback_discontinuity())
	_driver.seeked.connect(_on_seeked)
	_driver.paused_changed.connect(_on_paused_changed)
	_driver.play()


func _mount_highlights() -> void:
	var highlights: Array[Highlight] = _driver.find_highlights(_header_roster)
	var names: Dictionary[int, String] = ReplayHighlightTrack.names(
			_header_roster, _driver.get_events(), _goalies)
	var team_colors: Array[Dictionary] = [_home_colors, _away_colors]
	_reel = ReplayHighlightReel.new()
	add_child(_reel)
	_reel.setup(_driver, highlights, names, team_colors)
	_camera_director.aim_broadcast(HighlightShot.new(
			_records, _puck, _reel.playing, _driver.get_virtual_clock))
	_highlight_saver = ReplayHighlightSaver.new()
	add_child(_highlight_saver)
	_highlight_saver.setup(_driver, _codec, _records, _puck, _goalie_controllers,
			team_colors, highlights, names)
	_highlight_saver.posing_changed.connect(_on_saver_posing_changed)
	_highlight_saver.frame_changed.connect(_on_saver_frame)
	_highlight_saver.body_check.connect(func(team: int, force: float) -> void:
		if _stands != null:
			_stands.reactions().check_landed(team, force))
	_highlight_saver.boards_check.connect(GameManager.play_boards_check)


# The world runs for a play's cinematic over a paused playback, and goes back to
# the playback's own state after it.
func _on_saver_posing_changed(posing: bool) -> void:
	_hold_world(_driver.is_paused() and not posing)
	if not posing:
		_on_replay_game_state(_playback_game_state)
	elif _jumbotron != null:
		var credit: Dictionary = _highlight_saver.airing_credit()
		if (credit.highlight as Highlight).type != Highlight.Type.GOAL:
			return
		_jumbotron.show_goal(credit.scorer_name, credit.scoring_team_id)


func _on_saver_frame(gs: Dictionary) -> void:
	_replay_phase = int(gs.get("phase", -1))
	if _jumbotron != null:
		_jumbotron.apply_replay_game_state(gs)


# The drawn world runs on the playback clock: the bodies' cloth and eases and
# the bowl's sway and reactions go at the playback speed, and hold on a pause.
# Polled because the HUD writes the driver's speed directly.
func _process(_delta: float) -> void:
	if _driver == null:
		return
	var rate: float = 0.0 if _driver.is_paused() else _driver.playback_speed
	if _highlight_saver.is_posing():
		rate = 1.0
	RenderClock.rate = rate
	if _stands != null:
		_stands.reactions().set_clock_rate(rate)


func _fight_focus(near: Vector3) -> Vector3:
	var skaters: Array[Skater] = []
	for record: PlayerRecord in _records.values():
		if record.skater != null and is_instance_valid(record.skater):
			skaters.append(record.skater)
	return FightFocus.nearest(skaters, near)


func _on_replay_game_state(gs: Dictionary) -> void:
	_playback_game_state = gs
	_replay_phase = int(gs.get("phase", -1))
	if _stands != null and not _fights_recorded:
		_stands.reactions().watch_fight(_replay_phase == GamePhase.Phase.FIGHT)
	_replay_period = int(gs.get("period", 1))
	_replay_time_remaining = float(gs.get("time_remaining", 0.0))
	_refill_penalties()
	# Drive the arena scoreboard from the recorded game state — score, clock,
	# period, and the phase-selected page (GOAL during celebrations, BREAK
	# between periods, FINAL at game over) all track the playback clock.
	if _jumbotron != null:
		_jumbotron.apply_replay_game_state(gs)


# A jump in time: nothing sounding or drifting from the old clock belongs to
# the new one. The scoreboard's goal page is the one thing a crossed goal
# leaves behind, so it is refilled from the last goal before the clock.
func _on_seeked() -> void:
	SoundManager.stop_playback()
	if _crowd != null:
		_crowd.stop_reactions()
	_reseed_crowd()
	_refill_penalties()
	ReplayEffectClock.clear(_effect_emitters())
	var boards: BoardCheckVFX = find_child("BoardCheckVFX", true, false) as BoardCheckVFX
	if boards != null:
		boards.stop_rattle()
	# A rebuild's respawned emitters start at full rate.
	_hold_effects(_driver.is_paused())
	if _jumbotron != null:
		var goal: Dictionary = last_goal_before(_driver.get_events(), _driver.get_virtual_clock())
		if not goal.is_empty():
			_jumbotron.show_goal(str(goal.get("scorer", "")),
					clampi(int(goal.get("scoring_team_id", 0)), 0, 1))


# The bowl as the new clock has it: whatever it was doing dropped, then the
# reactions still playing out at the clock played up to it, in the order and at
# the spacing the recording has them.
func _reseed_crowd() -> void:
	if _stands == null:
		return
	var bowl: ArenaCrowdReactions = _stands.reactions()
	bowl.reset()
	var clock: float = _driver.get_virtual_clock()
	var span: float = ArenaCrowdReactions.EXCITE_SPAN_S
	var events: Array[Dictionary] = _driver.get_events()
	if ReplayCrowdTrack.fighting_before(events, clock - span):
		bowl.watch_fight(true)
		bowl.advance(span)
	var cues: Array[Dictionary] = ReplayCrowdTrack.recent(events, clock, span)
	for i: int in cues.size():
		var cue: Dictionary = cues[i].data as Dictionary
		_crowd_reacts(cue)
		# In playback the boards' own signal raises this (play_boards_check).
		bowl.boards_hit(ReplayCrowdTrack.board_contact(cue), float(cue.get("speed", 0.0)))
		var until: float = cues[i + 1].host_ts if i + 1 < cues.size() else clock
		bowl.advance(until - float(cues[i].host_ts))
	if not _fights_recorded and _replay_phase == GamePhase.Phase.FIGHT \
			and not bowl.is_watching_fight():
		bowl.watch_fight(true)
		bowl.advance(span)


# The stands' reaction to a recorded event, as the live game's signals raise it.
func _crowd_reacts(event: Dictionary) -> void:
	if _stands == null:
		return
	var bowl: ArenaCrowdReactions = _stands.reactions()
	match event.get("kind", ""):
		"goal":
			bowl.goal(clampi(int(event.get("scoring_team_id", 0)), 0, 1))
		ReplayCrowdTrack.PERIOD_END:
			bowl.horn(false, 0)
		ReplayCrowdTrack.GAME_OVER:
			var last: Dictionary = last_goal_before(_driver.get_events(), _driver.get_virtual_clock())
			bowl.horn(true, int(last.get("score0", 0)) - int(last.get("score1", 0)))
		ReplayCrowdTrack.FIGHT_START:
			bowl.watch_fight(true)
		ReplayCrowdTrack.FIGHT_END:
			bowl.watch_fight(false)
		"body_check":
			var checker: PlayerRecord = _records.get(int(event.get("checker_peer_id", -1)))
			bowl.check_landed(checker.team.team_id if checker != null and checker.team != null else -1,
					float(event.get("speed", 0.0)))


# The newest goal event at or before `clock`, or {} when there is none.
static func last_goal_before(events: Array[Dictionary], clock: float) -> Dictionary:
	var found: Dictionary = {}
	for event: Dictionary in events:
		if event.host_ts > clock:
			break
		var data: Dictionary = event.data
		if data.get("kind", "") == "goal":
			found = data
	return found


func _refill_penalties() -> void:
	ReplayPenaltyTrack.fill(_penalty_ledger, _penalty_snaps, _driver.get_virtual_clock(),
			_replay_period, _replay_time_remaining)


func _on_paused_changed(paused: bool) -> void:
	_hold_world(paused)


func _hold_world(paused: bool) -> void:
	SoundManager.set_playback_paused(paused)
	if _crowd != null:
		_crowd.set_reactions_paused(paused)
	_hold_effects(paused)


# A paused frame is one instant: the particles hang where they are and the
# puck's spin (stepped from its own tick, off its drawn position) stops with it.
func _hold_effects(paused: bool) -> void:
	ReplayEffectClock.set_held(_effect_emitters(), paused)
	if _puck != null:
		_puck.set_physics_process(not paused)


# Collected on each use rather than kept: the roster respawns on a seek and
# the arena rebuilds its own emitters, and a pause or a seek is rare enough to
# pay for the walk.
func _effect_emitters() -> Array[Node]:
	return ReplayEffectClock.collect(self)


# Dispatch on event kind so the viewer stays in sync with mid-game roster
# changes (player_joined / player_left); everything else is an audio / VFX
# event replayed onto the actors.
func _on_replay_event(event: Dictionary) -> void:
	if _apply_roster_event(event):
		return
	# A call assessed at a whistle changes the ledger with the game clock
	# stopped, so the game state alone would not refill it.
	if event.get("kind", "") == ReplayPenaltyTrack.KIND:
		_refill_penalties()
		return
	# Audio + body-check VFX events. Goal events flow through too — the
	# replayer ignores kinds it has no handler for.
	ReplayEventReplayer.dispatch(event, _records)
	_crowd_reacts(event)
	# The boards' thud and rattle, the snow off them and the fans behind them.
	var contact: Vector3 = ReplayEventReplayer.board_contact(event, _records)
	if contact != BoardCheckRules.NONE:
		GameManager.play_boards_check(contact, float(event.get("speed", 0.0)))
	# The live GameManager.goal_scored that sounds the crowd in a match doesn't
	# fire offline, so the recorded goal event does.
	if event.get("kind", "") == "goal":
		if _crowd != null:
			_crowd.goal(clampi(int(event.get("scoring_team_id", 0)), 0, 1))
		# Fill the jumbotron's GOAL page (scorer name + team flash); the
		# page itself is selected by the recorded phase.
		if _jumbotron != null:
			_jumbotron.show_goal(str(event.get("scorer", "")),
					clampi(int(event.get("scoring_team_id", 0)), 0, 1))


# True when `event` was a join or a leave, which is then applied.
func _apply_roster_event(event: Dictionary) -> bool:
	var kind: String = event.get("kind", "")
	if kind == "player_joined":
		_spawn_skater_from_roster(event)
		return true
	if kind == "player_left":
		_despawn_skater(int(event.get("peer_id", -1)))
		return true
	return false


func _despawn_skater(peer_id: int) -> void:
	if not _records.has(peer_id):
		return
	var record: PlayerRecord = _records[peer_id]
	if record.skater != null:
		record.skater.queue_free()
	if record.controller != null:
		record.controller.queue_free()
	_records.erase(peer_id)
	if peer_id == _recording_peer_id:
		_recording_skater = null


# A seek across a join or a leave: tear down every skater, respawn the header
# roster, then apply the joins and leaves up to the new clock. Only those: the
# other events are sounds and bursts of moments the seek jumped over.
func _on_roster_rebuild(events_through_t: Array) -> void:
	# Snapshot keys before iterating — _despawn_skater erases from _records.
	var current_peers: Array = _records.keys()
	for peer_id: Variant in current_peers:
		_despawn_skater(int(peer_id))
	for entry: Variant in _header_roster:
		_spawn_skater_from_roster(entry as Dictionary)
	for event: Variant in events_through_t:
		_apply_roster_event(event as Dictionary)


func _mount_hud(header: Dictionary) -> void:
	_hud = ReplayViewerHUD.new()
	add_child(_hud)
	_num_periods = _scoreboard_num_periods(header)
	_hud.setup(_driver, _camera_director, [_home_color_slot, _away_color_slot] as Array[int],
		_num_periods, Callable(self, "_scoreboard_players"),
		Callable(self, "_scoreboard_period_scores"), _highlight_saver, _reel)
	_hud.show_penalties(_penalty_ledger, _team_size, _peer_name,
			ReplayPenaltyTrack.spans(_penalty_snaps, _team_size,
					_driver.get_start_ts() + _driver.get_duration()))


func _peer_name(peer_id: int) -> String:
	var record: PlayerRecord = _records.get(peer_id)
	return record.display_name() if record != null else ""


# ── Tab-scoreboard data providers ────────────────────────────────────────────
# The replay reuses the live Scoreboard, which reads players + period scores.
# Replay world-state frames carry no per-player stats block (stats ship on a
# separate reliable channel that isn't recorded), so the only stats we can
# reconstruct are GOALS and ASSISTS — recorded goal events carry the scorer /
# assist display names. SOG / hits / blocks are not in the file and show 0.
# Goal events identify players by display name only (no peer id), so we match
# names against records; the synthesized scoreboard names ("P1"/"P2"/"P3" for
# nameless players) are deterministic, so they still match the recorded names.

# Returns peer_id → PlayerRecord, the exact shape GameManager.get_players()
# yields, after refreshing each record's goal / assist counts from the events.
func _scoreboard_players() -> Dictionary:
	_refresh_event_stats()
	return _records


# [team0_periods[], team1_periods[]] — same shape as GameManager.get_period_scores().
# Reconstructed from goal events with host_ts <= the current virtual clock so
# the board tracks live as the user scrubs.
func _scoreboard_period_scores() -> Array:
	var num_periods: int = maxi(1, _num_periods)
	var scores: Array = [[], []]
	for team: int in 2:
		for _p: int in num_periods:
			(scores[team] as Array).append(0)
	if _driver == null:
		return scores
	var clock: float = _driver.get_virtual_clock()
	for event: Dictionary in _driver.get_events():
		if event.host_ts > clock:
			continue
		var data: Dictionary = event.get("data", {}) as Dictionary
		if data.get("kind", "") != "goal":
			continue
		var team_id: int = clampi(int(data.get("scoring_team_id", 0)), 0, 1)
		var period_idx: int = clampi(int(data.get("period", 1)) - 1, 0, num_periods - 1)
		(scores[team_id] as Array)[period_idx] += 1
	return scores


# Recount goals + assists from the event stream up to the current clock and
# write them onto each record's PlayerStats. Idempotent — fully recomputed each
# call so scrubbing backward decrements correctly. Goal events carry only
# display names (no peer id), so credit by matching record.display_name().
func _refresh_event_stats() -> void:
	var by_name: Dictionary = {}  # display_name → PlayerStats
	for record: PlayerRecord in _records.values():
		if record == null or record.stats == null:
			continue
		record.stats.goals = 0
		record.stats.assists = 0
		by_name[record.display_name()] = record.stats
	if _driver == null:
		return
	var clock: float = _driver.get_virtual_clock()
	for event: Dictionary in _driver.get_events():
		if event.host_ts > clock:
			continue
		var data: Dictionary = event.get("data", {}) as Dictionary
		if data.get("kind", "") != "goal":
			continue
		var scorer: String = str(data.get("scorer", ""))
		if by_name.has(scorer):
			(by_name[scorer] as PlayerStats).goals += 1
		for key: String in ["assist1", "assist2"]:
			var assister: String = str(data.get(key, ""))
			if not assister.is_empty() and by_name.has(assister):
				(by_name[assister] as PlayerStats).assists += 1


# Header may carry a num_periods field; default to the rules constant. Accepts
# int OR float (JSON decodes numbers as float).
func _scoreboard_num_periods(header: Dictionary) -> int:
	var raw: Variant = header.get("num_periods", GameRules.NUM_PERIODS)
	if raw is int or raw is float:
		return maxi(1, int(raw))
	return GameRules.NUM_PERIODS


# ── Stub interface for RemoteController.setup(skater, puck, game_state) ─────
# Controllers early-return on NetworkManager.is_replay_mode(), so these are
# only consulted on the rare paths that don't gate (e.g. ghost flag updates).
# Reporting host=false / movement_locked=true keeps them inert.

func is_host() -> bool:
	return false


func is_movement_locked() -> bool:
	return true


# Recorded phase, updated from the driver's game_state_changed as frames
# apply (seeks included — a paused scrub re-applies the frame). The gait's
# faceoff ready-stance polls this through the game_state interface, exactly
# as it polls GameManager in live play.
func is_faceoff_prep() -> bool:
	return _replay_phase == GamePhase.Phase.FACEOFF_PREP


# Replay never wants stick wiggle — the recorded skater poses own the blade.
func allows_blade_aim_during_lock() -> bool:
	return false


func is_input_blocked() -> bool:
	return true


# ── Public accessors for the upcoming HUD ────────────────────────────────────