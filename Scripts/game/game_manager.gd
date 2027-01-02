extends Node

const SoundManagerScript := preload("res://Scripts/game/sound_manager.gd")

# Orchestrator. Owns the GameStateMachine and wires together six focused
# collaborators, each in its own file:
#
#   PlayerRegistry       — players dict, spawn/despawn, resolvers
#   WorldStateCodec      — RPC-wire serialization for world state + stats
#   ShotOnGoalTracker    — pending-shot state machine + assist crediting
#   HitTracker           — cross-team hit validation + stat crediting
#   PhaseCoordinator     — phase-entry side effects, goal pipeline, replay cinematic
#   SlotSwapCoordinator  — mid-game slot swap request/confirm
#
# The public signals below are re-exposed from collaborators so HUD / Camera /
# Scoreboard / Controllers continue to receive the same events.

# ── Signals ───────────────────────────────────────────────────────────────────
signal goal_scored(scoring_team: Team, scorer_name: String, assist1_name: String, assist2_name: String)
signal score_changed(score_0: int, score_1: int)
signal phase_changed(new_phase: GamePhase.Phase)
# Reliable-channel "faceoff prep begins now" beat: on the host it fires from
# PhaseCoordinator._enter_faceoff_prep; on the client it fires after the
# notify_faceoff_positions RPC lands. HUD listens for the countdown banner so
# it can't race the unreliable phase broadcast and start before the skater
# teleport.
signal faceoff_prep_announced
signal period_synced(new_period: int)
signal clock_updated(time_remaining: float)
signal game_over()
signal game_reset()
signal roster_announced(player_name: String, detail_key: StringName, team_colors: Dictionary)
signal stats_updated
signal shots_on_goal_changed(sog_0: int, sog_1: int)
signal team_colors_ready(home_primary: Color, home_secondary: Color, away_primary: Color, away_secondary: Color)
signal local_player_hit(magnitude: float)
# Local player DELIVERED a check (fires immediately off the predicted
# body_checked_player signal on the deliverer's machine — no host round-trip), so
# the camera can punch on the hit you land, not just the ones you take.
signal local_player_landed_hit(magnitude: float)
# Local player was involved in a hard hit (delivered OR taken), carrying the
# horizontal heading to lurch the camera and a 0..1 intensity. Separate from the
# magnitude-only signals above because the two hit scales differ (impact_force vs
# delivered impulse), so intensity is normalized at each emit site; the camera
# just consumes 0..1. Drives the directional impact kick.
signal local_player_impact(direction: Vector3, intensity: float)
# Host-authoritative body-check impact, live only, after its sound fires, with
# the hitter's team: what the crowd takes sides on. `force` is the same VFX-scale
# impact force.
signal body_check_by_team(hitter_team_id: int, force: float)
# A live puck met a goalie or the iron at `speed` (m/s), on every peer, once a
# contact. Not emitted for a replayed one.
signal goalie_stopped_puck(position: Vector3, speed: float)
signal post_struck(position: Vector3, speed: float)
# Fired (before faceoff_prep_announced) on the opening faceoff of a match —
# game start and rematch, never mid-game stoppages. The opening prep window is
# host-extended by `duration`, so listeners (camera sweep, HUD matchup card,
# crowd buzz) have that long before the normal faceoff countdown begins.
signal pregame_intro_started(duration: float)
# Fired (before faceoff_prep_announced) on a post-goal / stoppage faceoff, whose
# prep is held until the last skater arrives. `delay` is the seconds the HUD
# holds before the "2 → 1 → DROP" countdown (PhaseCoordinator.last_prep_preroll).
# The bench intros ride their own signals instead.
signal faceoff_skate_in_started(delay: float)
# Fired on every peer when END_OF_PERIOD begins — the between-period break.
# Skaters skate off to their bench doors over the window (PhaseCoordinator.
# on_period_break_entered) while the camera rises to the wide intro framing.
# `duration` is the break length (INTERMISSION_DURATION).
signal period_break_started(duration: float)
# Fired (before faceoff_prep_announced) on a period-start faceoff — the prep
# right after a period break. Same treatment as the pregame intro (bench
# skate-on, camera sweep, host-extended prep) with a "2ND PERIOD" card instead
# of the matchup card. `period` is the period being started (> num_periods → OT).
signal period_intro_started(period: int, duration: float)
signal replay_started
signal replay_stopped
# The goal replay's wipe covers the screen, before it reads which camera to hand
# back to: whatever cut in for the goal lets go here.
signal goal_replay_taking_over
signal goal_replay_frame_changed(game_state: Dictionary, carrier_team: int)
# The same frame feed from every other airing of a stored goal — the
# intermission and post-game reels and a goal re-aired for its GIF — and the
# end of each. Separate from the goal cinematic's pair because the crowd's
# sound does not follow these (the reels play silent); the board and the
# stands do.
signal highlight_frame_changed(game_state: Dictionary, carrier_team: int)
signal highlight_stopped
# A body check re-fired by a goal replay (the cinematic, or a stored goal
# re-aired for its GIF): body_check_by_team's counterpart for the stands.
signal replay_body_check(hitter_team_id: int, force: float)
# A hard check that drove its victim into the boards, or a skater crashing into
# them on his own, live or replayed, at the point on the glass he met
# (BoardCheckRules): the boards' thud and rattle, the snow off them and the fans
# behind them react to it.
signal boards_checked(contact: Vector3, force: float)
# Highlight GIF export (HighlightClipExporter). state is a HighlightClipExporter.State —
# the HUD reads it to swap its prompt between "save", "saving", and gone.
# finished carries the written path, or "" when the export failed.
signal goal_clip_state_changed(state: HighlightClipExporter.State)
signal goal_clip_available_changed(available: bool)
signal goal_clip_export_finished(path: String, ok: bool)
# Whether the post-game screen can start a save changed (can_save_highlight_gif):
# an export began or ended, or a stored play finished airing.
signal highlight_gif_saving_changed
# Between-period intermission presentation. started raises the band (score +
# countdown) on every peer INTERMISSION_SETTLE into the break, for `window_s`
# (IntermissionReelRules.window_s), with the ended period's highlights looping
# behind it when it has a reel. clip_started fires as each clip begins, with its
# HighlightStore entry, for the band's caption. ended fires when a reel is torn
# down (a reel-less break's band is dismissed by the next faceoff prep instead).
signal intermission_started(period: int, window_s: float)
signal intermission_clip_started(clip: Dictionary)
signal intermission_ended
# Fired alongside intermission_started when this peer has no clips to
# reel — the band will stand alone over the live rink for `window_seconds`.
# The rink's ice crew (IceResurfacer, wired in HockeyRink) fills the
# empty window. Local-only: a mid-game joiner with fewer clips than the host
# may run the crew while others watch a reel, which is fine — it's cosmetic.
signal intermission_idle_started(window_seconds: float)
# Live tally of unanimous skip-replay votes (emitted on every accepted vote and
# at replay start with current=0). Shared by the goal cinematic and the
# intermission reel — only one can be active at a time. HUD listens to keep
# the "[SPACE] TO SKIP (X/Y)" prompt current.
signal skip_replay_vote_updated(current: int, total: int)
# Emitted on the local peer when its spectator status changes — a lobby
# spectator slot landing, or a mid-game promote / demote. HUD / camera / input
# subsystems listen so they can flip spectator chrome on/off without polling.
signal local_spectator_state_changed(is_spectator: bool)
# Emitted on every peer the moment an out-of-play puck is confirmed (after the
# grace window). HUD listens to flash the "PUCK OUT OF PLAY" toast; the
# FACEOFF_PREP phase change drives the countdown banner separately.
signal puck_out_of_play()
# The authoritative board hit on every peer — the host's own, a client's from the
# host — never a client's predicted one, so a mark is left only where every peer
# agrees the puck struck.
# `speed` is the puck's as it met the boards, `impact` how much of it was square
# into them.
signal puck_marked_boards(position: Vector3, speed: float, impact: float)
# Emitted on every peer when an NHL-rule stoppage fires. Same role as
# puck_out_of_play but lets HUD differentiate the toast text. Hosts emit
# inside _consume_pending_faceoff; clients emit from the RPC handler.
signal icing_called()
signal goalie_freeze_called()
signal puck_frozen_called()
signal offside_called()
# Fights (FightTracker), emitted on every peer with the players' peer ids: a
# challenge made and lapsed, and a fight called (the whistle, or a second pair
# inside the stoppage). Hosts emit from the tracker's signals, clients from the
# RPC handlers.
signal fight_challenged(challenger_peer_id: int, target_peer_id: int)
signal fight_challenge_lapsed(challenger_peer_id: int)
signal fight_called(a_peer_id: int, b_peer_id: int)
# The referee's arm is up: `peer_id` was called for `foul` (PenaltyRules.Foul)
# and the whistle goes when his team has the puck.
signal penalty_called(peer_id: int, foul: int)
# The whistle for a penalty: the delayed call coming due, or (`shot_missed`) a
# penalty shot ending without a goal.
signal penalty_whistled(shot_missed: bool)
# Who is called or boxed changed; read get_penalty_ledger().
signal penalties_changed()
# Every peer: a skater of `team_id` came out of the penalty box.
signal skater_left_box(team_id: int)
# A punch landed on `victim_peer_id` (FightPunchJudge), on every peer:
# `intensity` 0..1 how hard (FightPunchRules.intensity).
signal punch_landed(victim_peer_id: int, intensity: float)
# Emitted on every peer when an NHL icing race opens (icing_team_id) or ends
# (-1, waved_off saying how). Hosts emit from _announce_icing_race; clients
# from the RPC handler.
signal icing_race_changed(icing_team_id: int, waved_off: bool)
# The local player earned a Game Puck (a ladder tier when `target` > 0;
# TrophyService). HUD toasts it.
signal game_puck_earned(puck_id: String, target: int)
signal match_pause_changed(paused: bool)
# Still paused: play resumes when this count runs out.
signal match_resume_countdown(seconds: float)

# ── Domain state ──────────────────────────────────────────────────────────────
# The goal close-up (ScorerCamera) has the screen: on-ice chrome drawn for the
# play camera stands down, as it does for a replay.
var is_close_up_on_air: bool = false
var _state_machine: GameStateMachine = null
var _last_emitted_clock_secs: int = -1
# True once any faceoff prep has been announced this match. The first prep
# after world setup / a reset is the OPENING faceoff — the only one that gets
# the pre-game intro. Tracked here (not in the domain SM) because clients
# never tick the SM but still need to fire their local intro cosmetics.
var _seen_first_prep: bool = false
var _last_ghost_state: Dictionary = {}  # peer_id -> bool, host only
# NHL delayed offside: peers who must get back to the blue line
# (GameStateMachine.must_tag_up). Filled by the host's diff in
# _apply_ghost_state, and on clients by notify_offside_state. Read by the HUD
# banner, the teammate markers and the bots.
var _tag_up_peers: Dictionary[int, bool] = {}
# Host: whose deliberate release the loose puck is still on, or -1
# (WorldSnapshot.loose_puck_released_by). Set by a release from carry or a
# one-timer; cleared by a pickup, a loose touch, a goalie touch or a stoppage.
var _loose_puck_released_by: int = -1
var _game_situation := AIGameSituation.new()
# Reused peer_id -> position scratch for the per-tick ghost-state and icing
# checks (host only). The domain calls read it synchronously and never retain
# it; each call site clears + refills before use.
var _positions_scratch: Dictionary = {}
# Its velocity twin, for the icing race.
var _velocities_scratch: Dictionary = {}
# The icing race last announced to every peer (host only) — see _announce_icing_race.
var _announced_icing_team: int = -1
var _announced_icing_races: int = 0
# Who released the puck that opened the current icing race — credited the icing
# at the whistle (host only).
var _icing_releaser: int = -1
var _icing_races_seen: int = 0
# The ghost-state result half of the same pair — _apply_ghost_state consumes the
# map in the same call it is filled and never retains it.
var _ghosts_scratch: Dictionary = {}
# The AI path's per-tick WorldSnapshot (host only). Refilled in place each tick
# instead of allocating a fresh snapshot + its five Dictionaries; safe because
# AICoordinator._stabilize_snapshot copies out of it rather than aliasing it.
var _ai_snapshot := WorldSnapshot.new()
# Per-team roster Arrays the AI enrichment publishes onto the snapshot, plus the
# two election-eligibility lists it builds per team. Pooled and refilled each
# tick (~6 Arrays/tick otherwise); see _enrich_snapshot_for_ai.
var _teammate_ids_pool: Dictionary = {}   # team_id -> Array[int]
var _human_ids_scratch: Array = []
var _camped_ids_scratch: Array = []
# The main thread's own corners for the rebound field's read of a shot on net
# (AILoosePuckChase.rebound_point); AIFieldGrid's are the AI worker's.
var _rebound_spots := PackedInt32Array([0, 0, 0, 0])
var _rebound_weights := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _input_blocked: bool = false
var _puck_oob_timer: float = 0.0
var _puck_net_stuck_timer: float = 0.0
# Swept goal detection (host): the puck path the goals test each tick.
var _goal_tracker := GoalCrossingTracker.new()

# True while the local goal cinematic OR intermission reel is playing. Gates
# the skip_replay action so we don't fire stray vote RPCs outside a skippable
# window.
var _in_replay_locally: bool = false
# Goal credit + period stamped onto the next captured goal clip (see
# _stash_goal_clip_meta / _on_goal_replay_started_capture).
var _pending_clip_meta: Dictionary = {}
# Holds an existing-players sync that arrived before _spawn_world ran. The
# host sends sync_existing_players just before assign_player_slot; if the
# RPCs land after the scene has changed but before on_slot_assigned has
# created _state_machine, the sync would otherwise be dropped and the host
# (only delivered through this path) would never spawn on the client.
var _pending_existing_players: Array = []
# Same defense for spawn_remote_skater RPCs: at game start the host's spawn
# burst (bots + peers assigned after us in the lobby fan-out) can land while
# _state_machine is still null (scene loading). Each entry is the full
# argument list of spawn_remote_skater; flushed in on_slot_assigned. Without
# this the skaters were silently dropped and never appeared on this client —
# there is no later re-sync.
var _pending_remote_spawns: Array[Array] = []
# Changes to a player that landed in the same window, by peer id. The queued
# spawns carry him as he was before them.
var _pending_looks: Dictionary[int, PlayerLook] = {}
# Wall-clock timestamp of the previous host physics tick. Used to record the
# inter-tick gap into NetworkTelemetry so F3 can surface host stalls.
var _last_phys_tick_us: int = 0

# ── Infrastructure ────────────────────────────────────────────────────────────
var _spawner: ActorSpawner = null
var teams: Array[Team] = []
var puck: Puck = null
# One TeamBrain per team, host-only. Allocated in _spawn_world. Bots read
# their role from here via SkaterAgent. Indexed by team_id (0=home, 1=away).
# AI consumes WorldSnapshots via get_state_at() rather than a separate
# perception buffer — the lag-comp ring already captures the same data.
var team_brains: Array[TeamBrain] = []
# Shared "current frame" world snapshot, refreshed once per host physics
# frame after StateBufferManager.capture. AIControllers and TeamBrains
# read from here instead of each fetching their own — saves redundant
# interpolation work and per-tick allocations.
var current_snapshot: WorldSnapshot = null
# Global per-skater acceleration read for the bots. Each skater's smoothed
# accel is identical for every bot, so it is computed once per host frame here
# and shared onto current_snapshot.accel_by_peer instead of all 6 bots
# recomputing the same velocity diff every tick (see AIAccelerationTracker).
var _accel_tracker: AIAccelerationTracker = AIAccelerationTracker.new()
# Drives all bot dispatch off the AI worker thread (AI threading). See AICoordinator.
var _ai_coordinator := AICoordinator.new()
# Bot difficulty knobs for this match, resolved from PlayerPrefs at match start
# (on_host_started). Drives the carrier reaction delay applied to current_
# snapshot below, and is read by PlayerRegistry.spawn_bot to wire each agent's
# execution knobs. Defaults to Hard so any path that spawns bots before
# resolution behaves close to the old perfect bot.
var bot_skill_profile: BotSkillProfile = BotSkillProfile.hard()
# Goalie difficulty for this match. Host-spawned AI (the host runs both nets),
# so like bot difficulty it's a host-local PlayerPrefs preference re-read each
# match. Defaults to Hard so any pre-resolution spawn matches today's goalie.
var goalie_skill_profile: GoalieSkillProfile = GoalieSkillProfile.hard()
# The TEAM's lagged possession belief, written onto the AI snapshot each frame
# (see _apply_bot_carrier_reaction_delay). Drives team SHAPE only — individual
# puck reactivity runs on the agent's own clock against the REAL carrier
# (SkaterAgentStateMachine._loose_elapsed_s), so a slow possession belief can no
# longer stall bots off a live puck. Rules + rationale on CarrierBelief.
var _carrier_belief := CarrierBelief.new()
# Private puck-state copy for the AI snapshot. The interpolated snapshot's
# puck_state is frequently the live ring-buffer object (see
# _apply_bot_carrier_reaction_delay), so the debounced carrier is written into
# this reused scratch instead — never the buffer. Filled once per tick and
# consumed synchronously by brains + agents within the same tick.
var _ai_puck_scratch: PuckNetworkState = PuckNetworkState.new()
var goals: Array[HockeyGoal] = []
var goalies: Array[Goalie] = []
var goalie_controllers: Array[GoalieController] = []
# Single stationary goalie spawned on demand for the Shooting tutorial's goalie
# drills (see spawn_tutorial_goalie). Kept out of the `goalies` arrays so the
# rest of the rink wiring (team brains, goalie data cache) ignores it.
var _tutorial_goalie: Goalie = null
var _tutorial_goalie_controller: GoalieController = null
# Single REACTIVE goalie for the penalty-shot drill — same single-net setup as
# the tutorial goalie, but ticking AI (is_server, process enabled) so it plays
# the breakaway. Also kept out of the `goalies` arrays.
var _penalty_goalie: Goalie = null
var _penalty_goalie_controller: GoalieController = null
var puck_controller: PuckController = null

# Every goalie's save boxes, in GoalieContactDetector's packed layout, for the
# stick's collision with him (GoalieGearCollision), and the same less his
# stick for the skater's body, which skates over a stick on the ice; refreshed
# once a physics tick, the gather's scratch kept so a tick allocates nothing.
var _cached_goalie_boxes := PackedFloat32Array()
var _cached_goalie_body_boxes := PackedFloat32Array()
var _box_goalies: Array = []
var _box_parts: Array = []
var _box_part_goalies: Array = []
var _box_velocities := PackedVector3Array()

# Tutorial mode gates offsides detection on this flag. Defaults to false so
# every step except STEP_OFFSIDES has it off; TutorialManager flips it true
# only when entering the offsides step. See _apply_ghost_state.
var _tutorial_offsides_active: bool = false

# ── Subsystems ────────────────────────────────────────────────────────────────
var _registry: PlayerRegistry = null
var _pings: SmartPingCoordinator = null
var _defensive_guide: DefensiveGuide = null
var _codec: WorldStateCodec = null
var _shot_tracker: ShotOnGoalTracker = null
# The xG stat's own scratch on the shot field: it reads at a release, on the main
# thread, while the AI worker reads through the default one.
var _xg_query := AIShotOdds.Query.new()
var _hit_tracker: HitTracker = null
var _highlight_spotter: HighlightSpotter = null
var _stick_ties: StickTieTracker = null
var _fights: FightTracker = null
var _penalties: PenaltyTracker = null
var _special_teams := SpecialTeamsTally.new()
# Host: the faceoff being set up has already been reset once for a seat swap.
# Every placement clears it, the reset's own included.
var _faceoff_reset_for_a_swap: bool = false
# The local player's view from the penalty box; built the first time he sits.
var _box_camera: PenaltyBoxCamera = null
# The local player's view of a penalty shot he is not taking.
var _shot_camera: SpectatorCamera = null
var _shot_watchers_scratch: Array[int] = []
# The newest ledger the host sent this client. Kept because one can arrive
# before the world it describes is up (a mid-match join); cleared on scene exit.
var _latest_penalty_wire: Array = []
# Host: every bot's grudge (FightGrudges), kept across stoppages, cleared for
# each new match and rematch.
var _grudges := FightGrudges.new()
var _punches: FightPunchJudge = null
# A punch's smack is the check's thud played short and bright: a fist on a face
# is a smaller, sharper sound than a body on a body, and lighter than a check.
const _PUNCH_VOL_MIN_DB: float = -16.0
const _PUNCH_VOL_MAX_DB: float = -4.0
const _PUNCH_PITCH_LIGHT: float = 1.5
const _PUNCH_PITCH_HEAVY: float = 1.2
# A punch's knockback lead, as a share of a check's of the same intensity.
const _PUNCH_KNOCKBACK_SHARE: float = 0.5
var _fighters_scratch: Array[Skater] = []
var _stick_tie_draw := StickTieDraw.new()
var _frozen_puck := FrozenPuckRules.State.new()
var _turnover_tracker: TurnoverTracker = null
# Host-only: who won the current possession back, for the goal feats.
var _feat_tracker: FeatTracker = null
var _possession_tracker: PossessionTracker = null
var _advanced_stats_tracker: AdvancedStatsTracker = null
# A CLIENT's copy of the game's shot log, pushed by the host at game-over
# (analytics B1). The host reads its own live buffer off _advanced_stats_tracker
# instead — get_shot_events() picks the right one. Cleared per match.
var _client_shot_events: Array[ShotEvent] = []
var _pickup_claim: PickupClaimResolver = null
var _poke_claim: PokeClaimResolver = null
var _stick_lift_claim: StickLiftClaimResolver = null
var _stick_tie_claim: StickTieClaimResolver = null
var _hit_claim: HitClaimResolver = null
var _phase_coord: PhaseCoordinator = null
var _match_pause: MatchPause = null
# Host: when the resume count runs out. Client: the host's pause as it stood
# when it arrived ahead of this client's world ([state, deadline]), applied
# once the world is up. Both in Time.get_ticks_msec().
var _resume_deadline_ms: int = 0
var _paused_at_ms: int = 0
var _hitch_sampler: HostHitchSampler = null
var _pending_remote_pause: Array = []
var _swap_coord: SlotSwapCoordinator = null
var _roster_announcer: RosterAnnouncer = null
var _match_listing: MatchListing = null
# Host, in a match others can join. Null anywhere else.
var _drop_ins: DropInSeats = null
var _telemetry: NetworkTelemetry = null
# Last phase pushed to telemetry.current_phase — dirty-checks the per-frame push so
# the GamePhase.Phase.keys() name lookup only runs on an actual transition.
var _last_telemetry_phase_id: int = -1
var _debug_overlay: NetworkDebugOverlay = null
var _shape_overlay: ShapeDebugOverlay = null
var _stick_overlay: StickDebugOverlay = null
# Shape-occupancy debug tally (F6 overlay). Host-only — it samples the
# team brains, which only exist where the bots are simulated. Public so the
# overlay can read it without a setter chain.
var shape_tally := AIPossessionShapeTally.new()
# Live breakout-outcome tally (F6 overlay) — the in-game counterpart of the
# breakout harness, so its staged verdicts can be checked against real play.
var breakout_episodes := AIBreakoutEpisodeTracker.new()
# Both tallies sample at the host tick, so they stay OFF until asked for:
# the overlay only exists in a debug build, and the first F6 press latches this.
# It never un-latches — closing the panel would otherwise punch a hole in the
# denominator and quietly corrupt every share it reports.
var shape_tally_armed: bool = false
var _state_buffer_manager: StateBufferManager = null
# Parks client claims until the buffer covers the instant they name — claims run
# on the input stream's timeline, not on packet arrival. See DeferredClaimQueue.
var _deferred_claims := DeferredClaimQueue.new()
# Per-team last-elected loose-puck chaser, fed back into
# AILoosePuckChase.elect each frame for incumbent hysteresis.
var _prev_chase_by_team: Dictionary[int, int] = {}
var _recorder: ReplayRecorder = null
var _goal_replay_driver: GoalReplayDriver = null
# Every goal's trimmed clip, kept for the whole match so the post-game screen
# can loop all of them (the recorder ring only holds the last few seconds).
var _highlights: HighlightStore = null
var _highlight_capture := HighlightCapture.new()
# Saves the goal cinematic / post-game reel as a GIF on request. Persistent
# (it owns a capture viewport and may be mid-encode across a teardown) while
# the drivers it listens to are rebuilt per match — hence re-setup per spawn.
var _highlight_clip_exporter: HighlightClipExporter = null
var _post_game_replay_driver: PostGameReplayDriver = null
# One-shot timer that starts the post-game highlight loop after the final-horn
# beat plays on the ice, roughly when the HUD reveals the final-score card.
var _post_game_replay_timer: SceneTreeTimer = null
# Intermission reel: the same playlist engine configured once-through +
# shared replay mode (see PostGameReplayDriver class doc). Host-started
# INTERMISSION_SETTLE after the period horn; clients start theirs off the
# mirrored replay-mode edge.
var _intermission_replay_driver: PostGameReplayDriver = null
var _intermission_timer: SceneTreeTimer = null
# Host-only: ends the intermission's window (stops the looping reel,
# which advances the period). Cleared alongside _intermission_timer.
var _intermission_end_timer: SceneTreeTimer = null
# This peer's clips of the break under way, and when its window is up on the
# host's clock (host only; 0 outside one).
var _intermission_clips: Array[Dictionary] = []
var _intermission_until: float = 0.0
# Client: a break announced before this peer saw the period end, as
# [window_s, types, times]; dropped by any phase but the break's.
var _early_intermission: Array = []
# Host-only: the referee's beat between a goalie securing the puck and the
# whistle (_on_goalie_covered_puck); one at a time.
var _cover_whistle: SceneTreeTimer = null
var _career_reporter: CareerStatsReporter = null
var _net_session_reporter: NetworkSessionReporter = null
# Double-post guard for the network-quality row: the game-over path reports
# "completed" and the scene-exit path reports abnormal ends ("quit",
# "host_lost", …) — whichever fires first wins. Re-armed at world spawn and on
# rematch reset (each game posts its own row).
var _net_session_reported: bool = false
var _trophies: TrophyService = null
# The party this session is, or was before its lobby (built in _ready).
var party: PartySession = null
# The tournament or season this session is playing, if any, and their saves. The
# lobby and the menus read it; its games are otherwise ordinary matches.
var tournament: TournamentCoordinator = TournamentCoordinator.new(
		func() -> Variant: return PlayerPrefs.tournament_save,
		func(save: Dictionary) -> void:
			PlayerPrefs.tournament_save = save
			PlayerPrefs.save(),
		func() -> Variant: return PlayerPrefs.season_save,
		func(save: Dictionary) -> void:
			PlayerPrefs.season_save = save
			PlayerPrefs.save())
var _stat_recorder: SteamStatRecorder = null
# Streams broadcast frames and events to user://replays/<game_id>.mreplay on a
# worker thread. Lives on every peer (host + client + spectator) for any session
# with a non-empty _game_id and PlayerPrefs.replay_recording_enabled. Opens
# once the registry has stabilized (post-_push_lobby_assignments_to_clients
# on host, post-sync_existing_players on clients) and closes on scene exit.
# Owns the writer, the frame throttle and the recording policy; this file keeps
# only the header/footer content, which is built from the roster and the state
# machine it owns.
var _replay_file := ReplayFileRecorder.new()

# ── Spectator state ───────────────────────────────────────────────────────────
# Host-side: peer_ids of connected spectators. Used to gate `_registry.spawn`
# and the `send_spawn_remote_skater` broadcast on join.  Locally cleared on
# scene exit. Spectators are NOT in `_registry`, so any path that iterates
# `_registry.all()` already excludes them naturally.
var _spectator_peers: Dictionary[int, bool] = {}
# ── Reconnect / slot reservation (host-side) ──────────────────────────────────
# steam_id -> { team_id, team_slot, stats: PlayerStats, attributes, token: int }.
# Populated when a player drops mid-match (on_player_disconnected); consumed when
# a peer with the same Steam ID rejoins (on_player_connected → restore). The
# domain GameStateMachine.reserved_slots mirrors the (team_id, team_slot) so the
# slot isn't reassigned and the team plays short-handed in the meantime. Each
# reservation carries a monotonic `token`; the expiry SceneTreeTimer captures it
# so a re-drop (which mints a fresh token) isn't expired by a stale timer.
# Cleared wholesale on scene exit. Keyed by Steam ID because a reconnecting peer
# gets a brand-new peer_id from the transport.
var _reserved_slots: Dictionary[int, Dictionary] = {}
var _reservation_token: int = 0
const RECONNECT_RESERVATION_S: float = 60.0
const RESUME_COUNTDOWN_S: float = 3.0
# Client-side: true when the local peer was assigned a spectator slot. Drives
# the SpectatorCamera mount and HUD chrome hiding. Also gates the local-skater
# spawn path in on_slot_assigned.
var _is_local_spectator: bool = false
var _camera_director: CameraDirector = null

# ── Game identity ─────────────────────────────────────────────────────────────
# Minted by the host in LobbyManager._on_start_pressed and broadcast via
# game_start, so EVERY lobby match carries one — including offline Play vs
# Bots, whose games therefore write local replays. Used as the .mreplay
# filename and stored on career_stats rows so a single game can be
# reconstructed across players. **Empty in free play / tutorial / drill
# sessions** (no lobby, nothing minted) — those don't write replays or career
# stats. Downstream consumers must treat empty as "skip recording".
var _game_id: String = ""
# True once this match has (ever) had two or more human players — the bar for
# uploading ranked backend rows (career stats, network-session telemetry).
# With the lobby's visibility toggle, an online-visible session can still be a
# solo-vs-bots game, so is_offline_mode alone no longer implies "unranked".
# Latched, not sampled: a human joining mid-match (spectator taking over a
# bot) makes the game ranked from then on, but players leaving before the
# horn don't un-rank it. Reset at world spawn and recomputed on rematch.
var _ranked_match: bool = false
# Peak human headcount seen this match (see _refresh_ranked_match). Stored on the
# career row so a future filter can pick its own bar instead of inheriting the
# latch's arbitrary 2.
var _peak_humans: int = 0
# True once this game's end-of-game stat sweep has run (_finalize_game_stats).
# One sweep per game on every peer: a client can be driven into it by either the
# host's final stats or the fallback timer, and both may happen. Cleared with the
# rest of the per-match state on world spawn and rematch.
var _career_reported: bool = false
# How long a client waits at the horn for the host's final stats before uploading
# what it already holds. Generous enough to cover a reliable retransmit on a poor
# link, short enough that the row still lands while the podium is up.
const _FINAL_STATS_WAIT_S: float = 3.0

# Sound wiring is split between persistent (NetworkManager autoload, GameManager
# self-signals — wire once for the lifetime of the process) and per-game (puck /
# puck_controller / _phase_coord — recreated each match in _spawn_world). The
# guard prevents duplicate connections to the persistent set on rematch.
var _persistent_sound_signals_wired: bool = false

# Echo-suppression for the broadcast puck-contact cues (post / goalie / boards /
# net frame). Every client predicts the loose puck through the shared analytic
# solver, and PuckController's predicted_*_contact signals fire the cue LOCALLY
# the instant the predicted flight makes contact (the live cue); the host's
# broadcast of the same contact lands ~RTT later — the same event twice. We
# stamp the local play time here and skip an incoming broadcast that lands
# within the echo window. Keyed on a real local play (not on a mode check), so
# a peer that did NOT predict the contact (fallback interpolation, deep loss,
# spectate edge cases) still hears the broadcast — no silence hole. See
# _cue_is_echo. On the host these stamps are set by the authoritative contact
# handlers but never read (the host receives no cue broadcasts).
var _local_post_cue_at: float = -1000.0
var _local_goalie_cue_at: float = -1000.0
var _local_boards_cue_at: float = -1000.0
var _local_net_cue_at: float = -1000.0
# Past the round trip, how late the host's broadcast of the local player's touch may land
# and still be the one this client cued: the lead's margin plus a jittered packet.
const _OWN_TOUCH_ECHO_SLACK_S: float = 0.15
var _local_touch_cue_at: float = -1000.0
var _local_strip_cue_at: float = -1000.0
var _local_block_cue_at: float = -1000.0
var _local_lift_cue_at: float = -1000.0
var _local_pickup_cue_at: float = -1000.0
# Another player's shot, cued off its announcement: when, and whose.
var _announced_shot_cue_at: float = -1000.0
var _announced_shot_cue_by: int = -1
# The local player's own check, cued off its predicted contact: when, and on whom.
var _local_check_cue_at: float = -1000.0
var _local_check_victim: int = -1

# Coalesces contact-path stat syncs to one flush per broadcast interval
# (see StatsSyncGate); flushed in _capture_and_broadcast_post_physics.
var _stats_sync_gate := StatsSyncGate.new()
# Client: whether this match's first stats have landed. They are a joiner's only
# word of the goals scored before he came.
var _has_box_score: bool = false

# ── Replay audio-event queue ──────────────────────────────────────────────────
# _record_replay_audio_event is reached from physics-tick paths (shot releases,
# the drained contact signals, credited body checks), so the tick side only
# stamps the raw fields into these preallocated parallel arrays; the Dictionary
# build, JSON encode for the .mreplay writer, and the client mirror RPC all run
# in the _process drain (_drain_replay_event_queue). Record-time gates
# (host / replay-mode / celebration / the recorder's own phase policy) are
# evaluated at QUEUE time so a phase flip before the drain can't change what
# gets recorded.
# Overflow: drop-newest with a warning — capacity covers any real per-frame
# event burst several times over.
const _REPLAY_EVENT_QUEUE_CAP: int = 32
const _EMPTY_EXTRA: Dictionary = {}
var _replay_evt_kinds: Array[String] = []
var _replay_evt_pos := PackedVector3Array()
var _replay_evt_speed := PackedFloat64Array()
var _replay_evt_ts := PackedFloat64Array()
var _replay_evt_to_file := PackedByteArray()
var _replay_evt_extra: Array[Dictionary] = []
var _replay_evt_count: int = 0
# Whether the last phase the replay file's phase events saw was a fight.
var _replay_event_fighting: bool = false


func _ready() -> void:
	randomize()
	print("[native] hot-path kernels: %s" % NativeKernels.summary())
	NativeCarryRolloutFactory.install()
	NativeShotOddsFactory.install()
	NativeCarrySpaceFactory.install()
	# The game boots into free play.
	AIShotOdds.prepare(PlayerPrefs.freeplay_goalie_difficulty)
	AIReboundField.prepare()
	# Make Manrope the engine-wide fallback font so every Control that
	# doesn't set its own font picks it up automatically — saves us from
	# touching every popup, dialog, and HUD label by hand. Explicit font
	# overrides (DISPLAY_FONT on the scorebug, player card, etc.) still
	# win since they're per-control theme overrides on top of the fallback.
	ThemeDB.fallback_font = MenuStyle.UI_FONT
	_career_reporter = CareerStatsReporter.new()
	_net_session_reporter = NetworkSessionReporter.new()
	_stat_recorder = SteamStatRecorder.new()
	_trophies = TrophyService.new(_stat_recorder.totals)
	_trophies.puck_earned.connect(game_puck_earned.emit)
	NetworkManager.session_reset.connect(tournament.end_session)
	party = PartySession.new(_build_lobby_roster_array, _leave_scene_for_party)
	_match_pause = MatchPause.new(get_tree())
	_match_pause.changed.connect(_on_match_pause_changed)
	_match_pause.resuming.connect(_on_match_resuming)
	NetworkManager.match_pause_received.connect(_on_remote_match_pause)
	NetworkManager.session_reset.connect(_match_pause.resume)
	tournament.changed.connect(_broadcast_tournament)
	tournament.cup_won.connect(_on_cup_won)
	# End-of-tick capture + broadcast (physics priority 2, after all actor
	# integration). The callback body carries all the session gates, so the hook
	# is safe to run from boot.
	var net_hook := PostPhysicsNetHook.new()
	net_hook.callback = _capture_and_broadcast_post_physics
	add_child(net_hook)
	_hitch_sampler = HostHitchSampler.new()
	add_child(_hitch_sampler)
	_replay_evt_kinds.resize(_REPLAY_EVENT_QUEUE_CAP)
	_replay_evt_pos.resize(_REPLAY_EVENT_QUEUE_CAP)
	_replay_evt_speed.resize(_REPLAY_EVENT_QUEUE_CAP)
	_replay_evt_ts.resize(_REPLAY_EVENT_QUEUE_CAP)
	_replay_evt_to_file.resize(_REPLAY_EVENT_QUEUE_CAP)
	_replay_evt_extra.resize(_REPLAY_EVENT_QUEUE_CAP)
	for i: int in _REPLAY_EVENT_QUEUE_CAP:
		_replay_evt_extra[i] = _EMPTY_EXTRA
	game_over.connect(_on_game_over)
	_wire_network_signals()


func _wire_network_signals() -> void:
	NetworkManager.set_world_state_provider(get_world_state)
	NetworkManager.set_keeper_wire_provider(_append_keeper_wire)
	NetworkManager.host_ready.connect(on_host_started)
	NetworkManager.feat_received.connect(_on_feat_received)
	NetworkManager.client_connected.connect(on_connected_to_server)
	NetworkManager.disconnected_from_server.connect(on_scene_exit)
	# Ahead of on_player_connected and the lobby's own handler, so a joiner
	# holds the bracket before the roster that makes it load a scene.
	NetworkManager.peer_joined.connect(_send_tournament_to)
	NetworkManager.tournament_synced.connect(_on_tournament_synced)
	NetworkManager.peer_joined.connect(on_player_connected)
	# After the roster, on the same ordered channel.
	NetworkManager.peer_joined.connect(_send_stats_to_joiner)
	NetworkManager.peer_joined.connect(_send_pause_to_joiner)
	NetworkManager.peer_joined.connect(_send_intermission_to_joiner)
	NetworkManager.peer_disconnected.connect(on_player_disconnected)
	NetworkManager.world_state_received.connect(_on_world_state_received)
	NetworkManager.keeper_wire_received.connect(_on_keeper_wire_received)
	NetworkManager.slot_assigned.connect(on_slot_assigned)
	NetworkManager.remote_skater_spawn_requested.connect(spawn_remote_skater)
	NetworkManager.existing_players_synced.connect(sync_existing_players)
	NetworkManager.local_puck_pickup_confirmed.connect(on_local_player_picked_up_puck)
	NetworkManager.local_puck_stolen.connect(on_local_player_puck_stolen)
	NetworkManager.remote_carrier_changed.connect(_on_remote_carrier_changed)
	NetworkManager.carrier_puck_dropped.connect(on_carrier_puck_dropped)
	NetworkManager.goal_received.connect(_on_goal_received)
	NetworkManager.puck_out_of_play_received.connect(_on_puck_out_of_play_received)
	NetworkManager.icing_called_received.connect(_on_icing_called_received)
	NetworkManager.icing_race_received.connect(icing_race_changed.emit)
	NetworkManager.goalie_freeze_called_received.connect(_on_goalie_freeze_called_received)
	NetworkManager.puck_frozen_called_received.connect(puck_frozen_called.emit)
	NetworkManager.offside_called_received.connect(_on_offside_called_received)
	NetworkManager.fight_challenge_received.connect(_on_fight_challenge_received)
	NetworkManager.fight_challenge_lapsed_received.connect(fight_challenge_lapsed.emit)
	NetworkManager.fight_called_received.connect(_on_fight_called_received)
	NetworkManager.punch_landed_received.connect(_play_punch)
	NetworkManager.faceoff_positions_received.connect(_on_faceoff_positions_received)
	NetworkManager.penalty_called_received.connect(_on_penalty_called_received)
	NetworkManager.penalty_whistled_received.connect(_on_penalty_whistled_received)
	NetworkManager.penalty_ledger_received.connect(_on_penalty_ledger_received)
	NetworkManager.game_reset_received.connect(on_game_reset)
	NetworkManager.stats_received.connect(_on_stats_received)
	NetworkManager.final_stats_received.connect(_on_final_stats_received)
	NetworkManager.shot_events_received.connect(_on_shot_events_received)
	NetworkManager.slot_swap_requested.connect(_on_slot_swap_requested)
	NetworkManager.slot_swap_confirmed.connect(_on_slot_swap_confirmed)
	NetworkManager.return_to_lobby_received.connect(_on_return_to_lobby)
	NetworkManager.local_identity_changed.connect(_on_local_identity_changed)
	NetworkManager.local_attributes_changed.connect(_on_local_attributes_changed)
	NetworkManager.local_tape_changed.connect(_on_local_tape_changed)
	NetworkManager.local_face_changed.connect(_on_local_face_changed)
	NetworkManager.local_gear_style_changed.connect(_on_local_gear_style_changed)
	NetworkManager.local_title_changed.connect(_on_local_title_changed)
	NetworkManager.local_poses_changed.connect(_on_local_poses_changed)
	NetworkManager.player_look_changed.connect(_on_player_look_changed)
	NetworkManager.local_preferred_color_changed.connect(_wear_club_colors)
	NetworkManager.team_colors_changed.connect(_on_team_colors_changed)
	NetworkManager.pickup_claim_received.connect(_on_pickup_claim_received)
	NetworkManager.pickup_claim_rejected_received.connect(_on_pickup_claim_rejected)
	NetworkManager.poke_claim_received.connect(_on_poke_claim_received)
	NetworkManager.stick_lift_claim_received.connect(_on_stick_lift_claim_received)
	NetworkManager.stick_tie_claim_received.connect(_on_stick_tie_claim_received)
	NetworkManager.ghost_state_received.connect(_on_ghost_state_received)
	NetworkManager.offside_state_received.connect(_on_offside_state_received)
	NetworkManager.hit_claim_received.connect(_on_hit_claim_received)
	NetworkManager.input_batch_received.connect(_on_input_batch_received)
	NetworkManager.spectator_demoted_received.connect(_on_spectator_demoted_received)
	NetworkManager.skip_replay_request_received.connect(_on_remote_skip_replay_request)
	NetworkManager.rematch_vote_requested.connect(_on_rematch_vote_requested)
	NetworkManager.skip_replay_vote_updated.connect(_on_remote_skip_replay_vote)
	NetworkManager.replay_event_received.connect(_on_replay_event_received)
	NetworkManager.replay_mode_changed.connect(_on_remote_replay_mode_changed)
	NetworkManager.intermission_received.connect(_on_remote_intermission)
	replay_started.connect(_on_local_replay_started)
	replay_stopped.connect(_on_local_replay_stopped)


# ── Process ───────────────────────────────────────────────────────────────────
func _process(delta: float) -> void:
	if _telemetry != null:
		_telemetry.tick(delta)
		_observe_telemetry()
	# Replay audio events queued on the physics tick build/encode/mirror here.
	# Before the state-machine tick below: a phase entry can start a cinematic
	# that extracts the recorder's events, which must include this frame's.
	_drain_replay_event_queue()
	_highlight_capture.tick(_live_phase())
	# Cosmetic, both roles: skaters "step off the ice" at their bench door
	# during the period-break skate-off (see _update_period_break_hiding).
	_update_period_break_hiding()
	# Cosmetic, every peer: tied sticks drawn meeting, and the clack.
	if _registry != null:
		_stick_tie_draw.update(_registry.skaters(), _registry.team_id_by_skater)
	if not NetworkManager.is_host or _state_machine == null:
		return
	if NetworkManager.is_replay_mode():
		return
	if _state_machine.tick(delta):
		_phase_coord.handle_phase_entered()
	_phase_coord.update_faceoff_drop()
	if _state_machine.current_phase == GamePhase.Phase.PLAYING:
		var secs: int = int(_state_machine.time_remaining)
		if secs != _last_emitted_clock_secs:
			_last_emitted_clock_secs = secs
			clock_updated.emit(_state_machine.time_remaining)


func _physics_process(delta: float) -> void:
	# Host-frame health telemetry: wall-clock gap between consecutive physics
	# ticks. The MEAN gap → effective tick rate (F3 "Sim rate"): ≈ target means
	# real-time, well below means the host is overloaded and the sim is dilating.
	# The MAX gap → worst stall (F3 "Worst stall"): CPU steal, a heavy sim frame,
	# GC pause, OS hitch. The raw gap is quantized to render frames, so we report
	# mean+max, not percentiles. Host only — clients don't run the sim loop.
	if NetworkManager.is_host:
		var now_us: int = Time.get_ticks_usec()
		if _last_phys_tick_us != 0:
			NetworkTelemetry.record_host_physics_tick_us(now_us - _last_phys_tick_us)
		_last_phys_tick_us = now_us
	if _state_machine != null and _registry != null:
		var local: PlayerRecord = _registry.get_local()
		var playing: bool = _state_machine.current_phase == GamePhase.Phase.PLAYING
		if local != null and playing and local.skater != null \
				and not (local.skater.in_box or local.skater.sidelined
						or local.skater.takes_penalty_shot):
			local.stats.toi_seconds += delta
		if _penalties != null:
			if playing and not NetworkManager.is_host:
				_penalties.ledger.tick_mirror(delta)
			# A replay draws each skater in or out of the box as the clip has him.
			if not NetworkManager.is_replay_mode():
				_penalties.update_visibility(
						_state_machine.current_phase == GamePhase.Phase.FACEOFF_PREP)
	# His gear once a tick, for every skater's stick and body: on host AND
	# clients, before the host gate below, since both clamp everywhere.
	_refresh_goalie_boxes()
	if _stick_tie_claim != null:
		_stick_tie_claim.maybe_send_claim()
	if not NetworkManager.is_host or puck == null or _state_machine == null:
		return
	# Goal replay temporarily owns actor positions on the host. Skip the live
	# simulation tick so authoritative state buffer captures, ghost checks, etc.
	# don't fight (or pollute the recorder with) replay positions.
	if NetworkManager.is_replay_mode():
		return
	# Build the shared "current frame" snapshot once per tick. AI controllers
	# and team brains both read from current_snapshot rather than each calling
	# get_state_delayed independently — at 6 bots + 2 brains that's 8 redundant
	# interpolation passes per frame, each allocating ~10 RefCounted state
	# objects. Reads the ring captured at the END of the previous tick.
	# Section timings for the F3 "Host AI cost" panel. Four get_ticks_usec reads
	# per tick, gated on the host — see HostCostProbe for why the AI is timed in
	# place rather than freeze-swept like the cosmetics.
	var t_section: int = Time.get_ticks_usec()
	if _state_buffer_manager != null:
		# Fresh ground-truth snapshot — bots track every position/velocity in
		# real time (so a receiver aims at the puck's ACTUAL spot, not a stale
		# one). The ONLY thing softened at lower difficulties is the discrete
		# carrier signal, debounced below after enrichment so the delayed
		# carrier reaches both the team brains and the agents.
		current_snapshot = get_state_delayed(0.0, _ai_snapshot)
		if current_snapshot != null:
			_drop_boxed_from_ai_snapshot(current_snapshot)
			_enrich_snapshot_for_ai(current_snapshot)
			# Shared dead-reckoning: advance the global accel estimate once and
			# hand it to every bot by reference (was recomputed per bot per tick).
			_accel_tracker.update(current_snapshot.skater_states, delta)
			current_snapshot.accel_by_peer = _accel_tracker.accel_by_peer
			current_snapshot.heading_omega_by_peer = _accel_tracker.heading_omega_by_peer
			_apply_bot_carrier_reaction_delay(current_snapshot, delta)
	HostCostProbe.record(HostCostProbe.Section.SNAPSHOT, Time.get_ticks_usec() - t_section)
	# Centralized AI dispatch. The coordinator's worker runs team strategy first,
	# then every bot against the SAME enriched snapshot the brains saw — unified
	# perception (see docs/ai-threading-plan.md). Nothing here touches a live
	# TeamBrain: the brain tick is on the worker, so the host's own brain writes
	# go through the coordinator's queue and its brain reads come from the
	# coordinator's published mirrors.
	if current_snapshot != null:
		if not team_brains.is_empty():
			# Shape-occupancy sample (debug instrument, F6). Sampled against the
			# PUBLISHED state so it measures the shape actually being run, and
			# only during live play — shares should describe hockey, not the
			# stoppages between it. Armed by the first F6 press (see
			# shape_tally_armed); a shipped build never reaches it at all.
			if shape_tally_armed and _state_machine != null \
					and _state_machine.current_phase == GamePhase.Phase.PLAYING:
				var tally_puck: PuckNetworkState = current_snapshot.puck_state
				var carrier_team: int = -1
				if tally_puck != null and tally_puck.carrier_peer_id != -1 \
						and _registry != null:
					carrier_team = _registry.team_id_by_peer.get(
							tally_puck.carrier_peer_id, -1)
				for brain: TeamBrain in team_brains:
					# Mirrored, not read live — the worker owns the brain tick.
					shape_tally.accumulate(brain.team_id,
							_ai_coordinator.brain_state(brain.team_id), delta,
							_ai_coordinator.brain_coverage_downgraded(brain.team_id))
					if tally_puck != null:
						breakout_episodes.tick(brain.team_id,
								GameRules.GOAL_LINE_Z if brain.team_id == 0
										else -GameRules.GOAL_LINE_Z,
								tally_puck.position, carrier_team, delta)
		if _registry != null:
			t_section = Time.get_ticks_usec()
			_ai_coordinator.dispatch(
					_registry.ai_controllers(), team_brains, current_snapshot, delta)
			HostCostProbe.record(HostCostProbe.Section.DISPATCH,
					Time.get_ticks_usec() - t_section)
			_defensive_guide.tick_host()
	if _ai_coordinator.harvested_this_tick():
		HostCostProbe.record(HostCostProbe.Section.WORKER, _ai_coordinator.last_worker_us)
		HostCostProbe.record(HostCostProbe.Section.BRAINS, _ai_coordinator.last_brain_us)
	t_section = Time.get_ticks_usec()
	_update_host_puck_tracking()
	_check_goal_crossing()
	_check_puck_out_of_bounds(delta)
	_check_puck_stuck_on_net(delta)
	_check_frozen_puck(delta)
	_apply_ghost_state(delta)
	_shot_tracker.tick(delta)
	_hit_tracker.tick(delta)
	_highlight_spotter.tick()
	_stick_ties.tick(not _state_machine.is_movement_locked())
	_fights.tick(delta, _fights_allowed(), _state_machine.current_phase)
	if _state_machine.current_phase == GamePhase.Phase.PLAYING:
		_penalties.tick(delta, _state_machine.team_size)
	if _penalties.is_shot_on() and PhaseRules.is_puck_live_phase(_state_machine.current_phase):
		_penalties.tick_shot(delta)
	_fighters_scratch.clear()
	for s: Skater in _registry.skaters():
		if s.fight_role == FightRules.Role.FIGHTING:
			_fighters_scratch.append(s)
	_punches.tick(_fighters_scratch, delta)
	_possession_tracker.tick(delta)
	# Release before _pickup_claim.tick so a claim coming due this frame can still
	# arm the contest window on the frame it lands.
	_deferred_claims.drain(_state_buffer_manager.newest_host_timestamp())
	_pickup_claim.tick(delta)
	HostCostProbe.record(HostCostProbe.Section.GM_TAIL, Time.get_ticks_usec() - t_section)


# End-of-tick host capture + broadcast, invoked by PostPhysicsNetHook at physics
# priority 2 — after SkaterController (−1), the bodies (0) and the puck's
# analytic step (+1) — so the ring slot holds this tick's fully-integrated,
# phase-coherent state. Don't move it back to a pre-actor phase; rationale in
# Scripts/networking/CLAUDE.md. Gates: host only, live session, not during goal
# replay (the recorder must not see replay positions).
func _capture_and_broadcast_post_physics() -> void:
	# Drain the puck's deferred contact-event queue FIRST, before this hook's
	# session gates and before the ring capture + broadcast below. INVARIANT:
	# clients must observe the identical event-vs-state ordering the old
	# synchronous emits produced, so the drain MUST precede the capture — every
	# contact's listener effects (the goalie's catch/butterfly state machine
	# transition, contact-cue RPCs, stat marks) land before the snapshot that
	# reflects the contact is captured and shipped. In particular the glove
	# catch (puck_caught_by_goalie → CATCHING transition) must be in this
	# tick's snapshot so remotes never render an uncaught frame. Deliberately
	# ahead of the host/_state_machine gates: tutorial and drill sessions
	# (which listen to these signals) drain here too.
	if puck != null:
		puck.drain_contact_events()
	if not NetworkManager.is_host or puck == null or _state_machine == null:
		return
	if NetworkManager.is_replay_mode():
		return
	# Contact-path stat syncs coalesce through the gate and flush here, with
	# (and just before) the state broadcast — at most one full-roster encode
	# per broadcast interval instead of one per contact. After the contact
	# drain above so a contact's stat lands in the same flush. Phase-transition
	# syncs still run immediately from their own call sites.
	if _stats_sync_gate.should_flush(NetworkManager.is_broadcast_due()):
		_sync_stats_to_clients()
	var t0: int = Time.get_ticks_usec()
	if _state_buffer_manager != null and puck_controller != null:
		_state_buffer_manager.capture(_registry, puck_controller, goalie_controllers)
		NetworkManager.try_broadcast()
	HostCostProbe.record(HostCostProbe.Section.NET_CAPTURE, Time.get_ticks_usec() - t0)
	# Closes the probe's window. GameManager is an autoload and ticks BEFORE the
	# scene's bodies, so closing it there would push every body's section into the
	# next window; this hook is the tick's documented last step.
	HostCostProbe.end_tick()


func _check_puck_out_of_bounds(delta: float) -> void:
	if _state_machine.current_phase != GamePhase.Phase.PLAYING:
		_puck_oob_timer = 0.0
		return
	# Scripted drills (tutorial, penalty shot) deliberately stash the puck far
	# outside the rink (e.g. at (100, 100) between attempts) and reposition it —
	# letting the OOB check fire a faceoff under a drill would derail the script.
	# The drill manager owns puck placement; nothing else can move it OOB anyway.
	if NetworkManager.is_drill_mode():
		_puck_oob_timer = 0.0
		return
	if puck.carrier != null:
		_puck_oob_timer = 0.0
		return
	var pos := puck.global_position
	var pos2d := Vector2(pos.x, pos.z)
	var clamped := GameRules.clamp_to_rink_inner(pos2d)
	var xz_outside: float = pos2d.distance_to(clamped)
	# The puck's collision face IS the inner boundary (kickplate lip), so a loose
	# puck's own radius keeps its center ≥6 cm inside it. Any center sustained
	# past the boundary — at any height — means the puck escaped into or through
	# the wall; the grace absorbs transient penetration spikes. See the tolerance
	# doc in GameRules for why there's no separate height branch anymore.
	if xz_outside > GameRules.PUCK_OOB_XZ_TOLERANCE:
		_puck_oob_timer += delta
		if _puck_oob_timer >= GameRules.PUCK_OOB_GRACE_DURATION:
			_puck_oob_timer = 0.0
			# Escape diagnostics. The analytic drive clamps the puck's center to
			# the rink's rounded rectangle on every sub-step, so a loose puck
			# cannot walk out — reaching here means something PLACED it outside
			# (and by less than Puck.CONTAINMENT_TELEPORT_SKIP, or the drive
			# would have left it parked). Rare event, so the log string build is
			# fine; playtest logs pinpoint where/how it got out.
			print("[puck-oob] whistle: pos=%.2v vel=%.1v height=%.2f xz_outside=%.3f" % [
					pos, puck.linear_velocity, pos.y - puck.ice_height, xz_outside])
			# Use the boundary projection — how far past the boards the puck
			# travelled shouldn't sway dot selection.
			var dot: Vector2 = GameRules.nearest_faceoff_dot(clamped)
			puck_out_of_play.emit()
			NetworkManager.notify_puck_out_of_play_to_all()
			_whistle_and_faceoff(dot)
	else:
		_puck_oob_timer = 0.0


# Host-only: catch a puck that settled motionless on the net frame. It never
# touches the ice, so the on-ice/airborne logic would leave it stuck forever. If
# it's only on the low back/skirt frame (a few cm up) it's realistically
# playable, so drop it to the ice; if it's perched up on the crossbar/crown it's
# genuinely unplayable, so whistle it dead like an out-of-play puck.
func _check_puck_stuck_on_net(delta: float) -> void:
	if _state_machine.current_phase != GamePhase.Phase.PLAYING:
		_puck_net_stuck_timer = 0.0
		return
	if NetworkManager.is_drill_mode() or puck.carrier != null:
		_puck_net_stuck_timer = 0.0
		return
	var pos: Vector3 = puck.global_position
	var settled: bool = puck.linear_velocity.length() < GameRules.NET_STUCK_MAX_SPEED
	if not (puck.is_airborne() and settled and GameRules.is_over_net_footprint(Vector2(pos.x, pos.z))):
		_puck_net_stuck_timer = 0.0
		return
	_puck_net_stuck_timer += delta
	if _puck_net_stuck_timer < GameRules.NET_STUCK_GRACE_DURATION:
		return
	_puck_net_stuck_timer = 0.0
	if pos.y - puck.ice_height <= GameRules.NET_STUCK_PLAYABLE_HEIGHT:
		# Low on the frame — realistically reachable. Drop it to the ice so play
		# continues instead of stopping for something a stick could poke free.
		puck.settle_to_ice()
		return
	# Perched up on the crossbar/crown — unplayable. Whistle dead and face off.
	var dot: Vector2 = GameRules.nearest_faceoff_dot(Vector2(pos.x, pos.z))
	puck_out_of_play.emit()
	NetworkManager.notify_puck_out_of_play_to_all()
	_whistle_and_faceoff(dot)


# Plays the whistle, transitions the state machine to FACEOFF_PREP at the
# given dot, and runs phase-entry side effects (puck reset, player teleport,
# RPC broadcast). Shared by the OOB path and the NHL stoppage paths; the
# caller is responsible for emitting its own pre-whistle signal + RPC so
# clients can play their own whistle/toast.
func _whistle_and_faceoff(dot: Vector2) -> void:
	SoundManager.play_crowd(SoundManager.Sound.FACEOFF_WHISTLE)
	# Flush the stat trackers BEFORE the phase-entry side effects run — the
	# puck drop they trigger must not arm hit grace off a dead-ball release.
	_on_stoppage_flush_stat_trackers(GamePhase.Phase.FACEOFF_PREP)
	_state_machine.begin_faceoff_prep(dot)
	# A whistle can find the puck on a stick (an offside carry-in, a delayed
	# penalty's touch), and the prep's puck reset sends only CARRIER_CHANGED(-1),
	# which leaves the carrier's own client pinned. After the phase change, so
	# the release arms no hit grace.
	_drop_puck_if_carried()
	_phase_coord.handle_phase_entered()


# Host-only: a goalie secured (smothered or caught) the puck. Where a cover
# whistles (GameRules.whistles_a_cover: NHL and ARCADE), the referee blows the
# play dead GameRules.COVER_WHISTLE_DELAY_S later and it faces off in the
# covering goalie's defensive zone (same dot geometry as icing — offender's-zone
# dot picked by puck X); in OFF the goalie's own hold-and-release plays it out.
# The timer runs on physics time, so a pause holds it, and ends after the tick
# that secured it, whose remainder must not run against a half-reset world.
func _on_goalie_covered_puck(covering_team_id: int) -> void:
	if not NetworkManager.is_host:
		return
	if _state_machine == null or not GameRules.whistles_a_cover(_state_machine.rule_set):
		return
	if _penalties != null and _penalties.is_shot_on():
		_penalties.note_shot_saved()  # the shot's own whistle, on the next tick
		return
	if _cover_whistle != null:
		return
	_cover_whistle = get_tree().create_timer(GameRules.COVER_WHISTLE_DELAY_S, false, true)
	_cover_whistle.timeout.connect(func() -> void:
		_cover_whistle = null
		_whistle_goalie_freeze(covering_team_id))


func _whistle_goalie_freeze(covering_team_id: int) -> void:
	# Re-check phase — a goal / period horn in the same frame wins.
	if _state_machine == null or _state_machine.current_phase != GamePhase.Phase.PLAYING:
		return
	goalie_freeze_called.emit()
	NetworkManager.notify_goalie_freeze_called_to_all()
	_whistle_and_faceoff(GameRules.icing_faceoff_dot(covering_team_id, puck.global_position.x))


# Host-only: a puck trapped on the boards under a skater held there
# (FrozenPuckRules), loose at his feet or still on his stick. NHL whistles it and
# faces off at the nearest dot; elsewhere the puck squirts free along the wall.
func _check_frozen_puck(delta: float) -> void:
	if _state_machine.current_phase != GamePhase.Phase.PLAYING:
		_frozen_puck.clear()
		return
	var puck_pos: Vector3 = puck.global_position
	var held: Skater = _held_on_the_puck(puck_pos)
	var trapped: bool = held != null and (puck.carrier == null or puck.carrier == held) \
			and FrozenPuckRules.near_boards(puck_pos)
	if trapped:
		var moving: Vector3 = held.velocity if puck.carrier == held else puck.linear_velocity
		trapped = moving.length() < FrozenPuckRules.SPEED_MAX_M_S
	if not FrozenPuckRules.step(_frozen_puck, puck_pos, trapped, delta):
		return
	if _state_machine.rule_set == GameRules.RuleSet.NHL:
		puck_frozen_called.emit()
		NetworkManager.notify_puck_frozen_called_to_all()
		_whistle_and_faceoff(GameRules.nearest_faceoff_dot(Vector2(puck_pos.x, puck_pos.z)))
		return
	if puck.carrier != null:
		puck.drop()
	puck.linear_velocity = FrozenPuckRules.squirt_velocity(puck_pos, held.global_position)


# The skater within reach of the puck whom an opponent holds on the boards, or
# null.
func _held_on_the_puck(puck_pos: Vector3) -> Skater:
	var skaters: Array[Skater] = _registry.skaters()
	for s: Skater in skaters:
		if s.is_ghost or s.is_knocked_down:
			continue
		var reach: float = FrozenPuckRules.REACH_M + s.collision_radius()
		if Vector2(s.global_position.x - puck_pos.x, s.global_position.z - puck_pos.z).length() \
				> reach:
			continue
		var team: int = _registry.team_id_by_skater.get(s, -1)
		for o: Skater in skaters:
			if o == s or o.is_ghost or _registry.team_id_by_skater.get(o, -1) == team:
				continue
			if FrozenPuckRules.held_on_boards(s.global_position, s.collision_radius(),
					o.global_position, o.collision_radius(), o.hit_committed):
				return s
	return null


# Host: whether this match fights at all (FightRules.allowed).
func _fights_allowed() -> bool:
	var practice: bool = NetworkManager.is_free_play_mode or NetworkManager.is_drill_mode()
	return FightRules.allowed(_state_machine.rule_set, _state_machine.fighting_enabled, practice)


func _on_fight_challenge_made(challenger: Skater, target: Skater) -> void:
	var c: int = _registry.resolve_peer_id(challenger)
	var t: int = _registry.resolve_peer_id(target)
	_announce_fight_challenge(c, t)
	NetworkManager.notify_fight_challenge_to_all(c, t)


# Every peer: the challenger is seen to call his man out, by both teams — a
# challenge is no secret — and the HUD prompts the man called out.
func _announce_fight_challenge(challenger_peer_id: int, target_peer_id: int) -> void:
	var rec: PlayerRecord = _registry.get_record(challenger_peer_id) if _registry != null else null
	if rec != null and rec.skater != null:
		rec.skater.show_ping_bubble(tr(&"BUBBLE_FIGHT_CHALLENGE"))
	fight_challenged.emit(challenger_peer_id, target_peer_id)


func _on_fight_challenge_lapsed(challenger: Skater) -> void:
	var c: int = _registry.resolve_peer_id(challenger)
	fight_challenge_lapsed.emit(c)
	NetworkManager.notify_fight_challenge_lapsed_to_all(c)


# A hunter leaves his team's shape while he goes after the man; the others cover.
func _on_hunt_started(hunter: Skater, _target: Skater) -> void:
	_set_hunter_in_shape(hunter, false)


func _on_hunt_ended(hunter: Skater) -> void:
	_set_hunter_in_shape(hunter, true)


func _set_hunter_in_shape(hunter: Skater, in_shape: bool) -> void:
	var team: int = _registry.team_id_by_skater.get(hunter, -1)
	if _ai_coordinator == null or team < 0 or team >= team_brains.size():
		return
	var pid: int = _registry.resolve_peer_id(hunter)
	if in_shape:
		_ai_coordinator.queue_include_skater(team, pid)
	else:
		_ai_coordinator.queue_exclude_skater(team, pid)


# The peer id of the man this bot is hunting to fight, or -1 (AIController).
func fight_hunt_target_peer(hunter: Skater) -> int:
	if _fights == null or _registry == null:
		return -1
	var target: Skater = _fights.hunt_target_of(hunter)
	return _registry.resolve_peer_id(target) if target != null else -1


# Host: both men agreed. The first pair whistles the play dead into the fight's
# stoppage, its faceoff at the dot nearest the puck; a pair inside the stoppage
# just joins it.
func _on_fight_started(a: Skater, b: Skater) -> void:
	if _state_machine.current_phase != GamePhase.Phase.FIGHT:
		var at: Vector3 = puck.global_position if puck != null else Vector3.ZERO
		if not _state_machine.begin_fight(GameRules.nearest_faceoff_dot(Vector2(at.x, at.z))):
			_fights.clear()
			return
		_on_stoppage_flush_stat_trackers(GamePhase.Phase.FIGHT)
		_phase_coord.handle_phase_entered()
	SoundManager.play_crowd(SoundManager.Sound.FACEOFF_WHISTLE)
	var pa: int = _registry.resolve_peer_id(a)
	var pb: int = _registry.resolve_peer_id(b)
	for pid: int in [pa, pb]:
		var rec: PlayerRecord = _registry.get_record(pid)
		if rec != null and rec.stats != null:
			rec.stats.fights += 1
	_stats_sync_gate.mark_dirty()
	fight_called.emit(pa, pb)
	NetworkManager.notify_fight_called_to_all(pa, pb)
	var practice: bool = NetworkManager.is_free_play_mode or NetworkManager.is_drill_mode()
	if PenaltyRules.penalizes_fights(_state_machine.rule_set, _state_machine.team_size,
			practice):
		_penalties.note_fight(pa, pb)


# Host: a fight ended with `winner` standing over `loser` (FightRules.result_of).
func _on_fight_won(winner: Skater, _loser: Skater) -> void:
	var rec: PlayerRecord = _registry.get_record(_registry.resolve_peer_id(winner))
	if rec == null or rec.stats == null:
		return
	rec.stats.fight_wins += 1
	_stats_sync_gate.mark_dirty()


# Host: a punch landed (FightPunchJudge). The victim takes it (Δv along the
# punch, flat on the ice, rattle, reel, maybe the knockdown), and every peer
# hears and sees it land.
func _on_punch_landed(attacker: Skater, victim: Skater, hit: int, speed: float,
		toward: Vector3) -> void:
	var flat := Vector3(toward.x, 0.0, toward.z)
	if flat.length_squared() < 1e-6:
		flat = victim.global_position - attacker.global_position
		flat.y = 0.0
	flat = flat.normalized()
	var victim_peer: int = _registry.resolve_peer_id(victim)
	var rec: PlayerRecord = _registry.get_record(victim_peer)
	if rec != null and rec.controller != null:
		rec.controller.absorb_punch(flat * FightPunchRules.impulse_dv(speed,
				victim.weight * FightPunchRules.NEUTRAL_MASS_KG), hit, speed)
	var t: float = FightPunchRules.intensity(hit, speed)
	_play_punch(victim_peer, t, flat.x, flat.z)
	NetworkManager.notify_punch_landed_to_all(victim_peer, t, flat.x, flat.z)


# Every peer: the smack of a punch on `victim_peer_id`'s head or body, harder
# and duller the harder it lands, with, on a client's remote victim, the
# check's knockback lead.
func _play_punch(victim_peer_id: int, intensity: float, dir_x: float, dir_z: float) -> void:
	var rec: PlayerRecord = _registry.get_record(victim_peer_id) if _registry != null else null
	if rec == null or rec.skater == null:
		return
	var dir := Vector3(dir_x, 0.0, dir_z)
	SoundManager.play_world(SoundManager.Sound.BODY_CHECK, FightPunchJudge.head_center(rec.skater),
			lerpf(_PUNCH_VOL_MIN_DB, _PUNCH_VOL_MAX_DB, intensity), 0.06,
			lerpf(_PUNCH_PITCH_LIGHT, _PUNCH_PITCH_HEAVY, intensity))
	var rc: RemoteController = rec.controller as RemoteController
	if rc != null:
		rc.start_knockback_lead(dir, intensity * _PUNCH_KNOCKBACK_SHARE)
	punch_landed.emit(victim_peer_id, intensity)


# Host: the last fight is over; play restarts with a faceoff.
func _on_fights_over() -> void:
	_penalties.call_fighters()
	if _state_machine.end_fight():
		_phase_coord.handle_phase_entered()


# Host: any transition out of live play (whistle prep, goal, period horn,
# game over) is a stoppage for stat attribution — resolve a still-pending
# draw via the last-toucher fallback and clear the assist chain, pending hits
# and release grace (nothing carries across dead play). The goal path resolved the draw to the
# scoring team already (more precise than last-toucher when a defender tips
# one in), so this finds nothing pending there. Idempotent with the explicit
# flush in _whistle_and_faceoff.
func _on_stoppage_flush_stat_trackers(phase: GamePhase.Phase) -> void:
	if not NetworkManager.is_host:
		return
	if phase == GamePhase.Phase.PLAYING or phase == GamePhase.Phase.FACEOFF:
		return
	_flush_pending_faceoff_win()
	_loose_puck_released_by = -1
	# After the flush: its last-toucher fallback reads the assist chain.
	if _shot_tracker != null:
		_shot_tracker.on_play_stopped()
	if _hit_tracker != null:
		_hit_tracker.on_play_stopped()
	if _possession_tracker != null:
		_possession_tracker.reset()
	if _feat_tracker != null:
		_feat_tracker.reset()
	# A whistled play is not a bottled-in breakout — resolve any open episode
	# as STOPPAGE rather than letting it age into the TIMEOUT bucket.
	breakout_episodes.close_on_stoppage()


# Host: play stopped before anyone established possession off a faceoff, so
# the NHL fallback applies — the draw goes to the team of the last toucher
# (the scoring team when the stoppage is a goal, via _on_goal_resolve_faceoff).
func _flush_pending_faceoff_win() -> void:
	if _turnover_tracker == null or not _turnover_tracker.has_pending_faceoff():
		return
	var team_id: int = -1
	if _registry != null and _shot_tracker != null:
		team_id = _registry.resolve_team_id_for_peer(_shot_tracker.get_last_toucher())
	if _turnover_tracker.resolve_pending_faceoff(team_id):
		_sync_stats_to_clients()


# ── Penalties (docs/penalties-plan.md) ───────────────────────────────────────

# Host: whether this match calls fouls at all (PenaltyRules.calls_fouls).
func _fouls_called() -> bool:
	var practice: bool = NetworkManager.is_free_play_mode or NetworkManager.is_drill_mode()
	return PenaltyRules.calls_fouls(_state_machine.rule_set, practice)


func get_penalty_ledger() -> PenaltyLedger:
	return _penalties.ledger if _penalties != null else null


# What the last foul was judged on, for the F3 overlay.
func last_penalty_facts() -> String:
	return _penalties.last_call_facts if _penalties != null else ""


func _on_opposing_contact(hitter_peer_id: int, victim_peer_id: int, force: float,
		hit_dir: Vector3, attacker_has_puck: bool, victim_is_carrier: bool,
		seconds_since_victim_lost_puck: float, attacker_committed: bool) -> void:
	if not NetworkManager.is_host or _state_machine == null or not _fouls_called() \
			or not PenaltyRules.judges_contact(_state_machine.current_phase,
					_state_machine.seconds_in_phase()):
		return
	_penalties.on_opposing_contact(hitter_peer_id, victim_peer_id, force, hit_dir,
			attacker_has_puck, victim_is_carrier, seconds_since_victim_lost_puck,
			attacker_committed, PhaseRules.is_puck_live_phase(_state_machine.current_phase))


func _on_penalty_foul_called(peer_id: int, foul: int) -> void:
	if foul != PenaltyRules.Foul.FIGHTING:
		print("[penalty] %s" % _penalties.last_call_facts)
	penalty_called.emit(peer_id, foul)
	NetworkManager.notify_penalty_called_to_all(peer_id, foul)


func _holding_team() -> int:
	return _possession_tracker.get_holding_team() if _possession_tracker != null else -1


# Host: the team a call is pending against has the puck. The whistle itself is
# the pending-faceoff path's (_consume_pending_faceoff), which the possession
# hook runs next.
func _on_penalty_possession_whistle(offending_team_id: int) -> void:
	if puck != null:
		_state_machine.request_penalty_faceoff(offending_team_id, puck.global_position.x)


# Host: pending calls become minors as the next faceoff is placed, so the men
# they box are skated to their doors by that placement.
func _on_faceoff_placement_starting() -> void:
	_faceoff_reset_for_a_swap = false
	if not NetworkManager.is_host or _penalties == null:
		return
	# A faceoff while a penalty shot is on (the puck out of play, stuck on the
	# net) ends it: its flags would otherwise set a second one up here.
	_penalties.end_shot()
	_penalties.assess_pending(_state_machine.period_duration, _state_machine.team_size)
	# Once the penalties are settled: they say who has to stay in his seat. A
	# penalty shot is placed, and watched, by whoever is there.
	if _drop_ins != null and not _penalties.is_shot_on():
		_drop_ins.hand_over()


func _on_goal_for_penalties(scoring_team: Team, _scorer: String, _a1: String,
		_a2: String) -> void:
	if NetworkManager.is_host and _penalties != null and scoring_team != null:
		if _state_machine.short_handed_team_id == 1 - scoring_team.team_id:
			_special_teams.note_power_play_goal(_state_machine.short_handed_team_id)
			_stats_sync_gate.mark_dirty()
		_penalties.end_shot()
		_penalties.on_goal(scoring_team.team_id, _state_machine.team_size)


func _on_penalty_ledger_changed() -> void:
	var began: bool = _state_machine.set_short_handed_team(
			_penalties.short_handed_team(_state_machine.team_size))
	if NetworkManager.is_host:
		_special_teams.note_strength(_state_machine.short_handed_team_id, began)
		_stats_sync_gate.mark_dirty()
	NetworkManager.send_penalty_ledger_to_all(_penalties.ledger.to_wire())
	penalties_changed.emit()


func _on_penalty_assessed(peer_id: int, minor_s: float) -> void:
	var record: PlayerRecord = _registry.get_record(peer_id) if _registry != null else null
	if record == null or record.stats == null:
		return
	record.stats.pim_seconds += roundi(minor_s)
	_stats_sync_gate.mark_dirty()


func _on_skater_boxed(peer_id: int) -> void:
	_on_box_state_changed(peer_id, true)


func _on_skater_released(peer_id: int) -> void:
	_on_box_state_changed(peer_id, false)


# Every peer. A boxed skater is no part of his team to its brain until he is out.
func _on_box_state_changed(peer_id: int, in_box: bool) -> void:
	var record: PlayerRecord = _registry.get_record(peer_id) if _registry != null else null
	if record == null:
		return
	if NetworkManager.is_host and _ai_coordinator != null and record.team != null:
		if in_box:
			_ai_coordinator.queue_exclude_skater(record.team.team_id, peer_id)
		else:
			_ai_coordinator.queue_include_skater(record.team.team_id, peer_id)
		_ai_coordinator.queue_force_retick()
	if record.is_local and record.team != null:
		_set_local_box_camera(in_box, record.team.team_id)
	if not in_box and record.team != null:
		skater_left_box.emit(record.team.team_id)


func _set_local_box_camera(in_box: bool, team_id: int) -> void:
	if not in_box:
		if is_instance_valid(_box_camera):
			_box_camera.deactivate()
		return
	if not is_instance_valid(_box_camera):
		_box_camera = PenaltyBoxCamera.new()
		get_tree().current_scene.add_child(_box_camera)
	_box_camera.setup(team_id,
			func() -> Vector3: return puck.global_position if puck != null else Vector3.ZERO)
	_box_camera.activate()


# The bots play as if a boxed skater were not there, and through a penalty
# shot as if only the shooter were: everyone else is off the play.
func _drop_boxed_from_ai_snapshot(snap: WorldSnapshot) -> void:
	if _penalties == null or _penalties.ledger.is_empty():
		return
	var shooter: int = _penalties.ledger.shooter_peer_id()
	_shot_watchers_scratch.clear()
	for pid: int in snap.skater_states:
		if _penalties.ledger.is_boxed(pid) or (shooter != -1 and pid != shooter):
			_shot_watchers_scratch.append(pid)
	for pid: int in _shot_watchers_scratch:
		snap.skater_states.erase(pid)


# Every peer: a penalty shot is set up. The clock stops with the puck live,
# and a local player who is not taking it watches from the broadcast camera.
func _on_penalty_shot_staged(shooter_peer_id: int) -> void:
	if NetworkManager.is_host:
		_state_machine.clock_held = true
		_state_machine.active_faceoff_dot = GameRules.CENTER_ICE_DOT
	var local: PlayerRecord = _registry.get_local() if _registry != null else null
	if local == null or local.peer_id == shooter_peer_id:
		return
	if not is_instance_valid(_shot_camera):
		_shot_camera = SpectatorCamera.new()
		get_tree().current_scene.add_child(_shot_camera)
		_shot_camera.setup(
				func() -> Vector3: return puck.global_position if puck != null else Vector3.ZERO)
	_shot_camera.activate()


func _on_penalty_shot_over() -> void:
	if _state_machine != null:
		_state_machine.clock_held = false
	if is_instance_valid(_shot_camera):
		_shot_camera.deactivate()


# Host: the shot is over without a goal, so play is whistled dead and faces
# off in the end it was taken at.
func _on_penalty_shot_missed() -> void:
	var defending_team_id: int = _penalties.ledger.shot_defending_team_id()
	_penalties.end_shot()
	if not PhaseRules.is_puck_live_phase(_state_machine.current_phase) or puck == null:
		return
	penalty_whistled.emit(true)
	NetworkManager.notify_penalty_whistled_to_all(true)
	_whistle_and_faceoff(
			GameRules.icing_faceoff_dot(defending_team_id, puck.global_position.x))


func _on_penalty_called_received(peer_id: int, foul: int) -> void:
	penalty_called.emit(peer_id, foul)


func _on_penalty_whistled_received(shot_missed: bool) -> void:
	penalty_whistled.emit(shot_missed)
	SoundManager.play_crowd(SoundManager.Sound.FACEOFF_WHISTLE)


func _on_penalty_ledger_received(wire: Array) -> void:
	_latest_penalty_wire = wire
	if _penalties == null:
		return
	_penalties.apply_remote(wire)
	penalties_changed.emit()


# Host: a peer that just got the roster gets the ledger behind it.
func _send_penalty_ledger_to(peer_id: int) -> void:
	if _penalties != null and not _penalties.ledger.is_empty():
		NetworkManager.send_penalty_ledger(peer_id, _penalties.ledger.to_wire())


# Host-only: a body check can end an active NHL delayed offside — see
# GameStateMachine.notify_offside_contact for which contacts count.
func _on_skater_contact_for_offside(attacker_peer_id: int, victim: Skater) -> void:
	if _state_machine == null or _registry == null:
		return
	var victim_peer_id: int = _registry.resolve_peer_id(victim)
	if victim_peer_id == -1:
		return
	var carrier_peer_id: int = -1
	if puck != null and puck.carrier != null:
		carrier_peer_id = _registry.resolve_peer_id(puck.carrier)
	_state_machine.notify_offside_contact(attacker_peer_id, victim_peer_id, carrier_peer_id)
	_consume_pending_faceoff()


# Host-only: drain a domain-flagged stoppage (icing race confirmed, offside
# touch). Called after every event that can set pending_faceoff_reason —
# loose-puck tick, pickups, deflections.
func _consume_pending_faceoff() -> void:
	if _state_machine == null:
		return
	var reason: int = _state_machine.consume_pending_faceoff()
	if reason == GameStateMachine.FaceoffReason.NONE:
		return
	var dot: Vector2 = _state_machine.pending_faceoff_dot
	match reason:
		GameStateMachine.FaceoffReason.ICING:
			_credit_icing()
			icing_called.emit()
			NetworkManager.notify_icing_called_to_all()
		GameStateMachine.FaceoffReason.OFFSIDE:
			offside_called.emit()
			NetworkManager.notify_offside_called_to_all()
		GameStateMachine.FaceoffReason.PENALTY:
			penalty_whistled.emit(false)
			NetworkManager.notify_penalty_whistled_to_all(false)
	_whistle_and_faceoff(dot)


# Host: an icing was whistled — count it against the player whose release
# opened the race, and log who it was (bot or human) for playtest reading.
func _credit_icing() -> void:
	var rec: PlayerRecord = _registry.get_record(_icing_releaser) if _registry != null else null
	if rec == null or rec.stats == null:
		print("[icing] releaser unknown")
		return
	rec.stats.icings += 1
	_stats_sync_gate.mark_dirty()
	print("[icing] %s (%s, team %d)" % [rec.player_name, "bot" if rec.is_bot else "human",
			rec.team.team_id if rec.team != null else -1])


func _update_host_puck_tracking() -> void:
	if puck.carrier != null:
		var carrier_team: Team = _registry.resolve_team(puck.carrier)
		if carrier_team != null:
			_state_machine.notify_puck_carried(carrier_team.team_id,
					puck.global_position.z, puck.global_position.x)
	elif _state_machine.current_phase == GamePhase.Phase.PLAYING:
		_registry.fill_puck_racers(_positions_scratch, _velocities_scratch)
		_state_machine.check_icing_for_loose_puck(
				puck.global_position, puck.get_release_velocity(),
				_positions_scratch, _velocities_scratch)
		if _state_machine.icing.races_opened != _icing_races_seen:
			_icing_races_seen = _state_machine.icing.races_opened
			_icing_releaser = _shot_tracker.get_last_toucher() if _shot_tracker != null else -1
	_consume_pending_faceoff()
	_announce_icing_race()


# Host: tell every peer when an icing race opens or ends. The race counter
# catches one that opened and ended inside a single tick.
func _announce_icing_race() -> void:
	var icing: IcingRace = _state_machine.icing
	if icing.pending_team_id == _announced_icing_team \
			and icing.races_opened == _announced_icing_races:
		return
	_announced_icing_team = icing.pending_team_id
	_announced_icing_races = icing.races_opened
	var waved_off: bool = icing.pending_team_id == -1 \
			and icing.last_call == InfractionRules.IcingCall.WAVED_OFF
	icing_race_changed.emit(icing.pending_team_id, waved_off)
	NetworkManager.send_icing_race_to_all(icing.pending_team_id, waved_off)


# Host-only swept goal detection. Feeds each goal the puck-center segment from
# last tick to this tick (GoalCrossingTracker); the goal emits `goal_scored` when
# the whole puck fully crosses its line inside the mouth (GoalDetectionRules).
# Runs BEFORE the OOB / stuck-on-net checks so a scored puck flips the phase out
# of PLAYING first and those checks early-return rather than whistling the goal
# dead.
func _check_goal_crossing() -> void:
	# Non-PLAYING phases never award goals; drills own their own detection. Reset
	# so the next live tick starts a fresh segment rather than spanning the gap.
	if _state_machine.current_phase != GamePhase.Phase.PLAYING \
			or NetworkManager.is_drill_mode():
		_goal_tracker.reset()
		return
	if not _goal_tracker.advance(puck):
		return
	for goal: HockeyGoal in goals:
		goal.check_goal_crossing(_goal_tracker.segment_start, _goal_tracker.segment_end)
	# A goal during an NHL delayed offside is whistled offside instead.
	_consume_pending_faceoff()


func _apply_ghost_state(delta: float) -> void:
	# Tutorial gates offsides detection to the OFFSIDES step. Other steps
	# (notably one-timer, where the player legitimately stands deep in the
	# O-zone while the puck is stashed off-rink during the prefire delay)
	# would otherwise trip offsides and ghost the player. Force-clear any
	# stale ghost while the gate is closed so the previous step's ghost
	# doesn't bleed into the next one.
	if NetworkManager.is_tutorial_mode and not _tutorial_offsides_active:
		for peer_id: int in _registry.all():
			var record: PlayerRecord = _registry.get_record(peer_id)
			if record != null and record.skater != null and record.skater.is_ghost:
				record.skater.set_ghost(false)
				_last_ghost_state[peer_id] = false
		return
	var positions: Dictionary = _positions_scratch
	positions.clear()
	var carrier_peer_id: int = -1
	for peer_id: int in _registry.all():
		var record: PlayerRecord = _registry.get_record(peer_id)
		positions[peer_id] = record.skater.global_position
		if puck.carrier != null and record.skater == puck.carrier:
			carrier_peer_id = peer_id
	var ghosts: Dictionary = _state_machine.compute_ghost_state(
			positions, carrier_peer_id, puck.global_position, delta, _ghosts_scratch)
	_state_machine.update_delayed_offside(positions, puck.global_position, carrier_peer_id)
	_consume_pending_faceoff()
	for peer_id in ghosts:
		var r: PlayerRecord = _registry.get_record(peer_id)
		if r != null:
			var new_ghost: bool = ghosts[peer_id] or r.skater.in_box
			r.skater.set_ghost(new_ghost)
			# A skater who ghosts (icing, etc.) while carrying must lose the puck —
			# set_ghost only severs collision/interaction layers, so without this a
			# ghosted carrier would keep the puck pinned to their blade and skate it
			# around untouchable. Drop it loose so play continues, and tell a human
			# carrier: CARRIER_CHANGED(-1) alone leaves his own client's local pin.
			if new_ghost and puck.carrier == r.skater:
				_drop_puck_if_carried()
			if new_ghost != _last_ghost_state.get(peer_id, false):
				_last_ghost_state[peer_id] = new_ghost
				NetworkManager.send_ghost_state_to_all(peer_id, new_ghost)
			var tag_up: bool = _state_machine.must_tag_up(peer_id, positions[peer_id].z)
			if tag_up != _tag_up_peers.has(peer_id):
				_set_tag_up(peer_id, tag_up)
				NetworkManager.send_offside_state_to_all(peer_id, tag_up)


# ── Network Callbacks ─────────────────────────────────────────────────────────
func on_host_started() -> void:
	# Resolve the match's bot difficulty before any bot spawns or the first
	# snapshot publishes. Host + offline + tutorial + free-play all enter here,
	# and GameManager is an autoload that survives between matches, so this must
	# re-read PlayerPrefs each match (not lazy-init-once).
	var bot_diff: int = PlayerPrefs.bot_difficulty
	# Free play has its own goalie difficulty (a personal-sandbox knob, default
	# Easy) distinct from the hosted/lobby setting — see PlayerPrefs.
	var goalie_diff: int = PlayerPrefs.freeplay_goalie_difficulty \
			if NetworkManager.is_free_play_mode else PlayerPrefs.goalie_difficulty
	# A tournament latched both when it was created.
	if tournament.is_active():
		bot_diff = tournament.active.bot_difficulty
		goalie_diff = tournament.active.goalie_difficulty
	if NetworkManager.match_config != null:
		bot_diff = NetworkManager.match_config.bot_difficulty
		goalie_diff = NetworkManager.match_config.goalie_difficulty
	SkaterCameraCull.nobody_watching = NetworkManager.is_dedicated_server
	bot_skill_profile = BotSkillProfile.for_difficulty(bot_diff)
	goalie_skill_profile = GoalieSkillProfile.for_difficulty(goalie_diff)
	# Sync the bots' shot model to the tier — otherwise they score their shots
	# against a Hard goalie's reads and pass up looks that beat a weaker one.
	AIGoalieModel.set_goalie_profile(goalie_skill_profile)
	AIShotOdds.use_tier(goalie_skill_profile.tier)
	# Arm the host AI timings for this match. Reset as well as enable: the probe
	# is static and survives between matches, so a previous match's session
	# maximum would otherwise be reported as this one's.
	HostCostProbe.enabled = true
	HostCostProbe.reset()
	_carrier_belief.reset()
	_spawn_world()
	if NetworkManager.is_dedicated_server:
		_push_lobby_assignments_to_clients()
	elif not NetworkManager.pending_lobby_slots.is_empty():
		var my_slot: Dictionary = NetworkManager.pending_lobby_slots.get(1, {})
		var team_id: int = my_slot.get("team_id", 0)
		var team_slot: int = my_slot.get("team_slot", 0)
		if team_id == GameRules.SPECTATOR_TEAM_ID:
			_spectator_peers[1] = true
			_become_local_spectator()
		else:
			_state_machine.register_remote_assigned_player(1, team_slot, team_id)
			_spawn_local(1, team_slot, teams[team_id])
		_push_lobby_assignments_to_clients()
	else:
		var assignment: Dictionary = _state_machine.register_host(1)
		_spawn_local(1, assignment.team_slot, teams[assignment.team_id])
	_spawn_bots_from_lobby()
	if not NetworkManager.is_drill_mode() and not NetworkManager.is_free_play_mode:
		_open_drop_ins()
		_match_listing = MatchListing.new(_state_machine, _registry, bot_diff, spectator_peer_count,
				_drop_ins)
	# Registry is fully populated by this point — capture roster + open file.
	_open_replay_file_writer()
	# Open the match with a faceoff countdown rather than dropping straight
	# into PLAYING. Tutorial scripts its own intro; free play is a casual
	# warmup that shouldn't gate the player behind a countdown — both stay
	# in PLAYING from the start. The opening prep is extended so the pre-game
	# intro (camera sweep + matchup card) plays before the countdown.
	if not NetworkManager.is_drill_mode() and not NetworkManager.is_free_play_mode:
		_state_machine.begin_faceoff_prep(GameRules.CENTER_ICE_DOT,
				GameRules.PREGAME_INTRO_DURATION if _pregame_intro_eligible() else 0.0)
		_phase_coord.handle_phase_entered()


func on_connected_to_server() -> void:
	pass


func on_slot_assigned(team_slot: int, team_id: int, jersey_color: Color, helmet_color: Color, pants_color: Color) -> void:
	# `_state_machine != null` means the world is already spawned → this is a
	# mid-game spectator-to-player promotion, not the initial scene load.
	var is_mid_game_promote: bool = _state_machine != null
	if not is_mid_game_promote:
		_spawn_world()
	# Flush stashed roster/spawn payloads now that the world exists — before the
	# spectator branch, since spectators need the existing skaters spawned too.
	_flush_pending_player_syncs()
	var peer_id: int = NetworkManager.local_peer_id()
	if team_id == GameRules.SPECTATOR_TEAM_ID:
		_become_local_spectator()
		_apply_pending_stats()
		_apply_pending_remote_pause()
		return
	if _is_local_spectator:
		_teardown_spectator_camera()
	var colors: Dictionary = TeamColorRegistry.get_colors(teams[team_id].color_slot, team_id)
	_state_machine.register_remote_assigned_player(peer_id, team_slot, team_id)
	_registry.spawn(peer_id, team_slot, teams[team_id],
			jersey_color, helmet_color, pants_color,
			colors.jersey_stripe, colors.gloves, colors.pants_stripe, colors.socks, colors.socks_stripe,
			colors.secondary, colors.text, colors.text_outline,
			NetworkManager.local_is_left_handed, NetworkManager.local_player_name, true,
			NetworkManager.local_jersey_number,
			NetworkManager.get_peer_attributes(peer_id))
	if is_mid_game_promote:
		_start_at_bench(peer_id)
	_apply_pending_stats()
	_apply_pending_remote_pause()


# Drains every queue of player data that landed before _spawn_world ran: the
# GameManager sync queue (RPC arrived after scene load, while _state_machine
# was null), NetworkManager.pending_join_players (RPC arrived during scene
# transition but pending_join_slot was empty when game_scene._ready ran), and
# queued spawn_remote_skater bursts (game-start fan-out racing the scene load).
func _flush_pending_player_syncs() -> void:
	if not _pending_existing_players.is_empty():
		var queued: Array = _pending_existing_players
		_pending_existing_players = []
		sync_existing_players(queued)
	if not NetworkManager.pending_join_players.is_empty():
		var deferred: Array = NetworkManager.pending_join_players
		NetworkManager.pending_join_players = []
		sync_existing_players(deferred)
	if not _pending_remote_spawns.is_empty():
		var spawns: Array[Array] = _pending_remote_spawns
		_pending_remote_spawns = []
		for args: Array in spawns:
			callv("spawn_remote_skater", args)
	var looks: Dictionary[int, PlayerLook] = _pending_looks
	_pending_looks = {}
	for peer_id: int in looks:
		NetworkManager.hold_look(peer_id, looks[peer_id])
		_wear_look(peer_id, looks[peer_id])


# Takes a peer who has left back out of what is waiting for the world to be built:
# a joiner still loading is told of him going after it was sent him.
func _drop_pending_spawns(peer_id: int) -> void:
	var is_someone_else: Callable = func(entry: Array) -> bool: return entry[0] != peer_id
	_pending_existing_players = _pending_existing_players.filter(is_someone_else)
	_pending_remote_spawns = _pending_remote_spawns.filter(is_someone_else)
	NetworkManager.pending_join_players = \
			NetworkManager.pending_join_players.filter(is_someone_else)


# The match under way, as a joiner is told it: what its start told everyone else.
func _join_config() -> Dictionary:
	return {
		"num_periods": _state_machine.num_periods,
		"period_duration": _state_machine.period_duration,
		"ot_enabled": _state_machine.ot_enabled,
		"ot_duration": _state_machine.ot_duration,
		"home_color_slot": NetworkManager.pending_home_color_slot,
		"away_color_slot": NetworkManager.pending_away_color_slot,
		"rule_set": _state_machine.rule_set,
		"team_size": _state_machine.team_size,
		"fighting": _state_machine.fighting_enabled,
		"game_id": _game_id,
	}


func on_player_connected(peer_id: int) -> void:
	if not NetworkManager.is_host or _state_machine == null:
		return
	var config: Dictionary = _join_config()
	# Reconnect branch: a peer whose Steam ID matches a live reservation reclaims
	# its held team/slot/stats instead of going through fresh auto-balance.
	var steam_id: int = NetworkManager.get_peer_steam_id(peer_id)
	if steam_id != 0 and _reserved_slots.has(steam_id):
		_restore_reserved_player(peer_id, steam_id, config)
		return
	# Spectator branch: declared via pending_lobby_slots[peer_id].team_id == -1.
	# Watching by choice is a lobby's to offer; whoever joins a match under way
	# comes to play.
	var pending_slot: Dictionary = NetworkManager.pending_lobby_slots.get(peer_id, {})
	if pending_slot.get("team_id", 0) == GameRules.SPECTATOR_TEAM_ID:
		_spectator_peers[peer_id] = true
		NetworkManager.send_join_in_progress(peer_id, config)
		NetworkManager.send_slot_assignment(peer_id,
				pending_slot.get("team_slot", 0), GameRules.SPECTATOR_TEAM_ID,
				Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0))
		NetworkManager.send_sync_existing_players(peer_id, _collect_existing_player_data())
		_send_penalty_ledger_to(peer_id)
		return
	# Roster gate: when both teams are at the latched team size, a mid-game
	# joiner comes in as a spectator instead of overflowing the roster — the
	# state machine would otherwise hand out team_slot == team_size, and the
	# next faceoff indexes FACEOFF_OFFSETS out of bounds in 5v5 (host-side
	# script error). If the spectator gallery is also full, kick with a reason.
	var home_count: int = _state_machine.count_players_on_team(0)
	var away_count: int = _state_machine.count_players_on_team(1)
	var roster_full: bool = home_count >= _state_machine.team_size \
			and away_count >= _state_machine.team_size
	# A tournament's opponent is all bots: a joiner that balance would seat with
	# it watches instead.
	var seat_refused: bool = not tournament.may_seat(
			PlayerRules.assign_team(home_count, away_count))
	var turned_away: bool = _drop_ins != null and not _drop_ins.admits(steam_id)
	if roster_full or seat_refused or turned_away:
		if _spectator_peers.size() >= GameRules.MAX_SPECTATORS:
			NetworkManager.kick_peer(peer_id, "Match is full.")
			return
		_spectator_peers[peer_id] = true
		NetworkManager.send_join_in_progress(peer_id, config,
				_drop_ins != null and _drop_ins.join_watching(peer_id, steam_id))
		NetworkManager.send_slot_assignment(peer_id, 0, GameRules.SPECTATOR_TEAM_ID,
				Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0))
		NetworkManager.send_sync_existing_players(peer_id, _collect_existing_player_data())
		_send_penalty_ledger_to(peer_id)
		return
	var assignment: Dictionary = _state_machine.on_player_connected(peer_id)
	NetworkManager.send_join_in_progress(peer_id, config)
	NetworkManager.send_sync_existing_players(peer_id, _collect_existing_player_data())
	_send_penalty_ledger_to(peer_id)
	_spawn_player_and_broadcast(peer_id, assignment.team_id, assignment.team_slot,
			NetworkManager.get_peer_handedness(peer_id),
			NetworkManager.get_peer_name(peer_id),
			NetworkManager.get_peer_number(peer_id),
			false)


func on_player_disconnected(peer_id: int) -> void:
	_spectator_peers.erase(peer_id)
	_drop_pending_spawns(peer_id)
	if _drop_ins != null:
		_drop_ins.forget(peer_id)
	var record: PlayerRecord = _registry.get_record(peer_id) if _registry != null else null
	if record == null:
		return
	# Drop the puck before freeing the controller so puck_released fires while
	# the record is still intact.
	if NetworkManager.is_host and puck != null and puck.carrier == record.skater:
		puck.drop()
	# Hold the slot open for a possible reconnect (host-only, active match, real
	# peer with a Steam ID) before the despawn frees the record.
	if not _maybe_reserve_slot(peer_id, record) and _drop_ins != null and not record.is_bot:
		_drop_ins.left_for_good(record.team.team_id, record.team_slot)
	_despawn_skater_for_peer(peer_id)


# Host-side: snapshot a dropped player's slot + stats so a reconnecting peer
# (matched by Steam ID) can reclaim them within RECONNECT_RESERVATION_S. No-op
# off-host, for bots, once the match is over, or when the peer has no Steam ID
# (pre-v7 / non-Steam). The team plays short-handed until the window lapses.
# Returns whether the seat is held for him.
func _maybe_reserve_slot(peer_id: int, record: PlayerRecord) -> bool:
	if not NetworkManager.is_host or _state_machine == null:
		return false
	if record.is_bot:
		return false
	if _state_machine.current_phase == GamePhase.Phase.GAME_OVER:
		return false
	# A kicked player must not be able to reclaim a slot by rejoining.
	if NetworkManager.was_peer_kicked(peer_id):
		return false
	var steam_id: int = NetworkManager.get_peer_steam_id(peer_id)
	if steam_id == 0:
		return false
	var team_id: int = record.team.team_id
	var team_slot: int = record.team_slot
	_reservation_token += 1
	var token: int = _reservation_token
	_reserved_slots[steam_id] = {
		"peer_id": peer_id,
		"team_id": team_id,
		"team_slot": team_slot,
		"stats": record.stats,
		"attributes": record.attributes,
		"token": token,
	}
	_state_machine.reserve_slot(team_id, team_slot)
	_time_reservation(steam_id, token)
	return true


func _time_reservation(steam_id: int, token: int) -> void:
	# Nobody else may join, so there is no one to free it for.
	if _is_closed_server():
		return
	# Off while paused: a pause is where a dropped player is waited for.
	var timer: SceneTreeTimer = get_tree().create_timer(RECONNECT_RESERVATION_S, false)
	timer.timeout.connect(_expire_reservation.bind(steam_id, token))


# A server whose match is for the players it was started with and nobody else.
func _is_closed_server() -> bool:
	return NetworkManager.is_dedicated_server and not NetworkManager.match_config.open \
			and NetworkManager.match_config.invite_code.is_empty()


# Server: keeps a seat for a player its config names who is not here yet. He
# joins into it as one who dropped comes back.
func hold_seat(steam_id: int, team_id: int, team_slot: int) -> void:
	_reservation_token += 1
	_reserved_slots[steam_id] = {"team_id": team_id, "team_slot": team_slot,
			"token": _reservation_token}
	_state_machine.reserve_slot(team_id, team_slot)
	_time_reservation(steam_id, _reservation_token)


# Reconnect window lapsed — free the held slot for real (the next joiner can
# take it, and a bot does at the next whistle). Guarded by token so a re-drop's
# fresh reservation isn't torn down by the previous drop's stale timer, and
# against a reservation already claimed by a successful reconnect.
func _expire_reservation(steam_id: int, token: int) -> void:
	var res: Dictionary = _reserved_slots.get(steam_id, {})
	if res.is_empty() or res.token != token:
		return
	_reserved_slots.erase(steam_id)
	if _state_machine != null:
		_state_machine.release_reserved(res.team_id, res.team_slot)
	if _drop_ins != null:
		_drop_ins.left_for_good(res.team_id, res.team_slot, steam_id)


# Host-side: a peer reconnected into a reserved slot. Restore team/slot, re-seed
# the preserved stats and locked attributes, then spawn + broadcast through the
# normal mid-game path.
func _restore_reserved_player(peer_id: int, steam_id: int, config: Dictionary) -> void:
	var res: Dictionary = _reserved_slots[steam_id]
	_reserved_slots.erase(steam_id)
	var team_id: int = res.team_id
	var team_slot: int = res.team_slot
	# Free the domain hold; _spawn_player_and_broadcast re-registers the peer into
	# the same slot via register_remote_assigned_player.
	_state_machine.release_reserved(team_id, team_slot)
	var was_here: bool = res.has("peer_id")
	# Re-lock the attributes the player held at their original join so a drop +
	# prefs edit + rejoin can't swap builds.
	if was_here:
		NetworkManager.set_peer_attributes(peer_id, res.attributes)
	NetworkManager.send_join_in_progress(peer_id, config)
	NetworkManager.send_sync_existing_players(peer_id, _collect_existing_player_data())
	_send_penalty_ledger_to(peer_id)
	_spawn_player_and_broadcast(peer_id, team_id, team_slot,
			NetworkManager.get_peer_handedness(peer_id),
			NetworkManager.get_peer_name(peer_id),
			NetworkManager.get_peer_number(peer_id),
			false, true, false, res.get("stats"))
	if not was_here:
		return
	_special_teams.rebind(res.peer_id, peer_id)
	# A player who dropped mid-penalty comes back into the box.
	if _penalties != null and _penalties.ledger.is_boxed(res.peer_id):
		_penalties.ledger.rebind(res.peer_id, peer_id)
		_penalties.apply_box_state()
		_on_penalty_ledger_changed()


# Tears down host/client-side actor state for a peer whose skater is going
# away (disconnect or mid-game demote). Caller is responsible for any
# host-only side effects that happen *before* the skater is queue_freed
# (puck drop, pending-claim clear) — those need the live record.
func _despawn_skater_for_peer(peer_id: int) -> void:
	if _registry == null or not _registry.has(peer_id):
		return
	var record: PlayerRecord = _registry.get_record(peer_id)
	if puck != null and record.skater != null:
		puck.remove_skater_cooldown(record.skater)
	if _state_buffer_manager != null:
		_state_buffer_manager.remove_player(peer_id)
	# remove() queue_frees the controller, and the AI worker may be running
	# decide() on it right now — wait the batch out before it can be freed.
	_ai_coordinator.await_idle()
	_registry.remove(peer_id)


func sync_existing_players(player_data: Array) -> void:
	if _state_machine == null:
		# RPC arrived between scene-load and on_slot_assigned (which builds
		# _state_machine via _spawn_world). Stash; on_slot_assigned will flush
		# once the world is up. Without this the host record (only delivered
		# through this path) is silently dropped on clients.
		_pending_existing_players = player_data
		return
	for entry: Array in player_data:
		var peer_id: int = entry[0]
		# Idempotency backstop — see spawn_remote_skater. Skip any peer already
		# spawned so a redundant delivery never orphans an existing skater node.
		if _registry.has(peer_id):
			continue
		var team_slot: int = entry[1]
		var team_id: int = entry[2]
		var jersey_color: Color = entry[3]
		var helmet_color: Color = entry[4]
		var pants_color: Color = entry[5]
		var is_left: bool = entry[6] if entry.size() > 6 else true
		var p_name: String = entry[7] if entry.size() > 7 else "Player"
		var p_number: int = entry[8] if entry.size() > 8 else 10
		var attrs: PlayerAttributes
		if entry.size() > 14:
			attrs = PlayerAttributes.new(int(entry[9]), int(entry[10]), int(entry[11]),
					int(entry[12]), int(entry[13]), int(entry[14]))
		else:
			attrs = PlayerAttributes.neutral()
		var tape_code: int = int(entry[15]) if entry.size() > 15 else StickTapeConfig.DEFAULT_CODE
		NetworkManager.set_peer_tape_code(peer_id, tape_code)
		var face_code: int = int(entry[16]) if entry.size() > 16 else FaceConfig.DEFAULT_CODE
		NetworkManager.set_peer_face(peer_id, face_code)
		var gear_style: int = int(entry[17]) if entry.size() > 17 else GearStyleConfig.DEFAULT_CODE
		NetworkManager.set_peer_gear_style(peer_id, gear_style)
		NetworkManager.set_peer_title(peer_id, String(entry[ROSTER_TITLE])
				if entry.size() > ROSTER_TITLE and entry[ROSTER_TITLE] is String else "")
		NetworkManager.set_peer_poses(peer_id, int(entry[ROSTER_POSES])
				if entry.size() > ROSTER_POSES else FigurePoses.DEFAULT_CODE)
		var colors: Dictionary = TeamColorRegistry.get_colors(teams[team_id].color_slot, team_id)
		_state_machine.register_remote_assigned_player(peer_id, team_slot, team_id)
		_registry.spawn(peer_id, team_slot, teams[team_id],
				jersey_color, helmet_color, pants_color,
				colors.jersey_stripe, colors.gloves, colors.pants_stripe, colors.socks, colors.socks_stripe,
				colors.secondary, colors.text, colors.text_outline,
				is_left, p_name, false, p_number, attrs)
	# A puck already carried when we joined: install the carrier view the events
	# before our world existed could not, unless an event since has.
	var roster_carrier: int = roster_carrier_peer_id(player_data)
	if roster_carrier != -1 and puck_controller != null \
			and puck_controller.get_client_carrier_peer_id() == -1:
		_on_remote_carrier_changed(roster_carrier)
	# Client / spectator: registry is now populated with all players the host
	# knew about at the moment we joined. Open the replay file so subsequent
	# world-state broadcasts get recorded. Idempotent — short-circuits if a
	# previous sync already opened it.
	_open_replay_file_writer()
	# The ledger can land before the skaters it boxes are spawned.
	if _penalties != null:
		_penalties.apply_box_state()


func spawn_remote_skater(peer_id: int, team_slot: int, team_id: int,
		jersey_color: Color, helmet_color: Color, pants_color: Color,
		is_left_handed: bool, player_name: String, jersey_number: int = 10,
		attributes: PlayerAttributes = null, from_spectator: bool = false) -> void:
	if peer_id == NetworkManager.local_peer_id():
		return
	if _state_machine == null:
		# World not built yet (scene loading) — queue instead of dropping;
		# on_slot_assigned flushes once _spawn_world has run.
		_pending_remote_spawns.append([peer_id, team_slot, team_id,
				jersey_color, helmet_color, pants_color,
				is_left_handed, player_name, jersey_number, attributes, from_spectator])
		return
	# Idempotency guard. The game-start fan-out routes each peer through a single
	# channel (see _push_lobby_assignments_to_clients), so this should not fire
	# there — but it's a cheap backstop against any path that delivers a peer
	# twice (mid-game RPC races, future spawn sites). A second _registry.spawn
	# would overwrite _players[peer_id] and orphan the first skater node in the
	# scene tree as an uncontrolled phantom (host never hits this; clients would).
	if _registry.has(peer_id):
		return
	var colors: Dictionary = TeamColorRegistry.get_colors(teams[team_id].color_slot, team_id)
	_state_machine.register_remote_assigned_player(peer_id, team_slot, team_id)
	if from_spectator: _spectator_peers[peer_id] = true
	_registry.spawn(peer_id, team_slot, teams[team_id],
			jersey_color, helmet_color, pants_color,
			colors.jersey_stripe, colors.gloves, colors.pants_stripe, colors.socks, colors.socks_stripe,
			colors.secondary, colors.text, colors.text_outline,
			is_left_handed, player_name, false, jersey_number,
			attributes if attributes != null else PlayerAttributes.neutral())
	_spectator_peers.erase(peer_id)


# ── World Spawn ───────────────────────────────────────────────────────────────
func _spawn_world() -> void:
	# Reset host-tick telemetry baseline. Without this, the first tick after a
	# scene change records a huge gap (whatever wall time elapsed during the
	# scene transition) and pollutes the p95/p99 for the first second.
	_last_phys_tick_us = 0
	_has_box_score = false
	_seen_first_prep = false  # fresh world → next prep is the opening faceoff
	_ranked_match = false  # re-latches as players spawn (_on_registry_player_added)
	_peak_humans = 0
	_career_reported = false
	_state_machine = GameStateMachine.new()
	if not NetworkManager.pending_game_config.is_empty():
		var cfg: Dictionary = NetworkManager.pending_game_config
		_state_machine.apply_config(cfg.num_periods, cfg.period_duration, cfg.ot_enabled, cfg.ot_duration,
				cfg.get("rule_set", GameRules.DEFAULT_RULE_SET),
				cfg.get("team_size", GameRules.DEFAULT_TEAM_SIZE),
				cfg.get("fighting", GameRules.FIGHTING_ENABLED))
		var cfg_id: String = cfg.get("game_id", "")
		if cfg_id.is_empty() or ReplayFileRecorder.is_valid_game_id(cfg_id):
			_game_id = cfg_id
		else:
			push_warning("rejected game_id from config: %s" % cfg_id)
		NetworkManager.pending_game_config = {}
	# Free play / tutorial / drill sessions intentionally leave _game_id
	# empty (their pending config carries none) and downstream consumers
	# (ReplayFileWriter, CareerStatsReporter) treat empty as "don't record".
	# Lobby matches — online AND offline vs bots — always carry one.
	_spawner = ActorSpawner.new()
	_spawner.setup(get_tree().current_scene)
	_create_teams()
	goals = _spawner.find_goals()
	_assign_goals_to_teams()
	_spawn_puck()
	_spawn_goalies()
	_wire_subsystems()
	if NetworkManager.is_host:
		team_brains = [
				TeamBrain.new(0, _registry.team_id_by_peer, _registry.caps_by_peer,
						_state_machine.team_size, _registry.position_by_peer,
						_registry.bot_peers),
				TeamBrain.new(1, _registry.team_id_by_peer, _registry.caps_by_peer,
						_state_machine.team_size, _registry.position_by_peer,
						_registry.bot_peers),
		]
		for brain: TeamBrain in team_brains:
			brain.rule_set = _state_machine.rule_set
			brain.set_tactics(NetworkManager.team_options_of(
					brain.team_id, teams[brain.team_id].color_slot).tactics)
		_connect_goal_signals()


func _create_teams() -> void:
	var t0 := Team.new()
	t0.team_id = 0
	t0.color_slot = NetworkManager.pending_home_color_slot
	var t1 := Team.new()
	t1.team_id = 1
	t1.color_slot = NetworkManager.pending_away_color_slot
	teams = [t0, t1]


func _assign_goals_to_teams() -> void:
	for goal: HockeyGoal in goals:
		# facing=+1 → positive-Z end → Team 0 defends it
		# facing=-1 → negative-Z end → Team 1 defends it
		var defending_team_id: int = 0 if goal.facing == 1 else 1
		teams[defending_team_id].defended_goal = goal
		goal.defending_team_id = defending_team_id


func _connect_goal_signals() -> void:
	for team: Team in teams:
		team.defended_goal.goal_scored.connect(func() -> void: _phase_coord.on_goal_scored_into(team))


func _spawn_puck() -> void:
	var result: Dictionary = _spawner.spawn_puck_with_controller(NetworkManager.is_host)
	puck = result.puck
	puck_controller = result.controller
	puck.set_team_resolver(_resolve_skater_team_id)
	puck_controller.set_peer_id_resolver(_resolve_skater_peer_id)
	# team_id_by_skater dict is owned by PlayerRegistry, which doesn't
	# exist yet — wired in `_wire_subsystems` below.
	# Returns the registry's live cached list (rebuilt on roster change) —
	# building a fresh array per call allocated twice per physics tick.
	puck_controller.set_skater_getter(func() -> Array:
		return _registry.skaters() if _registry != null else [])
	# The live goalie list: the host's analytic drive detects goalie contact
	# through it, and the client's Phase-3 loose-puck prediction uses it for the
	# goalie prediction-STOP (dev shadow harnesses also probe through it).
	puck_controller.set_skater_resolver(func(peer_id: int) -> Skater:
		var record: PlayerRecord = _registry.get_record(peer_id) if _registry != null else null
		return record.skater if record != null else null)
	puck_controller.set_goalie_provider(func() -> Array:
		return goalies)
	puck_controller.puck_picked_up_by.connect(_on_server_puck_picked_up_by)
	puck_controller.puck_released_by_carrier.connect(_on_server_puck_released_by_carrier)
	puck_controller.puck_stripped_from.connect(_on_server_puck_stripped_from)
	puck_controller.puck_poke_checked_by.connect(_on_server_puck_poke_checked_by)
	puck_controller.puck_touched_while_loose.connect(_on_server_puck_touched_while_loose)
	puck_controller.puck_touched_by_goalie.connect(_on_puck_touched_by_goalie)
	if NetworkManager.is_host:
		# Pipes = miss for SOG purposes (NHL). Sound/VFX for the ping are wired
		# separately in _wire_sound_signals.
		puck.puck_touched_post.connect(_on_host_puck_touched_post)


func _spawn_goalies() -> void:
	# Basics tutorial teaches shot mechanics on an empty net with a shot-on-net
	# pass criterion (TutorialManager watches puck position post-release). Skip
	# goalie spawn so the net stays open; the rest of the rink wiring tolerates
	# empty goalies / goalie_controllers arrays.
	if NetworkManager.is_tutorial_mode \
			and not TutorialRegistry.wants_goalies(NetworkManager.tutorial_id):
		return
	# Drills that dress their own net (penalty spawns a lone reactive goalie,
	# accuracy a lone frozen one) skip the pair; a future drill played against
	# live nets can opt back in via the registry.
	if not NetworkManager.drill_id.is_empty() \
			and not DrillRegistry.wants_goalie_pair(NetworkManager.drill_id):
		return
	var result: Dictionary = _spawner.spawn_goalie_pair(puck, NetworkManager.is_host, goalie_skill_profile)
	goalies = [result.top_goalie as Goalie, result.bottom_goalie as Goalie]
	goalie_controllers = [result.top_controller, result.bottom_controller]
	result.top_controller.team_id = 1
	result.bottom_controller.team_id = 0
	teams[1].goalie_controller = result.top_controller
	teams[0].goalie_controller = result.bottom_controller
	for team_id: int in [0, 1]:
		var goalie: Goalie = result.bottom_goalie if team_id == 0 else result.top_goalie
		_dress_goalie(goalie, team_id)


# In his club's kit, with his own name and number on it.
func _dress_goalie(goalie: Goalie, team_id: int) -> void:
	goalie.apply_uniform(TeamColorRegistry.get_colors(teams[team_id].color_slot, team_id))
	var identity: Dictionary = _goalie_identity(team_id)
	goalie.apply_jersey_info(identity.name, identity.number)


func _goalie_identity(team_id: int) -> Dictionary:
	return NetworkManager.goalie_of(team_id, teams[team_id].color_slot)


func _calls_icing() -> bool:
	return _state_machine != null and _state_machine.rule_set == GameRules.RuleSet.NHL


func _wire_subsystems() -> void:
	_registry = PlayerRegistry.new()
	_registry.setup(_spawner, _state_machine, teams,
			get_puck, self, _on_player_spawned)
	# Hand the puck controller a live reference to the registry's
	# Skater -> team_id dict so its poke-check loop can do O(1) lookups
	# instead of going through a Callable that re-scans `_players`.
	if puck_controller != null:
		puck_controller.set_team_id_by_skater(_registry.team_id_by_skater)
	# Goalie controllers need to scan for opposing skaters near the puck for
	# the crease-jam butterfly trigger. Same Callable shape as the puck
	# controller's getter; the registry's live cached list observes roster
	# churn without rebuilding an array per call (this fired 3-5× per goalie
	# per physics tick under crease pressure).
	var goalie_skater_getter: Callable = func() -> Array:
		return _registry.skaters() if _registry != null else []
	for gc: GoalieController in goalie_controllers:
		gc.set_skater_getter(goalie_skater_getter)
		if gc is KeeperController:
			(gc as KeeperController).icing_getter = _calls_icing
		# Cover/freeze resolution is ruleset-split in _on_goalie_covered_puck:
		# NHL and ARCADE whistle a defensive-zone faceoff; OFF lets the
		# controller's own hold-and-release play it out.
		gc.puck_covered.connect(_on_goalie_covered_puck)
		# A client draws each goalie predicted on the render clock, against its
		# own world (#903, Scripts/networking/CLAUDE.md).
		if not NetworkManager.is_host and puck_controller != null and gc is KeeperController:
			(gc as KeeperController).predict_in(GameKeeperWorld.new(puck_controller, _registry))
	_roster_announcer = RosterAnnouncer.new(_registry.player_added, _registry.player_removed, is_spectator_peer)
	_pings = SmartPingCoordinator.new()
	_pings.setup(get_tree(), _registry, get_puck, _local_cursor_on_ice,
			get_puck_carrier_peer_id,
			func() -> int: return puck_controller.get_carrier_peer_id() \
					if puck_controller != null else -1,
			func(peer_id: int) -> bool: return not _ai_coordinator.is_excluded(peer_id))
	_pings.ordered.connect(_on_ping_ordered)
	_defensive_guide = DefensiveGuide.new()
	_defensive_guide.setup(get_tree(), _registry, _ai_coordinator.duties,
			_ai_coordinator.duties_revision, get_puck, _is_local_player_defending)
	_roster_announcer.announced.connect(roster_announced.emit)
	_registry.player_added.connect(_on_registry_player_added)
	# Replay file roster events — fire whenever the registry changes after
	# the writer is open. The initial roster is captured in the file header
	# so these handlers no-op until _open_replay_file_writer has run, which
	# is only after the registry's initial population (host_started /
	# sync_existing_players) — no double-fire risk.
	_registry.player_added.connect(_on_replay_player_joined_event)
	_registry.player_removed.connect(_on_replay_player_left_event)
	_registry.player_removed.connect(
			func(r: PlayerRecord) -> void: _tag_up_peers.erase(r.peer_id))

	_state_buffer_manager = StateBufferManager.new()
	_state_buffer_manager.setup(_registry, goalie_controllers)

	# Goal-replay cinematic: every peer has its own recorder ring-buffer and
	# driver so host and clients all see the same 8-second instant-replay.
	# Driver is a Node so GameManager owns add_child / queue_free; cinematic
	# logic (start/stop, signal wiring) lives in PhaseCoordinator.
	_recorder = ReplayRecorder.new()
	_recorder.setup()
	_goal_replay_driver = GoalReplayDriver.new()
	add_child(_goal_replay_driver)
	_highlights = HighlightStore.new()
	_highlight_capture.setup(_recorder, _highlights)
	_goal_replay_driver.replay_started.connect(_on_goal_replay_started_capture)
	_goal_replay_driver.taking_over.connect(goal_replay_taking_over.emit)
	_goal_replay_driver.replay_frame_changed.connect(goal_replay_frame_changed.emit)
	_goal_replay_driver.body_check_replayed.connect(replay_body_check.emit)
	_goal_replay_driver.boards_check_replayed.connect(play_boards_check)
	_post_game_replay_driver = PostGameReplayDriver.new()
	add_child(_post_game_replay_driver)
	_post_game_replay_driver.replay_frame_changed.connect(highlight_frame_changed.emit)
	_post_game_replay_driver.reel_stopped.connect(highlight_stopped.emit)
	# Intermission reel: loops the ended period's clips for the break's window
	# (the host's timer ends it), replay mode mirrored so every peer's reel
	# brackets together. Its start/stop also
	# flips _in_replay_locally (skip-vote gate), same as the goal cinematic.
	_intermission_replay_driver = PostGameReplayDriver.new()
	_intermission_replay_driver.use_shared_replay_mode = true
	add_child(_intermission_replay_driver)
	_intermission_replay_driver.reel_started.connect(_on_local_replay_started)
	_intermission_replay_driver.clip_started.connect(_on_intermission_clip_started)
	_intermission_replay_driver.reel_stopped.connect(_on_intermission_reel_stopped)
	_intermission_replay_driver.reel_stopped.connect(_on_local_replay_stopped)
	_intermission_replay_driver.replay_frame_changed.connect(highlight_frame_changed.emit)
	_intermission_replay_driver.reel_stopped.connect(highlight_stopped.emit)

	# Highlight GIF export. Built once and re-pointed at each match's live
	# cinematic; after the match the post-game screen saves stored plays through
	# it (save_highlight_gif). Neither reel is wired — the break is a fixed window
	# nobody should be spending on file management.
	if _highlight_clip_exporter == null:
		_highlight_clip_exporter = HighlightClipExporter.new()
		add_child(_highlight_clip_exporter)
		_highlight_clip_exporter.state_changed.connect(goal_clip_state_changed.emit)
		_highlight_clip_exporter.availability_changed.connect(goal_clip_available_changed.emit)
		_highlight_clip_exporter.export_finished.connect(goal_clip_export_finished.emit)
		_highlight_clip_exporter.stored_replay_taking_over.connect(_stop_post_game_reel)
		_highlight_clip_exporter.stored_replay_finished.connect(_start_post_game_replay)
		_highlight_clip_exporter.stored_replay_finished.connect(highlight_gif_saving_changed.emit)
		_highlight_clip_exporter.stored_replay_frame_changed.connect(highlight_frame_changed.emit)
		_highlight_clip_exporter.stored_replay_stopped.connect(highlight_stopped.emit)
		_highlight_clip_exporter.stored_replay_body_check.connect(replay_body_check.emit)
		_highlight_clip_exporter.stored_replay_boards_check.connect(play_boards_check)
		_highlight_clip_exporter.state_changed.connect(
				func(_state: HighlightClipExporter.State) -> void: highlight_gif_saving_changed.emit())
		_highlight_clip_exporter.set_goal_label_provider(
				func() -> String: return String(_pending_clip_meta.get("scorer_name", "")))
	# A server has no picture to capture.
	_highlight_clip_exporter.setup(
			null if NetworkManager.is_dedicated_server else _goal_replay_driver)

	_codec = WorldStateCodec.new()
	_codec.setup(_registry, _state_machine,
			get_puck, _get_puck_controller, _get_goalie_controllers, _state_buffer_manager)
	_codec.phase_changed.connect(_on_remote_phase_changed)
	_codec.game_over_triggered.connect(game_over.emit)
	_codec.period_synced.connect(period_synced.emit)
	_codec.clock_updated.connect(_on_clock_updated_externally)
	_codec.shots_on_goal_changed.connect(shots_on_goal_changed.emit)
	_codec.queue_depth_feedback.connect(NetworkManager.on_queue_depth_received)

	_shot_tracker = ShotOnGoalTracker.new()
	_shot_tracker.setup(_registry, _state_machine)
	_shot_tracker.shots_on_goal_changed.connect(shots_on_goal_changed.emit)

	_hit_tracker = HitTracker.new()
	_hit_tracker.setup(_registry)
	if _stick_ties != null:
		_stick_ties.clear()
	_stick_ties = StickTieTracker.new()
	_stick_ties.setup(_registry, func() -> Skater: return puck.carrier if puck != null else null)
	if _fights != null:
		_fights.clear()
	_grudges.clear()
	_fights = FightTracker.new()
	_fights.setup(_registry, NetworkManager.local_time,
			func() -> Skater: return puck.carrier if puck != null else null, _grudges)
	_fights.challenge_made.connect(_on_fight_challenge_made)
	_fights.challenge_lapsed.connect(_on_fight_challenge_lapsed)
	_fights.fight_started.connect(_on_fight_started)
	_fights.fight_won.connect(_on_fight_won)
	_fights.fights_over.connect(_on_fights_over)
	_fights.hunt_started.connect(_on_hunt_started)
	_fights.hunt_ended.connect(_on_hunt_ended)
	if _punches != null:
		_punches.clear()
	_punches = FightPunchJudge.new()
	_punches.setup(_fights.partner_of, NetworkManager.local_time)
	_punches.punch_landed.connect(_on_punch_landed)
	_hit_tracker.impact_landed.connect(_on_impact_landed)
	_hit_tracker.hit_credited.connect(_on_hit_credited)
	_highlight_spotter = HighlightSpotter.new()
	_highlight_spotter.setup(_registry, NetworkManager.local_time,
			func() -> Vector3: return puck.get_puck_position())
	_shot_tracker.shot_resolved.connect(_highlight_spotter.on_shot_resolved)
	_hit_tracker.impact_landed.connect(_highlight_spotter.on_check)
	_highlight_spotter.spotted.connect(_on_highlight_spotted)
	_penalties = PenaltyTracker.new()
	_penalties.setup(_registry, _state_buffer_manager, get_puck, _holding_team)
	_special_teams.setup(_registry)
	_penalties.foul_called.connect(_on_penalty_foul_called)
	_penalties.possession_whistle.connect(_on_penalty_possession_whistle)
	_penalties.ledger_changed.connect(_on_penalty_ledger_changed)
	_penalties.skater_boxed.connect(_on_skater_boxed)
	_penalties.skater_released.connect(_on_skater_released)
	_penalties.shot_staged.connect(_on_penalty_shot_staged)
	_penalties.shot_over.connect(_on_penalty_shot_over)
	_penalties.shot_missed.connect(_on_penalty_shot_missed)
	_penalties.penalty_assessed.connect(_on_penalty_assessed)
	_hit_tracker.opposing_contact.connect(_on_opposing_contact)
	if not _latest_penalty_wire.is_empty():
		_penalties.apply_remote(_latest_penalty_wire)

	# Host-only takeaway / giveaway / interception / faceoff-win attribution off
	# possession changes. Fed by the pickup and strip hooks below and by each
	# release from carry (_note_release_for_turnovers); a confirmed shot-on-goal
	# refreshes the shot window at the save, so the rebound stays covered past the
	# shot's flight.
	_turnover_tracker = TurnoverTracker.new()
	_turnover_tracker.setup(_registry)
	# The faceoff placement's draw-taker, which a boxed centre never is.
	_turnover_tracker.set_draw_taker_check(func(r: PlayerRecord) -> bool:
		return r.skater != null and r.skater.is_faceoff_center)
	_feat_tracker = FeatTracker.new()
	_feat_tracker.setup(_registry)
	_turnover_tracker.possession_won.connect(_feat_tracker.on_possession_won)
	_shot_tracker.shot_on_goal_recorded.connect(_turnover_tracker.note_shot)

	# Host-only advanced-stat attribution (analytics A1): per-player Corsi/Fenwick
	# off the same shot-event signals. Counters ride the normal stats broadcast.
	_advanced_stats_tracker = AdvancedStatsTracker.new()
	_advanced_stats_tracker.setup(_registry)
	_shot_tracker.shot_resolved.connect(_advanced_stats_tracker.on_shot_resolved)
	# A client's pushed copy belongs to the PREVIOUS match — drop it alongside the
	# fresh host-side buffer this re-wire creates.
	_client_shot_events.clear()

	# Host-only established-possession model (PossessionRules): turnover /
	# faceoff-win crediting and assist-chain breaks key off ESTABLISHMENT
	# (held the puck, or made a deliberate play), never off momentary
	# scramble touches. Fed by the pickup/release/strip hooks below.
	_possession_tracker = PossessionTracker.new()
	_possession_tracker.setup(_registry)
	_possession_tracker.possession_established.connect(_on_possession_established)
	# Catch-all stoppage flush: any phase that isn't live play resolves a
	# still-pending draw and drops pending hits/grace. Covers the paths that
	# don't go through _whistle_and_faceoff — the period horn and game over.
	# `phase_changed` is GameManager's own signal and GameManager is a
	# persistent autoload, so this connection survives across matches — unlike
	# the fresh-per-match collaborator signals wired above. `_wire_subsystems`
	# re-runs on every `_spawn_world` (boot free-play → hosted match, rematch,
	# offline restart), so guard against the duplicate connect. The handler
	# reads GameManager's live `_*_tracker` fields, which the surrounding
	# re-wire refreshes, so one persistent connection stays correct.
	if not phase_changed.is_connected(_on_stoppage_flush_stat_trackers):
		phase_changed.connect(_on_stoppage_flush_stat_trackers)

	_pickup_claim = PickupClaimResolver.new()
	_pickup_claim.setup(_registry, _state_buffer_manager, get_puck, _get_puck_controller)
	# Claim-vs-present-time pickup arbitration (see arbitrate_present_grab):
	# the present-time grant consults the pending lag-comp claim by stamp
	# instead of silently discarding it via the grant-path clear().
	if puck_controller != null:
		puck_controller.set_present_grab_arbiter(_pickup_claim.arbitrate_present_grab)

	_poke_claim = PokeClaimResolver.new()
	_poke_claim.setup(_registry, _state_buffer_manager, get_puck, _get_puck_controller)

	_stick_lift_claim = StickLiftClaimResolver.new()
	_stick_lift_claim.setup(_registry, _state_buffer_manager, get_puck, _get_puck_controller)

	_stick_tie_claim = StickTieClaimResolver.new()
	_stick_tie_claim.setup(_registry, _state_buffer_manager,
			func() -> StickTieTracker: return _stick_ties, _get_puck_controller)

	_hit_claim = HitClaimResolver.new()
	_hit_claim.setup(_registry, _state_buffer_manager, _hit_tracker, _get_puck_controller)

	_phase_coord = PhaseCoordinator.new()
	# The last snapshot broadcast can be a period older than the goal, so the host
	# captures one of its own at it. A client cannot build one, and its recording
	# has the broadcasts either side.
	var record_goal_frame: Callable = func(ts: float) -> void:
		var goal_frame: PackedByteArray = _codec.encode_world_state()
		if goal_frame.is_empty():
			return
		_recorder.record_frame(goal_frame, ts)
		# Also enqueue to the .mreplay file so the puck-in-net moment lands
		# in the recording deterministically — see ReplayFileRecorder
		# .force_frame for what the throttled path would capture instead.
		_replay_file.force_frame(ts, goal_frame, _live_phase())
	_phase_coord.setup(_state_machine, _registry, teams,
			get_puck, _get_goalie_controllers, _shot_tracker, _drop_puck_if_carried,
			_recorder, _goal_replay_driver, _codec,
			get_tree(), NetworkManager.is_host, record_goal_frame,
			_is_pregame_intro_faceoff)
	_phase_coord.goal_scored.connect(goal_scored.emit)
	_phase_coord.goal_credited.connect(_on_goal_credited)
	_phase_coord.goal_scored.connect(_on_goal_for_replay_event)
	_phase_coord.goal_scored.connect(_stash_goal_clip_meta)
	_phase_coord.goal_scored.connect(_trigger_scorer_celebration)
	_phase_coord.goal_scored.connect(_on_goal_resolve_faceoff)
	_phase_coord.goal_scored.connect(_on_goal_for_penalties)
	_phase_coord.faceoff_placement_starting.connect(_on_faceoff_placement_starting)
	_phase_coord.score_changed.connect(score_changed.emit)
	_phase_coord.phase_changed.connect(phase_changed.emit)
	# Record period-end markers into the .mreplay event stream (like goals) so the
	# offline viewer can tick each period boundary. Uses the GameManager-level
	# phase_changed so it fires on host (via _phase_coord) and client (via the
	# codec decode path) alike, matching the goal-event recording. Guarded because
	# phase_changed is GameManager's OWN signal (autoload, persists across
	# matches), unlike the _phase_coord signals above which are re-created each
	# _spawn_world — without the guard a second match double-connects.
	if not phase_changed.is_connected(_on_phase_changed_for_replay_event):
		phase_changed.connect(_on_phase_changed_for_replay_event)
	if not penalties_changed.is_connected(_record_penalties_for_replay):
		penalties_changed.connect(_record_penalties_for_replay)
	_phase_coord.period_break_started.connect(_on_period_break_for_intermission)
	_phase_coord.faceoff_prep_announced.connect(_on_faceoff_prep_announced_from_coord)
	_phase_coord.period_break_started.connect(period_break_started.emit)
	_phase_coord.replay_started.connect(replay_started.emit)
	_phase_coord.replay_stopped.connect(replay_stopped.emit)
	_phase_coord.period_synced.connect(period_synced.emit)
	_phase_coord.clock_updated.connect(_on_clock_updated_externally)
	_phase_coord.game_over.connect(game_over.emit)
	_phase_coord.stats_need_sync.connect(_sync_stats_to_clients)
	_phase_coord.faceoff_positions_ready.connect(NetworkManager.send_faceoff_positions)
	_phase_coord.goal_broadcast_needed.connect(NetworkManager.notify_goal_to_all)

	_swap_coord = SlotSwapCoordinator.new()
	_swap_coord.setup(_registry, _state_machine, teams)
	_swap_coord.stats_updated.connect(stats_updated.emit)
	_swap_coord.carrier_swap_needs_drop.connect(_drop_puck_if_carried)

	_telemetry = NetworkTelemetry.new()
	NetworkTelemetry.instance = _telemetry
	_net_session_reported = false
	_debug_overlay = NetworkDebugOverlay.new()
	add_child(_debug_overlay)
	shape_tally.reset()
	breakout_episodes.reset()
	shape_tally_armed = false
	# Dev-only surface: no overlay in a shipped build, so F6 can never arm the
	# per-tick sampling there (same gate NetworkDebugOverlay's toasts use).
	if OS.is_debug_build():
		_shape_overlay = ShapeDebugOverlay.new()
		add_child(_shape_overlay)
		_stick_overlay = StickDebugOverlay.new()
		add_child(_stick_overlay)

	var _home_c := TeamColorRegistry.get_colors(teams[0].color_slot, 0)
	var _away_c := TeamColorRegistry.get_colors(teams[1].color_slot, 1)
	team_colors_ready.emit(_home_c.primary, _home_c.secondary, _away_c.primary, _away_c.secondary)

	_wire_sound_signals()


# The net at the end of the rink `pos` is in shakes to a puck at `spd` into it.
func _shake_net_at(pos: Vector3, spd: float) -> void:
	for team: Team in teams:
		var goal: HockeyGoal = team.defended_goal
		if goal != null and goal.vfx != null and signf(goal.goal_line_z()) == signf(pos.z):
			goal.vfx.puck_struck_net(spd)


func _wire_sound_signals() -> void:
	# Per-game connections: puck / puck_controller / _phase_coord are recreated
	# each match by _spawn_world, so these always get freshly wired here.
	_phase_coord.goal_scored.connect(
		func(team: Team, _s: String, _a1: String, _a2: String) -> void:
			if CrowdReactionRules.sounds_horn(team.team_id):
				SoundManager.play_crowd(SoundManager.Sound.GOAL_HORN))
	if NetworkManager.is_host:
		puck.puck_hit_boards.connect(func() -> void:
			var spd: float = puck.contact_speed
			SoundManager.play_world(SoundManagerScript.board_contact_sound(puck.get_puck_position()), puck.get_puck_position(), _puck_speed_volume(spd), 0.05)
			puck.fire_board_impact_vfx(spd)
			puck_marked_boards.emit(puck.get_puck_position(), spd, puck.board_impact_speed)
			NetworkManager.send_board_hit_to_all(puck.get_puck_position(), spd, puck.board_impact_speed)
			_record_replay_audio_event("puck_boards", puck.get_puck_position(), spd))
		puck.puck_hit_goal_body.connect(func() -> void:
			var spd: float = puck.contact_speed
			SoundManager.play_world(SoundManager.Sound.PUCK_GOAL_BODY, puck.get_puck_position(), _puck_speed_volume(spd), 0.06)
			_shake_net_at(puck.get_puck_position(), spd)
			NetworkManager.send_goal_body_hit_to_all(puck.get_puck_position(), spd)
			_record_replay_audio_event("puck_goal_body", puck.get_puck_position(), spd))
		puck.puck_touched_loose.connect(func(s: Skater) -> void:
			var spd: float = puck.contact_speed
			var left_at: float = puck.linear_velocity.length()
			SoundManager.play_world(SoundManager.Sound.PUCK_DEFLECTION, puck.get_puck_position(), _puck_speed_volume(spd), 0.06, _deflection_pitch(left_at))
			NetworkManager.send_deflection_to_all(puck.get_puck_position(), spd, left_at)
			_record_replay_audio_event("puck_deflection", puck.get_puck_position(), spd,
					{"team": s.get_team_id()}))
		puck.puck_body_blocked.connect(func(s: Skater) -> void:
			var spd: float = puck.contact_speed
			SoundManager.play_world(SoundManager.Sound.PUCK_BODY_BLOCK, puck.get_puck_position(), _puck_speed_volume(spd), 0.07)
			NetworkManager.send_body_block_to_all(puck.get_puck_position(), spd)
			_record_replay_audio_event("puck_body_block", puck.get_puck_position(), spd,
					{"team": s.get_team_id()}))
		puck_controller.puck_stripped_from.connect(func(_pid: int, stripper: int) -> void:
			var spd: float = puck.linear_velocity.length()
			var pos: Vector3 = puck.get_puck_position()
			if puck_controller.stick_lift_forced_seconds() > 0.0:
				# Distinct stick-lift cue instead of the generic puck-strip thud.
				SoundManager.play_world(SoundManager.Sound.STICK_LIFT, pos, _puck_speed_volume(spd), 0.06)
				puck.fire_stick_lift_vfx()
				NetworkManager.send_stick_lift_to_all(pos, spd)
				_record_replay_audio_event("stick_lift", pos, spd)
			else:
				SoundManager.play_world(SoundManager.Sound.PUCK_STRIP, pos, _puck_speed_volume(spd), 0.06)
				NetworkManager.send_puck_strip_to_all(pos, spd)
				_record_replay_audio_event("puck_strip", pos, spd, {"team": _registry.resolve_team_id_for_peer(stripper)}))
	else:
		# Client-side predicted contact cues: the loose-puck prediction detects
		# post / net / board / goalie contacts analytically, so these fire the
		# same instant the host hears its own sim instead of waiting ~RTT for the
		# broadcast — which still arrives and is echo-suppressed via the
		# _local_*_cue_at stamps.
		puck_controller.predicted_post_contact.connect(
			func(pos: Vector3, spd: float) -> void:
				SoundManager.play_world(SoundManager.Sound.PUCK_POST, pos, _puck_speed_volume(spd) + _POST_SAVE_VOLUME_BUMP_DB, 0.04, _post_pitch(spd))
				if puck != null:
					puck.fire_post_ping_vfx(spd)
				post_struck.emit(pos, spd)
				_local_post_cue_at = NetworkManager.local_time())
		puck_controller.predicted_net_contact.connect(
			func(pos: Vector3, spd: float) -> void:
				SoundManager.play_world(SoundManager.Sound.PUCK_GOAL_BODY, pos, _puck_speed_volume(spd), 0.06)
				_shake_net_at(pos, spd)
				_local_net_cue_at = NetworkManager.local_time())
		puck_controller.predicted_board_contact.connect(
			func(pos: Vector3, spd: float) -> void:
				SoundManager.play_world(SoundManagerScript.board_contact_sound(pos), pos, _puck_speed_volume(spd), 0.05)
				if puck != null:
					puck.fire_board_impact_vfx(spd)
				_local_boards_cue_at = NetworkManager.local_time())
		puck_controller.predicted_goalie_contact.connect(
			func(pos: Vector3, spd: float) -> void:
				SoundManager.play_world(SoundManager.Sound.PUCK_GOALIE, pos, _puck_speed_volume(spd) + _PAD_SAVE_VOLUME_BUMP_DB, 0.05)
				goalie_stopped_puck.emit(pos, spd)
				_local_goalie_cue_at = NetworkManager.local_time())
		puck_controller.predicted_blade_touch.connect(
			func(pos: Vector3, spd: float, left_at: float) -> void:
				SoundManager.play_world(SoundManager.Sound.PUCK_DEFLECTION, pos, _puck_speed_volume(spd), 0.06, _deflection_pitch(left_at))
				_local_touch_cue_at = NetworkManager.local_time())
		puck_controller.announced_release_played.connect(
			func(releaser_peer_id: int, pos: Vector3, spd: float, is_slapper: bool) -> void:
				_play_shot_sound(pos, is_slapper, spd)
				_announced_shot_cue_by = releaser_peer_id
				_announced_shot_cue_at = NetworkManager.local_time())
		puck_controller.predicted_pickup.connect(
			func(carrier: Skater) -> void:
				_play_pickup_sound(carrier)
				_local_pickup_cue_at = NetworkManager.local_time())
		puck_controller.predicted_body_block.connect(
			func(pos: Vector3, spd: float) -> void:
				SoundManager.play_world(SoundManager.Sound.PUCK_BODY_BLOCK, pos, _puck_speed_volume(spd), 0.07)
				_local_block_cue_at = NetworkManager.local_time())
		puck_controller.predicted_lift.connect(
			func(pos: Vector3, spd: float) -> void:
				SoundManager.play_world(SoundManager.Sound.STICK_LIFT, pos, _puck_speed_volume(spd), 0.06)
				if puck != null:
					puck.fire_stick_lift_vfx()
				_local_lift_cue_at = NetworkManager.local_time())
		puck_controller.predicted_strip.connect(
			func(pos: Vector3, spd: float) -> void:
				SoundManager.play_world(SoundManager.Sound.PUCK_STRIP, pos, _puck_speed_volume(spd), 0.06)
				_local_strip_cue_at = NetworkManager.local_time())
	puck.puck_touched_goalie.connect(
		func(_g: Goalie) -> void:
			var spd: float = puck.contact_speed
			SoundManager.play_world(SoundManager.Sound.PUCK_GOALIE, puck.get_puck_position(), _puck_speed_volume(spd) + _PAD_SAVE_VOLUME_BUMP_DB, 0.05)
			goalie_stopped_puck.emit(puck.get_puck_position(), spd)
			_local_goalie_cue_at = NetworkManager.local_time()
			if NetworkManager.is_host:
				NetworkManager.send_goalie_hit_to_all(puck.get_puck_position(), spd)
				_record_replay_audio_event("puck_goalie", puck.get_puck_position(), spd))
	puck.puck_touched_post.connect(
		func() -> void:
			var spd: float = puck.contact_speed
			SoundManager.play_world(SoundManager.Sound.PUCK_POST, puck.get_puck_position(), _puck_speed_volume(spd) + _POST_SAVE_VOLUME_BUMP_DB, 0.04, _post_pitch(spd))
			puck.fire_post_ping_vfx(spd)
			post_struck.emit(puck.get_puck_position(), spd)
			_local_post_cue_at = NetworkManager.local_time()
			if NetworkManager.is_host:
				NetworkManager.send_post_hit_to_all(puck.get_puck_position(), spd)
				_record_replay_audio_event("puck_post", puck.get_puck_position(), spd))

	# Persistent connections: NetworkManager autoload + GameManager self-signals
	# survive across rematches; wire once.
	if _persistent_sound_signals_wired:
		return
	_persistent_sound_signals_wired = true
	NetworkManager.local_puck_pickup_confirmed.connect(_on_local_pickup_sound)
	NetworkManager.remote_carrier_changed.connect(_on_remote_carrier_sound)
	NetworkManager.goal_received.connect(
		func(team_id: int, _s0: int, _s1: int, _sn: String, _a1: String, _a2: String,
				_ts: float) -> void:
			if CrowdReactionRules.sounds_horn(team_id):
				SoundManager.play_crowd(SoundManager.Sound.GOAL_HORN))
	NetworkManager.board_hit_received.connect(
		func(pos: Vector3, spd: float, impact: float) -> void:
			puck_marked_boards.emit(pos, spd, impact)
			if _cue_is_echo(_local_boards_cue_at):
				return
			SoundManager.play_world(SoundManagerScript.board_contact_sound(pos), pos, _puck_speed_volume(spd), 0.05)
			if puck != null:
				puck.fire_board_impact_vfx(spd))
	NetworkManager.goal_body_hit_received.connect(
		func(pos: Vector3, spd: float) -> void:
			if _cue_is_echo(_local_net_cue_at):
				return
			SoundManager.play_world(SoundManager.Sound.PUCK_GOAL_BODY, pos, _puck_speed_volume(spd), 0.06)
			_shake_net_at(pos, spd))
	NetworkManager.post_hit_received.connect(
		func(pos: Vector3, spd: float) -> void:
			if _cue_is_echo(_local_post_cue_at):
				return
			SoundManager.play_world(SoundManager.Sound.PUCK_POST, pos, _puck_speed_volume(spd) + _POST_SAVE_VOLUME_BUMP_DB, 0.04, _post_pitch(spd))
			post_struck.emit(pos, spd)
			if puck != null:
				puck.fire_post_ping_vfx(spd))
	NetworkManager.goalie_hit_received.connect(
		func(pos: Vector3, spd: float) -> void:
			if _cue_is_echo(_local_goalie_cue_at):
				return
			SoundManager.play_world(SoundManager.Sound.PUCK_GOALIE, pos, _puck_speed_volume(spd) + _PAD_SAVE_VOLUME_BUMP_DB, 0.05)
			goalie_stopped_puck.emit(pos, spd))
	NetworkManager.deflection_received.connect(
		func(pos: Vector3, spd: float, left_at: float) -> void:
			if _own_touch_cue_is_echo(_local_touch_cue_at):
				return
			SoundManager.play_world(SoundManager.Sound.PUCK_DEFLECTION, pos, _puck_speed_volume(spd), 0.06, _deflection_pitch(left_at)))
	NetworkManager.body_block_received.connect(
		func(pos: Vector3, spd: float) -> void:
			if _own_touch_cue_is_echo(_local_block_cue_at):
				return
			SoundManager.play_world(SoundManager.Sound.PUCK_BODY_BLOCK, pos, _puck_speed_volume(spd), 0.07))
	NetworkManager.puck_strip_received.connect(
		func(pos: Vector3, spd: float) -> void:
			if _own_touch_cue_is_echo(_local_strip_cue_at):
				return
			SoundManager.play_world(SoundManager.Sound.PUCK_STRIP, pos, _puck_speed_volume(spd), 0.06))
	NetworkManager.body_check_landed.connect(_on_body_check_landed)
	NetworkManager.board_slam_received.connect(_on_board_slam_received)
	NetworkManager.smart_ping_requested.connect(_on_smart_ping_requested)
	NetworkManager.smart_ping_received.connect(_on_smart_ping_received)
	NetworkManager.defensive_duty_received.connect(_on_defensive_duty_received)
	NetworkManager.smart_ping_acknowledged.connect(_on_smart_ping_acknowledged)
	NetworkManager.stick_lift_received.connect(
		func(pos: Vector3, spd: float) -> void:
			if _own_touch_cue_is_echo(_local_lift_cue_at):
				return
			SoundManager.play_world(SoundManager.Sound.STICK_LIFT, pos, _puck_speed_volume(spd), 0.06)
			if puck != null:
				puck.fire_stick_lift_vfx())
	NetworkManager.nudge_received.connect(func(pos: Vector3) -> void: _play_nudge_cue(pos))
	NetworkManager.shot_sound_received.connect(
		func(pos: Vector3, is_slapper: bool, power: float, shooter_peer_id: int) -> void:
			if shooter_peer_id == _announced_shot_cue_by \
					and _own_touch_cue_is_echo(_announced_shot_cue_at):
				return
			_play_shot_sound(pos, is_slapper, power))
	# Period-end buzzer fires only when a period actually ends — END_OF_PERIOD for
	# regulation periods, GAME_OVER for the final one. (Not period_synced, which
	# re-emits on every FACEOFF_PREP, i.e. every faceoff including post-goal.)
	# Named + guarded so a rematch doesn't stack a second lambda on GameManager's
	# persistent phase_changed and double-fire the buzzer (see the note above).
	if not phase_changed.is_connected(_on_phase_changed_period_buzzer):
		phase_changed.connect(_on_phase_changed_period_buzzer)


func _on_phase_changed_period_buzzer(p: GamePhase.Phase) -> void:
	if p == GamePhase.Phase.END_OF_PERIOD or p == GamePhase.Phase.GAME_OVER:
		SoundManager.play_crowd(SoundManager.Sound.PERIOD_BUZZER)


func _on_local_pickup_sound(_settle_until_ms: int, _feed_packed: int) -> void:
	# The grant of a pin already heard: it lands inside the pin's own wait.
	if puck_controller != null and NetworkManager.local_time() - _local_pickup_cue_at \
			< puck_controller.provisional_window_s():
		_local_pickup_cue_at = -1000.0
		return
	var record := _registry.get_local() if _registry != null else null
	if record != null and record.skater != null:
		_play_pickup_sound(record.skater)


func _on_remote_carrier_sound(new_carrier_peer_id: int) -> void:
	if _registry == null:
		return
	var record: PlayerRecord = _registry.get_record(new_carrier_peer_id)
	if record != null and record.skater != null:
		_play_pickup_sound(record.skater)


# Louder the harder the catch: the puck's arrival speed in the carrier's frame.
func _play_pickup_sound(carrier: Skater) -> void:
	var speed: float = puck_controller.arrival_speed_for(carrier) if puck_controller != null else 0.0
	SoundManager.play_world(SoundManager.Sound.PUCK_PICKUP, carrier.global_position,
			SoundManagerScript.reception_volume_db(speed), 0.05)
	if NetworkManager.is_host:
		_record_replay_audio_event("puck_pickup", carrier.global_position, speed,
				{"team": carrier.get_team_id()})


# Host-only: shadow a transient audio/VFX event into the in-memory recorder
# AND the .mreplay file writer so both replay paths (post-goal cinematic +
# offline file viewer) can re-fire the sound/VFX at the right virtual time.
# Audio-only events use kind ∈ { puck_boards, puck_goal_body, puck_deflection,
# puck_body_block, puck_strip, puck_goalie, puck_post, puck_pickup, shot };
# body_check carries extra payload via _record_body_check_replay_event, and
# `highlight` (no sound) a save or hit worth showing again (_on_highlight_spotted).
#
# Reached from physics-tick paths, so this only stamps the raw fields into the
# preallocated queue (allocation-free apart from any caller-built `extra`
# literal); the Dictionary/JSON/RPC work runs in _drain_replay_event_queue
# during _process. Gates are evaluated HERE (see the queue doc at the vars).
func _record_replay_audio_event(kind: String, position: Vector3, speed: float,
		extra: Dictionary = _EMPTY_EXTRA) -> void:
	if not NetworkManager.is_host:
		return
	# Don't shadow live events into the replay buffer while a replay is
	# actively playing — the cinematic is the consumer, not the producer.
	# Same gate for GOAL_CELEBRATION: those events belong to live gameplay,
	# not the clip (which ends at the goal-moment frame).
	if NetworkManager.is_replay_mode() or _recorder_closed(NetworkManager.local_time()):
		return
	# Nothing consumes events (no recorder, no file, no clients to mirror to):
	# skip queueing entirely. Ordered so a live match (recorder always present)
	# short-circuits before the peers query.
	if _recorder == null and not _replay_file.is_open() \
			and NetworkManager.connected_peer_ids().is_empty():
		return
	if _replay_evt_count >= _REPLAY_EVENT_QUEUE_CAP:
		push_warning("Replay event queue full — dropping '%s'" % kind)
		return
	var i: int = _replay_evt_count
	_replay_evt_kinds[i] = kind
	_replay_evt_pos[i] = position
	_replay_evt_speed[i] = speed
	_replay_evt_ts[i] = NetworkManager.local_time()
	_replay_evt_to_file[i] = 1 if _replay_file.is_open() \
			and _replay_file.should_record(_live_phase()) else 0
	_replay_evt_extra[i] = extra
	_replay_evt_count += 1


# _process side of _record_replay_audio_event: builds each queued event's
# Dictionary (same field order as always — kind, pos, speed, then extras — so
# the JSON payload written to the .mreplay file is byte-for-byte what the
# synchronous path produced), feeds the in-memory recorder, the file writer,
# and the client mirror RPC. Also called before the writer closes so end-of-
# game events land in the file.
func _drain_replay_event_queue() -> void:
	if _replay_evt_count == 0:
		return
	for i: int in _replay_evt_count:
		var pos: Vector3 = _replay_evt_pos[i]
		var event: Dictionary = {
			"kind": _replay_evt_kinds[i],
			"pos": [pos.x, pos.y, pos.z],
			"speed": _replay_evt_speed[i],
		}
		var extra: Dictionary = _replay_evt_extra[i]
		for k: Variant in extra:
			event[k] = extra[k]
		var ts: float = _replay_evt_ts[i]
		if _recorder != null:
			_recorder.record_event(ts, event)
			_watch_highlight(ts, event)
		if _replay_evt_to_file[i] == 1:
			_replay_file.record_event(ts, JSON.stringify(event).to_utf8_buffer())
		# Mirror the event onto every client / spectator so their recorders see
		# the same timeline. Required for the goal-replay cinematic to use the
		# same scoring-touch anchor + adaptive clip start everywhere.
		NetworkManager.notify_replay_event_to_all(ts, event)
		_replay_evt_kinds[i] = ""
		_replay_evt_extra[i] = _EMPTY_EXTRA
	_replay_evt_count = 0


# Client / spectator side: host broadcast each event it recorded; we mirror
# it into our local recorder so our goal-replay clip carries the same
# timeline (scoring touch, pickup chain, audio cues). Same gates the host
# applies to its own recording — skip while a cinematic is already playing.
func _on_replay_event_received(host_ts: float, event: Dictionary) -> void:
	if _recorder == null:
		return
	if NetworkManager.is_replay_mode() or _recorder_closed(host_ts):
		return
	_recorder.record_event(host_ts, event)
	_watch_highlight(host_ts, event)
	# Persist into the client's own .mreplay file too — the writer isn't
	# host-gated, so a client recording needs these events as well as the frames
	# or it plays back silent.
	if _replay_file.should_record(_live_phase()):
		_replay_file.record_event(host_ts, JSON.stringify(event).to_utf8_buffer())


# Client / spectator side: the host mirrors its replay-mode flag here when its
# cinematic takes the world over (true, at its wipe's full cover) and when it
# leaves (false). The client's own GoalReplayDriver normally started already,
# off the GOAL_SCORED phase byte (_on_remote_phase_changed), so `true` starts it
# only when that byte was lost — the recorder already holds the clip and
# on_goal_received has set the defending-goal Z for the net cam. On `false` we
# end it behind its outgoing wipe so the client's
# replay ends in lockstep with the host (which only resumes broadcasting / advances to
# FACEOFF_PREP after its own cinematic finishes), instead of overrunning into
# the live faceoff data on its independent outro timer.
func _on_remote_replay_mode_changed(active: bool) -> void:
	if NetworkManager.is_host or _phase_coord == null:
		return
	if active:
		# Which cinematic depends on where the game is: a replay-mode edge
		# during the period break is the intermission reel (the host waits
		# INTERMISSION_SETTLE after the horn, so the END_OF_PERIOD phase byte
		# has long since landed here); any other edge is the post-goal
		# cinematic.
		if _state_machine != null \
				and _state_machine.current_phase == GamePhase.Phase.END_OF_PERIOD:
			_start_intermission_reel()
		elif _goal_replay_driver != null and not _goal_replay_driver.is_active():
			_phase_coord.start_goal_replay()
	else:
		if _goal_replay_driver != null:
			_goal_replay_driver.finish()
		if _intermission_replay_driver != null:
			_intermission_replay_driver.stop()


# ── Post-game highlight reel ──────────────────────────────────────────────────

# Stamp the goal credit + period onto the clip that is about to be captured
# for this goal (the cinematic starts a beat after the goal signal). Fires on
# every peer alongside the goal broadcast, so each peer's store copy carries
# the same meta the intermission band captions with.
func _stash_goal_clip_meta(scoring_team: Team, scorer_name: String,
		assist1_name: String, assist2_name: String) -> void:
	_pending_clip_meta = {
		"period": _state_machine.current_period if _state_machine != null else 0,
		"scoring_team_id": scoring_team.team_id,
		"scorer_name": scorer_name,
		"assist1_name": assist1_name,
		"assist2_name": assist2_name,
	}


# Whether this match's highlights are ever shown again. Free play is an endless
# sandbox with no breaks and no game-over screen, and drills run neither.
func _keeps_highlights() -> bool:
	return _highlights != null and not NetworkManager.is_free_play_mode \
			and not NetworkManager.is_drill_mode()


# A save or hit just put in the recorder, on every peer.
func _watch_highlight(ts: float, event: Dictionary) -> void:
	if not _keeps_highlights():
		return
	var highlight: Highlight = Highlight.from_event(event, ts)
	if highlight == null:
		return
	var by: String = _goalie_identity(clampi(highlight.team_id, 0, 1)).name \
			if highlight.type == Highlight.Type.SAVE else _name_of(highlight.by_peer)
	var team: int = clampi(highlight.team_id, 0, 1)
	var colors: Dictionary = TeamColorRegistry.get_colors(teams[team].color_slot, team)
	_highlight_capture.watch(highlight, {
		"stinger_primary": colors.primary,
		"stinger_secondary": colors.secondary,
		"period": _state_machine.current_period if _state_machine != null else 0,
		"by_name": by,
		"on_name": _name_of(highlight.on_peer),
	})


func _name_of(peer_id: int) -> String:
	var record: PlayerRecord = _registry.get_record(peer_id) if _registry != null else null
	return record.display_name() if record != null else ""


# Copy the just-started goal cinematic's clip into the store. Fires on every peer
# (each runs its own GoalReplayDriver).
func _on_goal_replay_started_capture() -> void:
	if _goal_replay_driver == null or not _keeps_highlights():
		return
	var clip: Dictionary = _goal_replay_driver.get_active_clip()
	clip.merge(_pending_clip_meta)
	_highlights.add(clip, Highlight.goal(clip.goal_ts, int(clip.scoring_team_id)))


func _schedule_post_game_replay() -> void:
	if _post_game_replay_driver == null or _highlights == null:
		return
	_post_game_replay_timer = get_tree().create_timer(GameRules.GAME_OVER_PRESENT_DELAY_S)
	_post_game_replay_timer.timeout.connect(_start_post_game_replay)


func _start_post_game_replay() -> void:
	_post_game_replay_timer = null
	# The game may have been reset (rematch / leave) during the delay. With nothing
	# to show, the frozen final frame stays behind the card.
	if _post_game_replay_driver == null or _highlights == null \
			or _highlights.is_empty():
		return
	if _codec == null or puck == null or _registry == null:
		return
	_post_game_replay_driver.setup(_codec, _registry, puck, goalie_controllers)
	_post_game_replay_driver.start(_highlights.reel())


func _stop_post_game_replay() -> void:
	_stop_post_game_reel()
	# A goal airing for its GIF holds the same actors the reel does.
	if _highlight_clip_exporter != null:
		_highlight_clip_exporter.cancel_stored()


func _stop_post_game_reel() -> void:
	if _post_game_replay_timer != null:
		if _post_game_replay_timer.timeout.is_connected(_start_post_game_replay):
			_post_game_replay_timer.timeout.disconnect(_start_post_game_replay)
		_post_game_replay_timer = null
	if _post_game_replay_driver != null:
		_post_game_replay_driver.stop()


# The plays the post-game screen offers to save, in the order they happened.
# Read-only HighlightStore entries.
func saved_highlight_clips() -> Array[Dictionary]:
	if _highlights == null:
		return []
	return _highlights.reel()


func can_save_highlight_gif() -> bool:
	return _highlight_clip_exporter != null and _highlight_clip_exporter.can_save_stored() \
			and not saved_highlight_clips().is_empty()


# Post-game "save this play": it airs again as its cinematic and is captured. The
# highlight reel plays on under the incoming wipe, steps aside at full cover
# (HighlightClipExporter.stored_replay_taking_over), and resumes when the play has
# aired (stored_replay_finished).
func save_highlight_gif(index: int) -> void:
	if not can_save_highlight_gif() or _codec == null or puck == null or _registry == null:
		return
	var clips: Array[Dictionary] = saved_highlight_clips()
	if index < 0 or index >= clips.size():
		return
	_highlight_clip_exporter.save_stored(
			clips[index], _codec, _registry.all(), puck, goalie_controllers)


# ── Intermission (between-period break presentation) ─────────────────────────
# INTERMISSION_SETTLE after the horn (the chyron + skate-off beat, and the window
# that lets clients see the END_OF_PERIOD phase byte first) the host picks the
# break's reel and its length, tells every peer, and each raises the band and
# its countdown. With a reel, the host then starts it: replay mode freezes the SM
# timer, and the host's end timer (or a unanimous skip vote) stops the reel, whose
# reel_stopped rolls the next period via GameStateMachine.finish_period_break.
# Without one, the band stands over the wide rink and the ice crew, and rides the
# SM's INTERMISSION_DURATION timer.

func _on_period_break_for_intermission(_duration: float) -> void:
	if _state_machine == null:
		return
	_skip_votes.clear()  # the break is a fresh skippable window
	if not NetworkManager.is_host:
		if not _early_intermission.is_empty():
			_on_remote_intermission.callv(_early_intermission)
		return
	_intermission_timer = get_tree().create_timer(GameRules.INTERMISSION_SETTLE, false)
	_intermission_timer.timeout.connect(_on_intermission_settle_elapsed)


# Host: the settle beat is over.
func _on_intermission_settle_elapsed() -> void:
	_intermission_timer = null
	# The break may have been cut short (reset / return-to-lobby) during the
	# settle beat.
	if not is_period_break() or _highlights == null:
		return
	var clips: Array[Dictionary] = _highlights.intermission_reel(_state_machine.current_period)
	var reel: Array[Highlight] = _plays_of(clips)
	var window_s: float = IntermissionReelRules.window_s(reel)
	_intermission_until = NetworkManager.local_time() + window_s
	NetworkManager.notify_intermission_to_all(window_s, reel)
	_present_intermission(window_s, clips)
	# Re-baseline the skip tally every peer's band shows.
	var total: int = _total_skip_voters()
	NetworkManager.notify_skip_replay_vote_to_all(0, total)
	skip_replay_vote_updated.emit(0, total)
	if _start_intermission_reel():
		_intermission_end_timer = get_tree().create_timer(window_s, false)
		_intermission_end_timer.timeout.connect(_end_intermission_replay)


static func _plays_of(clips: Array[Dictionary]) -> Array[Highlight]:
	var plays: Array[Highlight] = []
	for clip: Dictionary in clips:
		plays.append(clip.highlight)
	return plays


# Client: the host's break. A mid-game joiner may hold fewer of its clips, and
# loops those, or none, and watches the ice crew.
func _on_remote_intermission(window_s: float, types: PackedByteArray,
		times: PackedFloat64Array) -> void:
	if NetworkManager.is_host:
		return
	if not is_period_break() or _highlights == null:
		_early_intermission = [window_s, types, times]
		return
	_early_intermission = []
	_present_intermission(window_s, _highlights.matching(types, times))


# A peer that joins during a break takes what is left of it. Its reel, if any,
# is not started: it has none of the clips.
func _send_intermission_to_joiner(peer_id: int) -> void:
	var left_s: float = _intermission_until - NetworkManager.local_time()
	if NetworkManager.is_host and is_period_break() and left_s > 0.0:
		NetworkManager.notify_intermission_to(peer_id, left_s, _plays_of(_intermission_clips))


func _present_intermission(window_s: float, clips: Array[Dictionary]) -> void:
	_intermission_clips = clips
	intermission_started.emit(_state_machine.current_period, window_s)
	if clips.is_empty():
		intermission_idle_started.emit(window_s)
		_set_ice_cleared_for_crew(true)


# Loops this peer's clips of the break, until the host ends it: the host's end
# timer or a skip stops its own, and the mirrored replay mode every client's.
# False when there are none.
func _start_intermission_reel() -> bool:
	if _intermission_replay_driver == null or _intermission_clips.is_empty() \
			or _codec == null or puck == null or _registry == null:
		return false
	_show_all_skaters()
	_intermission_replay_driver.setup(_codec, _registry, puck, goalie_controllers)
	_intermission_replay_driver.start(_intermission_clips)
	return true


# Host: the window is up — stop the looping reel, whose reel_stopped handler
# advances to the next period's prep.
func _end_intermission_replay() -> void:
	_intermission_end_timer = null
	if _intermission_replay_driver != null and _intermission_replay_driver.is_active():
		_intermission_replay_driver.stop()


# External teardown (scene exit / reset / return-to-lobby). Suppresses the
# host's advance-on-stop: reel_stopped would otherwise run finish_period_break
# + phase-entry side effects against a world that is being torn down. The
# end-timer and skip-vote paths stop the driver directly and do advance.
var _suppress_intermission_advance: bool = false

func _stop_intermission_replay() -> void:
	_intermission_clips = []
	_intermission_until = 0.0
	if _intermission_timer != null:
		if _intermission_timer.timeout.is_connected(_on_intermission_settle_elapsed):
			_intermission_timer.timeout.disconnect(_on_intermission_settle_elapsed)
		_intermission_timer = null
	if _intermission_end_timer != null:
		if _intermission_end_timer.timeout.is_connected(_end_intermission_replay):
			_intermission_end_timer.timeout.disconnect(_end_intermission_replay)
		_intermission_end_timer = null
	if _intermission_replay_driver != null:
		_suppress_intermission_advance = true
		_intermission_replay_driver.stop()
		_suppress_intermission_advance = false


func _on_intermission_clip_started(clip: Dictionary) -> void:
	intermission_clip_started.emit(clip)


# ── Period-break bench hiding ────────────────────────────────────────────────
# During the skate-off, a skater that reaches its bench door "steps off the
# ice": near-door players would otherwise finish their short glide and stand
# frozen for the rest of the break. Derived locally on every peer from
# position alone (host-driven approaches land exactly on the door; client
# remotes interpolate onto it), so no wire change. The pass self-restores:
# any phase/replay-mode edge away from the live break (the reel repositions
# every body, the next prep teleports them) unhides everyone — with explicit
# unhides at reel start so bodies never miss the reel's first frame.

# Planar distance-to-door within which a skater is considered "through the
# bench door" (approaches target the door exactly; this absorbs interpolation
# residue on remote skaters).
const _BENCH_HIDE_DIST_SQ: float = 0.75 * 0.75
var _any_bench_hidden: bool = false

# The ice crew drives the whole sheet through a scoreless break, the creases
# included, so the nets, the goalies and the puck come off for it and are back
# for the next faceoff's prep. Drawing only, on this peer: all go on simulating.
func _set_ice_cleared_for_crew(cleared: bool) -> void:
	for goal: HockeyGoal in goals:
		if is_instance_valid(goal):
			goal.visible = not cleared
	for keeper: GoalieController in goalie_controllers:
		if keeper != null and is_instance_valid(keeper.goalie):
			keeper.goalie.visible = not cleared
	if is_instance_valid(puck):
		puck.visible = not cleared


func _update_period_break_hiding() -> void:
	if _registry == null or _state_machine == null:
		return
	var in_live_break: bool = \
			_state_machine.current_phase == GamePhase.Phase.END_OF_PERIOD \
			and not NetworkManager.is_replay_mode()
	if not in_live_break:
		if _any_bench_hidden:
			_show_all_skaters()
		return
	for peer_id: int in _registry.all():
		var record: PlayerRecord = _registry.get_record(peer_id)
		if record == null or record.skater == null or not record.skater.visible:
			continue
		var door: Vector3 = PlayerRules.bench_start_position(
				record.team.team_id, record.team_slot)
		var dx: float = record.skater.global_position.x - door.x
		var dz: float = record.skater.global_position.z - door.z
		if dx * dx + dz * dz < _BENCH_HIDE_DIST_SQ:
			record.skater.visible = false
			_any_bench_hidden = true


func _show_all_skaters() -> void:
	_any_bench_hidden = false
	if _registry == null:
		return
	for peer_id: int in _registry.all():
		var record: PlayerRecord = _registry.get_record(peer_id)
		if record != null and record.skater != null and not record.skater.in_box:
			record.skater.visible = true


# Fires when the reel stops: the host's end timer, skip-vote unanimity, or
# teardown. On the host the stop is what rolls the next period's faceoff prep
# (mirrors PhaseCoordinator._on_goal_replay_stopped).
func _on_intermission_reel_stopped() -> void:
	intermission_ended.emit()
	if not NetworkManager.is_host or _suppress_intermission_advance:
		return
	if _state_machine != null and _state_machine.finish_period_break() \
			and _phase_coord != null:
		_phase_coord.handle_phase_entered()


# Recorder-recording gate. The goal clip runs GoalReplayRules.POST_GOAL_TAIL
# past the goal-moment frame (PhaseCoordinator._mark_goal_moment) so
# the replay's slow motion lands on the puck in the net; the rest of
# GOAL_CELEBRATION is live play that doesn't belong in the clip.
func _recorder_closed(ts: float) -> bool:
	return is_in_goal_celebration() and _recorder != null and _recorder.past_goal_tail(ts)


# Public phase query for controllers (the AIController uses this to drop
# bot input during the celebration beat — bots coast on residual velocity
# instead of trying to play during a stopped puck).
func is_in_goal_celebration() -> bool:
	return _state_machine != null \
			and _state_machine.current_phase == GamePhase.Phase.GOAL_CELEBRATION


func _record_body_check_replay_event(checker_peer_id: int, victim: Skater,
		force: float, hit_dir: Vector3) -> void:
	var victim_peer_id: int = _registry.resolve_peer_id(victim) if _registry != null and victim != null else -1
	var checker_pos: Vector3 = Vector3.ZERO
	if _registry != null:
		var rec: PlayerRecord = _registry.get_record(checker_peer_id)
		if rec != null and rec.skater != null:
			checker_pos = rec.skater.global_position
	var extra: Dictionary = {
		"checker_peer_id": checker_peer_id,
		"victim_peer_id": victim_peer_id,
		"hit_dir": [hit_dir.x, hit_dir.y, hit_dir.z],
	}
	# Where it drove him into the boards, if it did: a viewer that seeks into
	# the reaction has no posed victim to read it off.
	if victim != null:
		var contact: Vector3 = BoardCheckRules.contact(victim.global_position, hit_dir)
		if contact != BoardCheckRules.NONE:
			extra[ReplayCrowdTrack.BOARD_CONTACT] = [contact.x, contact.y, contact.z]
	_record_replay_audio_event("body_check", checker_pos, force, extra)


func _on_highlight_spotted(highlight: Highlight, pos: Vector3) -> void:
	_record_replay_audio_event(Highlight.EVENT_KIND, pos, 0.0,
			highlight.to_event(NetworkManager.local_time()))


# Local peer is a spectator. Set the flag so HUD chrome can hide local-only
# elements, and mount a CameraDirector tracking the puck. No skater is
# created — the spectator renders the active 6 via the existing remote-controller
# path that all clients already use. The director owns broadcast / chase /
# free cameras and the input handlers that switch between them.
func _become_local_spectator() -> void:
	_is_local_spectator = true
	if _camera_director == null:
		_camera_director = CameraDirector.new()
		get_tree().current_scene.add_child(_camera_director)
		_camera_director.setup(
			func() -> Vector3:
				return puck.global_position if puck != null else Vector3.ZERO,
			func() -> Array[Skater]:
				var out: Array[Skater] = []
				if _registry == null:
					return out
				for record: PlayerRecord in _registry.all().values():
					if record != null and record.skater != null and is_instance_valid(record.skater):
						out.append(record.skater)
				return out)
		_camera_director.activate_initial()
	local_spectator_state_changed.emit(true)


func is_local_spectator() -> bool:
	return _is_local_spectator


func get_game_id() -> String:
	return _game_id


# The match as it stands, for a server to report when it ends.
func match_result() -> Dictionary:
	var result: Dictionary = {"game_id": _game_id, "version": BuildInfo.VERSION}
	if _state_machine != null:
		result["score"] = _state_machine.scores
		result["periods_played"] = _state_machine.current_period
		result["overtime"] = _state_machine.is_overtime()
		result["team_size"] = _state_machine.team_size
	return result


# Host-only accurate. Clients hold only the peers they saw demoted, so callers
# iterating peer IDs should be host-gated.
func is_spectator_peer(peer_id: int) -> bool:
	return _spectator_peers.has(peer_id)


func spectator_peer_count() -> int:
	return _spectator_peers.size()


# ── Mid-game spectator ↔ player swap ─────────────────────────────────────────
# Both directions branch out of `_on_slot_swap_requested` (host-only). The
# demote path despawns the skater everywhere via `notify_spectator_demoted`;
# the promote path spawns a fresh skater everywhere by reusing the
# spawn_remote_skater + assign_player_slot RPCs that mid-game joins use.

func _demote_player_to_spectator(peer_id: int) -> void:
	if _registry == null or not _registry.has(peer_id):
		return
	var record: PlayerRecord = _registry.get_record(peer_id)
	# Drop the puck before broadcasting so the carrier change goes out while
	# the controller still exists (mirrors on_player_disconnected). The
	# pending pickup claim self-cleans at apply time via registry lookup,
	# so no extra mirror-clear is needed here.
	if puck != null and puck.carrier == record.skater:
		puck.drop()
	NetworkManager.send_spectator_demoted_to_all(peer_id)


# Runs on every peer (host + clients) when a demotion is broadcast. Despawns
# the demoted peer's skater locally; the demoted peer additionally tears down
# its LocalController and mounts SpectatorCamera.
func _on_spectator_demoted_received(peer_id: int) -> void:
	var is_local_demote: bool = peer_id == NetworkManager.local_peer_id()
	if is_local_demote:
		# Stop input batches before the controller is queue_freed — the Callable
		# would otherwise reference a dead object.
		NetworkManager.set_input_batch_provider(Callable())
	# Marked before the despawn so RosterAnnouncer reads it as spectating, not leaving.
	_spectator_peers[peer_id] = true
	_drop_pending_spawns(peer_id)
	_despawn_skater_for_peer(peer_id)
	if is_local_demote:
		_become_local_spectator()


# Host-only. Spawns a skater for a peer that's currently a spectator and tells
# every peer to do the same (clients via spawn_remote_skater, the promoted peer
# via assign_player_slot). Validation is inline because `try_swap_slot` only
# operates on peers already in `_state_machine.players`.
func _promote_spectator_to_player(peer_id: int, new_team_id: int, new_slot: int) -> void:
	if _state_machine == null or _registry == null:
		return
	if new_team_id < 0 or new_team_id > 1:
		return
	if new_slot < 0 or new_slot >= _state_machine.team_size:
		return
	# Liveness guard: a swap-request RPC can still be in flight when the requesting
	# spectator disconnects. Without this the host would spawn + broadcast a skater
	# for a gone peer that no disconnect will ever clean up (phantom on all clients).
	if peer_id != NetworkManager.local_peer_id() and peer_id not in NetworkManager.connected_peer_ids():
		return
	for other_id: int in _state_machine.players:
		var p: Dictionary = _state_machine.players[other_id]
		if p.team_id == new_team_id and p.team_slot == new_slot:
			return
	# Don't promote into a slot held for a reconnecting player (see try_swap_slot).
	if _state_machine.is_slot_reserved(new_team_id, new_slot):
		return
	if _state_machine.count_players_on_team(new_team_id) >= _state_machine.team_size:
		return
	var is_local: bool = peer_id == NetworkManager.local_peer_id()
	if is_local and _is_local_spectator:
		# Host promoting itself: tear down the spectator camera before the
		# LocalController spawns its own camera.
		_teardown_spectator_camera()
	_spawn_player_and_broadcast(peer_id, new_team_id, new_slot,
			NetworkManager.get_peer_handedness(peer_id),
			NetworkManager.get_peer_name(peer_id),
			NetworkManager.get_peer_number(peer_id),
			is_local, true, true)
	# Cleared after the spawn so RosterAnnouncer reads it as a return, not a join.
	_spectator_peers.erase(peer_id)
	_start_at_bench(peer_id)
	if _drop_ins != null:
		_drop_ins.forget(peer_id)


# A skater who comes into a match under way comes off his bench. The host and the
# player's own machine both put him there, so the faceoff he is in time for skates
# him in from the same place on each.
func _start_at_bench(peer_id: int) -> void:
	var record: PlayerRecord = _registry.get_record(peer_id)
	if record == null or record.controller == null:
		return
	record.controller.teleport_to(PlayerRules.bench_start_position(
			record.team.team_id, record.team_slot), PlayerRules.bench_facing())


func _open_drop_ins() -> void:
	var sides: Array[int] = DropInSeats.BOTH_SIDES
	var is_closed: bool = not NetworkManager.pending_drop_in
	if tournament.is_active():
		sides = []
		is_closed = false
	elif NetworkManager.match_config != null:
		is_closed = not NetworkManager.match_config.late_joiners
		if NetworkManager.match_config.goes_on and not NetworkManager.match_config.open:
			sides = StandardGame.PARTY_SIDES
	_drop_ins = DropInSeats.new(_state_machine, sides, is_closed)
	_drop_ins.is_held = func(peer_id: int) -> bool: return _penalties.holds_in_seat(peer_id)
	_drop_ins.is_ready = NetworkManager.has_loaded_match
	_drop_ins.remove_bot = NetworkManager.send_bot_left
	_drop_ins.seat_player = _promote_spectator_to_player
	_drop_ins.move_player = _move_player
	_drop_ins.seat_bot = _seat_bot_for_leaver


func _teardown_spectator_camera() -> void:
	if _camera_director != null:
		_camera_director.teardown()
		_camera_director = null
	if _is_local_spectator:
		_is_local_spectator = false
		local_spectator_state_changed.emit(false)


# ── Vote-to-skip (goal replay + intermission) ────────────────────────────────
# Rocket-League-style unanimous skip over one host-owned tally scoped to "the
# current skippable window": the goal cinematic, or the between-period break
# (reel or not). The window opening clears the tally; a vote adds the peer and
# broadcasts the count; unanimity runs the window's end action
# (_end_skip_window). Clients mirror by stopping their own driver when they
# receive (N, N). In offline / free-play the local player is the only voter,
# so a single press instantly resolves to (1, 1) → end.

# Which peers have voted to skip the current window. Host-authoritative;
# cleared at every window open (goal replay start, break entry).
var _skip_votes: Dictionary[int, bool] = {}

func _on_local_replay_started() -> void:
	_in_replay_locally = true
	# A goal cinematic (or intermission reel) is a fresh skippable window.
	_skip_votes.clear()
	# Reset HUD prompt immediately. On the host this is also the first
	# authoritative broadcast of the voter total so clients see (0/N) right
	# when their own driver starts.
	if NetworkManager.is_host:
		var total: int = _total_skip_voters()
		NetworkManager.notify_skip_replay_vote_to_all(0, total)
		skip_replay_vote_updated.emit(0, total)


func _on_local_replay_stopped() -> void:
	_in_replay_locally = false


func request_local_skip_vote() -> void:
	if not _in_replay_locally and not is_period_break():
		return
	if NetworkManager.is_host:
		_register_skip_vote(NetworkManager.local_peer_id())
	else:
		NetworkManager.send_skip_replay_request()


# HUD entry point. Called from _unhandled_input when the player presses
# save_goal_clip during the goal cinematic or the post-game reel. Purely local
# — every peer captures its own view and writes its own file, so unlike the
# skip vote there is nothing here to agree on.
func request_goal_clip_export() -> void:
	if _highlight_clip_exporter != null:
		_highlight_clip_exporter.request_export()


func can_export_goal_clip() -> bool:
	return _highlight_clip_exporter != null and _highlight_clip_exporter.can_export()


func _on_remote_skip_replay_request(peer_id: int) -> void:
	_register_skip_vote(peer_id)


func _on_rematch_vote_requested(peer_id: int, vote: int) -> void:
	if RematchVoteRules.accepts_remote_vote(vote,
			_live_phase() == GamePhase.Phase.GAME_OVER, is_spectator_peer(peer_id)):
		NetworkManager.relay_rematch_vote(peer_id, vote)


# Host-only: add the vote to the window tally, broadcast it, and end the
# window at unanimity. Late votes (window closed before the RPC landed) are
# dropped silently — broadcasting (0, total) would reset client HUDs that are
# already transitioning to FACEOFF. Bots aren't in connected_peer_ids() so
# they never count toward the total; spectators do (they have an ENet
# connection).
func _register_skip_vote(peer_id: int) -> void:
	if not NetworkManager.is_host or not _is_skip_window_open():
		return
	_skip_votes[peer_id] = true
	var current: int = _skip_votes.size()
	var total: int = _total_skip_voters()
	NetworkManager.notify_skip_replay_vote_to_all(current, total)
	skip_replay_vote_updated.emit(current, total)
	if current >= total:
		_end_skip_window()


func _is_skip_window_open() -> bool:
	if _goal_replay_driver != null and _goal_replay_driver.is_active():
		return true
	if _intermission_replay_driver != null and _intermission_replay_driver.is_active():
		return true
	return is_period_break()


# The unanimity action for whichever window is open. Ending a driver runs
# its normal end flow (goal replay → outgoing wipe → post-goal advance via
# PhaseCoordinator; intermission reel → finish_period_break via reel_stopped);
# a reel-less break has no driver, so the break is finished directly.
func _end_skip_window() -> void:
	if _goal_replay_driver != null and _goal_replay_driver.is_active():
		_goal_replay_driver.finish()
		return
	if _intermission_replay_driver != null and _intermission_replay_driver.is_active():
		_intermission_replay_driver.stop()
		return
	if _state_machine != null and _state_machine.finish_period_break() \
			and _phase_coord != null:
		_phase_coord.handle_phase_entered()


# Client-side handler for the host's tally broadcast. Forwards to HUD via the
# local signal; on unanimity, also ends the local driver so every peer leaves
# the cinematic at the same wall-clock moment. finish() / stop() no-op on
# whichever driver isn't running.
func _on_remote_skip_replay_vote(current: int, total: int) -> void:
	if NetworkManager.is_host:
		return  # host emits locally in _register_skip_vote
	skip_replay_vote_updated.emit(current, total)
	if total > 0 and current >= total:
		if _goal_replay_driver != null:
			_goal_replay_driver.finish()
		if _intermission_replay_driver != null:
			_intermission_replay_driver.stop()


func _total_skip_voters() -> int:
	var local_voters: int = 0 if NetworkManager.is_dedicated_server else 1
	return local_voters + NetworkManager.connected_peer_ids().size()


# ── Replay file recording ────────────────────────────────────────────────────
# ReplayFileRecorder owns the writer and the throttle; what stays here is the
# file's CONTENT — the header, the footer and the event payloads, all built from
# the roster, the state machine and the shot log this file owns.
func _open_replay_file_writer() -> void:
	# A server's disk goes when its match does.
	if NetworkManager.is_dedicated_server:
		return
	_replay_file.open(_game_id, _build_replay_header(), tournament.kept_game_ids())


func _close_replay_file_writer() -> void:
	if not _replay_file.is_open():
		return
	# Queued-but-undrained events (final horn, OS window close) must reach the
	# writer before its worker drains for the last time.
	_drain_replay_event_queue()
	_replay_file.close(_build_replay_footer())


# Rematch path: close the current .mreplay (writes its footer with the
# previous game's final scores) and open a new one against new_game_id so
# the rematch lands in a separate file. Empty new_game_id (offline /
# tutorial / recording disabled) is a no-op — there's no writer to roll.
# Note: between the host's notify_reset_to_all and the client receiving
# it, a couple of post-reset world-state frames may land in the OLD file
# instead of the new one. They're recorded with reset state (0-0, period
# 1) and show up as a brief "score-reset glitch" at the very end of the
# old file's playback. Acceptable for v1; the alternative is throttling
# host broadcasts during rollover, which adds complexity for marginal
# benefit.
func _rollover_replay_file_to(new_game_id: String) -> void:
	if new_game_id.is_empty():
		return
	if not ReplayFileRecorder.is_valid_game_id(new_game_id):
		push_warning("rejected new_game_id: %s" % new_game_id)
		return
	_close_replay_file_writer()
	_replay_file.reset_phase()
	_game_id = new_game_id
	_open_replay_file_writer()


# The .mreplay's per-player record. Re-exported from ReplayFileRecorder so the
# viewer-side decode and its test keep one name to point at.
static func replay_roster_entry(record: PlayerRecord) -> Dictionary:
	return ReplayFileRecorder.roster_entry(record)


# Roster captured at game-start; mid-game joiners aren't in here but the viewer
# can still observe them appearing in later world-state packets.
func _build_replay_header() -> Dictionary:
	var roster: Array[Dictionary] = []
	if _registry != null:
		for peer_id: int in _registry.all():
			var entry: Dictionary = replay_roster_entry(_registry.get_record(peer_id))
			entry["is_local"] = peer_id == NetworkManager.local_peer_id()
			roster.append(entry)
	return {
		"game_id": _game_id,
		"started_at": Time.get_unix_time_from_system(),
		"build_version": BuildInfo.VERSION,
		"num_periods": _state_machine.num_periods if _state_machine != null else GameRules.NUM_PERIODS,
		"period_duration": _state_machine.period_duration if _state_machine != null else GameRules.PERIOD_DURATION,
		"ot_enabled": _state_machine.ot_enabled if _state_machine != null else GameRules.OT_ENABLED,
		"rule_set": _state_machine.rule_set if _state_machine != null else GameRules.DEFAULT_RULE_SET,
		"team_size": _state_machine.team_size if _state_machine != null else GameRules.DEFAULT_TEAM_SIZE,
		"home_color_slot": NetworkManager.pending_home_color_slot,
		"away_color_slot": NetworkManager.pending_away_color_slot,
		"goalies": [_goalie_identity(0), _goalie_identity(1)] if teams.size() == 2 else [],
		"recorded_by_peer_id": NetworkManager.local_peer_id(),
		"roster": roster,
	}


func _build_replay_footer() -> Dictionary:
	var footer: Dictionary = {}
	if _state_machine != null:
		footer["final_score_home"] = _state_machine.scores[0]
		footer["final_score_away"] = _state_machine.scores[1]
		# Period-by-period scores, same shape the scoreboard / career screen use:
		# [[home p1, p2, …], [away p1, p2, …]]. Lets the local replay browser draw
		# the period breakdown without any backend.
		footer["period_scores"] = _state_machine.period_scores
	# Per-player box score, keyed by peer_id so the browser can join it to the
	# header roster for names. Every peer has all players' stats (the live
	# scoreboard renders from the same broadcast), so this is complete on any
	# recording peer. Mirrors career_stats columns minus the career-only fields.
	var players: Array[Dictionary] = []
	if _registry != null:
		for peer_id: int in _registry.all():
			var r: PlayerRecord = _registry.get_record(peer_id)
			if r == null or r.stats == null:
				continue
			players.append({
				"peer_id": peer_id,
				"team_id": r.team.team_id if r.team != null else 0,
				"goals": r.stats.goals,
				"assists": r.stats.assists,
				"shots_on_goal": r.stats.shots_on_goal,
				"hits": r.stats.hits,
				"shots_blocked": r.stats.shots_blocked,
				"hits_taken": r.stats.hits_taken,
				"takeaways": r.stats.takeaways,
				"giveaways": r.stats.giveaways,
				"faceoff_wins": r.stats.faceoff_wins,
				"faceoff_losses": r.stats.faceoff_losses,
				"toi_seconds": roundi(r.stats.toi_seconds),
			})
	footer["players"] = players
	# Shot log (analytics B1), so a .mreplay is SELF-CONTAINED for the post-game
	# analytics views: the shot map and the tape regenerate from this and the box
	# score above without any backend. That matters most exactly where
	# the backend isn't available: stat sharing off, Steam signed out, or a game
	# that simply failed to upload. Host-only, like the Supabase batch.
	var shot_rows: Array = []
	if _advanced_stats_tracker != null:
		shot_rows = ShotEvent.encode_list(_advanced_stats_tracker.get_shot_events())
	footer["shot_events"] = shot_rows
	# Roster size, so the browser can badge the mode without the backend.
	footer["team_size"] = _state_machine.team_size if _state_machine != null else 0
	footer["ended_at"] = Time.get_unix_time_from_system()
	return footer


# Goals don't appear in the world-state packet (they're broadcast via the
# notify_goal RPC on a separate channel), so the viewer has no way to render
# the goal banner / jump-to-goal buttons unless we capture them as events
# alongside the frame stream. Fires on every peer when phase_coord re-emits
# goal_scored locally — host detects + emits, clients receive notify_goal +
# emit. JSON payload because goals are infrequent (~10/game) and the field
# set is small enough that the byte overhead doesn't matter.
func _on_goal_for_replay_event(scoring_team: Team, scorer: String,
		assist1: String, assist2: String) -> void:
	if not _replay_file.is_open() or _state_machine == null:
		return
	var ts: float = NetworkManager.local_time() if NetworkManager.is_host \
			else NetworkManager.estimated_host_time()
	var payload: PackedByteArray = JSON.stringify({
		"kind": "goal",
		"scoring_team_id": scoring_team.team_id,
		"score0": _state_machine.scores[0],
		"score1": _state_machine.scores[1],
		"period": _state_machine.current_period,
		"scorer": scorer,
		"assist1": assist1,
		"assist2": assist2,
	}).to_utf8_buffer()
	_replay_file.record_event(ts, payload)


# Record the phase edges the .mreplay viewer cannot read off a frame it has
# seeked past (ReplayCrowdTrack.phase_kinds): a period's end, which is also the
# timeline's tick, the game's end, and a fight's start and end. current_period
# at a period's end is the period that just ended. Recorded on every peer, like
# goals.
func _on_phase_changed_for_replay_event(new_phase: GamePhase.Phase) -> void:
	# ReplayPenaltyTrack runs a snapshot's clocks down by the game clock, which
	# only holds within one stretch of play.
	if new_phase == GamePhase.Phase.PLAYING:
		_record_penalties_for_replay()
	var was_fighting: bool = _replay_event_fighting
	_replay_event_fighting = new_phase == GamePhase.Phase.FIGHT
	if not _replay_file.is_open() or _state_machine == null:
		return
	var ts: float = NetworkManager.local_time() if NetworkManager.is_host \
			else NetworkManager.estimated_host_time()
	for kind: String in ReplayCrowdTrack.phase_kinds(new_phase, was_fighting):
		_replay_file.record_event(ts, JSON.stringify({
			"kind": kind,
			"period": _state_machine.current_period,
		}).to_utf8_buffer())


# The penalty ledger rides a reliable channel of its own, not the world state,
# so the viewer only has what is written here. Recorded on every peer.
func _record_penalties_for_replay() -> void:
	if not _replay_file.is_open() or _state_machine == null or _penalties == null:
		return
	var ts: float = NetworkManager.local_time() if NetworkManager.is_host \
			else NetworkManager.estimated_host_time()
	_replay_file.record_event(ts, JSON.stringify(ReplayPenaltyTrack.event(
			_penalties.ledger, _state_machine.current_period,
			_state_machine.time_remaining)).to_utf8_buffer())


# Roster events for the .mreplay viewer. Header captures the initial roster;
# these fire only for mid-game changes (joins, demotes, promotes,
# disconnects) so the viewer can spawn / despawn actors instead of leaving
# them stuck or invisible. The recorder is closed during the initial
# registry-population pass (it opens AFTER the registry stabilizes), so the
# `is_open()` guard naturally suppresses the initial spawns.
func _on_replay_player_joined_event(record: PlayerRecord) -> void:
	if not _replay_file.is_open():
		return
	var ts: float = NetworkManager.local_time() if NetworkManager.is_host \
			else NetworkManager.estimated_host_time()
	var entry: Dictionary = replay_roster_entry(record)
	entry["kind"] = "player_joined"
	var payload: PackedByteArray = JSON.stringify(entry).to_utf8_buffer()
	_replay_file.record_event(ts, payload)


func _on_replay_player_left_event(record: PlayerRecord) -> void:
	if not _replay_file.is_open():
		return
	var ts: float = NetworkManager.local_time() if NetworkManager.is_host \
			else NetworkManager.estimated_host_time()
	var payload: PackedByteArray = JSON.stringify({
		"kind": "player_left",
		"peer_id": record.peer_id,
	}).to_utf8_buffer()
	_replay_file.record_event(ts, payload)


# Common path shared by every host-side player-spawn site:
#   - register the slot in the state machine
#   - send_slot_assignment to the joining peer (skipped if the peer is the
#     local host, who already has its slot)
#   - broadcast spawn_remote_skater to all peers (handler short-circuits
#     for the local peer) — unless `broadcast` is false
#   - _registry.spawn locally
#
# `broadcast` defaults true (mid-game join, where existing clients learn the
# new peer only through this broadcast). The game-start lobby push passes false
# because it fans the full roster out through a single sync_existing_players
# instead — broadcasting there would double-deliver and orphan phantom skaters.
#
# Returns the resolved colors dict so callers can reuse it for adjacent
# bookkeeping. Adjacent RPCs that vary by call site (send_join_in_progress,
# send_sync_existing_players, spectator-camera teardown) stay inline at
# the caller — this helper owns only the shared shape.
func _spawn_player_and_broadcast(peer_id: int, team_id: int, team_slot: int,
		is_left: bool, p_name: String, p_number: int, is_local: bool,
		broadcast: bool = true, from_spectator: bool = false,
		stats: PlayerStats = null) -> Dictionary:
	var team: Team = teams[team_id]
	var colors: Dictionary = TeamColorRegistry.get_colors(team.color_slot, team_id)
	var attrs: PlayerAttributes = NetworkManager.get_peer_attributes(peer_id)
	_state_machine.register_remote_assigned_player(peer_id, team_slot, team_id)
	if not is_local:
		NetworkManager.send_slot_assignment(peer_id, team_slot, team_id,
				colors.jersey, colors.helmet, colors.pants)
	if broadcast:
		NetworkManager.send_spawn_remote_skater(peer_id, team_slot, team_id,
				colors.jersey, colors.helmet, colors.pants, is_left, p_name, p_number, attrs, from_spectator)
	_registry.spawn(peer_id, team_slot, team,
			colors.jersey, colors.helmet, colors.pants,
			colors.jersey_stripe, colors.gloves, colors.pants_stripe,
			colors.socks, colors.socks_stripe,
			colors.secondary, colors.text, colors.text_outline,
			is_left, p_name, is_local, p_number, attrs, stats)
	return colors


func _spawn_local(peer_id: int, team_slot: int, team: Team) -> void:
	var colors: Dictionary = TeamColorRegistry.get_colors(team.color_slot, team.team_id)
	_registry.spawn(peer_id, team_slot, team,
			colors.jersey, colors.helmet, colors.pants,
			colors.jersey_stripe, colors.gloves, colors.pants_stripe, colors.socks, colors.socks_stripe,
			colors.secondary, colors.text, colors.text_outline,
			NetworkManager.local_is_left_handed, NetworkManager.local_player_name, true,
			NetworkManager.local_jersey_number,
			NetworkManager.get_peer_attributes(peer_id))


# ── Spawn wire-up (callback invoked by PlayerRegistry after spawn) ───────────
func _on_player_spawned(record: PlayerRecord) -> void:
	# Machine-authority flags for the body-check transfer gate (Lever D). Set once
	# here where the registry record + NetworkManager are in scope, so Skater never
	# reaches into an autoload itself.
	record.skater.is_host_machine = NetworkManager.is_host
	record.skater.is_local_skater = record.is_local
	record.awaits_stats = not NetworkManager.is_host
	# The analytic skater-vs-goalie body block reads his gear as the stick does,
	# less his stick; empty until goalies exist (tutorial dummy / test), so the
	# block no-ops there.
	record.skater.set_goalie_boxes_provider(get_goalie_body_boxes)
	record.controller.net_peer_id = record.peer_id
	if record.is_local:
		var local_ctrl: LocalController = record.controller as LocalController
		local_ctrl.set_goal_context(
				teams[0].defended_goal, teams[1].defended_goal,
				_get_puck_carrier_team_id, get_puck_carrier)
		local_ctrl.puck_release_requested.connect(_on_puck_release_requested)
		local_ctrl.nudge_requested.connect(_on_nudge_requested)
		local_ctrl.hit_received.connect(func(impulse: Vector3) -> void:
			local_player_hit.emit(impulse.length())
			# Victim Δv scale (m/s), the same magnitude the stagger keys off:
			# ~0.6 stagger floor, ~1.35 a full check, ~1.8 a knockdown, up to ~3.1
			# maximal (BodyCheckRules). Kick the camera along the shove, from nothing
			# at a sub-stagger bump up to full by a knockdown.
			local_player_impact.emit(impulse, clampf((impulse.length() - 0.6) / 1.5, 0.0, 1.0)))
		NetworkManager.set_input_batch_provider(local_ctrl.fill_input_batch)
		local_ctrl.set_forecasts_provider(_remote_forecasts)
	# AI bots release shots through the same signal as humans, but they live
	# only on the host (record.is_local is false). Without this connection
	# the wrister state machine transitions to FOLLOW_THROUGH but the puck
	# never leaves the blade — _do_release emits puck_release_requested
	# into the void.
	if record.is_bot:
		record.controller.puck_release_requested.connect(_on_puck_release_requested)
		record.controller.nudge_requested.connect(_on_nudge_requested)
	# Remote human on the host: its RemoteController runs the shot state machine from
	# the replayed input stream and computes a host-derived shot, emitting
	# puck_release_requested. This is the ONLY path that fires a remote human's shot —
	# there is no shot RPC; the host derives and fires it from the inputs it replays.
	if NetworkManager.is_host and not record.is_local and not record.is_bot:
		# Shot Power Sensitivity the client sent at join — the host fires this
		# player's wrister at the same power their own client predicted.
		record.controller.net_shot_power_sensitivity = \
				NetworkManager.get_peer_shot_sensitivity(record.peer_id)
		record.controller.puck_release_requested.connect(
				_on_remote_derived_release.bind(record.peer_id))
		record.controller.nudge_requested.connect(
				_on_remote_derived_nudge.bind(record.peer_id))
		# The deflection one-timer (release without possession) rides the same
		# input stream: it fires on the tick the host's own sim lands the swing,
		# and the shooter's view of the puck is reconstructed by the lead rewind
		# below rather than sent over the wire.
		var remote_ctrl: RemoteController = record.controller as RemoteController
		if remote_ctrl != null:
			remote_ctrl.set_puck_history_provider(_sample_puck_at)
			remote_ctrl.one_timer_release_requested.connect(
					_on_remote_derived_one_timer.bind(record.skater, record.peer_id))
			remote_ctrl.one_timer_trap_requested.connect(
					_on_one_timer_trap_requested.bind(record.skater))
	if record.is_local or record.is_bot:
		record.controller.one_timer_release_requested.connect(
				_on_one_timer_release_requested.bind(record.skater))
		record.controller.one_timer_trap_requested.connect(
				_on_one_timer_trap_requested.bind(record.skater))
	var pid: int = record.peer_id
	record.skater.body_checked_player.connect(
		func(v: Skater, f: float, d: Vector3) -> void: _on_hit_landed(pid, v, f, d)
	)
	record.controller.crashed_into_boards.connect(
			_on_skater_crashed_into_boards.bind(pid, record.skater, record.is_local))
	# Impact sound + replay recording are NOT driven here — they fire from
	# the host-authoritative body_check_landed broadcast (_on_body_check_landed)
	# once the contact validates (HitTracker.impact_landed), so they read
	# identically on every client AND the replay captures only the credited,
	# deduped hits that actually played (not this raw per-contact signal). This
	# closure only routes the contact into the credit/claim path
	# (_on_hit_landed → HitClaimResolver).
	if NetworkManager.is_host:
		# NHL delayed offside: a check on the defending carrier can end it
		# (Rule 83.3) — see notify_offside_contact. Host-only: the host
		# simulates every skater, so this fires reliably for any pair regardless
		# of who's local, unlike prediction-only contact events.
		record.skater.body_checked_player.connect(
			func(v: Skater, _f: float, _d: Vector3) -> void:
				_on_skater_contact_for_offside(pid, v)
		)
	if not NetworkManager.is_dedicated_server:
		var snd := SkaterSoundController.new()
		record.skater.add_child(snd)
		snd.setup(record.skater, record.controller)
	if _penalties != null:
		_penalties.seat_late_arrival(record)


func _on_registry_player_added(record: PlayerRecord) -> void:
	stats_updated.emit()
	if NetworkManager.is_host:
		_sync_stats_to_clients()
	if _state_buffer_manager != null:
		_state_buffer_manager.add_player(record.peer_id)
	_refresh_ranked_match()


# The clock and the score as the bots read them: the period's seconds left, and
# each side's AIGameSituation.concede_weight over regulation's remaining play
# (overtime and an unclocked match read level).
func _fill_game_situation(snap: WorldSnapshot) -> void:
	var sm: GameStateMachine = _state_machine
	var clocked: bool = sm != null and not sm.infinite_time
	snap.period_left_s = sm.time_remaining if clocked else INF
	var periods_after: int = sm.num_periods - sm.current_period if clocked else -1
	if periods_after < 0:
		_game_situation.update(0, 0, INF, 0.0)
	else:
		var game_left_s: float = sm.time_remaining + periods_after * sm.period_duration
		_game_situation.update(sm.scores[0], sm.scores[1], game_left_s,
				sm.num_periods * sm.period_duration - game_left_s)
	snap.concede_weight_by_team[0] = _game_situation.concede_weight_by_team[0]
	snap.concede_weight_by_team[1] = _game_situation.concede_weight_by_team[1]


# Populates per-frame AI caches on the live snapshot — a per-team peer-id
# roster + closest-teammate-to-puck. Bots and brains read these instead of
# re-partitioning `snapshot.skater_states` and re-scanning for the closest
# teammate every tick. Called once per host physics frame; lag-comp rewind
# snapshots are NOT enriched (they don't feed AI).
#
# The per-team roster Arrays it publishes are pooled and refilled in place, so
# they are live for one tick only — AICoordinator._stabilize_snapshot copies
# their contents for the worker rather than sharing the Array.
func _enrich_snapshot_for_ai(snap: WorldSnapshot) -> void:
	snap.teammate_ids_by_team.clear()
	snap.closest_to_puck_by_team.clear()
	snap.tag_up_peers.clear()
	snap.loose_puck_released_by = _loose_puck_released_by \
			if puck != null and puck.get_carrier() == null else -1
	snap.fouls_called = _state_machine != null and _fouls_called()
	snap.puck_in_play = _state_machine == null \
			or PhaseRules.is_puck_live_phase(_state_machine.current_phase)
	snap.short_handed_team_id = _state_machine.short_handed_team_id \
			if _state_machine != null else -1
	if _state_machine != null:
		snap.draw_on = _state_machine.current_phase == GamePhase.Phase.FACEOFF_PREP \
				or _state_machine.current_phase == GamePhase.Phase.FACEOFF
		snap.draw_dot = _state_machine.active_faceoff_dot
	_fill_game_situation(snap)
	for pid: int in _tag_up_peers:
		snap.tag_up_peers[pid] = true
	if _registry == null:
		return
	var team_map: Dictionary = _registry.team_id_by_peer
	for pid: int in snap.skater_states:
		var team_id: int = team_map.get(pid, -1)
		if team_id == -1:
			continue
		if not snap.teammate_ids_by_team.has(team_id):
			snap.teammate_ids_by_team[team_id] = _pooled_team_ids(team_id)
		var ids: Array = snap.teammate_ids_by_team[team_id]
		ids.append(pid)
	if snap.puck_state == null:
		return
	var puck_pos: Vector3 = snap.puck_state.position
	var puck_vel: Vector3 = snap.puck_state.velocity
	# A locked loose puck is DEAD — a goalie smother (COVERING hold) or a phase
	# lock (faceoff prep / celebration). Publishing a -1 election makes every
	# bot exit/skip CHASE_PUCK and play its positional role instead of crowding
	# a puck nothing can touch; the next enrichment after the release/unlock
	# elects a fresh chaser immediately.
	var puck_playable: bool = not (puck != null and puck.pickup_locked \
			and puck.get_carrier() == null)
	var rebound_at: Vector3 = Vector3.INF
	if snap.skater_states.has(snap.loose_puck_released_by):
		rebound_at = AILoosePuckChase.rebound_point(puck_pos, puck_vel,
				snap.skater_states[snap.loose_puck_released_by].position, _rebound_spots,
				_rebound_weights)
	for team_id: int in snap.teammate_ids_by_team:
		var ids: Array = snap.teammate_ids_by_team[team_id]
		# Election-side eligibility (see AILoosePuckChase.elect): humans
		# can't be assigned by an election (they only suppress the bots
		# while demonstrably playing the puck), and a one-timer camper — or a
		# bot that may not touch the puck (ghosted, or owing an NHL tag-up) —
		# has opted out of loose-puck work (its veto would refuse the chase
		# while nobody else was elected — the frozen-team pickup).
		# Cleared per team rather than allocated: elect() reads both inline and
		# retains neither, and neither reaches the snapshot the worker sees.
		var human_ids: Array = _human_ids_scratch
		human_ids.clear()
		var camped_ids: Array = _camped_ids_scratch
		camped_ids.clear()
		var brain: TeamBrain = team_brains[team_id] \
				if team_id >= 0 and team_id < team_brains.size() else null
		for pid: int in ids:
			var rec: PlayerRecord = _registry.get_record(pid)
			if rec != null and not rec.is_bot:
				human_ids.append(pid)
			elif snap.is_out_of_play(pid) \
					or (brain != null and brain.is_one_timer_ready(pid)):
				camped_ids.append(pid)
		# Momentum-aware + hysteretic election (see AILoosePuckChase):
		# the teammate who actually arrives first keeps the role unless
		# a challenger clearly beats them, instead of the raw-nearest bot
		# flickering frame-to-frame.
		var best_pid: int = AILoosePuckChase.elect(
				snap.skater_states, ids, puck_pos, puck_vel,
				_prev_chase_by_team.get(team_id, -1), _registry.caps_by_peer,
				puck_playable, human_ids, camped_ids, rebound_at)
		# Smart-ping GET_PUCK: a live retrieval order replaces the natural
		# election for its duration — the ordered bot chases (the state
		# machine's decline gates are bypassed for it too) and nobody else
		# doubles up on the puck.
		if puck_playable and team_id >= 0 and team_id < team_brains.size():
			# Mirrored, not read live — the worker advances + expires the ping
			# directives this comes from (see AICoordinator).
			best_pid = AILoosePuckChase.with_order(best_pid,
					_ai_coordinator.ping_chase_peer(team_id), ids, snap)
		_prev_chase_by_team[team_id] = best_pid
		snap.closest_to_puck_by_team[team_id] = best_pid


# This team's pooled roster Array, emptied for a fresh fill. Allocates only the
# first time a team_id is seen.
func _pooled_team_ids(team_id: int) -> Array:
	if not _teammate_ids_pool.has(team_id):
		_teammate_ids_pool[team_id] = []
	var ids: Array = _teammate_ids_pool[team_id]
	ids.clear()
	return ids


# ── Puck / Puck controller signal handlers ───────────────────────────────────
func _resolve_skater_team_id(skater: Skater) -> int:
	return _registry.resolve_team_id(skater) if _registry != null else -1


# The puck's carrier as THIS peer sees it, or null while loose.
#
# `puck.carrier` is host-only — set by the server's physics callbacks and never
# written on clients (see Scripts/networking/CLAUDE.md) — so a client has to read
# the event-driven carrier view instead. Every presentation-side "who has it"
# read goes through here; reaching for `puck.get_carrier()` outside host-only
# code silently reports "loose" for the whole lobby except the host.
#
# The client view is consulted first because it also covers the host's own local
# carry; the two sources never disagree when both resolve.
func get_puck_carrier() -> Skater:
	if puck_controller != null:
		var viewed: Skater = puck_controller.get_client_carrier_skater()
		if viewed != null:
			return viewed
	if puck != null:
		return puck.get_carrier()
	return null


# get_puck_carrier's peer, -1 when loose. PuckController.get_carrier_peer_id
# is the host's alone and reads loose on every client.
func get_puck_carrier_peer_id() -> int:
	return _registry.resolve_peer_id(get_puck_carrier()) if _registry != null else -1


func _get_puck_carrier_team_id() -> int:
	var carrier: Skater = get_puck_carrier()
	return _resolve_skater_team_id(carrier) if carrier != null else -1


func _resolve_skater_peer_id(skater: Skater) -> int:
	return _registry.resolve_peer_id(skater) if _registry != null else -1


func _on_server_puck_picked_up_by(peer_id: int, settle_s: float, feed: Vector2) -> void:
	# clear_for_grant, not clear(): if a different peer's claim was pending,
	# NACK it so their optimistic pin rolls back now (covers every
	# authoritative grant path, including the one-timer catch).
	_pickup_claim.clear_for_grant(peer_id)
	_loose_puck_released_by = -1
	var record: PlayerRecord = _registry.get_record(peer_id)
	if record == null:
		return
	# Read the phase BEFORE on_pickup transitions FACEOFF -> PLAYING, so the
	# tracker knows this pickup won the draw.
	var was_faceoff: bool = _state_machine != null \
			and _state_machine.current_phase == GamePhase.Phase.FACEOFF
	if _shot_tracker.on_pickup(peer_id):
		_stats_sync_gate.mark_dirty()
	# Carrying again — a hit landing now must wait for a FRESH possession loss,
	# not credit off the stale just-released grace from their last touch.
	if _hit_tracker != null:
		_hit_tracker.note_possession_gained(peer_id)
	_phase_coord.on_pickup(peer_id)
	# Compute the turnover/faceoff candidate now (context is freshest at the
	# pickup) — the stat credits later, when this carrier ESTABLISHES
	# possession (_on_possession_established). Scramble touches credit nothing.
	if _turnover_tracker != null:
		_turnover_tracker.on_carrier_gained(peer_id, was_faceoff)
	if _possession_tracker != null:
		_possession_tracker.on_pickup(peer_id)
	var settle_until_ms: int = record.controller.settle_deadline_ms(settle_s)
	# Quantized before the host uses it, so the host's one-timer reads the feed
	# its client decodes.
	var feed_packed: int = SnapshotEventLog.pack_feed(feed)
	record.controller.on_puck_picked_up_network(settle_until_ms,
			SnapshotEventLog.unpack_feed(feed_packed))
	if not record.is_local:
		NetworkManager.send_puck_picked_up(peer_id, settle_until_ms, feed_packed)
	NetworkManager.send_carrier_changed_to_all(peer_id)
	# NHL delayed-offside: pickup by an offending-team attacker whistles the
	# play dead. Consume immediately so the faceoff fires before the next
	# physics frame.
	_state_machine.notify_puck_touch(peer_id)
	_consume_pending_faceoff()
	# Carrier just changed — force both team brains to recompute
	# possession state + role assignments on the next physics frame
	# instead of waiting up to TeamBrain.TICK_PERIOD (~166 ms). The
	# natural cadence is fine for steady-state, but a pickup flips
	# both teams' possession state and the previous-carrier-team's
	# CARRIER slot is now stale.
	_force_retick_team_brains()


func _on_offside_state_received(peer_id: int, tag_up: bool) -> void:
	_set_tag_up(peer_id, tag_up)


func _set_tag_up(peer_id: int, tag_up: bool) -> void:
	if tag_up:
		_tag_up_peers[peer_id] = true
	else:
		_tag_up_peers.erase(peer_id)
	var record: PlayerRecord = _registry.get_record(peer_id) if _registry != null else null
	if record != null and record.skater != null:
		record.skater.offside_marked = tag_up


func _clear_tag_up_peers() -> void:
	for peer_id: int in _tag_up_peers.keys():
		_set_tag_up(peer_id, false)


func _on_ghost_state_received(peer_id: int, is_ghost: bool) -> void:
	if _registry == null:
		return
	var record: PlayerRecord = _registry.get_record(peer_id)
	if record == null or record.skater == null or record.is_local:
		return
	(record.controller as RemoteController).apply_ghost_rpc(is_ghost)


# Client: host NACK'd our pickup claim — roll the optimistic pin back now.
func _on_pickup_claim_rejected() -> void:
	if puck_controller != null:
		puck_controller.notify_claim_rejected()


func _on_pickup_claim_received(peer_id: int, host_timestamp: float, interp_delay_ms: float,
		input_lead_ms: float, blade_curr: Vector3, blade_prev: Vector3) -> void:
	if not NetworkManager.is_host:
		return
	_deferred_claims.submit(
			LagCompRewind.self_view_time(host_timestamp, input_lead_ms),
			_state_buffer_manager.newest_host_timestamp(),
			_pickup_claim.receive_claim,
			[peer_id, host_timestamp, interp_delay_ms, input_lead_ms, blade_curr, blade_prev],
			is_match_paused())


func _on_poke_claim_received(peer_id: int, host_timestamp: float, interp_delay_ms: float,
		input_lead_ms: float, expected_carrier_peer_id: int, blade_curr: Vector3, blade_prev: Vector3) -> void:
	if not NetworkManager.is_host:
		return
	_deferred_claims.submit(
			LagCompRewind.self_view_time(host_timestamp, input_lead_ms),
			_state_buffer_manager.newest_host_timestamp(),
			_poke_claim.receive_claim,
			[peer_id, host_timestamp, interp_delay_ms, input_lead_ms, expected_carrier_peer_id,
			blade_curr, blade_prev],
			is_match_paused())


func _on_stick_lift_claim_received(peer_id: int, host_timestamp: float, interp_delay_ms: float,
		input_lead_ms: float, expected_carrier_peer_id: int, blade_curr: Vector3) -> void:
	if not NetworkManager.is_host:
		return
	_deferred_claims.submit(
			LagCompRewind.self_view_time(host_timestamp, input_lead_ms),
			_state_buffer_manager.newest_host_timestamp(),
			_stick_lift_claim.receive_claim,
			[peer_id, host_timestamp, interp_delay_ms, input_lead_ms, expected_carrier_peer_id, blade_curr],
			is_match_paused())


func _on_stick_tie_claim_received(peer_id: int, host_timestamp: float, interp_delay_ms: float,
		input_lead_ms: float, target_peer_id: int, blade_curr: Vector3) -> void:
	if not NetworkManager.is_host:
		return
	_deferred_claims.submit(
			LagCompRewind.self_view_time(host_timestamp, input_lead_ms),
			_state_buffer_manager.newest_host_timestamp(),
			_stick_tie_claim.receive_claim,
			[peer_id, host_timestamp, interp_delay_ms, input_lead_ms, target_peer_id, blade_curr],
			is_match_paused())


func _on_server_puck_released_by_carrier(peer_id: int) -> void:
	var record: PlayerRecord = _registry.get_record(peer_id)
	if record == null:
		return
	# Deliberate release (pass/shot) — a pending body check on this carrier
	# did NOT dispossess them (they played through it), so it cancels; the
	# just-released grace still starts so a check finishing through the
	# release credits (see HitTracker). Involuntary losses arrive via
	# _on_server_puck_stripped_from, which runs first on a strip. Gated to
	# live play: a whistle drop() also lands here, and arming the grace off
	# it would score a post-whistle shove as a finished check.
	if _hit_tracker != null and _state_machine != null \
			and _state_machine.current_phase == GamePhase.Phase.PLAYING:
		_hit_tracker.note_possession_released(peer_id)
	if _possession_tracker != null:
		_possession_tracker.on_puck_lost(peer_id)
	record.controller.on_puck_released_network()
	NetworkManager.send_carrier_changed_to_all(-1)
	# Carrier released — possession state likely flips (TRANS_OFFENSE →
	# NEUTRAL or TRANS_OFFENSE → TRANS_DEFENSE on a steal). See pickup hook
	# for rationale.
	_force_retick_team_brains()


# Host: `peer_id` just fired the puck. Opens the one turnover window the release
# earns (TurnoverRules.release_kind): a shot's rebound, a dump's concession, or a
# pass an opponent can pick off. Runs after _note_shot_trajectory, which notes
# the directed-at-net read the shot tracker answers from, and only from the
# paths that fire a puck: a strip, a nudge and a whistle drop also raise the
# puck's release signal, and none of them is a pass. Nor is a puck the post or
# the boards knocked off the stick, which opens no window: lost to an opponent
# it is a fumble. A one-timer redirects a puck its shooter never carried, so
# `redirected` reads it as a shot wherever it goes.
# get_release_velocity (not linear_velocity): release() queues the launch for the
# next drive step, so linear_velocity reads ~zero in this same-frame window.
func _note_release_for_turnovers(peer_id: int, redirected: bool = false) -> void:
	if _turnover_tracker == null or _shot_tracker == null or puck == null \
			or _state_machine == null \
			or _state_machine.current_phase != GamePhase.Phase.PLAYING:
		return
	var record: PlayerRecord = _registry.get_record(peer_id)
	if record == null or record.team == null:
		return
	if not redirected and record.controller != null \
			and record.controller.last_release_was_forced:
		return
	var vel: Vector3 = puck.get_release_velocity()
	var launch_pos: Vector3 = puck.get_puck_position()
	var team_id: int = record.team.team_id
	var teammates: Array[Vector2] = []
	for pid: int in _registry.all():
		if pid == peer_id:
			continue
		var r: PlayerRecord = _registry.get_record(pid)
		if r == null or r.team == null or r.team.team_id != team_id or r.skater == null:
			continue
		var pos: Vector3 = r.skater.global_position
		teammates.append(Vector2(pos.x, pos.z))
	match TurnoverRules.release_kind(
			redirected or _shot_tracker.pending_is_shot_attempt(),
			Vector2(launch_pos.x, launch_pos.z), Vector2(vel.x, vel.z), teammates):
		TurnoverRules.Release.SHOT:
			_turnover_tracker.note_shot(peer_id)
		TurnoverRules.Release.DUMP:
			_turnover_tracker.note_dump(peer_id)
		TurnoverRules.Release.PASS:
			_turnover_tracker.note_pass(peer_id)


# Forces both team brains to re-evaluate possession state + role
# assignments on the next brain tick, bypassing the natural
# TeamBrain.TICK_PERIOD rate-limit. Called from the puck pickup /
# release hooks where the carrier change makes the current role
# assignment immediately stale. Both teams re-tick because a carrier
# change affects both possession states symmetrically. Queued rather than
# applied: the worker owns the brains (see AICoordinator).
func _force_retick_team_brains() -> void:
	_ai_coordinator.queue_force_retick()


func _on_server_puck_stripped_from(peer_id: int, stripper_peer_id: int) -> void:
	var record: PlayerRecord = _registry.get_record(peer_id)
	if record == null:
		return
	# Dispossessed — resolves any pending body check on this carrier into a
	# credited hit (the strip path a check-knocked-loose puck goes through).
	if _hit_tracker != null:
		_hit_tracker.note_possession_stripped(peer_id)
	# The takeaway credits the defender who made the play (stripper), not
	# whoever recovers the loose puck. -1 (goalie strip) credits nobody.
	if _turnover_tracker != null:
		_turnover_tracker.note_strip(peer_id, stripper_peer_id)
	if _possession_tracker != null:
		_possession_tracker.on_puck_lost(peer_id)
	_state_machine.notify_icing_touch(_registry.resolve_team_id_for_peer(stripper_peer_id),
			puck.global_position.z, puck.global_position.x)
	if not record.is_local:
		# Tell the victim's client how long a stick lift holds their blade up, so it
		# pops it locally (their prediction never saw the host force).
		NetworkManager.send_puck_stolen(peer_id, puck_controller.stick_lift_forced_seconds())


# Host: a defender poke-checked the carrier. Record the poker as the most recent
# toucher so a puck poked straight off the carrier's stick into the net is
# credited to the poker (get_last_toucher) rather than resolving to the victim
# as an own goal. A poke that feeds a teammate earns the poker an assist.
func _on_server_puck_poke_checked_by(peer_id: int) -> void:
	if _shot_tracker != null:
		_shot_tracker.on_poke_check(peer_id)


# Host: the carrier ESTABLISHED possession (held it, or made a deliberate
# play) — land the stat credits that key off establishment: the pending
# turnover / faceoff win, and the assist-chain possession upgrade.
func _on_possession_established(peer_id: int, team_id: int) -> void:
	if _shot_tracker != null:
		_shot_tracker.on_possession_established(peer_id)
	if _feat_tracker != null:
		_feat_tracker.on_possession_established(peer_id, team_id)
	# A turnover/faceoff stat landed — mark for the per-broadcast-interval flush
	# (≤ one broadcast interval of delay for the HUD stat feed / client
	# scoreboards) instead of re-encoding the full roster per event.
	if _turnover_tracker != null \
			and _turnover_tracker.on_possession_established(peer_id):
		_stats_sync_gate.mark_dirty()
	# ARCADE offside: the defending team ESTABLISHING possession (this same
	# signal — held it or made a deliberate play, not a raw touch) clears the
	# offending team's ghosts in their own zone.
	if _state_machine != null and puck != null:
		_state_machine.notify_possession_established(team_id, puck.global_position.z)
		if _penalties != null:
			_penalties.on_possession_established(team_id)
		_consume_pending_faceoff()


# Host: the goal's feats (FeatRules), read before the shot tracker's pending state
# clears. Only a real match earns them, as with every Game Puck.
func _on_goal_credited(scorer_id: int, is_own_goal: bool, goal_line_z: float) -> void:
	if not _achievements_active() or _shot_tracker == null:
		return
	var ctx := GoalFeatContext.new()
	ctx.scorer = scorer_id
	ctx.is_own_goal = is_own_goal
	var assists: Array[int] = _shot_tracker.last_assist_ids()
	ctx.primary_assist = assists[0] if not assists.is_empty() else -1
	if _shot_tracker.has_pending_shot():
		ctx.shooter = _shot_tracker.get_shooter_peer_id()
		ctx.is_one_timer = _shot_tracker.pending_is_one_timer()
		ctx.loft_level = _shot_tracker.pending_loft_level()
		ctx.is_backhand = _shot_tracker.pending_is_backhand()
		var origin: Vector3 = _shot_tracker.pending_origin()
		ctx.release_distance_m = absf(origin.z - goal_line_z)
		ctx.release_xz = Vector2(origin.x, origin.z * signf(goal_line_z))
	if _feat_tracker != null:
		_feat_tracker.fill(ctx, _registry.resolve_team_id_for_peer(scorer_id))
	for earned: Dictionary in FeatRules.goal_feats(ctx):
		_award_feat(int(earned["peer"]), String(earned["feat"]))


# A feat for `peer_id`: earned here for the local player, sent to a remote one,
# and nothing for a bot.
func _award_feat(peer_id: int, feat: String) -> void:
	var record: PlayerRecord = _registry.get_record(peer_id)
	if record == null or record.is_bot:
		return
	if record.is_local:
		_trophies.on_feat(feat)
	else:
		NetworkManager.send_feat(peer_id, feat)


func _on_feat_received(feat: String) -> void:
	if _trophies != null and _achievements_active():
		_trophies.on_feat(feat)


# Host: a goal ends any still-unresolved draw scramble — the draw goes to the
# scoring team (they won the scramble emphatically). Clients no-op: their
# trackers are never fed, so has_pending_faceoff is always false there.
func _on_goal_resolve_faceoff(scoring_team: Team,
		_scorer: String, _assist1: String, _assist2: String) -> void:
	if not NetworkManager.is_host:
		return
	if _turnover_tracker != null \
			and _turnover_tracker.resolve_pending_faceoff(scoring_team.team_id):
		_sync_stats_to_clients()
	# Post-goal play restarts at a faceoff — neutral possession.
	if _possession_tracker != null:
		_possession_tracker.reset()


func _on_server_puck_touched_while_loose(peer_id: int) -> void:
	_loose_puck_released_by = -1
	# A loose-puck touch during FACEOFF (deflect / body redirect) makes the puck
	# live — end the faceoff so a goal off the deflection counts (see P2-2).
	_phase_coord.on_puck_touched_live()
	_state_machine.notify_icing_touch(_registry.resolve_team_id_for_peer(peer_id),
			puck.global_position.z, puck.global_position.x)
	# Deflection or body-block by an offending-team attacker also counts as a
	# touch that whistles a delayed offside.
	_state_machine.notify_puck_touch(peer_id)
	_consume_pending_faceoff()
	if _shot_tracker.on_block(peer_id):
		_stats_sync_gate.mark_dirty()
		return
	_shot_tracker.on_deflection(peer_id)
	# The deflect/body-block handlers set the puck's redirected velocity before
	# emitting, so this reads the NEW flight — a tip can put a wide shot on net
	# (or take an on-net shot wide).
	_note_shot_trajectory()


func _on_puck_touched_by_goalie(goalie: Goalie) -> void:
	if not NetworkManager.is_host:
		return
	var defending_team_id: int = _defending_team_id_for_goalie(goalie)
	_loose_puck_released_by = -1
	_shot_tracker.on_goalie_touch(defending_team_id)
	_stats_sync_gate.mark_dirty()
	# A goalie touch only ever waves icing off, so no whistle fires mid-tick here.
	_state_machine.notify_icing_touch(defending_team_id,
			puck.global_position.z, puck.global_position.x, true)


func _defending_team_id_for_goalie(goalie: Goalie) -> int:
	for team: Team in teams:
		if team.goalie_controller != null and team.goalie_controller.goalie == goalie:
			return team.team_id
	return -1


# ── Puck release / one-timer ─────────────────────────────────────────────────
func _play_shot_sound(pos: Vector3, is_slapper: bool, power: float) -> void:
	SoundManager.play_world(SoundManager.Sound.SHOT_SLAPPER if is_slapper \
			else SoundManager.Sound.SHOT_WRISTER, pos, SoundManagerScript.shot_volume_db(power), 0.04)


func _on_puck_release_requested(direction: Vector3, power: float, is_slapper: bool) -> void:
	_play_shot_sound(puck.get_puck_position(), is_slapper, power)
	if NetworkManager.is_host:
		_record_replay_audio_event("shot", puck.get_puck_position(), power,
				{"is_slapper": is_slapper, "team": _registry.resolve_team_id(puck.get_carrier())})
	if NetworkManager.is_host:
		# Host-local (or bot) shot: every client needs the cue. No shooter to
		# exclude — the host already played it locally above.
		var releaser_peer_id: int = _registry.resolve_peer_id(puck.get_carrier())
		NetworkManager.send_shot_to_all(puck.get_puck_position(), is_slapper, power, releaser_peer_id)
		if not _start_pending_shot_from_carrier():
			return
		puck.release(direction, power)
		_note_shot_trajectory()
		_note_release_for_turnovers(releaser_peer_id)
	else:
		var record := _registry.get_local()
		if record != null:
			record.controller.on_puck_released_network()
		# Seed local puck prediction only. The host fires the authoritative shot from
		# THIS client's input-stream release (host-derived, _on_remote_derived_release),
		# so there is no shot RPC — the inputs the host already replays carry it.
		puck_controller.notify_local_release(direction, power)


# Nudge (self-tap). Mirrors the shot-release split — host fires the
# authoritative tap, a client seeds local puck prediction — but it is NOT a
# shot: no shot-on-goal tracking, no shot RPC, and a soft stick-lift cue rather
# than a wrister/slapper crack. The host re-derives a remote player's nudge from
# the replayed input stream via _on_remote_derived_nudge (no RPC), same as shots.
func _on_nudge_requested(velocity: Vector3) -> void:
	# The actor's own machine plays the cue immediately (this runs on the local
	# player's client, or on the host for a host-local player / bot).
	_play_nudge_cue(puck.get_puck_position())
	if NetworkManager.is_host:
		var team: int = _registry.resolve_team_id(puck.get_carrier())
		puck.nudge(velocity)
		var pos: Vector3 = puck.get_puck_position()
		_record_replay_audio_event("nudge", pos, velocity.length(), {"team": team})
		# Fan the cue to the clients — this host/bot already played it locally.
		NetworkManager.send_nudge_to_all(pos)
	else:
		var record := _registry.get_local()
		if record != null:
			record.controller.on_puck_released_network()
		puck_controller.notify_local_nudge(velocity)


# Host-side authoritative nudge derived from a remote player's replayed input.
# The velocity arrives computed from the host's authoritative skater state (the
# controller emitted it during live remote-input processing), so it's used
# directly — no client trust. Guards mirror _on_remote_derived_release.
func _on_remote_derived_nudge(velocity: Vector3, nudger_peer_id: int) -> void:
	if not NetworkManager.is_host:
		return
	if puck == null or _registry == null or puck.carrier == null:
		return
	var record: PlayerRecord = _registry.get_record(nudger_peer_id)
	if record == null or record.skater == null:
		return
	if _registry.resolve_peer_id(puck.carrier) != nudger_peer_id:
		return
	puck.nudge(velocity)
	var pos: Vector3 = puck.get_puck_position()
	# The host plays the remote player's nudge, and every OTHER client hears it —
	# the nudger already played it locally the instant they tapped.
	_play_nudge_cue(pos)
	_record_replay_audio_event("nudge", pos, velocity.length(),
			{"team": record.skater.get_team_id()})
	NetworkManager.send_nudge_to_all(pos, nudger_peer_id)


# Single nudge cue path so the sound/VFX stays identical for everyone (local
# play, host fan-out, and remote receivers all route here). Uses the quick-shot
# (wrister) sound — a nudge is a soft self-pass — at a reduced fixed volume so it
# reads as a quiet tap rather than a real shot.
func _play_nudge_cue(pos: Vector3) -> void:
	SoundManager.play_world(SoundManager.Sound.SHOT_WRISTER, pos, -6.0, 0.04)
	if puck != null:
		puck.fire_stick_lift_vfx()


# A committed one-timer's feed got there before the blade: hold the loose puck
# against it. No touch, no possession: the shot is what plays it, and until then
# anyone in reach can still take it away.
func _on_one_timer_trap_requested(position: Vector3, skater: Skater) -> void:
	if puck == null or skater == null:
		return
	var riding := Vector3(skater.velocity.x, 0.0, skater.velocity.z)
	if not NetworkManager.is_host:
		if puck_controller != null:
			puck_controller.notify_local_trap(position, riding)
		return
	if _one_timer_blocked(skater):
		return
	puck.set_puck_position(position)
	puck.set_puck_velocity(riding)


# The gates an ordinary corral would apply, since a one-timer takes the puck
# without one.
func _one_timer_blocked(skater: Skater) -> bool:
	return ShotReleaseRules.one_timer_claim_blocked(
			puck.carrier != null, puck.pickup_locked, is_movement_locked(),
			skater.is_ghost, puck.is_on_cooldown(skater))


func _on_one_timer_release_requested(direction: Vector3, power: float, skater: Skater) -> void:
	if NetworkManager.is_host and _one_timer_blocked(skater):
		return
	# One-timers are always slappers (release_slapper at full charge); record the
	# shot sound + replay event here so the goal-replay driver can find the last
	# "shot" event when scanning the clip — otherwise the slo-mo trims back to
	# the start of the play instead of the moment of release.
	_play_shot_sound(puck.get_puck_position(), true, power)
	if NetworkManager.is_host:
		_record_replay_audio_event("shot", puck.get_puck_position(), power,
				{"is_slapper": true, "team": skater.get_team_id()})
	if not NetworkManager.is_host:
		# Client path: seed local puck prediction only. The host fires the
		# authoritative one-timer off this client's input-stream release
		# (_on_remote_derived_one_timer), so there is no shot RPC — the same
		# shape every other release already had.
		if puck_controller != null:
			puck_controller.notify_local_release(direction, power, skater)
		return
	NetworkManager.send_shot_to_all(puck.get_puck_position(), true, power,
			_registry.resolve_peer_id(skater))
	_host_release_one_timer(direction, power, skater)


# Host-authoritative remote ONE-TIMER, the possession-less sibling of
# _on_remote_derived_release. The host's RemoteController ran the shooter's
# swing off the replayed input stream, judged the contact against the
# puck THEY saw (RemoteController.sample_shooter_puck_view), and emitted this — so direction and power are already host-derived from
# the host's own sim of that swing. Nothing here is client-supplied.
#
# Of the gates (_one_timer_blocked), `is_on_cooldown` is the double-fire guard: host and client can disagree about
# whether the swing had the puck (the host's own pickup detection may grant the
# feed DURING the hold), and if the host resolved the same swing as a carried
# slapshot through _on_remote_derived_release, that release left carrier == null
# and stamped the shooter's reattach cooldown — which is exactly "this skater
# just put this puck in flight".
func _on_remote_derived_one_timer(direction: Vector3, power: float,
		skater: Skater, shooter_peer_id: int) -> void:
	if not NetworkManager.is_host or puck == null or _registry == null or skater == null:
		return
	var record: PlayerRecord = _registry.get_record(shooter_peer_id)
	if record == null or record.controller == null:
		return
	if _one_timer_blocked(skater):
		return
	# The instant the SHOOTER perceived this release at: they applied the input
	# one lead before the host replays it. The staleness check is anchored there
	# rather than at the host's own tick.
	var shooter_view_ts: float = record.controller.last_processed_host_timestamp \
			- NetworkManager.peer_input_lead_s(shooter_peer_id)
	# Somebody else played the puck after this shooter committed, so the loose
	# puck the carrier check sees is one already in flight. The contact test
	# can't notice — it evaluates the shooter's own view, where the puck was on
	# their blade.
	if ShotReleaseRules.one_timer_claim_is_stale(shooter_view_ts, puck.last_played_time):
		return
	# Defense-in-depth, mirroring _fire_remote_shot: the host derived both of
	# these from its own sim, but that sim consumed the shooter's replicated
	# cursor, so a forged one still can't loft or overpower the redirect.
	direction = ShotReleaseRules.sanitize_direction(direction)
	if direction == Vector3.ZERO:
		return
	power = ShotReleaseRules.clamp_power(power,
			record.controller.max_slapper_power
					* (1.0 + record.controller.one_timer_center_power_bonus))
	var shot_pos: Vector3 = puck.get_puck_position()
	_play_shot_sound(shot_pos, true, power)
	_record_replay_audio_event("shot", shot_pos, power,
			{"is_slapper": true, "team": skater.get_team_id()})
	# Fan the cue out to the other clients (the shooter already played it locally).
	NetworkManager.send_shot_to_all(shot_pos, true, power, shooter_peer_id)
	_host_release_one_timer(direction, power, skater)


# The host's world-state buffer, sampled as a loose-puck view. Leaves `out`
# untouched when there is no sample at `host_time` (warmup, or a time older than
# the buffer) so the caller keeps whatever it seeded. Handed to each
# RemoteController as its puck-history provider.
func _sample_puck_at(host_time: float, out: SkaterController.PuckView) -> void:
	if _state_buffer_manager == null or not _state_buffer_manager.is_ready():
		return
	var snap: WorldSnapshot = _state_buffer_manager.get_state_at(host_time)
	if snap == null or snap.puck_state == null:
		return
	out.position = snap.puck_state.position
	out.velocity = snap.puck_state.velocity


# The fire point is always the host's own blade: puck.release() snaps to the
# carrier's blade contact, and the host reaches this on the same sim tick the
# shooter did, so its blade already IS the release pose. Nothing rewinds the
# goalie: the one on this tick is the one the shooter drew
# (Scripts/networking/CLAUDE.md, shot lag compensation).
func _host_release_one_timer(direction: Vector3, power: float, skater: Skater) -> void:
	# A one-timer is a possession-less engagement — if it fires during FACEOFF it
	# makes the puck live, so end the faceoff or the resulting goal is voided (P2-2).
	_phase_coord.on_puck_touched_live()
	var pid: int = _registry.resolve_peer_id(skater)
	# One-timers skip the normal pickup flow, so the shooter is never recorded
	# in the carrier history. Record them as a deflection (the shooter redirects
	# a moving puck without possessing it) so goal attribution and assist credit
	# work — without this, get_last_toucher() returns the passer at goal time.
	_shot_tracker.on_deflection(pid)
	_shot_tracker.on_shot_started(pid, true)  # one-timer tag → One-Timer achievement
	_shot_tracker.note_release_style(skater.elevation_level, false)
	_loose_puck_released_by = pid
	# A claim still waiting out its contest window would take the shot back.
	_pickup_claim.clear_for_grant(pid)
	puck.set_carrier(skater)
	puck.release(direction, power)
	_note_shot_trajectory()
	_note_release_for_turnovers(pid, true)


# Fires a remote human's authoritative shot on the host. Called only from
# _on_remote_derived_release (the input-stream release) — there is no shot RPC.
# Every parameter is host-derived. The carrier guard and the sanitize/clamp
# calls stay as defense-in-depth even though nothing here is client-supplied.
#
# The fire POINT is not a parameter: puck.release() seats the puck itself, and it
# is the only code that knows a slapper's puck sits on its ice pin rather than at
# the blade lifted over the shoulder. Never reposition the puck after release() —
# see the note there.
func _fire_remote_shot(direction: Vector3, power: float, is_slapper: bool, shooter_peer_id: int) -> void:
	# Sender must be the current carrier on the host.
	# A `puck.carrier == null` here means a different code path already released the
	# puck; ignore the duplicate. The shot sound stays below the validation.
	if NetworkManager.is_host:
		if puck == null or _registry == null:
			return
		if puck.carrier == null:
			return
		if _registry.resolve_peer_id(puck.carrier) != shooter_peer_id:
			return
	# Defense in depth — nothing here is client-supplied, but every parameter is
	# bounded before it touches the sim (ShotReleaseRules): direction normalized
	# and elevation-capped, power capped to the shooter's attribute-scaled
	# maximum.
	if NetworkManager.is_host:
		direction = ShotReleaseRules.sanitize_direction(direction)
		if direction == Vector3.ZERO:
			return
		var shooter: PlayerRecord = _registry.get_record(shooter_peer_id)
		if shooter != null and shooter.controller != null:
			var max_power: float = shooter.controller.max_slapper_power if is_slapper \
					else shooter.controller.max_wrister_power
			# A wrist shot keeps the shooter's motion (ReleaseMomentum), read off
			# the host's own copy of the body.
			if not is_slapper and shooter.skater != null:
				max_power = ShotReleaseRules.release_power_bound(max_power,
						shooter.skater.velocity)
			power = ShotReleaseRules.clamp_power(power, max_power)
	var shot_pos: Vector3 = puck.get_puck_position() if puck != null else Vector3.ZERO
	_play_shot_sound(shot_pos, is_slapper, power)
	if NetworkManager.is_host:
		_record_replay_audio_event("shot", shot_pos, power,
				{"is_slapper": is_slapper, "team": _registry.resolve_team_id_for_peer(shooter_peer_id)})
		# Fan the cue out to the other clients (the shooter already played it
		# locally the instant they released).
		NetworkManager.send_shot_to_all(shot_pos, is_slapper, power, shooter_peer_id)
	if NetworkManager.is_host:
		if not _start_pending_shot_from_carrier():
			return
		puck.release(direction, power)
		_note_shot_trajectory()
		_note_release_for_turnovers(shooter_peer_id)
		return
	puck.release(direction, power)


# Host-authoritative remote shot. The host's RemoteController reached the shooter's
# release input and computed its OWN dir/power via _release_wrister, emitting
# puck_release_requested. Fire the authoritative puck from that, on the tick the
# host replays the release input — host-derived params only. This is the only
# path that fires a remote human's shot (no shot RPC).
func _on_remote_derived_release(direction: Vector3, power: float, is_slapper: bool, shooter_peer_id: int) -> void:
	if not NetworkManager.is_host:
		return
	if puck == null or _registry == null or puck.carrier == null:
		return
	var record: PlayerRecord = _registry.get_record(shooter_peer_id)
	if record == null or record.skater == null or record.controller == null:
		return
	if _registry.resolve_peer_id(puck.carrier) != shooter_peer_id:
		return
	_fire_remote_shot(direction, power, is_slapper, shooter_peer_id)


# Arms the shot trackers for the carrier's release. False when there is none to
# fire: a release establishes possession, and with a penalty pending against his
# team that is the whistle, which takes the puck off his stick in here.
func _start_pending_shot_from_carrier() -> bool:
	if puck == null or puck.carrier == null:
		return false
	var shooter_peer_id: int = _registry.resolve_peer_id(puck.carrier)
	_loose_puck_released_by = shooter_peer_id
	# A pass/shot from carry is a deliberate play — instant possession
	# establishment (PossessionRules), even off a one-touch. Runs while the
	# carrier is still set, before release() fires the generic release signal.
	if _possession_tracker != null:
		_possession_tracker.on_deliberate_release(shooter_peer_id)
		if puck.carrier == null:
			return false
	_shot_tracker.on_shot_started(shooter_peer_id)
	# Release INTENT, which the trajectory read can't recover: a pass is a paced
	# wrister in Mitts, so an errant one aimed up the middle projects at the far
	# mouth and logs as a missed shot attempt from the passer's own end (#579).
	# The controller latched it just before emitting puck_release_requested.
	var shooter: PlayerRecord = _registry.get_record(shooter_peer_id)
	if shooter != null and shooter.controller != null:
		_shot_tracker.note_release_intent(shooter.controller.last_release_was_shot)
		_shot_tracker.note_release_style(puck.carrier.elevation_level,
				shooter.controller.last_release_hand == "BH")
	return true


# Re-reads the pending shot's on-net flag from the puck's live ballistic
# trajectory (ShotOnNetRules against both goal mouths — on_goalie_touch's
# own-team gate sorts out direction). Called right after every authoritative
# release (post origin-rewind, so the projection starts from the true fire
# point) and after each mid-flight deflection, whose handlers emit with the
# post-redirect velocity already applied.
func _note_shot_trajectory() -> void:
	if puck == null or _shot_tracker == null or not _shot_tracker.has_pending_shot():
		return
	var pos: Vector3 = puck.get_puck_position()
	# get_release_velocity, NOT linear_velocity: release() queues the launch
	# vector for the analytic drive's next tick, so linear_velocity reads ZERO in
	# the same-frame window this runs in (every shot would project as off-net).
	# Mid-flight (deflection re-reads) the pending vector is spent and this
	# returns live linear_velocity.
	var vel: Vector3 = puck.get_release_velocity()
	# A shot attempt is a puck directed at the OPPONENT'S net — Corsi/Fenwick/xG
	# only ever count attacking-net attempts. Both mouths pass the same ballistic
	# test (it only requires the puck to travel toward that end), so without this
	# gate a D-zone clearing whack or a breakout pass that happened to line up with
	# the shooter's OWN net logged a shot attempt for the DEFENDING team, priced its
	# xG off that net's geometry, and painted a point-blank chance at the wrong end
	# of the shot map. Falls back to reading both goals when the shooter's team
	# can't be resolved (drills, unassigned goals) — over-crediting beats swallowing
	# real shots.
	var shooter_team: int = -1
	if _registry != null:
		shooter_team = _registry.resolve_team_id_for_peer(_shot_tracker.get_shooter_peer_id())
	var on_net: bool = false
	var directed: bool = false
	var directed_line_z: float = 0.0
	for goal: HockeyGoal in goals:
		if shooter_team != -1 and goal.defending_team_id == shooter_team:
			continue  # the shooter's own net — never an attempt for their team
		var line_z: float = goal.goal_line_z()
		# Nothing released from the shooter's own half is a shot event of any kind
		# (see ShotOnNetRules.is_release_in_own_half for why the ballistic test
		# can't refuse these itself). Skipped when the team won't resolve, like the
		# own-net gate above — a drill has no half to be behind. Mid-flight
		# deflection re-reads pass the LIVE position, so a breakout pass tipped at
		# the blue line is judged from the tip rather than from the pass.
		if shooter_team != -1 and ShotOnNetRules.is_release_in_own_half(pos.z, line_z):
			continue
		if ShotOnNetRules.is_on_net(pos, vel, line_z):
			on_net = true
			directed = true
			directed_line_z = line_z
			break
		# Wider Corsi/Fenwick mouth: a shot that misses within the margin is still
		# an attempt (is_on_net ⊆ is_directed_at_net, so only check when off net).
		if ShotOnNetRules.is_directed_at_net(pos, vel, line_z):
			directed = true
			directed_line_z = line_z
	_shot_tracker.note_trajectory(on_net)
	_shot_tracker.note_directed_at_net(directed)
	# Release position for the shot map (B1). Noted UNCONDITIONALLY: an undirected
	# release still resolves into a plotted event when it goes in off someone (an
	# own goal is credited to the other team via on_goal_confirmed), and gating this
	# on `directed` parked those dots at centre ice.
	_shot_tracker.note_shot_origin(pos)
	# Release CONTEXT for the shot log (the defending goalie's situation plus the
	# shooter's). Location alone cannot be compared to a public xG model, because a
	# fitted model has the context baked into its location term — see ShotEvent.
	# Sampled here because this is the release tick and everything below is already
	# computed for the goalie's own read.
	_note_shot_context(vel, shooter_team)
	# xG (A2): evaluate this shot's expected goals against the real goalie at
	# release, and hold it on the pending shot to commit when it resolves. Only
	# directed shots can become counted attempts, so only they need an xG — an
	# undirected release keeps xG 0, which is honest: we never evaluated it.
	if directed:
		var xg: float = AIActionScoring.expected_goals(
				pos, Vector3(0.0, 0.0, directed_line_z),
				_defending_goalie_pos(directed_line_z), _shot_release_spread(),
				AIShotOdds.Stance.UPRIGHT, _xg_query, _shot_tracker.release_history())
		_shot_tracker.note_xg(xg)


# The pending shot's release-difficulty spread — the "can you hit it" half of the
# xG model. Reads the shot's CONTEXT (which hand, how fast the shooter is moving),
# never the shooter's skill: a weaker player drawing lower xG on an identical
# chance would make goals-above-expected circular. Falls back to the settled
# reference when the shooter's actors aren't resolvable.
# v1 note: on a mid-flight tip this still reads the ORIGINAL shooter's hand — the
# tipper's own release context isn't captured. Minor; tips carry their own tag.
func _shot_release_spread() -> float:
	if _shot_tracker == null or _registry == null:
		return AIActionScoring.XG_BASE_SPREAD_RAD
	var rec: PlayerRecord = _registry.get_record(_shot_tracker.get_shooter_peer_id())
	if rec == null or rec.skater == null or rec.controller == null:
		return AIActionScoring.XG_BASE_SPREAD_RAD
	var horizontal := Vector3(rec.skater.velocity.x, 0.0, rec.skater.velocity.z)
	return AIActionScoring.xg_release_spread(
			rec.controller.last_release_hand == "BH", horizontal.length())


# The position of the goalie defending the net at `line_z` (same end, matched by
# z-sign), for the release-time xG geometry. Falls back to the goal centre when
# no goalie is present (drills / degenerate setups).
func _defending_goalie_pos(line_z: float) -> Vector3:
	for gc: GoalieController in goalie_controllers:
		if gc != null and gc.goalie != null \
				and signf(gc.goalie.global_position.z) == signf(line_z):
			return gc.goalie.global_position
	return Vector3(0.0, 0.0, line_z)


# Sum of individual xG (PlayerStats.xg_for) over a team's players — the team xGF
# for a game, and (for the opponent) the team xGA. Read at game-over for the
# career xGF% columns; every peer has all rows via the stats broadcast.
# The host pushed its per-game shot log at game-over (analytics B1). Clients keep
# it so the post-game analytics views read from the same list the host has.
func _on_shot_events_received(data: Array) -> void:
	_client_shot_events = ShotEvent.decode_list(data)


# The game's shot log, whichever role this peer is: the host's live buffer, or a
# client's pushed copy. The seam the post-game shot map reads from.
func get_shot_events() -> Array[ShotEvent]:
	if NetworkManager.is_host and _advanced_stats_tracker != null:
		return _advanced_stats_tracker.get_shot_events()
	return _client_shot_events


func _team_xg_sum(team_id: int) -> float:
	var total: float = 0.0
	if _registry == null:
		return total
	for peer_id: int in _registry.all():
		var record: PlayerRecord = _registry.get_record(peer_id)
		if record != null and record.team != null and record.team.team_id == team_id \
				and record.stats != null:
			total += record.stats.xg_for
	return total


# Host-side: a shot off the pipes is a miss in NHL scoring — drop the pending
# shot's on-net read so a goalie touch on the ricochet doesn't confirm a SOG.
func _on_host_puck_touched_post() -> void:
	if _shot_tracker != null:
		_shot_tracker.on_post_hit()


# ── Puck network events ──────────────────────────────────────────────────────
func _on_remote_carrier_changed(new_carrier_peer_id: int) -> void:
	if puck_controller == null:
		return
	if new_carrier_peer_id == -1:
		puck_controller.notify_remote_carrier_changed(-1)
		return
	# Pin the puck to the carrier's interpolated blade so it shares one render
	# timeline with the stick instead of interpolating from its own buffer. Fall
	# back to the plain carrier-changed path (stop predicting, no pin) when the
	# carrier is the local player — handled by on_local_player_picked_up_puck —
	# or their skater isn't spawned on this client yet.
	var record: PlayerRecord = _registry.get_record(new_carrier_peer_id) if _registry != null else null
	if record == null or record.skater == null or record.is_local:
		puck_controller.notify_remote_carrier_changed(new_carrier_peer_id)
		return
	puck_controller.notify_remote_pickup(record.skater, new_carrier_peer_id)


func on_carrier_puck_dropped() -> void:
	var local_record := _registry.get_local() if _registry != null else null
	if local_record != null:
		local_record.controller.on_puck_released_network()
		puck_controller.notify_local_puck_dropped()


func on_local_player_picked_up_puck(settle_until_ms: int = 0, feed_packed: int = 0) -> void:
	var record := _registry.get_local() if _registry != null else null
	if record != null:
		record.controller.on_puck_picked_up_network(settle_until_ms,
				SnapshotEventLog.unpack_feed(feed_packed))
		puck_controller.notify_local_pickup(record.skater, settle_until_ms)


func on_local_player_puck_stolen(forced_lift_s: float = 0.0) -> void:
	var local_record := _registry.get_local() if _registry != null else null
	if local_record != null:
		local_record.controller.on_puck_released_network()
		puck_controller.notify_local_puck_dropped()
		# Stick-lift victim cue: pop our own blade up so the strip reads as a
		# lift on our screen too (the host forced it, but our local prediction
		# of our own skater never saw that). Reuses the exact lift mechanic.
		if forced_lift_s > 0.0 and local_record.skater != null:
			local_record.skater.force_blade_lift(forced_lift_s)


# ── Goal received (client-side RPC) ──────────────────────────────────────────
func _on_goal_received(scoring_team_id: int, score0: int, score1: int,
		scorer_name: String, assist1_name: String, assist2_name: String, goal_ts: float) -> void:
	if _phase_coord == null:
		return
	_phase_coord.on_goal_received(scoring_team_id, score0, score1,
			scorer_name, assist1_name, assist2_name, goal_ts)


func _on_faceoff_positions_received(positions: Array, preroll: float) -> void:
	if _phase_coord != null:
		_phase_coord.on_faceoff_positions(positions, preroll)


func _on_puck_out_of_play_received() -> void:
	# Client-side mirror of the host's OOB-confirmed moment. The FACEOFF_PREP
	# phase change still arrives via world state; this just lights up the
	# whistle + toast for clients at the same beat the host plays them.
	puck_out_of_play.emit()
	SoundManager.play_crowd(SoundManager.Sound.FACEOFF_WHISTLE)


func _on_icing_called_received() -> void:
	icing_called.emit()
	SoundManager.play_crowd(SoundManager.Sound.FACEOFF_WHISTLE)


func _on_goalie_freeze_called_received() -> void:
	goalie_freeze_called.emit()
	SoundManager.play_crowd(SoundManager.Sound.FACEOFF_WHISTLE)


func _on_fight_challenge_received(challenger_peer_id: int, target_peer_id: int) -> void:
	_announce_fight_challenge(challenger_peer_id, target_peer_id)


func _on_fight_called_received(a_peer_id: int, b_peer_id: int) -> void:
	fight_called.emit(a_peer_id, b_peer_id)
	SoundManager.play_crowd(SoundManager.Sound.FACEOFF_WHISTLE)


func _on_offside_called_received() -> void:
	offside_called.emit()
	SoundManager.play_crowd(SoundManager.Sound.FACEOFF_WHISTLE)


# ── Input batches from peers (host only) ─────────────────────────────────────
# NetworkManager emits `input_batch_received` from its receive_input_batch RPC;
# we route to the matching RemoteController. Drops batches for unregistered
# peers or freed controllers (peer left mid-flight).
func _on_input_batch_received(peer_id: int, inputs: Array[InputState]) -> void:
	if not NetworkManager.is_host or _registry == null:
		return
	var record: PlayerRecord = _registry.get_record(peer_id)
	if record == null or not is_instance_valid(record.controller):
		return
	var remote: RemoteController = record.controller as RemoteController
	if remote == null:
		return
	# Feed the queue's dedupe watermark back so the decoder can skip this peer's
	# redundant records before paying for them. Reported only on the path that
	# actually consumed the batch — a dropped batch must not advance it.
	NetworkManager.report_input_watermark(peer_id, remote.receive_input_batch(inputs))


# ── World state & stats RPC forwarding ───────────────────────────────────────
func _append_keeper_wire(body: PackedByteArray) -> void:
	KeeperWireTail.append(body, goalie_controllers)


func _on_keeper_wire_received(tail: PackedByteArray, host_ts: float, seq: int) -> void:
	KeeperWireTail.dispatch(tail, goalie_controllers, host_ts, seq)


func _on_world_state_received(data: PackedByteArray) -> void:
	if _codec != null:
		_codec.decode_world_state(data)  # updates _state_machine.current_phase
	if data.size() < WorldStateCodec.WS_HOST_TIME_OFFSET + 4:
		return
	var host_ts: float = float(data.decode_u32(WorldStateCodec.WS_HOST_TIME_OFFSET)) \
			/ Constants.TIME_WIRE_SCALE
	# Feed the in-memory ring buffer so this peer's GoalReplayDriver has a
	# clip to extract when a goal fires. Skipped during the cinematic itself
	# (NetworkManager.is_replay_mode is mirrored to clients) so we don't
	# overwrite the live pre-goal frames with frozen mid-replay state.
	if _recorder != null and not NetworkManager.is_replay_mode() \
			and not _recorder_closed(host_ts):
		_recorder.record_frame(data, host_ts)
	# Tee the broadcast into the local .mreplay file (throttled to
	# REPLAY_FILE_RATE). Use the host_ts encoded in the packet so timestamps align
	# across host + client recordings — local_time() differs per peer.
	_record_world_state_to_file(host_ts, data)


func _on_stats_received(data: Array) -> void:
	if _codec == null or NetworkManager.scene_swap_pending:
		NetworkManager.pending_join_stats = data
		return
	_codec.decode_stats(data)
	# After these, each goal's own RPC moves the score.
	if not _has_box_score:
		_has_box_score = true
		score_changed.emit(_state_machine.goals_on_the_board(0),
				_state_machine.goals_on_the_board(1))
	stats_updated.emit()


func _apply_pending_stats() -> void:
	if NetworkManager.pending_join_stats.is_empty():
		return
	var data: Array = NetworkManager.pending_join_stats
	NetworkManager.pending_join_stats = []
	_on_stats_received(data)


# Host: the score and the box score as they stand, for a peer that has just
# joined the match.
func _send_stats_to_joiner(peer_id: int) -> void:
	if NetworkManager.is_host and _codec != null:
		NetworkManager.send_stats_to(peer_id, _codec.encode_stats())


func _on_remote_phase_changed(new_phase: GamePhase.Phase) -> void:
	_last_emitted_clock_secs = -1
	if new_phase != GamePhase.Phase.END_OF_PERIOD:
		_early_intermission = []
	# Clients mirror the host's period-break skate-off off the WS phase byte —
	# there's no reliable RPC for END_OF_PERIOD, and the multi-second break makes
	# the unreliable channel safe (idempotence guarded inside the coordinator).
	if new_phase == GamePhase.Phase.END_OF_PERIOD and _phase_coord != null:
		_phase_coord.on_period_break_entered()
	phase_changed.emit(new_phase)
	# The host starts its cinematic on entering GOAL_SCORED and keeps simulating
	# and broadcasting under the incoming wipe, so the phase byte lands here a
	# one-way trip later and the client's wipe sweeps over live play in step
	# with the host's. The reliable notify_replay_mode edge starts it instead
	# when every packet carrying the byte was lost.
	if new_phase == GamePhase.Phase.GOAL_SCORED and _phase_coord != null:
		_phase_coord.start_goal_replay()


func _on_clock_updated_externally(t: float) -> void:
	_last_emitted_clock_secs = -1
	clock_updated.emit(t)


func _observe_telemetry() -> void:
	var skater_buf: int = -1
	var extrapolating: bool = false
	if _registry != null:
		for peer_id: int in _registry.all():
			var r: PlayerRecord = _registry.get_record(peer_id)
			if r == null or r.is_local:
				# The local skater's reconciles are counted at their per-world-state
				# source (LocalController.reconcile), not sampled here per rendered
				# frame — per-frame sampling undercounted on sub-120fps clients.
				continue
			var rc := r.controller as RemoteController
			if rc != null:
				skater_buf = NetworkTelemetry.shallowest_depth(skater_buf, rc.get_buffer_depth())
				extrapolating = extrapolating or rc.is_extrapolating
	var puck_buf: int = puck_controller.get_buffer_depth() if puck_controller != null else 0
	var goalie_buf: int = -1
	for gc: GoalieController in goalie_controllers:
		goalie_buf = NetworkTelemetry.shallowest_depth(goalie_buf, gc.get_buffer_depth())
		extrapolating = extrapolating or gc.is_extrapolating
	if puck_controller != null:
		extrapolating = extrapolating or puck_controller.is_extrapolating
	# A replay parks the interpolators with whatever each last said.
	_telemetry.observe_actors(skater_buf, puck_buf, goalie_buf,
			extrapolating and not NetworkManager.is_replay_mode())
	# Host-stall attribution context (see NetworkTelemetry.current_phase). Phase
	# name resolves only on a transition — GamePhase.Phase.keys() allocates, so the
	# dirty check keeps it off the per-frame path. Actor count is a cached size.
	if _state_machine != null and _state_machine.current_phase != _last_telemetry_phase_id:
		_last_telemetry_phase_id = _state_machine.current_phase
		_telemetry.current_phase = GamePhase.Phase.keys()[_state_machine.current_phase]
	_telemetry.current_actor_count = (_registry.skaters().size() if _registry != null else 0) + goalie_controllers.size()
	# Connection facts the static record_* path doesn't carry — sampled by the
	# session fold at window rollover. Clients refresh their link-to-host reads;
	# the host refreshes its per-peer view instead (its own RTT/loss are 0).
	if not NetworkManager.is_offline_mode:
		if NetworkManager.is_host:
			var peers: PackedInt32Array = NetworkManager.connected_peer_ids()
			_telemetry.current_peer_count = peers.size()
			var worst_rtt: float = 0.0
			var worst_loss: float = 0.0
			for pid: int in peers:
				worst_rtt = maxf(worst_rtt, float(NetworkManager.get_peer_ping_ms(pid)))
				worst_loss = maxf(worst_loss, NetworkManager.get_peer_loss_rate(pid))
			_telemetry.current_worst_peer_rtt_ms = worst_rtt
			_telemetry.current_worst_peer_loss_pct = worst_loss
		else:
			_telemetry.current_rtt_ms = NetworkManager.get_rtt_ms()
			_telemetry.current_delay_spread_ms = NetworkManager.get_packet_delay_spread_ms()
			_telemetry.current_clock_correction_ms = NetworkManager.get_clock_correction_ms()
			_telemetry.current_input_margin_ms = NetworkManager.input_margin_s() * 1000.0
			_telemetry.current_input_lead_extra_ms = NetworkManager.get_input_lead_ms() \
					- _telemetry.current_input_margin_ms


func _sync_stats_to_clients() -> void:
	# An immediate sync supersedes any pending contact-path flush (StatsSyncGate)
	# — clear it so the next broadcast tick doesn't re-encode redundantly.
	_stats_sync_gate.clear()
	stats_updated.emit()
	if not NetworkManager.is_host or _codec == null:
		return
	# No clients connected (offline / free play / drills): the RPC loop below
	# would send to nobody, so skip the full-roster encode outright.
	if NetworkManager.connected_peer_ids().is_empty():
		return
	NetworkManager.send_stats_to_all(_codec.encode_stats())


# ── Slot swap ─────────────────────────────────────────────────────────────────
func _on_slot_swap_requested(peer_id: int, new_team_id: int, new_slot: int) -> void:
	if not NetworkManager.is_host or _swap_coord == null:
		return
	if not tournament.may_seat(new_team_id):
		return
	# Player → spectator: any peer requesting a spectator slot.
	if new_team_id == GameRules.SPECTATOR_TEAM_ID:
		if _may_change_seats(peer_id, false):
			_demote_player_to_spectator(peer_id)
		return
	# Spectator → player: peer is in the spectator set, requesting a player slot.
	# `try_swap_slot` won't validate this because the peer isn't in
	# `_state_machine.players` yet, so we run a dedicated promotion path.
	if _spectator_peers.has(peer_id):
		if _drop_ins == null or (_drop_ins.may_take_a_seat(peer_id)
				and not _drop_ins.ask_for(peer_id, Vector2i(new_team_id, new_slot))):
			_promote_spectator_to_player(peer_id, new_team_id, new_slot)
		return
	if _drop_ins != null and _drop_ins.ask_for(peer_id, Vector2i(new_team_id, new_slot)):
		return
	var resets_faceoff: bool = _swap_lands_in_a_faceoff_set_up()
	if not _may_change_seats(peer_id, resets_faceoff):
		return
	if not _move_player(peer_id, new_team_id, new_slot):
		return
	if resets_faceoff:
		# Everyone is already cast into the spots for the seats as they were.
		_phase_coord.reset_faceoff()
		_faceoff_reset_for_a_swap = true


# Host: a player into an empty seat, on every machine. False if he may not have it.
func _move_player(peer_id: int, new_team_id: int, new_slot: int) -> bool:
	var carrier: Skater = puck.carrier if puck != null else null
	var confirmation: Dictionary = _swap_coord.request_swap(peer_id, new_team_id, new_slot, carrier)
	if confirmation.is_empty():
		return false
	NetworkManager.send_confirm_slot_swap(peer_id,
			confirmation.old_team_id, confirmation.old_slot,
			confirmation.new_team_id, confirmation.new_slot,
			confirmation.jersey, confirmation.helmet, confirmation.pants)
	if _drop_ins != null:
		_drop_ins.moved(peer_id, Vector2i(confirmation.old_team_id, confirmation.old_slot),
				Vector2i(new_team_id, new_slot))
	return true


# Host: a faceoff is being set up from the ice (not a bench intro, whose hold
# is the intro's own length), so a seat that changes now changes the cast.
func _swap_lands_in_a_faceoff_set_up() -> bool:
	return _state_machine.current_phase == GamePhase.Phase.FACEOFF_PREP \
			and _phase_coord != null and _phase_coord.last_prep_preroll > 0.0


# Host: a set-up is reset for one swap only, so swapping cannot hold the puck
# drop off.
func _may_change_seats(peer_id: int, resets_faceoff: bool) -> bool:
	if resets_faceoff and _faceoff_reset_for_a_swap:
		return false
	return _penalties == null or not _penalties.holds_in_seat(peer_id)


func _on_slot_swap_confirmed(peer_id: int, old_team_id: int, old_slot: int,
		new_team_id: int, new_slot: int,
		jersey: Color, helmet: Color, pants: Color) -> void:
	if _swap_coord != null:
		_swap_coord.apply_confirmed_swap(peer_id, old_team_id, old_slot,
				new_team_id, new_slot, jersey, helmet, pants)
	# Update the local controller's team context (camera flip, move vector, shot
	# direction) when the local player is the one who swapped.
	if _registry != null:
		var record: PlayerRecord = _registry.get_record(peer_id)
		_roster_announcer.on_swap_confirmed(record, old_team_id)
		if record != null and record.is_local:
			var local_ctrl: LocalController = record.controller as LocalController
			if local_ctrl != null:
				local_ctrl.set_local_team_id(new_team_id)


func _on_hit_landed(hitter_peer_id: int, victim: Skater, impulse_magnitude: float,
		hit_dir: Vector3) -> void:
	if _hit_claim.notify_local_hit(hitter_peer_id, victim, impulse_magnitude):
		_cue_predicted_check(hitter_peer_id, victim, impulse_magnitude, hit_dir)
	# Only the local player's own deliveries drive the "you landed a hit" feedback,
	# and this signal fires on the deliverer's machine, so gate on local peer.
	if hitter_peer_id == NetworkManager.local_peer_id():
		local_player_landed_hit.emit(impulse_magnitude)
		# Kick the camera along the direction you drove the hit (follow-through),
		# ramping from nothing at the register-a-hit floor to full one span above
		# it — so an ordinary lined-up check kicks, not only head-on collisions.
		# The impact_force scale's landmarks live on HitRules. The span is a FEEL
		# value, not a landmark: it tops out a bit past KNOCKDOWN_IMPULSE so only
		# the hardest hits max the kick.
		const KICK_FULL_SPAN: float = 4.0
		local_player_impact.emit(hit_dir, clampf(
				(impulse_magnitude - HitRules.MIN_HIT_IMPULSE) / KICK_FULL_SPAN, 0.0, 1.0))
		# Live Game Puck — excluded in free play / drills (no pucks there).
		if _trophies != null and _achievements_active():
			_trophies.on_local_hit(impulse_magnitude)


# Host-only (impact_landed fires only on the host, from the deduped contact
# path). Broadcast the authoritative impact at CONTACT time — the thud
# can't wait on the possession-loss verdict that gates the stat — and self-fire
# locally since the RPC reaches only remote peers (and so offline/free-play
# still gets the impact).
func _on_impact_landed(hitter_peer_id: int, victim_peer_id: int,
		force: float, hit_dir: Vector3) -> void:
	_fights.note_check(hitter_peer_id, victim_peer_id, force)
	NetworkManager.send_body_check_to_all(hitter_peer_id, victim_peer_id, force, hit_dir)
	_on_body_check_landed(hitter_peer_id, victim_peer_id, force, hit_dir)


# Host-only. The hit stat may land up to POSSESSION_LOSS_WINDOW_S after the
# contact (it waits for the victim to lose the puck — see HitTracker), so this
# only marks stats for the per-broadcast-interval flush; the impact broadcast
# already fired from _on_impact_landed.
func _on_hit_credited(_victim_peer_id: int, _force: float, _hit_dir: Vector3) -> void:
	_stats_sync_gate.mark_dirty()


# Drives the body-check feedback on every machine (clients via the RPC signal,
# host via the self-fire above). `force` is VFX-scale impact force, fed
# straight into SkaterVFX.check_* — the same path the replay system uses. Local
# victim camera shake is NOT driven here: it already fires immediately off the
# predicted body_check_impulse_applied → local_player_hit path.
func _on_body_check_landed(hitter_peer_id: int, victim_peer_id: int,
		force: float, hit_dir: Vector3) -> void:
	if _registry == null:
		return
	# The host calls a pair once a cooldown, so its next call on this victim
	# inside one is the check already cued.
	if victim_peer_id == _local_check_victim and hitter_peer_id == NetworkManager.local_peer_id() \
			and NetworkManager.local_time() - _local_check_cue_at < HitTracker.HIT_COOLDOWN_S:
		_local_check_victim = -1
		return
	_play_body_check(hitter_peer_id, victim_peer_id, force, hit_dir)


# Client: the local player's own check, cued as its predicted contact lands
# rather than on the host's call. Only the case the host calls without anything
# this client cannot see: a committed check, claimed, on the man it draws with
# the puck. The grace after a release is the host's to judge, and cues on its call.
func _cue_predicted_check(hitter_peer_id: int, victim: Skater, force: float,
		hit_dir: Vector3) -> void:
	if hitter_peer_id != NetworkManager.local_peer_id():
		return
	var victim_peer_id: int = _registry.resolve_peer_id(victim)
	if puck_controller == null or puck_controller.drawn_carrier() != victim:
		return
	if _registry.resolve_team_id(victim) == _registry.resolve_team_id_for_peer(hitter_peer_id):
		return
	_local_check_cue_at = NetworkManager.local_time()
	_local_check_victim = victim_peer_id
	_play_body_check(hitter_peer_id, victim_peer_id, force, hit_dir)


func _play_body_check(hitter_peer_id: int, victim_peer_id: int,
		force: float, hit_dir: Vector3) -> void:
	var victim_rec: PlayerRecord = _registry.get_record(victim_peer_id)
	if victim_rec == null or victim_rec.skater == null:
		return
	# Record the replay event from THIS authoritative funnel — the
	# same credited-and-deduped contact that plays live — rather than the raw
	# body_checked_player signal, which fires on every closing contact (bumps,
	# uncommitted collisions, per-tick re-fires). Self-gates to host + not-replaying;
	# the replayer's own check_sound_audible gate then matches the live silence
	# floor for soft hits.
	_record_body_check_replay_event(hitter_peer_id, victim_rec.skater, force, hit_dir)
	# The thud is reserved for stagger-class-or-harder hits — a committed bump /
	# board rub stays silent (see SkaterVFX.check_sound_audible).
	if SkaterVFX.check_sound_audible(force):
		SoundManager.play_world(SoundManager.Sound.BODY_CHECK, victim_rec.skater.global_position,
				SkaterVFX.check_sound_volume_db(force), 0.08, SkaterVFX.check_sound_pitch_scale(force))
	body_check_by_team.emit(_registry.resolve_team_id_for_peer(hitter_peer_id), force)
	play_boards_check(BoardCheckRules.contact(victim_rec.skater.global_position, hit_dir), force)
	# The hitter's check-delivery body pose (shoulder drive through the contact)
	# rides the same broadcast as the thud so both land the identical
	# frame on every machine. Intensity shares the VFX hardness curve.
	var hitter_rec: PlayerRecord = _registry.get_record(hitter_peer_id)
	if hitter_rec != null and hitter_rec.controller != null:
		hitter_rec.controller.start_check_drive(hit_dir, SkaterVFX.check_intensity(force))
	# Lever B: lead the knockback on a remotely-interpolated victim so the hit reads
	# punchy instead of mushy-late. No-op for the local (predicted) victim — its
	# controller isn't a RemoteController — and on the host (guarded inside).
	var rc: RemoteController = victim_rec.controller as RemoteController
	if rc != null:
		rc.start_knockback_lead(hit_dir, SkaterVFX.check_intensity(force))


# A body into the boards (`contact`, NONE when a check did not drive him
# there): a heavy thud and the glass's rattle under it, then the cosmetic
# listeners. Only contact hard enough to be heard reaches the boards.
func play_boards_check(contact: Vector3, force: float) -> void:
	if contact == BoardCheckRules.NONE or not SkaterVFX.check_sound_audible(force):
		return
	var level: float = SkaterVFX.check_sound_volume_db(force)
	SoundManager.play_world(SoundManager.Sound.BOARD_CHECK, contact, level, 0.06)
	SoundManager.play_world(SoundManager.Sound.GLASS_RATTLE, contact, level, 0.1)
	boards_checked.emit(contact, force)


# A skater crashed into the boards on his own (SkaterController.crashed_into_boards):
# raised on the host for every skater, and on a client for its own player, who
# plays it at once from his prediction and skips the host's echo of it
# (_on_board_slam_received).
func _on_skater_crashed_into_boards(contact: Vector3, force: float, wall_out: Vector2,
		peer_id: int, skater: Skater, is_local: bool) -> void:
	if NetworkManager.is_host:
		NetworkManager.send_board_slam_to_all(peer_id, contact, force)
		_record_replay_audio_event("board_slam", contact, force, {"peer_id": peer_id})
	play_boards_check(contact, force)
	if is_local:
		# The wall shoves him back off it, from nothing at his brace to full at a
		# full crash.
		local_player_impact.emit(Vector3(-wall_out.x, 0.0, -wall_out.y),
				BoardWallRules.slam_share(force / maxf(skater.weight, 0.001)))


func _on_board_slam_received(peer_id: int, contact: Vector3, force: float) -> void:
	if peer_id == NetworkManager.local_peer_id():
		return
	play_boards_check(contact, force)


func _on_hit_claim_received(hitter_peer_id: int, victim_peer_id: int, host_timestamp: float,
		interp_delay_ms: float, input_lead_ms: float) -> void:
	if not NetworkManager.is_host:
		return
	_deferred_claims.submit(
			LagCompRewind.self_view_time(host_timestamp, input_lead_ms),
			_state_buffer_manager.newest_host_timestamp(),
			_hit_claim.receive_claim,
			[hitter_peer_id, victim_peer_id, host_timestamp, interp_delay_ms, input_lead_ms],
			is_match_paused())


# Relay for PhaseCoordinator.faceoff_prep_announced that recognizes the
# OPENING faceoff (first prep since world setup / reset) and fires the
# pre-game intro signal first, so HUD/camera/crowd listeners can set up
# before the countdown wiring reacts. Runs on host and clients alike —
# both sides' prep announcement funnels through here.
func _on_faceoff_prep_announced_from_coord() -> void:
	_set_ice_cleared_for_crew(false)
	var opening: bool = not _seen_first_prep
	_seen_first_prep = true
	if opening and _pregame_intro_eligible():
		pregame_intro_started.emit(GameRules.PREGAME_INTRO_DURATION)
	elif _phase_coord != null and _phase_coord.last_prep_was_period_intro:
		# Period-start bench intro: camera sweep + period card over the extended
		# prep, mirroring the opening intro's presentation path. The period comes
		# from the coordinator's break-time stash, not the state machine — a
		# client's replicated current_period may not have advanced yet.
		period_intro_started.emit(
				_phase_coord.period_after_break, GameRules.PERIOD_INTRO_DURATION)
	elif _phase_coord != null and _phase_coord.last_prep_preroll > 0.0:
		# Post-goal / stoppage skate-in: hold the countdown until everyone is set
		# so it lands on the extended drop. Guarded by the intro branch above so the
		# opening faceoff never double-counts (its pre-roll is the intro's).
		faceoff_skate_in_started.emit(_phase_coord.last_prep_preroll)
	faceoff_prep_announced.emit()


# Whether the faceoff PhaseCoordinator is currently placing is the opening/
# rematch intro — the one where skaters skate out from their benches. Same
# condition that fires the pre-game intro, evaluated BEFORE this prep's announce
# flips _seen_first_prep (placement runs first on both host and client). Injected
# into PhaseCoordinator as a Callable so it can pick bench vs current-position
# skate-in starts without reaching back into GameManager's flags directly.
func _is_pregame_intro_faceoff() -> bool:
	return (not _seen_first_prep) and _pregame_intro_eligible()


# Whether the opening-faceoff pre-game intro should play. Beyond the mode
# gates, the fresh-match check keeps a mid-game joiner's FIRST prep (some
# later stoppage, normal-length window) from playing a 4 s intro over a 2 s
# prep. The clock counts up in infinite-time mode, down otherwise.
func _pregame_intro_eligible() -> bool:
	if NetworkManager.is_free_play_mode or NetworkManager.is_drill_mode() \
			or NetworkManager.is_replay_mode():
		return false
	if _state_machine == null:
		return false
	if _state_machine.current_period != 1:
		return false
	if _state_machine.scores[0] != 0 or _state_machine.scores[1] != 0:
		return false
	if _state_machine.infinite_time:
		return _state_machine.time_remaining <= 0.01
	return _state_machine.time_remaining >= _state_machine.period_duration - 0.01


# Three Stars of the Game, ranked best first, computed locally from the
# replicated stat counters. Every machine sees the same counters (including
# the host-stamped game-winning-goal flag) and the same sorted-peer-id
# candidate order, and StarOfGameRules breaks ties explicitly, so selection
# is deterministic without an RPC. The GWG bonus scales with the final margin
# (a one-goal winner is the story of the night, a blowout GWG is trivia),
# losing-team stat lines are discounted at selection, and the first star
# always comes from the winning team; humans and bots compete on equal
# footing. The two AI goalies are candidates too (after the skaters in the
# stable order), rated on goals saved above the Mitts-average expectation —
# team shots and scores are replicated, so their scores are as deterministic
# as the skaters'. Can return fewer than three entries (empty when nobody
# registered a counting stat).
func get_stars_of_game() -> Array[PlayerRecord]:
	var result: Array[PlayerRecord] = []
	if _registry == null:
		return result
	var goal_margin: int = 0
	var winning_team: int = -1
	if _state_machine != null:
		goal_margin = absi(_state_machine.scores[0] - _state_machine.scores[1])
		if goal_margin > 0:
			winning_team = 0 if _state_machine.scores[0] > _state_machine.scores[1] else 1
	var peer_ids: Array[int] = []
	for pid: int in _registry.all().keys():
		peer_ids.append(pid)
	peer_ids.sort()
	var scores: Array[float] = []
	var on_losing_team: Array[bool] = []
	for pid: int in peer_ids:
		var rec: PlayerRecord = _registry.get_record(pid)
		scores.append(StarOfGameRules.score(rec.stats, goal_margin))
		on_losing_team.append(winning_team != -1 and rec.team != null
				and rec.team.team_id != winning_team)
	var goalie_candidates: bool = _state_machine != null and teams.size() == 2
	if goalie_candidates:
		for team_id: int in 2:
			scores.append(StarOfGameRules.goalie_score(
					_state_machine.team_shots[1 - team_id],
					_state_machine.scores[1 - team_id]))
			on_losing_team.append(winning_team != -1 and team_id != winning_team)
	for star_idx: int in StarOfGameRules.pick_stars(scores, on_losing_team):
		if star_idx < peer_ids.size():
			result.append(_registry.get_record(peer_ids[star_idx]))
		else:
			result.append(_goalie_star_record(star_idx - peer_ids.size()))
	return result


# A starred goalie has no roster record, so the podium gets a synthesized
# one carrying just what the HUD reads (name, number, team, is_goalie). It
# never enters the registry.
func _goalie_star_record(team_id: int) -> PlayerRecord:
	var rec := PlayerRecord.new(BotIdentityRegistry.goalie_peer_id(team_id), 0, false, teams[team_id])
	var identity: Dictionary = _goalie_identity(team_id)
	rec.player_name = identity.name
	rec.jersey_number = identity.number
	rec.is_bot = true
	rec.is_goalie = true
	return rec


# Replicated team shots-on-goal (NHL convention: goals count as shots). The
# HUD reads this at podium time to caption a starred goalie's saves line.
func get_power_plays(team_id: int) -> int:
	return _state_machine.power_plays[team_id] if _state_machine != null else 0


func get_power_play_goals(team_id: int) -> int:
	return _state_machine.power_play_goals[team_id] if _state_machine != null else 0


func get_team_shots(team_id: int) -> int:
	if _state_machine == null:
		return 0
	return _state_machine.team_shots[team_id]


# ── Scene exit & reset ───────────────────────────────────────────────────────
func _on_game_over() -> void:
	# Highlight reel runs for every game-over (online + Play vs Bots), so it's
	# scheduled ahead of the stat sweep and its gates.
	_schedule_post_game_replay()
	_start_winners_celebration()
	# Ship the game's shot log to clients (analytics B1) — same reasoning: the
	# post-game analytics views are a LOCAL view of the match everyone just
	# played, so this rides ahead of the Supabase upload gates below (those gate
	# what leaves the machine, not what a peer sees of its own game). No-op with
	# no peers, so offline / Play vs Bots costs nothing.
	if NetworkManager.is_host and _advanced_stats_tracker != null:
		NetworkManager.send_shot_events_to_all(
				ShotEvent.encode_list(_advanced_stats_tracker.get_shot_events()))
	if NetworkManager.is_host:
		if _penalties != null:
			_penalties.end_game(_state_machine.period_duration, _state_machine.team_size)
		# Side 0 is the game's home club. A no-op outside a tournament or season.
		tournament.record_result(_state_machine.scores[0], _state_machine.scores[1],
				_state_machine.is_overtime(), _season_lines(), _game_id)
		# The host's own counters ARE the authority — nothing is in flight, so its
		# sweep runs now. Clients get those same counters as one reliable packet
		# that doubles as their cue to run theirs.
		_broadcast_final_stats()
		_finalize_game_stats()
		return
	# A client's counters arrive on a channel with no ordering against the phase
	# byte that brought it here, so anything that changed in the last moments of
	# the game may still be in flight. Wait for the host's final stats rather than
	# sweeping stale ones; the timer is only the safety net for never getting them.
	_arm_final_stats_fallback()


# What the season keeps of the match; empty outside one.
func _season_lines() -> Array[SeasonStatLine]:
	if tournament.season == null or _registry == null or teams.size() != 2:
		return []
	var records: Array[PlayerRecord] = []
	records.assign(_registry.all().values())
	return SeasonBox.lines(records, teams, [_goalie_identity(0), _goalie_identity(1)],
			_state_machine.scores, _state_machine.team_shots, _state_machine.is_overtime())


# Host: push the settled counters to every client, superseding any pending
# contact-path flush (StatsSyncGate) the way an immediate sync does.
func _broadcast_final_stats() -> void:
	_stats_sync_gate.clear()
	if _codec == null or NetworkManager.connected_peer_ids().is_empty():
		return
	NetworkManager.send_final_stats_to_all(_codec.encode_stats())


# Client: the host's settled counters landed. Apply them, then sweep.
func _on_final_stats_received(data: Array) -> void:
	_on_stats_received(data)
	_finalize_game_stats()


# Client: upload what we have if the host's final stats never arrive (it died
# between the world-state packet that ended the game and the reliable send).
# Losing the row entirely is worse than posting one a hit short.
func _arm_final_stats_fallback() -> void:
	var game_id: String = _game_id
	get_tree().create_timer(_FINAL_STATS_WAIT_S).timeout.connect(func() -> void:
		# A rematch started while we waited: that game's row either posted or is
		# gone, and the counters now in the registry belong to the NEW game.
		if _game_id == game_id:
			_finalize_game_stats()
	, CONNECT_ONE_SHOT)


# The end-of-game stat sweep: achievements, Steam career stats, the Supabase
# career row, the shot log, the network-quality row. Runs once per game on every
# peer — the host at the horn, a client when the host's final stats land (or the
# fallback fires). Everything here reads counters that must be settled first,
# which is what the guard and the two entry points are for.
func _finalize_game_stats() -> void:
	if _career_reported:
		return
	_career_reported = true
	if _state_machine == null or _registry == null or _career_reporter == null:
		return
	var local: PlayerRecord = _registry.get_local()
	var team_id: int = -1
	var gf: int = 0
	var ga: int = 0
	var outcome: String = "draw"
	if local != null and local.team != null:
		team_id = local.team.team_id
		gf = _state_machine.scores[team_id]
		ga = _state_machine.scores[1 - team_id]
		if gf > ga:
			outcome = "win"
		elif gf < ga:
			outcome = "loss"
		# Game Pucks + Steam career stats count any real match — online OR a
		# configured "Play vs Bots" game — but never free play or tutorial/drill
		# practice (see _achievements_active). Steam Stats are the player's own
		# account data, so they're NOT gated on share_gameplay_stats or online.
		# The totals are read before this game is recorded so a ladder tier lands
		# on the game that crosses it. No Supabase dependency.
		if _achievements_active() and _trophies != null and _stat_recorder != null:
			var totals_before: Dictionary = _stat_recorder.totals()
			_stat_recorder.record_game(local.stats, outcome)
			_trophies.evaluate_game_over(local.stats,
					{"outcome": outcome, "goals_for": gf, "goals_against": ga},
					Array(NetworkManager.steam_ids_here()), SteamManager.steam_id, totals_before)
	# Supabase career row: EVERY real match counts, offline vs bots exactly like
	# online. Most play happens offline, and a career page that ignores it isn't
	# the player's career. The online/offline distinction is preserved as a column
	# (`is_online`) rather than as an upload gate, so a human-only leaderboard
	# stays possible later without having thrown the data away.
	# Free play, tutorial, and drills are still excluded — game_over doesn't fire
	# in those lobby-less modes, and `_achievements_active` is the established
	# "this was a real match" predicate, so state it rather than rely on that.
	if not _achievements_active():
		return
	# Privacy opt-out: with stat sharing off, no career row is uploaded to Supabase.
	# The Career screen's history reads from that backend data, so it stays empty by
	# the player's choice (see PlayerPrefs.share_gameplay_stats). Local replays and
	# Steam achievements/stats above are unaffected — they never touch the backend.
	if not _uploads_stats():
		return
	# Network-quality row: online only — an offline match has no link to measure.
	# (The helper re-checks its own gates.)
	if not NetworkManager.is_offline_mode:
		_report_net_session("completed")
	# A server plays nobody, but it is the one machine with the match's shots.
	if NetworkManager.is_dedicated_server:
		_report_shots()
		return
	if local == null or local.team == null:
		return
	# Every backend row keys on steam_id. Online sessions always have one; an
	# offline session without Steam running does not, and a row we can't attribute
	# is unreadable by the career screen and pure pollution — so skip it.
	if SteamManager.steam_id == 0:
		return
	# Archival, not gates. `is_online` is the session type; `_peak_humans` is the
	# stronger signal — an online lobby nobody joined is a bot game with extra
	# steps. Stored as a COUNT rather than a "was it ranked" flag: Mitts has no
	# ranked mode, and a count lets a future filter choose its own bar (1 = solo,
	# 2+ = a real opponent, 6 = a full lobby) instead of inheriting this one.
	var is_online: bool = not NetworkManager.is_offline_mode
	_career_reporter.report(local, gf, ga, outcome,
			_game_id, team_id, _state_machine.period_scores, _state_machine.num_periods,
			_state_machine.team_shots[team_id], _state_machine.team_shots[1 - team_id],
			_team_xg_sum(team_id), _team_xg_sum(1 - team_id), is_online, _peak_humans,
			_state_machine.team_size, _state_machine.rule_set,
			roundi(_state_machine.period_duration))
	# Shot-event log (B1) — host-only: it holds the authoritative per-game buffer,
	# so a single batch from the host avoids per-peer duplication. Offline the
	# local player IS the host, so bot games log their shots too (which is what
	# fills the career heatmap). The share gate above is the host's own; each
	# other player's shots go only if that player shares too.
	if NetworkManager.is_host:
		_report_shots()


func _report_shots() -> void:
	if _advanced_stats_tracker == null:
		return
	_career_reporter.report_shot_events(
			_advanced_stats_tracker.get_shot_events(), _game_id,
			NetworkManager.get_peer_steam_id, _state_machine.team_size,
			NetworkManager.peer_shares_stats)


# A server's rows name nobody who has not agreed to it (_report_shots asks each
# player), and it has no preference of its own to read. One run from source is a
# test of the server and not a match.
func _uploads_stats() -> bool:
	if NetworkManager.is_dedicated_server:
		return BuildInfo.VERSION != "dev"
	return PlayerPrefs.share_gameplay_stats


# One network-quality row per game, guarded so the game-over and scene-exit
# paths can both call it without double-posting. `end_reason`: "completed"
# (game over), "quit" (local player left mid-game), or a client-side abnormal
# end from NetworkManager ("host_lost" / "host_ended" / "kicked"). Applies the
# same offline + privacy gates as career stats; the reporter's own 30 s floor
# still filters rage-quit warmups.
func _report_net_session(end_reason: String) -> void:
	if _net_session_reported or _telemetry == null or _net_session_reporter == null:
		return
	if NetworkManager.is_offline_mode or not _uploads_stats():
		return
	_net_session_reported = true
	var role: String = "client"
	if NetworkManager.is_host:
		role = "server" if NetworkManager.is_dedicated_server else "host"
	_net_session_reporter.report(_telemetry.session, role, NetworkSimManager.enabled,
			_game_id, end_reason)


# True for a real match that should award achievements + Steam career stats: any
# online or "Play vs Bots" game, but never free play (a casual endless sandbox)
# or tutorial / penalty-drill practice.
func _achievements_active() -> bool:
	return not NetworkManager.is_free_play_mode and not NetworkManager.is_drill_mode()


# Called from the tutorial-completion paths (TutorialManager / TutorialHUD) each
# time a tutorial is marked complete. Earns the "Student of the Game" puck once
# the whole course is done. Deliberately outside _achievements_active — the
# course runs in tutorial mode, where that gate is closed, so the meta hook is
# called directly. Idempotent downstream (the ledger earns a puck once).
func notify_tutorial_completed() -> void:
	if _trophies == null:
		return
	for id: String in TutorialRegistry.ALL_IDS:
		if not PlayerPrefs.is_tutorial_complete(id):
			return
	_trophies.on_tutorials_complete()


# Latches _ranked_match (see its doc) once two humans share the match, and tracks
# the PEAK human headcount for the career row. Called from
# _on_registry_player_added so both the initial roster population and a mid-match
# join re-evaluate it; _apply_reset re-runs it for rematches.
# Peak rather than final: someone who plays three periods and drops before the
# horn still made it a human game, and a headcount taken at game-over would miss
# them. Counted offline too (the local player is a human), where it reads 1.
func _refresh_ranked_match() -> void:
	if _registry == null:
		return
	var humans: int = 0
	for record: PlayerRecord in _registry.all().values():
		if not record.is_bot:
			humans += 1
	_peak_humans = maxi(_peak_humans, humans)
	if _ranked_match or NetworkManager.is_offline_mode:
		return
	_ranked_match = humans >= 2


# Window-close hook — closes the replay file cleanly when the user clicks
# the OS window's X. Without this, a quit mid-game leaves the .mreplay
# without END_OF_RECORDS or the footer, and the OS may signal mid-write
# leaving the last record torn. NOTIFICATION_WM_CLOSE_REQUEST fires before
# Godot's auto-quit cascade so we have time to drain the worker thread
# synchronously via close_async (which blocks on wait_to_finish). The
# in-game scene-transition path (back to main menu, rematch) already
# closes via on_scene_exit; this only catches the OS-level close case.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_close_replay_file_writer()
	# Release process-lifetime GPU caches before the RenderingServer finalizes.
	# HockeyRink._build_cache (ice/stripe ImageTextures) and ArenaStands'
	# _crowd_material / _layout_cache live in static vars that survive scene
	# changes for perf; a static var is freed at script-unload, AFTER the server,
	# so at exit their RIDs are reported as leaked. As an autoload, GameManager's
	# EXIT_TREE fires only at real app shutdown — covering both the menu-Quit
	# (get_tree().quit()) and window-close paths — while WM_CLOSE covers the
	# window close before the quit cascade. release_shared_cache is idempotent.
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		HockeyRink.release_shared_cache()
		ArenaStands.release_shared_cache()
		# Join the AI worker thread at app shutdown (no-op unless threaded and
		# started) so a live Thread is never leaked past exit.
		_ai_coordinator.shutdown()


func on_scene_exit() -> void:
	set_input_blocked(false)
	_match_pause.resume()
	_pending_remote_pause = []
	# Drain + flush the replay file before tearing down state — close_async
	# blocks until the worker exits, so we must call this while the registry
	# (used to build the footer) is still intact.
	_close_replay_file_writer()
	_replay_file.reset_phase()
	# Session-scoped — a scene exit mid goal-replay must not carry a stale
	# "in replay" flag into the next session (a fresh driver is created there, so
	# a leftover true would let a skip vote fire before any replay is running).
	_in_replay_locally = false
	if _shot_tracker != null:
		_shot_tracker.clear_state()
	if _registry != null:
		_registry.clear_state()
	_state_machine = null
	_spawner = null
	# Stale stashes must not survive into the next session — a sync that
	# landed just as a host vanished mid-join would otherwise be flushed by
	# the next on_slot_assigned and spawn the wrong roster.
	_pending_existing_players = []
	_pending_remote_spawns = []
	_pending_looks = {}
	_reserved_slots.clear()
	_last_ghost_state.clear()
	_tag_up_peers.clear()
	teams.clear()
	puck = null
	goals.clear()
	goalies.clear()
	goalie_controllers.clear()
	puck_controller = null
	_registry = null
	_match_listing = null
	_drop_ins = null
	_pings = null
	_defensive_guide = null
	_codec = null
	_state_buffer_manager = null
	current_snapshot = null
	# Stop + join the AI worker thread (no-op unless started), so a torn-down
	# match never leaves a live thread referencing freed controllers. BEFORE
	# dropping team_brains: the worker ticks them, so it must be joined while
	# they are still the live set.
	_ai_coordinator.shutdown()
	team_brains = []
	HostCostProbe.enabled = false
	# Null PhaseCoordinator's _state_machine before stopping the driver so
	# any replay_stopped signal that fires during teardown returns early from
	# _on_goal_replay_stopped's guard rather than calling handle_phase_entered
	# against partially-torn-down state.
	if _phase_coord != null:
		_phase_coord.cleanup()
	if _goal_replay_driver != null:
		_goal_replay_driver.stop()
		_goal_replay_driver.queue_free()
		_goal_replay_driver = null
	_stop_post_game_replay()
	if _post_game_replay_driver != null:
		_post_game_replay_driver.queue_free()
		_post_game_replay_driver = null
	_stop_intermission_replay()
	if _intermission_replay_driver != null:
		_intermission_replay_driver.queue_free()
		_intermission_replay_driver = null
	# Runs after the drivers stop, so a clip the player armed mid-cinematic has
	# already been handed to the encoder by the stop()'s replay_stopped edge;
	# this only drops whatever was still speculative.
	if _highlight_clip_exporter != null:
		_highlight_clip_exporter.abort()
	_highlights = null
	_recorder = null
	_shot_tracker = null
	_pickup_claim = null
	_poke_claim = null
	_stick_lift_claim = null
	_stick_tie_claim = null
	_hit_claim = null
	if _stick_ties != null:
		_stick_ties.clear()
	_stick_ties = null
	if _fights != null:
		_fights.clear()
	_fights = null
	# Dropped, not cleared: clearing walks the skaters back out of the box, and
	# they are on their way out with the scene.
	_penalties = null
	_latest_penalty_wire = []
	if _punches != null:
		_punches.clear()
	_punches = null
	_phase_coord = null
	_swap_coord = null
	if _debug_overlay:
		_debug_overlay.queue_free()
		_debug_overlay = null
	if _stick_overlay:
		_stick_overlay.queue_free()
		_stick_overlay = null
	# Mid-game exits (quit to free play, host lost, host ended, kicked) still
	# ship a network-quality row — the sessions that end badly are the most
	# diagnostic ones, and the game-over-only path never saw them. No-op when
	# the game already reported at game-over (the _net_session_reported guard).
	# The take() runs unconditionally so a stale reason never survives teardown.
	var abnormal_reason: String = NetworkManager.take_session_end_reason()
	_report_net_session(abnormal_reason if not abnormal_reason.is_empty() else "quit")
	_telemetry = null
	NetworkTelemetry.instance = null
	_last_emitted_clock_secs = -1
	_puck_oob_timer = 0.0
	_teardown_spectator_camera()
	_spectator_peers.clear()
	_game_id = ""
	NetworkManager.prepare_for_new_game()


func reset_game() -> void:
	# Host-authoritative (offline/free-play are is_host too). A stray client call
	# would reset only that client's SM/stats and fork it from the host; the
	# notify_reset_to_all RPC below is authority-gated so no remote harm, but guard
	# for symmetry with return_to_lobby.
	if not NetworkManager.is_host:
		return
	_match_pause.resume()
	_drop_puck_if_carried()
	_apply_reset()
	# Each rematch gets its own .mreplay so the viewer doesn't render two
	# games concatenated as one continuous file with a visible score reset
	# in the middle. Host mints the new game_id and ships it so every peer
	# rolls over to the same filename.
	var new_id: String = ""
	if not _game_id.is_empty():
		new_id = PlayerPrefs.generate_uuid()
	NetworkManager.notify_reset_to_all(new_id)
	_rollover_replay_file_to(new_id)
	# A rematch is a fresh match — its opening faceoff gets the intro too.
	_state_machine.begin_faceoff_prep(GameRules.CENTER_ICE_DOT,
			GameRules.PREGAME_INTRO_DURATION if _pregame_intro_eligible() else 0.0)
	_phase_coord.handle_phase_entered()
	game_reset.emit()


func on_game_reset(new_game_id: String = "") -> void:
	# The rematch RPC can land while this client is mid scene-transition
	# (lobby return / disconnect teardown) — guard like sibling RPC handlers.
	if _state_machine == null:
		return
	_apply_reset()
	_rollover_replay_file_to(new_game_id)
	# Clear client-side carry state so PuckController stops pinning to blade.
	var local_record := _registry.get_local() if _registry != null else null
	if local_record != null and local_record.controller.has_puck:
		local_record.controller.on_puck_released_network()
		puck_controller.notify_local_puck_dropped()
	game_reset.emit()


func _apply_reset() -> void:
	# A rematch is a fresh match: fresh telemetry session (its row keys to the
	# new game_id minted by the rollover) and a re-armed reporter guard, so each
	# game posts exactly one row that aggregates only its own play.
	if _telemetry != null:
		_telemetry.reset_session()
	_net_session_reported = false
	_career_reported = false
	# End any highlight reel (post-game loop or a mid-break intermission cut
	# short by the rematch) and drop the previous match's clips so a rematch's
	# screens only reel their own goals.
	_stop_post_game_replay()
	_stop_intermission_replay()
	if _highlights != null:
		_highlights.clear()
	_highlight_capture.clear()
	_pending_clip_meta = {}
	_state_machine.reset_all()  # also clears the domain-side reserved_slots mirror
	# Clear the host-side reservation store in lockstep with the domain mirror.
	# reset_all() frees the domain slots, so a leftover _reserved_slots entry would
	# force a reconnecting peer into a slot that a rematch joiner/swapper can now
	# retake (double-booking) AND carry the PREVIOUS match's stats into the fresh
	# 0-0 game. Host-only dict; a no-op on clients. Pending expiry timers are token-
	# guarded, so they harmlessly no-op after the clear.
	if _drop_ins != null:
		for steam_id: int in _reserved_slots:
			var held: Dictionary = _reserved_slots[steam_id]
			_drop_ins.left_for_good(held.team_id, held.team_slot, steam_id)
	_reserved_slots.clear()
	if _penalties != null:
		_penalties.clear()
		if NetworkManager.is_host:
			_on_penalty_ledger_changed()
	_seen_first_prep = false  # next prep is a rematch's opening faceoff
	_last_emitted_clock_secs = -1
	_last_ghost_state.clear()
	_clear_tag_up_peers()
	_hit_claim.reset_throttle()
	_deferred_claims.clear()
	_puck_oob_timer = 0.0
	score_changed.emit(0, 0)
	period_synced.emit(1)
	clock_updated.emit(_state_machine.period_duration)
	_registry.reset_all_stats()
	_shot_tracker.reset_all()
	# The shot log is per-GAME, and a rematch doesn't respawn the world that built
	# these — so clear them here or the next game-over posts this game's shots
	# again under the rematch's game_id (and its analytics screens draw both).
	if _advanced_stats_tracker != null:
		_advanced_stats_tracker.reset()
	_client_shot_events.clear()
	if _phase_coord != null:
		_phase_coord.reset_goal_log()
	if _turnover_tracker != null:
		_turnover_tracker.reset()
	if _possession_tracker != null:
		_possession_tracker.reset()
	_grudges.clear()
	stats_updated.emit()
	# A rematch is a fresh match for ranking purposes: re-derive the two-human
	# latch from who's actually still here.
	_ranked_match = false
	_peak_humans = 0
	_refresh_ranked_match()


# ── Return to Lobby ──────────────────────────────────────────────────────────
func return_to_lobby() -> void:
	if not NetworkManager.is_host:
		return
	if NetworkManager.is_dedicated_server:
		NetworkManager.send_party_home()
		return
	if NetworkManager.is_standard_game:
		leave_for_free_play()
		return
	_match_pause.resume()
	_drop_puck_if_carried()
	# Rebuild pending_bot_slots from registry's bot records so the lobby
	# reloads with the same bot configuration the host took into the game.
	# Bots are stripped from the roster (they're not real peers) and instead
	# round-trip as bot-slot markers; this is what restores the "X" action
	# on the host's slot cards. Identities are reconstructed from the
	# PlayerRecord so the lobby card shows the same name/number the bot
	# wore in the previous match instead of falling back to "BOT".
	var bot_slots: Dictionary[int, bool] = {}
	var bot_identities: Dictionary[int, Dictionary] = {}
	if _registry != null:
		for peer_id: int in _registry.all():
			var r: PlayerRecord = _registry.get_record(peer_id)
			if r == null or not r.is_bot or r.team == null:
				continue
			var slot_key: int = LobbySlotKey.encode(r.team.team_id, r.team_slot)
			bot_slots[slot_key] = true
			var bot_identity: Dictionary = r.attributes.to_dict()
			bot_identity["name"] = r.player_name
			bot_identity["number"] = r.jersey_number
			bot_identity["is_left_handed"] = r.is_left_handed
			# Carry the resolved look too, or a rematch re-rolls it: hash-derived
			# cosmetics would survive (same name → same hash) but a card-pinned
			# face/tape/gear pick would silently reset to the fallback.
			bot_identity["face_code"] = r.face_code
			bot_identity["tape_code"] = r.tape_code
			bot_identity["gear_style_code"] = r.gear_style_code
			bot_identity["pose_code"] = r.pose_code
			bot_identities[slot_key] = bot_identity
	NetworkManager.pending_bot_slots = bot_slots
	NetworkManager.pending_bot_identities = bot_identities
	for peer_id: int in NetworkManager.connected_peer_ids():
		NetworkManager.send_bot_slots_to(peer_id, bot_slots, bot_identities)
	NetworkManager.send_return_to_lobby_to_all(_build_lobby_roster_array())


# A party going back to free play ends the tournament its lobby was playing.
func _leave_scene_for_party() -> void:
	_match_pause.resume()
	if NetworkManager.is_host:
		tournament.end_session()
	on_scene_exit()
	NetworkSimManager.clear_pending()


func _on_return_to_lobby(_roster: Array) -> void:
	on_scene_exit()
	NetworkSimManager.clear_pending()
	get_tree().change_scene_to_file(Constants.SCENE_LOBBY)


# Another peer's player changed, or this one's change was refused.
func _on_player_look_changed(peer_id: int) -> void:
	var look: PlayerLook = NetworkManager.held_look(peer_id)
	if _state_machine == null and not NetworkManager.is_host:
		_pending_looks[peer_id] = look
	else:
		_wear_look(peer_id, look)


# The live half of PlayerRegistry.spawn's dressing, in its order: the hand before
# the build, whose reach is cut to it, and tape and gear before the lettering.
func _wear_look(peer_id: int, look: PlayerLook) -> void:
	var record: PlayerRecord = _registry.get_record(peer_id) if _registry != null else null
	if record == null:
		return
	record.player_name = look.player_name
	record.jersey_number = look.jersey_number
	record.is_left_handed = look.is_left_handed
	record.attributes = look.attributes
	record.tape_code = look.tape_code
	record.gear_style_code = look.gear_style_code
	record.face_code = look.face_code
	record.title_id = look.title_id
	record.pose_code = look.pose_code
	var skater: Skater = record.skater
	skater.is_left_handed = look.is_left_handed
	record.controller.apply_attributes(look.attributes)
	_registry.refresh_caps(peer_id)
	skater.set_player_name(look.player_name)
	skater.set_tape_config(StickTapeConfig.from_code(look.tape_code))
	skater.set_gear_style(GearStyleConfig.from_code(look.gear_style_code))
	skater.set_face(look.face_code)
	skater.set_jersey_info(look.player_name, look.jersey_number)


# Live-update the local skater + record when the player edits their identity
# via the SideMenu's player card.
func _on_local_identity_changed(p_name: String, p_number: int, p_is_left: bool) -> void:
	if _registry == null:
		return
	var record: PlayerRecord = _registry.get_local()
	if record == null:
		return
	record.player_name = p_name
	record.jersey_number = p_number
	record.is_left_handed = p_is_left
	if record.skater != null:
		record.skater.set_player_name(p_name)
		record.skater.set_jersey_info(p_name, p_number)
		record.skater.is_left_handed = p_is_left


# Repaints the local skater's tape job live.
func _on_local_tape_changed(tape_code: int) -> void:
	if _registry == null:
		return
	var record: PlayerRecord = _registry.get_local()
	if record == null:
		return
	record.tape_code = tape_code
	if record.skater != null:
		record.skater.set_tape_config(StickTapeConfig.from_code(tape_code))


# Puts the local skater's new face on live.
func _on_local_face_changed(face_code: int) -> void:
	if _registry == null:
		return
	var record: PlayerRecord = _registry.get_local()
	if record == null:
		return
	record.face_code = face_code
	if record.skater != null:
		record.skater.set_face(face_code)


func _on_local_title_changed(title_id: String) -> void:
	var record: PlayerRecord = _registry.get_local() if _registry != null else null
	if record != null:
		record.title_id = title_id


func _on_local_poses_changed(pose_code: int) -> void:
	var record: PlayerRecord = _registry.get_local() if _registry != null else null
	if record != null:
		record.pose_code = pose_code


# Repaints the local skater's gear (skate/glove color) live.
func _on_local_gear_style_changed(gear_style_code: int) -> void:
	if _registry == null:
		return
	var record: PlayerRecord = _registry.get_local()
	if record == null:
		return
	record.gear_style_code = gear_style_code
	if record.skater != null:
		record.skater.set_gear_style(GearStyleConfig.from_code(gear_style_code))


# Pushes new attribute multipliers into the live local controller. Always
# updates the record (so the next respawn lands the new values), but only
# touches the running controller when we're not in an active online match,
# where every peer simulates the numbers it began with.
func _on_local_attributes_changed(attrs: PlayerAttributes) -> void:
	if _registry == null or attrs == null:
		return
	var record: PlayerRecord = _registry.get_local()
	if record == null:
		return
	record.attributes = attrs
	# Customized your build — a moment puck, fired directly (this signal only
	# fires from the free-play picker Apply, where the game-over sweep never runs).
	if _trophies != null:
		_trophies.on_build_edited()
	if NetworkManager.is_in_online_match() and not NetworkManager.connected_peer_ids().is_empty():
		return
	if record.controller != null:
		(record.controller as SkaterController).apply_attributes(attrs)
		# Refresh the memoized per-peer caps so bots model this player's new build.
		_registry.refresh_caps(record.peer_id)


# The leader changed the clubs of the free play this machine is a guest in. In a
# lobby the same notice is the lobby's.
func _on_team_colors_changed(home_color_slot: int, away_color_slot: int) -> void:
	if NetworkManager.is_free_play_mode:
		_wear_club_colors(home_color_slot, away_color_slot)


# Re-tints free play when its host picks a new favorite club from the SideMenu's
# player card: everyone on the home side and its goalie, and the away side too
# when apply_preferred_color re-rolled it to avoid a collision.
func _wear_club_colors(home_color_slot: int, away_color_slot: int) -> void:
	if teams.size() < 2:
		return
	var home_changed: bool = teams[0].color_slot != home_color_slot
	var away_changed: bool = teams[1].color_slot != away_color_slot
	if not home_changed and not away_changed:
		return
	teams[0].color_slot = home_color_slot
	teams[1].color_slot = away_color_slot
	if home_changed:
		_apply_team_colors_to_actors(0)
	if away_changed:
		_apply_team_colors_to_actors(1)
	var home_c: Dictionary = TeamColorRegistry.get_colors(teams[0].color_slot, 0)
	var away_c: Dictionary = TeamColorRegistry.get_colors(teams[1].color_slot, 1)
	team_colors_ready.emit(home_c.primary, home_c.secondary, away_c.primary, away_c.secondary)


func _apply_team_colors_to_actors(team_id: int) -> void:
	var colors: Dictionary = TeamColorRegistry.get_colors(teams[team_id].color_slot, team_id)
	# `goalies` is stored positionally ([top, bottom]) while team_id is
	# semantic (0 = home = bottom net, 1 = away = top net) — indexing the
	# array directly by team_id flips the two. Route through the team's
	# goalie_controller, which is the authoritative team-to-goalie binding
	# set up in _spawn_goalies.
	var gc: GoalieController = teams[team_id].goalie_controller
	if gc != null and gc.goalie != null:
		_dress_goalie(gc.goalie, team_id)
	if _registry == null:
		return
	for peer_id: int in _registry.all():
		var record: PlayerRecord = _registry.get_record(peer_id)
		if record == null or record.skater == null or record.team == null:
			continue
		if record.team.team_id != team_id:
			continue
		record.jersey_color = colors.jersey
		record.helmet_color = colors.helmet
		record.pants_color = colors.pants
		record.socks_color = colors.socks
		record.jersey_stripe_color = colors.jersey_stripe
		record.pants_stripe_color = colors.pants_stripe
		record.socks_stripe_color = colors.socks_stripe
		record.text_color = colors.text
		record.text_outline_color = colors.text_outline
		record.secondary_color = colors.secondary
		record.skater.set_uniform(colors)
		record.skater.set_jersey_info(record.player_name, record.jersey_number)


func _build_lobby_roster_array() -> Array:
	var result: Array = []
	if _registry == null:
		return result
	for peer_id: int in _registry.all():
		var r: PlayerRecord = _registry.get_record(peer_id)
		# Bots are not real peers — they round-trip through pending_bot_slots,
		# not the roster. Including them here would render them as human-filled
		# cards in the lobby with no remove action.
		if r.is_bot:
			continue
		var team_id: int = r.team.team_id if r.team != null else 0
		result.append([peer_id, team_id, r.team_slot, r.player_name,
				r.is_left_handed, r.jersey_number, false] + r.look().cosmetics_to_wire())
	# Spectators aren't in _registry, so without this they'd come back to the
	# lobby as orphan peers — no slot, no name, no jersey number — and the
	# host's identity lookup would default everything to "Player" / 10. Append
	# them explicitly using the names/handedness/numbers tracked by
	# NetworkManager from request_join. Spectator slots are reassigned 0..N
	# since the original index isn't preserved across the game session.
	var spec_idx: int = 0
	for peer_id: int in _spectator_peers:
		result.append([peer_id, GameRules.SPECTATOR_TEAM_ID, spec_idx,
				NetworkManager.get_peer_name(peer_id),
				NetworkManager.get_peer_handedness(peer_id),
				NetworkManager.get_peer_number(peer_id)])
		spec_idx += 1
	return result


# Re-read the free-play goalie difficulty and push it onto the live crease
# goalies without a match reload. Free play is effectively the main menu (no
# reload path), so the options-panel goalie dropdown tunes the running goalies in
# place. No-op outside free play and on peers with no host-side goalie controllers.
func refresh_freeplay_goalie_difficulty() -> void:
	if not NetworkManager.is_free_play_mode:
		return
	goalie_skill_profile = GoalieSkillProfile.for_difficulty(PlayerPrefs.freeplay_goalie_difficulty)
	AIGoalieModel.set_goalie_profile(goalie_skill_profile)
	AIShotOdds.use_tier(goalie_skill_profile.tier)
	for gc: GoalieController in goalie_controllers:
		gc.apply_skill_profile(goalie_skill_profile)


# Host: the tournament or season, or the empty dictionary outside one, to every
# client. Runs on every change, a session ending included.
func _broadcast_tournament() -> void:
	if NetworkManager.is_host:
		NetworkManager.send_tournament_to_all(tournament.to_wire())


func _send_tournament_to(peer_id: int) -> void:
	if NetworkManager.is_host:
		NetworkManager.send_tournament_to(peer_id, tournament.to_wire())


# The Game Puck for a cup goes to whoever skated in the final: a spectator has
# no record in the registry.
func _on_cup_won() -> void:
	if _trophies != null and _achievements_active() \
			and _registry != null and _registry.get_local() != null:
		_trophies.on_cup_won()


func _on_tournament_synced(data: Dictionary) -> void:
	if not NetworkManager.is_host:
		tournament.adopt_remote(data, party.trip.brings_a_cup())


func return_to_free_play() -> void:
	# Free play is the new "home" — there is no main menu screen to land on.
	# Tear down whatever activity the player was in (lobby, match, tutorial,
	# replay), re-arm offline mode with the player's favorite home palette
	# and a random away, and drop them back on the ice. The SideMenu
	# (opened with Escape) is where they pick a new activity.
	on_scene_exit()
	NetworkSimManager.clear_pending()
	NetworkManager.reset()
	NetworkManager.start_free_play()
	get_tree().change_scene_to_file(Constants.SCENE_HOCKEY)


# Out of a lobby or a match: a host takes whoever is with it along.
func leave_for_free_play() -> void:
	if party.trip.is_away():
		party.trip.leave()
	elif party.leads_others():
		party.bring_back()
	else:
		return_to_free_play()


# From the replay viewer back to where `watched` was opened from: the lobby of
# the season still being played, or else the career screen's games.
func return_to_replays(watched: String) -> void:
	NetworkManager.pending_watched_replay = watched
	if tournament.season != null:
		on_scene_exit()
		NetworkSimManager.clear_pending()
		get_tree().change_scene_to_file(Constants.SCENE_LOBBY)
		return
	return_to_free_play()


# ── Helpers ──────────────────────────────────────────────────────────────────
func _puck_speed_volume(speed: float) -> float:
	return lerpf(-10.0, 0.0, clampf((speed - 1.0) / 20.0, 0.0, 1.0))


# Base loudness bumps layered on top of the speed curve for the two save cues.
# `_puck_speed_volume` ceilings at 0 dB (it only attenuates), so a hard clang off
# the iron or a fat pad save was never louder than the stream baseline; the bump
# lets a save carry the way it should. Post rings brighter/louder than the
# damped pad thump. Kept in sync with ReplayEventReplayer's mirrored constants.
const _POST_SAVE_VOLUME_BUMP_DB: float = 4.0
const _PAD_SAVE_VOLUME_BUMP_DB: float = 2.0


# Pitch for a puck-off-the-post cue. A hard shot rings the iron bright and
# sharp; a slow puck clunks dull. Speed-driven off the same replicated puck
# velocity the volume uses, so host and remote peers ring a given post alike.
# Kept in sync with ReplayEventReplayer._post_pitch.
func _post_pitch(speed: float) -> float:
	return lerpf(0.9, 1.12, clampf((speed - 5.0) / 25.0, 0.0, 1.0))


# True if a broadcast contact cue arriving now is the echo of a local (predicted)
# play this peer already made — see the _local_*_cue_at doc-block. The window is
# the expected echo delay: the local play leads the host's broadcast by ~one RTT
# (the client's prediction runs ahead, the host echoes back a round-trip later),
# the same RTT-based hand-off the puck predictor's post-contact window uses.
# Clamped so a normal RTT can't under-cover the echo and a lag spike can't gate a
# genuinely separate second contact. `local_cue_at` starts far in the past, so a
# peer that never played locally (never predicted the contact) is never suppressed.
func _cue_is_echo(local_cue_at: float) -> bool:
	var window: float = clampf(NetworkManager.get_latest_rtt_ms() / 1000.0 + 0.05, 0.08, 0.5)
	return NetworkManager.local_time() - local_cue_at < window


# The echo of the local player's own touch, strip or block. The broadcast names no
# player, so the window is wide enough to take a late one of the touch already
# cued, and another player's touch inside it goes unheard with it.
func _own_touch_cue_is_echo(local_cue_at: float) -> bool:
	return NetworkManager.local_time() - local_cue_at \
			< NetworkManager.get_latest_rtt_ms() / 1000.0 + _OWN_TOUCH_ECHO_SLACK_S


# Pitch for a blade deflection cue. A low-speed result is a bobble (the blade
# smothered the puck) and reads duller; a faster exit is a live redirect and reads
# sharp. Speed-driven off the same replicated puck velocity the volume uses, so
# host and remote peers classify a given deflect identically. `puck` may be null
# when a remote cue arrives between spawns — fall back to the redirect pitch.
func _deflection_pitch(speed: float) -> float:
	if puck != null and speed < puck.bobble_speed_threshold:
		return 0.85
	return 1.2


# Drops a carried puck and notifies the remote carrier. Returns the carrier
# peer_id (-1 if no carrier). Host-only — safe to call from dead phases.
func _drop_puck_if_carried() -> int:
	if puck == null or puck.carrier == null:
		return -1
	var carrier_peer_id: int = _resolve_skater_peer_id(puck.carrier)
	puck.drop()
	if carrier_peer_id != -1 and NetworkManager.connected_peer_ids().has(carrier_peer_id):
		NetworkManager.notify_puck_dropped_to_carrier(carrier_peer_id)
	return carrier_peer_id


func _push_lobby_assignments_to_clients() -> void:
	var slots: Dictionary = NetworkManager.pending_lobby_slots
	# Two-phase fan-out. Phase 1 spawns every assigned player on the host and
	# tells each client its own slot — but does NOT broadcast spawn_remote_skater.
	# Phase 2 then sends every connected peer a single sync_existing_players
	# carrying the complete roster minus themselves. Routing every peer through
	# exactly one delivery channel is what prevents the double-spawn that
	# orphaned phantom skaters on clients (a broadcast spawn plus the same peer
	# inside a later client's sync). It also lets the sync carry full attributes
	# via _collect_existing_player_data.
	for peer_id: int in slots:
		if peer_id == 1:
			continue
		var entry: Dictionary = slots[peer_id]
		var team_id: int = entry.team_id
		var team_slot: int = entry.team_slot
		if team_id == GameRules.SPECTATOR_TEAM_ID:
			# Spectators get the slot-assignment RPC so they take the SpectatorCamera
			# path on the client. No state-machine slot is reserved and no skater is
			# spawned; the phase-2 sync below renders the player actors for them.
			_spectator_peers[peer_id] = true
			NetworkManager.send_slot_assignment(peer_id, team_slot, team_id,
					Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0))
			continue
		_spawn_player_and_broadcast(
				peer_id, team_id, team_slot,
				entry.get("is_left_handed", true),
				entry.get("player_name", "Player"),
				entry.get("jersey_number", 10), false, false)
	# Phase 2: registry now holds the full roster. Sync it to each peer,
	# excluding their own record (clients spawn their own skater locally via
	# on_slot_assigned, so re-sending it would spawn a remote-controlled twin).
	var full: Array[Array] = _collect_existing_player_data()
	for peer_id: int in slots:
		if peer_id == 1:
			continue
		NetworkManager.send_sync_existing_players(peer_id, _roster_excluding(full, peer_id))
		_send_penalty_ledger_to(peer_id)
	NetworkManager.pending_lobby_slots = {}


# Returns a copy of a roster array (as built by _collect_existing_player_data)
# with the given peer's entry removed. Used so a client's existing-players sync
# never contains itself.
func _roster_excluding(roster: Array[Array], peer_id: int) -> Array[Array]:
	var out: Array[Array] = []
	for entry: Array in roster:
		if entry[0] != peer_id:
			out.append(entry)
	return out


func _spawn_bots_from_lobby() -> void:
	# Host-only. Iterates pending_bot_slots (set by lobby toggles), spawns an
	# AIController-driven skater per marked slot, and broadcasts a remote-skater
	# spawn so clients render each bot through their existing RemoteController
	# pipeline. Synthetic peer_ids from BOT_ID_BASE (10000) upward avoid
	# colliding with real peers; send_slot_assignment is skipped because it
	# targets peer_ids and bots have no peer connection.
	if not NetworkManager.is_host:
		return
	if NetworkManager.pending_bot_slots.is_empty():
		return
	# The lobby cast these seats as it was drawn, so this changes nobody there;
	# a match started without a lobby is cast here.
	NetworkManager.cast_bots(teams[0].color_slot, teams[1].color_slot, _state_machine.team_size)
	var bot_id: int = 0
	for slot_key: int in NetworkManager.pending_bot_slots:
		if not NetworkManager.pending_bot_slots[slot_key]:
			continue
		# Slot keys for non-spectator slots: team*MAX_PER_TEAM+slot (the fixed
		# capacity stride — see LobbySlotKey). Spectator keys are >= 100 and
		# bots can't occupy them; skip defensively.
		if slot_key < 0 or slot_key >= PlayerRules.MAX_PER_TEAM * 2:
			continue
		var team_id: int = LobbySlotKey.team_id(slot_key)
		var team_slot: int = LobbySlotKey.slot(slot_key)
		# 3v3 never fields the D slots even if a stale bot toggle survives a
		# mode flip — the latched size is the roster authority.
		if team_slot >= _state_machine.team_size:
			continue
		# Refuse to overwrite a slot that a human already claimed.
		if _slot_already_taken(team_id, team_slot):
			continue
		_spawn_bot_and_broadcast(bot_id, team_id, team_slot,
				NetworkManager.pending_bot_identities.get(slot_key, {}))
		bot_id += 1
	# Clear after spawning so a return-to-lobby + restart starts fresh; the
	# host will re-toggle bot slots in the next lobby session if desired.
	NetworkManager.pending_bot_slots = {}
	NetworkManager.pending_bot_identities = {}


# Clients take a bot by the RPC humans come in on, as a RemoteController-driven
# skater because its peer_id is not their own. The broadcast is a lobby bot's only
# delivery: it spawns after _push_lobby_assignments_to_clients runs, so it is in no
# sync_existing_players payload.
func _spawn_bot_and_broadcast(bot_id: int, team_id: int, team_slot: int,
		identity: Dictionary) -> PlayerRecord:
	var team: Team = teams[team_id]
	var colors: Dictionary = TeamColorRegistry.get_colors(team.color_slot, team_id)
	var record: PlayerRecord = _registry.spawn_bot(bot_id, team_slot, team, identity)
	_state_machine.register_remote_assigned_player(record.peer_id, team_slot, team_id)
	# In the peer maps before the broadcast, which reads the get_peer_* values.
	NetworkManager.set_peer_face(record.peer_id, record.face_code)
	NetworkManager.set_peer_tape_code(record.peer_id, record.tape_code)
	NetworkManager.set_peer_gear_style(record.peer_id, record.gear_style_code)
	NetworkManager.set_peer_poses(record.peer_id, record.pose_code)
	NetworkManager.send_spawn_remote_skater(record.peer_id, team_slot, team_id,
			colors.jersey, colors.helmet, colors.pants,
			record.is_left_handed, record.player_name, record.jersey_number, record.attributes)
	return record


func _seat_bot_for_leaver(team_id: int, team_slot: int) -> void:
	var names: Array[String] = []
	# Counted down from the top, where the lobby's bots count up: the goal log and
	# the shots still name a bot who has gone by his id.
	var bot_id: int = PlayerRules.MAX_PER_TEAM * 2 - 1
	for peer_id: int in _registry.all():
		names.append(_registry.get_record(peer_id).player_name)
	while bot_id > 0 and _registry.has(NetworkManager.BOT_ID_BASE + bot_id):
		bot_id -= 1
	var record: PlayerRecord = _spawn_bot_and_broadcast(bot_id, team_id, team_slot,
			BotIdentityRegistry.cast(TeamColorRegistry.get_preset_name(teams[team_id].color_slot),
					LobbySlotKey.encode(team_id, team_slot), _state_machine.team_size, names))
	_start_at_bench(record.peer_id)


func _slot_already_taken(team_id: int, team_slot: int) -> bool:
	for peer_id: int in _registry.all():
		var r: PlayerRecord = _registry.get_record(peer_id)
		if r.team.team_id == team_id and r.team_slot == team_slot:
			return true
	return false


# Public AI-facing snapshot accessor. Captured snapshots and query timestamps
# both live in `NetworkManager.local_time()` (session-relative) — same time
# base as world-state broadcast headers and client claim RPCs, so callers
# can mix host-internal and client-supplied timestamps freely. Pass 0 for
# the freshest captured state.
# `out`, when supplied, is refilled in place instead of a fresh snapshot being
# allocated — for the per-tick AI query only, whose caller owns the snapshot.
func get_state_delayed(delay_seconds: float, out: WorldSnapshot = null) -> WorldSnapshot:
	if _state_buffer_manager == null:
		return null
	var ts: float = NetworkManager.local_time() - delay_seconds
	return _state_buffer_manager.get_state_at(ts, out)


# Every remote skater's forecast, for the local player's own prediction. One list
# refilled: it is read every tick and at every snapshot.
var _remote_forecast_list: Array[ContactForecast] = []

func _remote_forecasts() -> Array[ContactForecast]:
	_remote_forecast_list.clear()
	if _registry == null:
		return _remote_forecast_list
	var players: Dictionary = _registry.all()
	for peer_id: int in players:
		var rec: PlayerRecord = players[peer_id]
		var remote: RemoteController = rec.controller as RemoteController
		if rec.skater != null and remote != null and remote.forecast != null:
			_remote_forecast_list.append(remote.forecast)
	return _remote_forecast_list


# Bots' discrete-event reaction delay. Positions/velocities on `snap` stay
# real time; only the puck's CARRIER signal is debounced, so the AI keeps
# acting on its prior read of who-controls-the-puck for carrier_reaction_delay
# seconds after the puck actually changes hands (a pass release, reception, or
# strip) before recognising it — the human "can't react to a pass within a
# tick" model. Self-possession is exempted: the real carrier is stashed on the
# snapshot so a bot reads its OWN possession instantly (see SkaterAgentState-
# Machine have_puck).
#
# The commit rule (and why it is bounded rather than restart-on-change) lives on
# CarrierBelief. Shared across all bots — difficulty is a global match setting
# and a possession change affects both teams symmetrically (matching how the
# team brains are reticked together).
#
# This belief is TEAM SHAPE only. Whether a bot goes and gets a live puck is
# individual reactivity and reads the REAL carrier on its own clock
# (SkaterAgentStateMachine._loose_elapsed_s) — gating that on this lagged belief
# is what used to freeze the whole team off a loose puck for the full window.
func _apply_bot_carrier_reaction_delay(snap: WorldSnapshot, delta: float) -> void:
	if snap.puck_state == null:
		return
	var real_carrier: int = snap.puck_state.carrier_peer_id
	snap.real_puck_carrier_peer_id = real_carrier
	# StateBufferManager._interpolate_puck returns the live ring-buffer object
	# directly when the query is at/after the newest sample (the common case for
	# get_state_delayed(0.0)). Writing the debounced carrier into it would
	# corrupt the authoritative buffer that lag-comp rewind + reconcile read, so
	# the AI snapshot points at a private scratch copy whose carrier we debounce.
	_ai_puck_scratch.copy_from(snap.puck_state)
	snap.puck_state = _ai_puck_scratch
	var delay: float = bot_skill_profile.carrier_reaction_delay_s if bot_skill_profile != null else 0.0
	snap.puck_state.carrier_peer_id = _carrier_belief.update(real_carrier, delay, delta)


func _collect_existing_player_data() -> Array[Array]:
	var existing: Array[Array] = []
	var carrier: Skater = puck.get_carrier() if puck != null else null
	for peer_id: int in _registry.all():
		var r: PlayerRecord = _registry.get_record(peer_id)
		var attrs: PlayerAttributes = r.attributes if r.attributes != null else PlayerAttributes.neutral()
		existing.append([peer_id, r.team_slot, r.team.team_id,
				r.jersey_color, r.helmet_color, r.pants_color,
				r.is_left_handed, r.player_name, r.jersey_number,
				attrs.height, attrs.weight, attrs.profile,
				attrs.curve, attrs.flex, attrs.length,
				r.tape_code, r.face_code, r.gear_style_code, r.title_id,
				r.pose_code, carrier != null and r.skater == carrier])
	return existing


# The roster entry's carrier flag: a joiner's only word of who holds the puck,
# since carrier events outlive the snapshot block by a second at most and the
# carrier view is never read off world state. -1 when nobody carries.
const ROSTER_CARRIES_PUCK: int = 20
# The roster entry's Titles id, "" for none.
const ROSTER_TITLE: int = 18
# The roster entry's packed FigurePoses picks.
const ROSTER_POSES: int = 19

static func roster_carrier_peer_id(player_data: Array) -> int:
	for entry: Array in player_data:
		if entry.size() > ROSTER_CARRIES_PUCK and bool(entry[ROSTER_CARRIES_PUCK]):
			return int(entry[0])
	return -1


# ── Getters passed as Callables to collaborators ─────────────────────────────
func _get_puck_controller() -> PuckController:
	return puck_controller


func _get_goalie_controllers() -> Array:
	return goalie_controllers


# ── World state (NetworkManager provider callback) ───────────────────────────
func get_world_state() -> PackedByteArray:
	var state: PackedByteArray = _codec.encode_world_state() if _codec != null else PackedByteArray()
	if state.is_empty():
		return state
	var ts: float = NetworkManager.local_time()
	# In-memory recorder feeds GoalReplayDriver; gated by is_replay_mode and by
	# GOAL_CELEBRATION past the goal's tail (see _recorder_closed).
	if _recorder != null and not NetworkManager.is_replay_mode() \
			and not _recorder_closed(ts):
		_recorder.record_frame(state, ts)
	# The file recorder throttles to REPLAY_FILE_RATE and skips dead-puck phase
	# ticks past the first one (see ReplayFileRecorder.should_record).
	_record_world_state_to_file(ts, state)
	return state


# Tee a broadcast world-state frame into the .mreplay file. The viewer
# interpolates between snapshots, so the steady PLAYING stream is decimated from
# STATE_RATE to REPLAY_FILE_RATE at no perceptible playback cost. The throttle
# and the phase rules are the recorder's.
func _record_world_state_to_file(host_ts: float, data: PackedByteArray) -> void:
	_replay_file.record_frame(host_ts, data, _live_phase())


# The phase the recorder judges a frame by, or -1 before the state machine
# exists (record everything).
func _live_phase() -> int:
	return _state_machine.current_phase if _state_machine != null else -1


# ── Public API consumed by controllers, HUD, camera, scoreboard ──────────────
func is_host() -> bool:
	return NetworkManager.is_host


# False on a client whose scene is up and whose host has not seated him yet.
func is_world_up() -> bool:
	return _state_machine != null


func is_movement_locked() -> bool:
	if _state_machine == null:
		return false
	return _state_machine.is_movement_locked()


# Whether skaters pass through each other (PhaseRules.suspends_contact): read by
# each skater's collision resolve through the game_state interface.
func is_contact_suspended() -> bool:
	if _state_machine == null:
		return false
	return PhaseRules.suspends_contact(_state_machine.current_phase)


# The fight's stoppage (GamePhase.Phase.FIGHT). Read by the bots, who stand down.
func is_in_fight() -> bool:
	return _state_machine != null and _state_machine.current_phase == GamePhase.Phase.FIGHT


# Every peer: FightFocus.nearest over the roster. The fight camera centres on it.
func fight_focus(near: Vector3) -> Vector3:
	if _registry == null:
		return Vector3.INF
	return FightFocus.nearest(_registry.skaters(), near)


# True during the FACEOFF_PREP countdown. Read by SkaterController's gait
# (via the game_state interface) to pose the faceoff ready stance — phase is
# replicated, so every machine answers identically.
func is_faceoff_prep() -> bool:
	if _state_machine == null:
		return false
	return _state_machine.current_phase == GamePhase.Phase.FACEOFF_PREP


# True during the between-period break (END_OF_PERIOD). Read by
# SkaterController.tick_faceoff_approach (via the game_state interface) so the
# period-break skate-off glide runs under the same movement lock that freezes
# everything else — same replicated-phase determinism as is_faceoff_prep.
func is_period_break() -> bool:
	if _state_machine == null:
		return false
	return _state_machine.current_phase == GamePhase.Phase.END_OF_PERIOD


# Seconds until the puck drops during FACEOFF_PREP (0 otherwise). Read by the AI
# center to time its draw swing to crest on the drop (AIController).
func faceoff_time_until_drop() -> float:
	if _state_machine == null:
		return 0.0
	return _state_machine.faceoff_prep_time_until_drop()


# Cosmetic: the scorer raises the stick and bounces through the
# GOAL_CELEBRATION beat. goal_scored is emitted locally on every machine (host
# detects, clients get notify_goal), so the timer starts EVERYWHERE for the
# scorer's record: machines that simulate the skater apply the raised-stick
# pose (which rides the hand/blade wire state outward, including the host's sim
# of a remote human scorer), and every machine's gait reads the same timer for
# the celebration leg bounce (legs are computed locally per machine and never
# ride the wire). The window opens once the goal clip has closed, so the
# replay never records a stick the knees and fist do not replay with it.
func _trigger_scorer_celebration(_team: Team, scorer_name: String,
		_assist1: String, _assist2: String) -> void:
	if scorer_name.is_empty():
		return
	for record: PlayerRecord in _registry.all().values():
		if record.player_name != scorer_name or record.controller == null:
			continue
		record.controller.start_celebration(
				GameRules.GOAL_CELEBRATION_DURATION - GoalReplayRules.POST_GOAL_TAIL,
				GoalReplayRules.POST_GOAL_TAIL)
		return


# Cosmetic, on every machine as the scorer's is: the winning team raises its
# sticks through the organ's final riff. A tie has no winners.
func _start_winners_celebration() -> void:
	var scores: Array[int] = _state_machine.scores
	if scores[0] == scores[1]:
		return
	var winners: int = 0 if scores[0] > scores[1] else 1
	for record: PlayerRecord in _registry.all().values():
		if record.controller != null and record.team != null \
				and record.team.team_id == winners:
			record.controller.start_celebration(
					GameRules.FINAL_CELEBRATION_S, GameRules.FINAL_CELEBRATION_LEAD_S)


func allows_blade_aim_during_lock() -> bool:
	if _state_machine == null:
		return false
	return _state_machine.allows_blade_aim_during_lock()


func is_input_blocked() -> bool:
	return _input_blocked


func set_input_blocked(blocked: bool) -> void:
	_input_blocked = blocked


func can_pause_match() -> bool:
	return MatchPause.allowed(NetworkManager.is_host, _state_machine != null
			and _state_machine.current_phase == GamePhase.Phase.GAME_OVER)


func is_match_paused() -> bool:
	return _match_pause.is_paused()


func is_match_resuming() -> bool:
	return _match_pause.state() == MatchPause.State.RESUMING


# The host's alone: a client's pause is the host's, taken and lifted by its
# notices. With anyone else in the match a resume is counted down first.
func set_match_paused(paused: bool) -> void:
	if not NetworkManager.is_host:
		return
	if paused:
		if can_pause_match():
			_match_pause.pause()
	elif NetworkManager.connected_peer_ids().is_empty():
		_match_pause.resume()
	elif _match_pause.state() == MatchPause.State.PAUSED:
		_resume_deadline_ms = Time.get_ticks_msec() + roundi(RESUME_COUNTDOWN_S * 1000.0)
		_match_pause.begin_countdown(RESUME_COUNTDOWN_S)
		var timer: SceneTreeTimer = get_tree().create_timer(RESUME_COUNTDOWN_S, true, false, true)
		timer.timeout.connect(_on_resume_countdown_elapsed)


# A pause lifted another way while the count ran (a session reset) and taken
# again must not be cut short by the old count.
func _on_resume_countdown_elapsed() -> void:
	if _match_pause.state() == MatchPause.State.RESUMING:
		_match_pause.resume()


func _on_match_pause_changed(paused: bool) -> void:
	# The pause is not a stall: restart the host-tick gap telemetry across it.
	_last_phys_tick_us = 0
	_hitch_sampler.skip_frame()
	if paused:
		_paused_at_ms = Time.get_ticks_msec()
	elif _telemetry != null:
		_telemetry.session.record_pause((Time.get_ticks_msec() - _paused_at_ms) / 1000.0)
	NetworkManager.send_match_pause_to_all(
			MatchPause.State.PAUSED if paused else MatchPause.State.RUNNING, 0.0)
	match_pause_changed.emit(paused)


func _on_match_resuming(seconds: float) -> void:
	NetworkManager.send_match_pause_to_all(MatchPause.State.RESUMING, seconds)
	match_resume_countdown.emit(seconds)


# A peer that joins a paused match takes the pause as it stands.
func _send_pause_to_joiner(peer_id: int) -> void:
	if not NetworkManager.is_host or not _match_pause.is_paused():
		return
	var left_s: float = maxf(_resume_deadline_ms - Time.get_ticks_msec(), 0.0) / 1000.0
	NetworkManager.send_match_pause_to(peer_id, _match_pause.state(),
			left_s if is_match_resuming() else 0.0)


func _on_remote_match_pause(state: int, countdown_s: float) -> void:
	# A joiner still loading has no world to freeze, and a frozen tree would
	# stall the load.
	if _state_machine == null or NetworkManager.scene_swap_pending:
		_pending_remote_pause = [] if state == MatchPause.State.RUNNING else \
				[state, Time.get_ticks_msec() + roundi(countdown_s * 1000.0)]
		return
	_apply_remote_match_pause(state, countdown_s)


func _apply_pending_remote_pause() -> void:
	if _pending_remote_pause.is_empty():
		return
	var state: int = _pending_remote_pause[0]
	var left_s: float = maxf((_pending_remote_pause[1] as int) - Time.get_ticks_msec(), 0.0) / 1000.0
	_pending_remote_pause = []
	_apply_remote_match_pause(state, left_s)


func _apply_remote_match_pause(state: int, countdown_s: float) -> void:
	match state:
		MatchPause.State.PAUSED:
			_match_pause.pause()
		MatchPause.State.RESUMING:
			_match_pause.pause()
			_match_pause.begin_countdown(countdown_s)
		_:
			_match_pause.resume()
			NetworkManager.resync_clock_quickly()


func get_scorer_skater(scorer_name: String) -> Skater:
	if _registry == null or scorer_name.is_empty():
		return null
	for record: PlayerRecord in _registry.all().values():
		if record.player_name == scorer_name:
			return record.skater
	return null


func get_puck() -> Puck:
	return puck


# Tutorial-only: enable offsides ghosting on/off for the active step. The
# OFFSIDES step turns it on; every other step (including one-timer, which
# legitimately positions the player deep in the O-zone) leaves it off.
func set_tutorial_offsides_active(active: bool) -> void:
	_tutorial_offsides_active = active


# Tutorial-only: put the puck on a skater's stick through the same grant path
# as a real pickup (PuckController bookkeeping + controller notify). A bare
# Puck.set_carrier skips PuckController's carrier tracking, so the release
# that follows never notifies the controller — has_puck leaks true and the
# player can "shoot" a puck that isn't on their stick.
func tutorial_give_puck(record: PlayerRecord) -> void:
	if puck == null or puck_controller == null or record == null \
			or not is_instance_valid(record.skater):
		return
	if puck.carrier == record.skater:
		return
	if puck.carrier != null:
		puck.drop()
	puck_controller.apply_scripted_grant(record.skater)


# Tutorial-only: park the puck loose and at rest at `pos` this frame.
func tutorial_place_puck(pos: Vector3) -> void:
	if puck_controller != null:
		puck_controller.stage_scripted(pos)


# Spawn an AI-controlled bot in scripted/puppet mode for tutorial
# demonstrations — an opponent on team 1 (default) or a teammate on team 0
# for the passing drills. The bot uses the same spawn path as normal bots (so
# the team_id resolver, jersey colors, and interaction wiring all come up), then
# is flipped into scripted_mode and excluded from TeamBrain role assignment.
#
# Returns the PlayerRecord so the tutorial can hold a reference for
# script_* commands and free it later via despawn_tutorial_bot.
func spawn_tutorial_bot(position: Vector3, bot_id: int = 0, team_id: int = 1) -> PlayerRecord:
	if _registry == null or teams.size() < 2:
		return null
	var team: Team = teams[team_id]
	# The tutorial player occupies team 0 slot 0, so a teammate puppet takes
	# slot 1; opponent puppets keep slot 0 on team 1.
	var team_slot: int = 1 if team_id == 0 else 0
	var identity: Dictionary = {"name": "Tutorial", "number": 99, "is_left_handed": false}
	var record: PlayerRecord = _registry.spawn_bot(bot_id, team_slot, team, identity)
	if record == null:
		return null
	# Position the bot at the requested location (spawn_bot places it at the
	# faceoff position by default).
	if record.skater != null:
		record.skater.global_position = position
	var ai_ctrl: AIController = record.controller as AIController
	if ai_ctrl != null:
		ai_ctrl.set_scripted_mode(true)
	if team.team_id < team_brains.size():
		_ai_coordinator.queue_exclude_skater(team.team_id, record.peer_id)
	return record


# Tear down a puppeted bot spawned by spawn_tutorial_bot. Drops the puck
# first if the bot was carrying it so the carrier pointer doesn't dangle,
# re-includes the peer in its TeamBrain (defensive — the registry remove
# will also drop the slot), and frees the skater + controller nodes.
func despawn_tutorial_bot(record: PlayerRecord) -> void:
	if record == null or _registry == null:
		return
	if puck != null and puck.carrier == record.skater:
		puck.drop()
	if record.team != null and record.team.team_id < team_brains.size():
		_ai_coordinator.queue_include_skater(record.team.team_id, record.peer_id)
	# See _despawn_skater_for_peer — remove() queue_frees a controller the worker
	# may be mid-decide() on.
	_ai_coordinator.await_idle()
	_registry.remove(record.peer_id)


# Spawns a single goalie in the net the tutorial player attacks (team 0 shoots
# toward -Z). Two modes:
#   live=false (default) — STATIONARY shooting target for the "Beat the Goalie"
#     drill: is_server=false wires no puck-reaction signals and the AI tick is
#     disabled, so it freezes in the crease (where setup() places it). Its
#     collision still saves shots, so the corners and five-hole are the only gaps.
#   live=true — the FINALE goalie: is_server=true wires the puck-reaction signals
#     and the AI tick is left running, and it gets the beginner-tuned EASY profile
#     so it tracks, positions, and saves like a real goalie while staying scorable.
#     (The optional skater-getter is left unset — crease-jam / screen reads guard
#     on is_valid() and simply no-op solo, which is correct in a 1-shooter drill.)
# Idempotent: a second call while one exists is a no-op.
func spawn_tutorial_goalie(live: bool = false) -> void:
	if _tutorial_goalie != null:
		return
	if _spawner == null or puck == null:
		return
	var result: Dictionary = _spawner.spawn_single_goalie(puck, -GameRules.GOAL_LINE_Z, live)
	_tutorial_goalie = result.goalie as Goalie
	_tutorial_goalie_controller = result.controller as GoalieController
	if live:
		_tutorial_goalie_controller.apply_skill_profile(GoalieSkillProfile.easy())
	else:
		_tutorial_goalie_controller.set_physics_process(false)
		_tutorial_goalie_controller.set_process(false)
		# Frozen, he never ticks: posed once in his stance, the five-hole the
		# drill asks the player to shoot at open between his pads.
		_tutorial_goalie_controller.snap_to_standing_pose(true)
	if teams.size() > 1:
		_dress_goalie(_tutorial_goalie, 1)


func despawn_tutorial_goalie() -> void:
	if _tutorial_goalie_controller != null:
		_tutorial_goalie_controller.queue_free()
		_tutorial_goalie_controller = null
	if _tutorial_goalie != null:
		_tutorial_goalie.queue_free()
		_tutorial_goalie = null


# Reactive goalie defending the -Z net (the one team 0 attacks) for the penalty
# drill. Unlike the tutorial goalie, AI ticks normally so it challenges and
# saves the breakaway. Difficulty follows the match goalie_skill_profile.
# Idempotent: a second call while one exists is a no-op.
func spawn_penalty_goalie() -> void:
	if _penalty_goalie != null:
		return
	if _spawner == null or puck == null:
		return
	var result: Dictionary = _spawner.spawn_single_goalie(
			puck, -GameRules.GOAL_LINE_Z, true, goalie_skill_profile)
	_penalty_goalie = result.goalie as Goalie
	_penalty_goalie_controller = result.controller as GoalieController
	# The -Z net belongs to team 1 (the side team 0 attacks); match the pair's
	# wiring so the AI's threat/facing logic reads the breakaway correctly.
	_penalty_goalie_controller.team_id = 1
	if teams.size() > 1:
		_dress_goalie(_penalty_goalie, 1)


func despawn_penalty_goalie() -> void:
	if _penalty_goalie_controller != null:
		_penalty_goalie_controller.queue_free()
		_penalty_goalie_controller = null
	if _penalty_goalie != null:
		_penalty_goalie.queue_free()
		_penalty_goalie = null


# Drops the penalty-drill goalie back into its crease between attempts.
func reset_penalty_goalie() -> void:
	if _penalty_goalie_controller != null:
		_penalty_goalie_controller.reset_to_crease()


func get_goalie_boxes() -> PackedFloat32Array:
	return _cached_goalie_boxes


func get_goalie_body_boxes() -> PackedFloat32Array:
	return _cached_goalie_body_boxes


# Every goalie's save boxes, packed. The single-net drill goalies (tutorial /
# penalty), kept out of the `goalies` array, are added when present so the
# stick's wall and the body block hold the skater clear of them too: nothing
# else would stop a skater walking through the drill goalie into the net.
func _refresh_goalie_boxes() -> void:
	_box_goalies.clear()
	_box_goalies.append_array(goalies)
	if _tutorial_goalie != null:
		_box_goalies.append(_tutorial_goalie)
	if _penalty_goalie != null:
		_box_goalies.append(_penalty_goalie)
	var boxes: int = GoalieContactDetector.gather_boxes(_box_goalies, _cached_goalie_boxes, _box_parts,
			_box_part_goalies, _box_velocities, false)
	var per: int = GoalieGearCollision.FLOATS_PER_BOX
	_cached_goalie_boxes.resize(boxes * per)
	var body: int = 0
	for b: int in boxes:
		var part := _box_parts[b] as CollisionObject3D
		if part != null and part.collision_layer == Constants.LAYER_GOALIE_STICK:
			continue
		if _cached_goalie_body_boxes.size() < (body + 1) * per:
			_cached_goalie_body_boxes.resize((body + 1) * per)
		for f: int in per:
			_cached_goalie_body_boxes[body * per + f] = _cached_goalie_boxes[b * per + f]
		body += 1
	_cached_goalie_body_boxes.resize(body * per)


func get_slot_roster() -> Array[Dictionary]:
	if _registry == null:
		var empty: Array[Dictionary] = []
		return empty
	return _registry.get_slot_roster()


func get_local_player() -> PlayerRecord:
	return _registry.get_local() if _registry != null else null


func get_players() -> Dictionary[int, PlayerRecord]:
	if _registry == null:
		var empty: Dictionary[int, PlayerRecord] = {}
		return empty
	return _registry.all()


# ── Smart ping (SmartPingCoordinator) ────────────────────────────────────────

# `slice` throughout is SmartPingCoordinator.TAP / CALLED_OFF or a PingRules.Wheel.

func begin_smart_ping() -> bool:
	return _pings != null and _pings.begin()


func end_smart_ping(slice: int) -> void:
	if _pings != null:
		_pings.end(slice)


func is_smart_ping_held() -> bool:
	return _pings != null and _pings.is_held()


func smart_ping_call(slice: int) -> PingRules.Resolution:
	return _pings.call_on(slice) if _pings != null else null


func preview_smart_ping(slice: int) -> void:
	if _pings != null:
		_pings.preview(slice)


func smart_ping_press_point() -> Vector3:
	return _pings.press_point() if _pings != null else Vector3.INF


# Holds the local player's aim where it is while the ping wheel takes the hand
# that moves it (LocalInputGatherer.hold_cursor).
func hold_local_aim(held: bool) -> void:
	var lc: LocalController = _local_controller()
	if lc != null:
		lc.hold_aim(held)


func held_aim_offset() -> Vector2:
	var lc: LocalController = _local_controller()
	return lc.held_aim_offset() if lc != null else Vector2.ZERO


func _local_controller() -> LocalController:
	var rec: PlayerRecord = get_local_player()
	return rec.controller as LocalController if rec != null else null


func _on_smart_ping_requested(sender_peer_id: int, ping_type: int, target_peer_id: int) -> void:
	if _pings != null:
		_pings.on_requested(sender_peer_id, ping_type, target_peer_id)


func _on_smart_ping_received(sender_peer_id: int, ping_type: int,
		target_peer_id: int, addressee_peer_id: int) -> void:
	if _pings != null:
		_pings.on_received(sender_peer_id, ping_type, target_peer_id, addressee_peer_id)


func _on_smart_ping_acknowledged(obeyer_peer_id: int, pinger_peer_id: int) -> void:
	if _pings != null:
		_pings.on_acknowledged(obeyer_peer_id, pinger_peer_id)


func _on_ping_ordered(team_id: int, ping_type: int, pinger_peer_id: int,
		target_peer_id: int, addressee_peer_id: int) -> void:
	if team_id >= 0 and team_id < team_brains.size():
		_ai_coordinator.queue_ping(team_id, ping_type, pinger_peer_id,
				target_peer_id, addressee_peer_id)


func _on_defensive_duty_received(duty: AIDefensiveDuty) -> void:
	if _defensive_guide != null:
		_defensive_guide.on_received(duty)


# Whether the arrow to the local player's job may show: live play in a match,
# and nobody on his team on the puck as he sees it.
func _is_local_player_defending() -> bool:
	if _state_machine == null or _state_machine.current_phase != GamePhase.Phase.PLAYING \
			or NetworkManager.is_replay_mode() or NetworkManager.is_tutorial_mode \
			or NetworkManager.is_drill_mode():
		return false
	var carrier_team: int = _get_puck_carrier_team_id()
	return carrier_team == -1 \
			or carrier_team != _registry.team_id_by_peer.get(NetworkManager.local_peer_id(), -1)


# Where the local player's cursor lies on the ice, Vector3.INF when he has none
# to ping with: a replay, the gallery, no skater of his own yet.
func _local_cursor_on_ice() -> Vector3:
	if NetworkManager.is_replay_mode() or is_local_spectator():
		return Vector3.INF
	var lc: LocalController = _local_controller()
	var input: InputState = lc.get_current_input() if lc != null else null
	return input.mouse_world_pos if input != null else Vector3.INF


func get_period_duration() -> float:
	return _state_machine.period_duration if _state_machine != null else GameRules.PERIOD_DURATION


func get_num_periods() -> int:
	return _state_machine.num_periods if _state_machine != null else GameRules.NUM_PERIODS


# Whether peer_id must get back to the blue line under NHL delayed offside.
func must_tag_up(peer_id: int) -> bool:
	return _tag_up_peers.has(peer_id)


func get_rule_set() -> int:
	return _state_machine.rule_set if _state_machine != null else GameRules.DEFAULT_RULE_SET


func get_team_size() -> int:
	return _state_machine.team_size if _state_machine != null else GameRules.DEFAULT_TEAM_SIZE


func get_period_scores() -> Array:
	if _state_machine == null:
		return GameStateMachine._make_period_scores(GameRules.NUM_PERIODS)
	return _state_machine.period_scores


func _note_shot_context(vel: Vector3, shooter_team: int) -> void:
	if shooter_team != 0 and shooter_team != 1:
		return
	var defending: int = 1 - shooter_team
	if defending >= teams.size():
		return
	var gc: GoalieController = teams[defending].goalie_controller
	if gc == null:
		return
	var shooter_speed: float = 0.0
	if _registry != null:
		var rec: PlayerRecord = _registry.get_record(_shot_tracker.get_shooter_peer_id())
		if rec != null and rec.skater != null:
			shooter_speed = Vector2(rec.skater.velocity.x, rec.skater.velocity.z).length()
	_shot_tracker.note_goalie_context([
		gc.stance(), gc.unset_fraction(), gc.challenge_radius(), gc.lateral_x(),
		gc.screen_delay_for(vel), shooter_speed, gc.seconds_since_last_save(),
		absf(vel.x),
	])
