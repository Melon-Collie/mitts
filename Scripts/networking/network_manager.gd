extends Node

# AI bots are tracked in PlayerRegistry alongside human peers but never
# correspond to an ENet connection — synthesizing a peer_id from a high
# range keeps PlayerRecord keys unique without colliding with either real
# ENet ids (1..MAX_CONNECTIONS, well under 1000) or domain "no peer / not
# found" sentinels (commonly -1, 0). Code that dispatches per-peer RPCs
# must use is_bot_peer / is_real_peer to gate routing — peer_id sign is
# NOT a bot indicator and must not be assumed.
const BOT_ID_BASE: int = 10_000
const BOT_ID_MAX: int = BOT_ID_BASE + 9  # 10 bots max (5 per team, 5v5 capacity)

# Re-exported from ClockSync so lag-comp resolvers can reference it without
# loading the script directly. Single source of truth lives in clock_sync.gd.
const _ClockSyncScript: GDScript = preload("res://Scripts/networking/clock_sync.gd")
const INPUT_LEAD_SEC: float = _ClockSyncScript.INPUT_LEAD_SEC
const MAX_INPUT_LEAD_SEC: float = _ClockSyncScript.MAX_INPUT_LEAD_SEC


func is_bot_peer(peer_id: int) -> bool:
	return peer_id >= BOT_ID_BASE and peer_id <= BOT_ID_MAX


# True iff peer_id is a real ENet connection (positive, not a bot, not the
# -1/0 "no peer" sentinel). Use this when iterating PlayerRegistry to
# decide whether rpc_id can target the peer.
#
# IMPORTANT: ENet peer ids in Godot 4 come from MultiplayerPeer.generate_unique_id(),
# which returns a random 31-bit int — typically in the billions, almost never
# below 10_000. So a "peer_id < BOT_ID_BASE" check excludes nearly every real
# human client. Excluding only the tight bot window is what makes this correct.
# (Probability of an ENet-assigned id colliding with one of the six bot slots
# is 6 / 2^31, i.e. negligible.)
func is_real_peer(peer_id: int) -> bool:
	return peer_id > 0 and not is_bot_peer(peer_id)

# ── Outbound signals (application layer listens) ─────────────────────────────
# NetworkManager observes ENet + RPC traffic; GameManager connects to these in
# _ready and executes the corresponding orchestration work. Keeps the upward
# call discipline — infrastructure never calls into application directly.
signal host_ready
# Emitted at the end of reset(): the session that was running is gone.
signal session_reset
# Host: the Steam lobby is up and the SteamMultiplayerPeer is assigned — the
# menu waits on this before changing to the Lobby scene (Steam lobby creation
# is async, unlike ENet's instant create_server). Failure path mirrors it.
signal host_lobby_ready
signal host_lobby_failed(reason: String)
# Client: lobby join failed before the connection handshake even began (Steam
# couldn't enter the lobby). Post-join handshake failures still surface via the
# existing connection_failed / CONNECT_TIMEOUT paths.
signal client_lobby_failed(reason: String)
signal client_connected
signal disconnected_from_server
# Client: the host refused our request_join (version mismatch, match full).
# Fires before the host drops the connection so the join UI can show the
# reason instead of a generic timeout.
signal join_rejected(reason: String)
signal peer_joined(peer_id: int)
# Client: the party is off to a server, to a game of its own or as visitors.
signal sent_to_server(host: String, port: int, visits: bool)
# At a server: its row on Open Games, and whether this is one to put it there.
signal listing_received(listing: String, may_list: bool)
signal sent_to_lobby(lobby_id: int)              # client: the party is off to this Steam lobby
# Client: the party behind the invite is at a server that will have him.
signal invited_to_server(host: String, port: int)
signal party_home_requested(peer_id: int)        # server: a player asks to end it for all
signal sent_party_home                           # server: everyone has been told
signal removal_requested(by_peer_id: int, peer_id: int)  # server: to put a player out
signal called_home                               # client: the server is done with us
signal peer_disconnected(peer_id: int)
signal world_state_received(data: PackedByteArray)
# Client: the goalies' whole sim states a snapshot carried (KeeperWireTail),
# with its host capture time and sequence; emitted just before
# world_state_received.
signal keeper_wire_received(tail: PackedByteArray, host_ts: float, seq: int)
signal slot_assigned(team_slot: int, team_id: int, jersey_color: Color, helmet_color: Color, pants_color: Color)
signal remote_skater_spawn_requested(peer_id: int, team_slot: int, team_id: int, jersey_color: Color, helmet_color: Color, pants_color: Color, is_left_handed: bool, player_name: String, jersey_number: int, attributes: PlayerAttributes, from_spectator: bool)
signal existing_players_synced(player_data: Array)
signal local_puck_pickup_confirmed(settle_until_ms: int, feed_packed: int)  # settle lock deadline (0 = none), the feed (SnapshotEventLog.pack_feed)
signal local_puck_stolen(forced_lift_s: float)
signal carrier_puck_dropped
signal remote_carrier_changed(new_carrier_peer_id: int)
signal ghost_state_received(peer_id: int, is_ghost: bool)
signal offside_state_received(peer_id: int, must_tag_up: bool)
signal goal_received(scoring_team_id: int, score0: int, score1: int, scorer_name: String, assist1_name: String, assist2_name: String, goal_ts: float)
signal puck_out_of_play_received
signal icing_called_received
signal icing_race_received(icing_team_id: int, waved_off: bool)
signal goalie_freeze_called_received
signal fight_challenge_received(challenger_peer_id: int, target_peer_id: int)
signal fight_challenge_lapsed_received(challenger_peer_id: int)
signal fight_called_received(a_peer_id: int, b_peer_id: int)
signal penalty_called_received(peer_id: int, foul: int)
signal penalty_whistled_received(shot_missed: bool)
signal penalty_ledger_received(wire: Array)
signal punch_landed_received(victim_peer_id: int, intensity: float, dir_x: float, dir_z: float)
signal puck_frozen_called_received
signal offside_called_received
signal faceoff_positions_received(positions: Array, preroll: float)
signal game_reset_received(new_game_id: String)
signal stats_received(data: Array)
# The game's final stats, sent once at the horn — a client's cue that its own
# counters are settled and its end-of-game sweep can run. See receive_final_stats.
signal final_stats_received(data: Array)
# The host's per-game shot log, pushed once at game-over (analytics B1) so a
# client can render its own post-game shot map. Payload is ShotEvent.encode_list.
signal shot_events_received(data: Array)
signal slot_swap_requested(peer_id: int, new_team_id: int, new_slot: int)
signal slot_swap_confirmed(peer_id: int, old_team_id: int, old_slot: int, new_team_id: int, new_slot: int, jersey: Color, helmet: Color, pants: Color)
signal game_started(config: Dictionary)
signal lobby_roster_synced(roster: Array)
# Client: the host's tournament or season (TournamentCoordinator.to_wire), or an
# empty dictionary when the session is not (or is no longer) one.
signal tournament_synced(data: Dictionary)
signal tournament_handed_over(peer_id: int, data: Dictionary)  # server: the leader's save
signal color_vote_changed(peer_id: int, color_slot: int)
signal color_votes_synced(votes: Dictionary)
signal team_colors_changed(home_slot: int, away_slot: int)
signal lobby_settings_synced(num_periods: int, period_duration: float, ot_enabled: bool, rule_set: int, team_size: int, bot_difficulty: int, goalie_difficulty: int, fighting: bool, drop_in: bool)
signal return_to_lobby_received(roster: Array)
# The party is on its way to free play together (PartySession.bring_back).
signal party_free_play_received
signal player_ready_changed(peer_id: int, is_ready: bool)
# Lobby per-slot bot toggle. Slot keys follow LobbyManager._slot_key (team*3+slot).
# Host authoritative; clients mirror. Phase 1 only emits on host-driven changes.
signal bot_slot_changed(slot_key: int, is_bot: bool)
signal bot_slots_synced(bot_slots: Dictionary)
signal rematch_vote_changed(peer_id: int, vote: int)
# Host: a remote peer's vote, before GameManager decides whether it counts.
signal rematch_vote_requested(peer_id: int, vote: int)
signal rematch_voters_changed(total: int)
signal clock_ready
signal pickup_claim_received(peer_id: int, host_timestamp: float, interp_delay_ms: float, input_lead_ms: float, blade_curr: Vector3, blade_prev: Vector3)
# Client: the host resolved our pickup claim to no-grant (stamp reject,
# geometry miss, deflect verdict, contest loss). Rolls the optimistic pin
# back immediately instead of waiting out the RTT-scaled timeout.
signal pickup_claim_rejected_received
signal poke_claim_received(peer_id: int, host_timestamp: float, interp_delay_ms: float, input_lead_ms: float, expected_carrier_peer_id: int, blade_curr: Vector3, blade_prev: Vector3)
signal stick_lift_claim_received(peer_id: int, host_timestamp: float, interp_delay_ms: float, input_lead_ms: float, expected_carrier_peer_id: int, blade_curr: Vector3)
signal hit_claim_received(hitter_peer_id: int, victim_peer_id: int, host_timestamp: float, interp_delay_ms: float, input_lead_ms: float)
# `speed` is the puck's as it met the boards; `impact` is how much of it was
# square into them, which a glancing rim lacks however fast it is.
signal board_hit_received(position: Vector3, speed: float, impact: float)
signal goal_body_hit_received(position: Vector3, speed: float)
signal post_hit_received(position: Vector3, speed: float)
signal goalie_hit_received(position: Vector3, speed: float)
# `speed` is how far the blade changed the puck's velocity (the cue's volume);
# `exit_speed` is what the puck left at, which tells a bobble from a redirect.
signal deflection_received(position: Vector3, speed: float, exit_speed: float)
signal body_block_received(position: Vector3, speed: float)
signal puck_strip_received(position: Vector3, speed: float)
signal stick_tie_claim_received(peer_id: int, host_timestamp: float, interp_delay_ms: float, input_lead_ms: float, target_peer_id: int, blade_curr: Vector3)
signal stick_lift_received(position: Vector3, speed: float)
# Distinct from stick_lift_received on purpose: a nudge (self-tap) is its own
# gameplay event, so it carries its own cue and can be re-sounded independently
# later without disturbing the opponent stick-lift strip.
signal nudge_received(position: Vector3)
signal shot_sound_received(position: Vector3, is_slapper: bool, power: float)
# Host-authoritative body-check impact (Lever A). Fired on every client (and
# self-emitted on the host) when a hit is credited, so impact VFX/sound — and
# the hitter's check-delivery body pose — are consistent everywhere instead of
# relying on each client's non-authoritative local collision detection.
# `force` is the VFX-scale impact force.
signal body_check_landed(hitter_peer_id: int, victim_peer_id: int, force: float, hit_dir: Vector3)
# Host-authoritative crash into the boards by `peer_id` (no check involved), at
# `contact` on the glass, `force` on the body-check impact scale. The crasher's
# own client already played it from its prediction.
signal board_slam_received(peer_id: int, contact: Vector3, force: float)
# Smart ping (context-sensitive team message). Fired on every peer (host
# self-emits) with the sender's resolved ping: `ping_type` is PingRules.Type,
# `target_peer_id` whom it is about, `addressee_peer_id` the teammate the host
# finds it is for (either -1 for none).
signal smart_ping_received(sender_peer_id: int, ping_type: int, target_peer_id: int,
		addressee_peer_id: int)
# Host only: a player has sent a ping, not yet told to anyone.
signal smart_ping_requested(sender_peer_id: int, ping_type: int, target_peer_id: int)
# The local player's own defensive job, from the host.
signal defensive_duty_received(duty: AIDefensiveDuty)
# A bot has taken `pinger_peer_id`'s ping as its order. Fired on every peer.
signal smart_ping_acknowledged(obeyer_peer_id: int, pinger_peer_id: int)
signal input_batch_received(peer_id: int, inputs: Array[InputState])
# Mid-game player → spectator transition. Host broadcasts to all peers; every
# receiver despawns the demoted peer's skater locally (registry.remove handles
# state-machine cleanup, queue_free, etc.). The demoted peer's local
# GameManager additionally tears down its LocalController and mounts
# SpectatorCamera. The opposite direction (spectator → player) reuses the
# existing assign_player_slot + spawn_remote_skater RPCs and needs no new
# broadcast.
signal spectator_demoted_received(peer_id: int)

# Vote-to-skip goal replay (Rocket-League style). Clients send their vote via
# request_skip_replay; host counts and broadcasts the running tally back to
# everyone. Drivers tear down when current == total. Bots never have an ENet
# connection so they're not in the voter total; spectators are.
signal skip_replay_request_received(peer_id: int)
signal skip_replay_vote_updated(current: int, total: int)

# Replay-recorder events (shot, puck_pickup, puck_boards, body_check, etc.).
# Host records each event into its own ring buffer AND broadcasts it so every
# client / spectator mirrors the same event timeline. Without this clients'
# in-memory clip would have only frames (no events), so their goal replays
# would miss the adaptive clip-start logic, the shot-anchored slow-mo cut, the
# behind-net cam's lateral offset, and the audio cue dispatch during playback.
signal replay_event_received(host_ts: float, event: Dictionary)

# Host's goal-replay cinematic took the world over (true) or ended (false).
# Mirrored to clients via notify_replay_mode: the false edge ends their own
# GoalReplayDriver in lockstep with the host's, and the true edge starts it
# only when the GOAL_SCORED phase byte that normally does was lost.
signal replay_mode_changed(active: bool)
# The host's break between periods: how long its band is up, and the plays its
# reel shows, a Highlight.Type and the host's stamp each.
signal intermission_received(window_s: float, types: PackedByteArray, times: PackedFloat64Array)
# The host's pause (GameManager's MatchPause.State) and the count before a resume.
signal match_pause_received(state: int, countdown_s: float)

# Local player edited their identity (name / jersey number / handedness)
# while a session is live (e.g. from the SideMenu's player card during free
# play). GameManager listens and pushes the change to the local skater
# without a respawn.
signal local_identity_changed(player_name: String, jersey_number: int, is_left_handed: bool)

# Fires after a local tape-job edit lands in the peer map (apply_local_tape).
# Cosmetic — carries the packed StickTapeConfig code.
signal local_tape_changed(tape_code: int)
signal local_skin_changed(skin_tone: int)
# Fires after a local gear-style edit (skate/glove color) lands in the peer
# map (apply_local_gear_style). Cosmetic — carries the packed GearStyleConfig
# code.
signal local_gear_style_changed(gear_style_code: int)
# The host saw the local player make a feat play (a FeatRules id).
signal feat_received(puck_id: String)
# Fires after a local title pick lands in the peer map (apply_local_title).
signal local_title_changed(title_id: String)
# Fires after a local pose pick lands in the peer map (apply_local_poses).
signal local_poses_changed(pose_code: int)

# Local player picked a different build. Fires after it lands in PlayerPrefs and
# the peer map; GameManager re-applies the multipliers to the local skater's
# controller, except in an online match, where the build is locked.
signal local_attributes_changed(attributes: PlayerAttributes)

# Another player in the party changed theirs, or the host refused a change of
# ours: held_look(peer_id) is what he is now.
signal player_look_changed(peer_id: int)

# Local player picked a different favorite team palette. Fired by
# apply_preferred_color (which writes PlayerPrefs.preferred_color_slot).
# GameManager re-tints the home team's local actors and, if the new home
# now collides with the current away, re-rolls the away color too.
signal local_preferred_color_changed(home_color_slot: int, away_color_slot: int)

# ── State ─────────────────────────────────────────────────────────────────────
var is_host: bool = false
var game_initiated: bool = false
var local_is_left_handed: bool = true
var local_player_name: String = "Player"
var local_jersey_number: int = 10
var pending_game_config: Dictionary = {}
var pending_lobby_slots: Dictionary = {}  # peer_id → { team_id, team_slot, player_name, is_left_handed }
var pending_lobby_roster: Array = []
var pending_join_slot: Dictionary = {}   # { team_slot, team_id, jersey_color, helmet_color, pants_color }
var is_offline_mode: bool = false
var is_tutorial_mode: bool = false
# Which offline practice drill is running ("" when none) — see DrillRegistry
# for the catalogue. Like tutorial mode, a drill is a single-local-player
# offline session whose flow is owned by a dedicated manager (spawned by
# game_scene.gd from the registry) rather than the normal match orchestration.
var drill_id: String = ""
# Which tutorial to run. game_scene.gd reads this when instantiating
# TutorialManager. Empty when not in tutorial mode.
var tutorial_id: String = ""
# Free play is the boot mode: offline, no bots, direct entry to Hockey.tscn,
# Escape opens the SideMenu instead of the in-match PauseMenu. Set true by
# Boot and by return-to-free-play; cleared by reset() and whenever any other
# activity (host, client, lobby-with-bots, tutorial) is started.
var is_free_play_mode: bool = false
# A StandardGame, started out of free play: it has no lobby to go back to.
var is_standard_game: bool = false
# The next game starts by itself when this one is over (Quick Play). Every peer's.
var goes_on: bool = false
# Host: what the match was started from when no lobby set it up, else null. The
# match reads its difficulties here and not from this machine's preferences.
var match_config: MatchConfig = null
# The simulating machine seats nobody: no skater, no spectator seat, no vote.
# Peer 1 is then the server and never a player (docs/dedicated-server-plan.md).
var is_dedicated_server: bool = false
# Host: (peer_id, steam_id, invite) -> why this joiner is refused, "" to let him in.
var join_gate: Callable = Callable()
# Server: (peer_id) -> bool, whether he is one to put an open match on the list.
var may_list: Callable = Callable()
# Client: the party this machine joins somebody else's game with, by its leader's
# SteamID, and how many it is; 0 alone. Spent on the join, which tells the host.
var travel_party: int = 0
var travel_party_size: int = 1
# Client: what the server's match asks of a friend who was not named in it
# (MatchConfig.invite_code). Kept until free play, for a dropped connection.
var travel_invite: String = ""
var pending_home_color_slot: int = TeamColorRegistry.DEFAULT_HOME_SLOT
var pending_away_color_slot: int = TeamColorRegistry.DEFAULT_AWAY_SLOT
var pending_color_votes: Dictionary = {}  # peer_id → color_slot (int; host authoritative; all peers mirror)
# slot_key (team*3+slot, matching LobbyManager._slot_key) → bool. Empty slots
# marked true get an AI bot at game start. Host authoritative; clients mirror.
var pending_bot_slots: Dictionary[int, bool] = {}
# Parallel to pending_bot_slots: the curated identity (name / number /
# handedness) in each bot slot. The host casts them (cast_bots) and broadcasts so the lobby UI can show the actual
# bot that will spawn instead of a generic "BOT" placeholder.
var pending_bot_identities: Dictionary[int, Dictionary] = {}
# Integer physics-tick counter on the host. Used by AI/perception code as a
# deterministic salt for per-tick RNG. Clients do not maintain or consume
# this — they read estimated_host_time() instead.
var host_tick: int = 0
var pending_num_periods: int = GameRules.NUM_PERIODS
var pending_period_duration: float = GameRules.PERIOD_DURATION
var pending_ot_enabled: bool = GameRules.OT_ENABLED
var pending_rule_set: int = GameRules.DEFAULT_RULE_SET
var pending_team_size: int = GameRules.DEFAULT_TEAM_SIZE
var pending_fighting: bool = GameRules.FIGHTING_ENABLED
# Whether whoever joins the match under way gets a seat in it (DropInSeats).
var pending_drop_in: bool = true
# Client: joined a match with every seat taken, and is in at a whistle.
var is_waiting_for_seat: bool = false
# Client: the match's two goalies, home then away, from the host's roster
# (goalie_of); empty before a match and on the host.
var pending_goalies: Array = []
# The two sides' options for the next match, home then away; the host's, mirrored
# to its guests. Read them through team_options_of.
var pending_team_options: Array[TeamOptions] = []
# Host's AI difficulty picks, mirrored to clients for lobby DISPLAY only —
# the AI itself is host-simulated from the host's PlayerPrefs, so clients
# never feed these back into gameplay (and never write them to their own
# prefs).
var pending_bot_difficulty: int = BotSkillProfile.Difficulty.NORMAL
var pending_goalie_difficulty: int = GoalieSkillProfile.Difficulty.NORMAL
var pending_join_players: Array = []     # sync_existing_players data for join-in-progress

# Client: true between learning that a Hockey-scene (re)load is coming
# (join-in-progress / game-start RPC) and the new scene's on_game_scene_ready.
# Forces assign_player_slot / sync_existing_players into their stash path —
# the scene-path check alone passes when joining FROM free play (the dying
# scene is also Hockey.tscn), which spawned the world into a scene about to
# be freed.
var scene_swap_pending: bool = false
# Path to a .mreplay set by the career screen's games or a season's schedule
# before changing scene to the viewer. Cleared by ReplayViewer._ready after consumption.
var pending_replay_path: String = ""
# Whether that one opens playing only its highlights. Cleared with it.
var pending_replay_highlights: bool = false
# The replay just left for the list it came from: the free-play SideMenu opens
# the career screen on it, or a season's lobby its schedule. Not cleared by
# reset(), which leaving a replay runs; whichever opens on it clears it.
var pending_watched_replay: String = ""
var _peer_handedness: Dictionary = {}     # peer_id -> bool (host only)
var _peer_names: Dictionary = {}          # peer_id -> String (host only)
var _peer_numbers: Dictionary = {}        # peer_id -> int (host only)
# peer_id -> SteamID64 (host only), captured from request_join. Stable across a
# reconnect (the peer_id is not), so GameManager keys reserved slots by it to
# restore a returning player's team/slot/stats. 0 when the joiner sent no Steam
# ID (pre-v7 build, or a non-Steam transport).
var _peer_steam_ids: Dictionary[int, int] = {}
# peer_ids the host intentionally kicked (host only). Read during the
# peer_disconnected emit so GameManager skips the reconnect reservation — a
# kicked player must not be able to reclaim a held slot by rejoining. Erased
# after the emit / on reset.
var _kicked_peers: Dictionary[int, bool] = {}
# peer_id -> PlayerAttributes. Populated from request_join on the host and
# from sync_existing_players / spawn_remote_skater on clients. The host's
# own entry (key 1) is seeded from PlayerPrefs at startup and updated when
# the local player edits attributes in offline play.
var _peer_attributes: Dictionary[int, PlayerAttributes] = {}
# peer_id -> Shot Power Sensitivity (0.25..4.0), from request_join. The host
# reads it for a remote human's RemoteController so their authoritative wrister
# power matches what the client predicted with its own sensitivity.
var _peer_shot_sensitivity: Dictionary[int, float] = {}
# peer_id -> packed StickTapeConfig code (cosmetic tape job). Same population
# pattern as _peer_attributes; absent peers (bots, older payloads) read as the
# default team-taped look.
var _peer_tape_codes: Dictionary[int, int] = {}
var _peer_skin_tones: Dictionary[int, int] = {}
var _peer_gear_styles: Dictionary[int, int] = {}
# The Titles id each peer wears ("" for none), sent once at join like the
# cosmetics above. Bots never hold one.
var _peer_titles: Dictionary[int, String] = {}
# Each peer's packed FigurePoses picks, sent once at join like the rest.
var _peer_poses: Dictionary[int, int] = {}
# Preferred position (PlayerRules.POSITION_NAMES index) — read by the lobby's
# host-side seat assignment, never by spawn.
var _peer_positions: Dictionary[int, int] = {}
# peer_id -> what he sent as travel_party and travel_party_size. Host only.
var _peer_parties: Dictionary[int, int] = {}
var _peer_party_sizes: Dictionary[int, int] = {}
var _peer_ping_ms: Dictionary[int, int] = {}  # peer_id -> latest RTT in ms (all peers)
# Host-only: EMA of the host's OWN round-trip measurement to each peer
# (host_ping/host_pong). Backs _peer_ping_ms on the host — the trusted RTT that
# lag-comp claim validation reads via get_peer_ping_ms — so a modified client
# can't forge the value (the old client-self-reported report_ping). Float here
# for smoothing; the rounded int is mirrored into _peer_ping_ms for consumers.
var _peer_rtt_ema_ms: Dictionary[int, float] = {}
# The send times of the host's probes each peer has yet to answer, oldest first.
var _host_pings_out: Dictionary[int, PackedFloat64Array] = {}
const _HOST_PINGS_OUT_MAX: int = 8
const _PEER_RTT_EMA_ALPHA: float = 0.3

# Host: peers that have connected but not yet sent request_join, keyed to
# their connect time (local_time()). Swept in _process — a peer that never
# completes the handshake within _HANDSHAKE_TIMEOUT_S is dropped so it can't
# hold a lobby slot forever.
var _pending_handshake: Dictionary[int, float] = {}
const _HANDSHAKE_TIMEOUT_S: float = 10.0
const _KICK_FLUSH_DELAY_S: float = 0.5
# Host: last time (local_time()) each connected peer sent us anything — input
# batches (~input rate), its clock-sync pings (every second) and its answers to
# the host's own (every 2 s). In the lobby and for a spectator the two probe streams are
# all there is, and both are unreliable, so a peer is dropped only when both lose
# every packet for the whole timeout, never on one lost probe. Swept in _process; a peer
# silent past _PEER_LIVENESS_TIMEOUT_S is force-disconnected. ENet's per-peer
# timeout used to cover this; Steam's relay keepalive does eventually, but ~2x
# slower, so a hard-crashed or network-yanked peer's skater lingers frozen on
# everyone's screen. This detects it app-side from the traffic that's already
# flowing. Bots never enter here (no real connection); offline mode stays empty.
var _peer_last_seen: Dictionary[int, float] = {}
const _PEER_LIVENESS_TIMEOUT_S: float = 5.0
# A peer told to change scene loads it synchronously and sends nothing until it
# is done, which a slow machine can take longer than the timeout to do. Its
# liveness clock is pushed this far ahead when it is told, and traffic only ever
# moves the clock forward — packets already in flight when the grace is granted
# would otherwise wipe it before the load began. A peer that dies mid-load is
# still dropped once the grace runs out.
const _PEER_LOAD_GRACE_S: float = 30.0
# Callable () -> Array. Set by GameManager at startup so the broadcast loop
# can pull world state without reaching up into the application layer.
var _world_state_provider: Callable = Callable()
# Callable (body: PackedByteArray) -> void, set by GameManager: appends the
# goalies' sim states to an outgoing snapshot body (KeeperWireTail.append).
var _keeper_wire_provider: Callable = Callable()
# Callable (batch_frames: int) -> Array[InputState]. Set by GameManager when the
# local player spawns; the input-tick poll uses it to gather a batch without
# holding a controller reference.
var _input_batch_provider: Callable = Callable()
# Reused across the per-tick input sends: the provider fills the Array, the buffer
# is resized to the exact packet size and written at offsets. Both are consumed
# entirely within one send.
var _input_batch_scratch: Array[InputState] = []
var _input_batch_buf := PackedByteArray()
var _clock_sync: RefCounted = null  # ClockSync instance, client only

# ── Tick-domain simulation clock ─────────────────────────────────────────────
# The clock that owns everything produced or consumed once per tick — input
# stamps, the host's consumption gate, pop-overdue. It advances exactly
# TICK_DURATION per physics step and is slewed toward estimated_host_time(),
# which stays the clock for RENDER instants. See CLAUDE.md in this directory,
# "Two clocks, and the input path uses the tick one", for why a wall-derived
# clock cannot stamp a per-tick event.
const _SIM_SLEW_S: float = 0.0001   # 0.1 ms/tick = 9 ms/s of drift tracking at 90 Hz
const _SIM_RESYNC_S: float = 0.1    # beyond this, snap: NTP warmup, not drift
# The least a resync advances a stamp, as a share of a tick: half a tick is far over
# the 0.1 ms wire grid, so a step back never repeats or regresses one.
const _SIM_MIN_ADVANCE: float = 0.5
var _sim_resync_pending: bool = false
var _sim_last_step_frame: int = -1
var _sim_ticks: int = 0
var _sim_offset: float = 0.0
var _sim_started: bool = false
# Carrier-event redundancy (see SnapshotEventLog). Connection-scoped: replaced
# only in reset(), never in prepare_for_new_game() — a rematch keeps client
# connections and their seq watermarks alive, and restarting the seq would make
# them silently drop every event of the next match.
var _event_log: SnapshotEventLog = SnapshotEventLog.new()
# Snapshot deltas (SnapshotDelta): the host's ring and each peer's newest acked
# snapshot, the client's ring. Connection-scoped like the event log: reset()
# replaces them, prepare_for_new_game() does not.
var _delta_sender := SnapshotDelta.Sender.new()
var _delta_receiver := SnapshotDelta.Receiver.new()
var _peer_snapshot_acks: Dictionary = {}
# Stored once so the client receive path doesn't allocate a bound
# Callable per packet.
var _snapshot_event_dispatch: Callable = _dispatch_snapshot_event
var _session_start_us: int = 0
var _replay_mode: bool = false
var _replay_clock: float = 0.0
# Host: the last pause notice sent. Client: the newest one applied.
var _pause_seq: int = 0

# ── Packet-loss tracking ──────────────────────────────────────────────────────
# Client-side: gap detection from received WS sequence numbers.
var _last_ws_seq_received: int = -1
var _ws_drop_window: int = 0
var _ws_recv_window: int = 0
var _ws_loss_window_timer: float = 0.0
var packet_loss_pct: float = 0.0
# Host-side: per-peer downstream (host->client) loss %. The client measures its OWN
# world-state loss from gaps in the seq numbers it received (the accurate signal —
# _ws_drop_window below) and reports it in each input-batch header; the host stores
# it here verbatim rather than re-deriving it from an echoed seq, which undersamples
# a stream that broadcasts far faster than the echo. Read by get_peer_loss_rate.
var _peer_loss_rates: Dictionary = {}
# peer_id -> newest input stamp that peer's RemoteController already holds, in
# raw wire units (u32 @ 0.1 ms). The input decoder's skip gate — see
# report_input_watermark. Torn down with the rest of the per-peer books.
var _peer_input_watermarks: Dictionary = {}
# Jitter measurement (client side)
var _jitter_samples: Array[float] = []
var _last_ws_arrival_time: float = -1.0
# Packet delay (PDV) measurement — see _record_packet_delay. Each packet's delay
# vs the synced host clock, NOT the raw inter-arrival gap, so relay clumping
# barely moves it. This de-clumped spread is the jitter cushion fed into the
# interp-delay target (_compute_target_interpolation_delay) as well as the F3
# "Delay spread" readout. The floor starts unset (INF), never at a sentinel a
# measured delay can reach: clock-sync error makes a LAN delay negative.
var _pdv_floor: float = INF
var _pdv_mean: float = 0.0
var _pdv_dev: float = 0.0
# get_target_interpolation_delay() per-physics-frame cache (see that function).
var _target_interp_cached: float = -1.0
var _target_interp_frame: int = -1

# ── Timers ────────────────────────────────────────────────────────────────────
var pending_error: String = ""
# Set when a client loses an established connection mid-match (not a kick or a
# graceful host shutdown) so the rebuilt free-play SideMenu can offer a
# Reconnect button into the same Steam lobby — the host may be holding the slot
# open. Deliberately NOT cleared by reset() (it must survive the
# return_to_free_play teardown); SideMenu consumes and clears it on _ready.
var pending_reconnect_lobby_id: int = 0
# Why the online session is ending, for the network_sessions telemetry row.
# Set by the abnormal-end handlers just before they trigger teardown
# ("host_lost" / "host_ended" / "kicked"); consumed one-shot by
# GameManager.on_scene_exit via take_session_end_reason(). Empty means the
# local player left on their own (reported as "quit") or the game completed
# (the game-over path reports "completed" first and wins the double-post
# guard). Cleared by reset() so a reason from an aborted join can't leak
# into the next session's row.
var pending_session_end_reason: String = ""

var _input_timer: float = 0.0
var _snapshot_ack_timer: float = 0.0
# A third of a broadcast-window ack lag (SnapshotDelta.MAX_BASELINE_AGE at 45 Hz
# is ~0.7 s).
const _SNAPSHOT_ACK_INTERVAL_S: float = 1.0 / 15.0
# Broadcast cadence. Counter ticks here every physics frame (see
# `_physics_process`); the broadcast call itself fires from `try_broadcast`,
# invoked end-of-tick by GameManager._capture_and_broadcast_post_physics
# (PostPhysicsNetHook, physics priority 2) right after StateBufferManager
# .capture, so the broadcast ships this tick's post-integration state.
# `_last_broadcast_us` is the last broadcast on `SimClock`, for telemetry.
var _state_tick_counter: int = 0
var _last_broadcast_us: int = 0
var _ping_timer: float = 0.0
const _PING_INTERVAL: float = 2.0
var _connect_timer: float = -1.0
var input_delta: float = 1.0 / Constants.INPUT_RATE
var state_delta: float = 1.0 / Constants.STATE_RATE
# Number of physics ticks between broadcasts. PHYSICS_TICK / STATE_RATE
# (90/45 = 2 — every other tick). Recomputed by `set_broadcast_rate`, a runtime
# knob with no callers today, kept for future congestion response; the cadence
# must not be downshifted per phase, since the client jitter window assumes
# STATE_RATE packet spacing. Stall resilience: on a host main-thread freeze
# Godot's physics catch-up fires several back-to-back ticks, the counter
# increments for each, and try_broadcast() fires per tick — so clients get one
# snapshot per eligible tick instead of one snap. Their millisecond labels can
# coincide inside one frame; the skater and puck buffers keep the later of a
# tie (BufferedStateInterpolator.intake).
var _state_tick_divisor: int = Constants.PHYSICS_TICK / Constants.STATE_RATE
const CONNECT_TIMEOUT: float = 10.0

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	# Seed local identity from saved prefs. PlayerSettingsPopup writes both
	# PlayerPrefs and these fields on Apply, but on a fresh launch nothing
	# else copies the saved values across, so without this the menu shows
	# the user's name/number while spawn falls back to "Player"/10/true.
	# PlayerPrefs' Steam Cloud reconcile runs deferred, after this — on a new
	# machine the values read here are still the defaults, so re-seed on adopt.
	local_player_name = PlayerPrefs.player_name
	local_jersey_number = PlayerPrefs.jersey_number
	local_is_left_handed = PlayerPrefs.is_left_handed
	PlayerPrefs.cloud_prefs_adopted.connect(_on_cloud_prefs_adopted)
	_peer_attributes[1] = PlayerPrefs.get_player_attributes()
	_peer_tape_codes[1] = PlayerPrefs.worn_tape_code()
	_peer_skin_tones[1] = SkinToneRegistry.clamp_index(PlayerPrefs.skin_tone)
	_peer_gear_styles[1] = PlayerPrefs.worn_gear_style_code()
	_peer_positions[1] = PlayerPrefs.preferred_position
	_peer_titles[1] = Titles.coerce(PlayerPrefs.equipped_title)
	_peer_poses[1] = PlayerPrefs.worn_pose_code()


# Routed through apply_local_identity so a mid-session adopt (Deck resume)
# also reaches the live skater.
func _on_cloud_prefs_adopted() -> void:
	apply_local_identity(PlayerPrefs.player_name, PlayerPrefs.jersey_number,
			PlayerPrefs.is_left_handed)
	share_local_look()


# ── Connection ────────────────────────────────────────────────────────────────
func start_offline() -> void:
	is_host = true
	game_initiated = true
	is_offline_mode = true
	# Seed the hosted lobby's mode and rule set from the saved preferences (the
	# last ones picked while hosting). Free play / tutorial / drills also pass
	# through here but never read either pending value — their configs below
	# carry both directly — so the seed only reaches the unified lobby.
	pending_team_size = PlayerPrefs.preferred_team_size
	pending_rule_set = PlayerPrefs.preferred_rule_set
	_peer_handedness[1] = local_is_left_handed
	_peer_names[1] = local_player_name
	_peer_numbers[1] = local_jersey_number
	_peer_attributes[1] = PlayerPrefs.get_player_attributes()
	_peer_tape_codes[1] = PlayerPrefs.worn_tape_code()
	_peer_skin_tones[1] = SkinToneRegistry.clamp_index(PlayerPrefs.skin_tone)
	_peer_gear_styles[1] = PlayerPrefs.worn_gear_style_code()
	_peer_positions[1] = PlayerPrefs.preferred_position
	_peer_titles[1] = Titles.coerce(PlayerPrefs.equipped_title)
	_peer_poses[1] = PlayerPrefs.worn_pose_code()
	pending_game_config = {"num_periods": 1, "period_duration": 0.0, "ot_enabled": false, "ot_duration": 0.0,
			"rule_set": GameRules.DEFAULT_RULE_SET,
			"team_size": GameRules.DEFAULT_TEAM_SIZE}


# A host that plays nobody. It carries no transport of its own: the session is
# offline until one is attached.
func start_server() -> void:
	is_host = true
	game_initiated = true
	is_offline_mode = true
	is_dedicated_server = true


# Entry point that wraps start_offline with the free-play-specific seeding:
# home color = the player's saved favorite (or DEFAULT_HOME_SLOT if none picked
# yet), away color = a random non-home slot from the registry, and the
# player is always pinned to team 0 / slot 0 so they spawn as the home team
# instead of whichever side the state machine's host-registration happens
# to pick. Used by both Boot (initial launch) and
# GameManager.return_to_free_play.
func start_free_play() -> void:
	_travel_as(0, 1)
	travel_invite = ""
	pending_home_color_slot = _resolve_preferred_home_slot()
	pending_away_color_slot = _pick_random_away_slot(pending_home_color_slot)
	pending_lobby_slots[1] = {"team_id": 0, "team_slot": 0}
	start_offline()
	_arm_free_play()


# Free play is a casual warmup/practice mode, so nothing whistles (OFF disables
# offside and crease protection) and nothing runs out. Both sides take a full
# 5v5, which is the room a party has on the ice.
func _arm_free_play() -> void:
	pending_game_config = {"num_periods": 1, "period_duration": 0.0, "ot_enabled": false,
			"ot_duration": 0.0, "rule_set": GameRules.RuleSet.OFF,
			"team_size": PlayerRules.MAX_PER_TEAM}
	is_free_play_mode = true


# Update PlayerPrefs.preferred_color_slot and broadcast the change. Re-rolls
# the away color if the new home matches the current away so the player
# never faces a team wearing the same palette.
func apply_preferred_color(color_slot: int) -> void:
	PlayerPrefs.preferred_color_slot = color_slot
	PlayerPrefs.save()
	# A friend's ice wears its leader's clubs.
	if not is_host:
		return
	pending_home_color_slot = color_slot
	if pending_away_color_slot == color_slot:
		pending_away_color_slot = _pick_random_away_slot(color_slot)
	local_preferred_color_changed.emit(pending_home_color_slot, pending_away_color_slot)
	send_team_colors(pending_home_color_slot, pending_away_color_slot)


func _resolve_preferred_home_slot() -> int:
	var saved: int = PlayerPrefs.preferred_color_slot
	if saved < 0:
		return TeamColorRegistry.DEFAULT_HOME_SLOT
	# Defensive: if the user's saved slot was removed from the registry (e.g.
	# team list edited between releases), fall back to the default rather
	# than crashing downstream lookups.
	if not TeamColorRegistry.get_all_slots().has(saved):
		return TeamColorRegistry.DEFAULT_HOME_SLOT
	return saved


func _pick_random_away_slot(home_slot: int) -> int:
	var slots: Array[int] = TeamColorRegistry.get_all_slots()
	var candidates: Array[int] = []
	for slot: int in slots:
		if slot != home_slot:
			candidates.append(slot)
	if candidates.is_empty():
		return TeamColorRegistry.DEFAULT_AWAY_SLOT
	return candidates[randi() % candidates.size()]


# Single entry point for in-session identity edits. PlayerSettingsPopup
# writes both PlayerPrefs and these fields on Apply; routing through here
# lets GameManager (and any future peer-broadcast) react to the change
# without each call site having to know about every listener.
func apply_local_identity(p_name: String, p_number: int, p_is_left: bool) -> void:
	local_player_name = p_name
	local_jersey_number = p_number
	local_is_left_handed = p_is_left
	_peer_names[local_peer_id()] = p_name
	_peer_numbers[local_peer_id()] = p_number
	_peer_handedness[local_peer_id()] = p_is_left
	local_identity_changed.emit(p_name, p_number, p_is_left)


func start_tutorial(id: String = TutorialRegistry.MOVEMENT_ID) -> void:
	is_tutorial_mode = true
	tutorial_id = id
	# Pre-assign team 0, slot 0 so the player always spawns as the home team.
	# on_host_started reads pending_lobby_slots[1] and skips the random assignment path.
	pending_lobby_slots[1] = {"team_id": 0, "team_slot": 0}
	start_offline()


# Offline practice drill (see DrillRegistry). Mirrors start_tutorial: one
# local player on team 0, no bots, no clock; the drill's registered manager
# (spawned by game_scene.gd) owns the staging, scoring, and score-X-of-N loop.
# Forces RuleSet.OFF so offsides/crease whistles can't interrupt an attempt.
func start_drill(id: String) -> void:
	drill_id = id
	pending_lobby_slots[1] = {"team_id": 0, "team_slot": 0}
	start_offline()
	pending_game_config["rule_set"] = GameRules.RuleSet.OFF


# True for the single-local-player scripted offline modes (tutorial, practice
# drills) where a dedicated manager owns puck placement and scoring, so the
# normal match machinery — out-of-bounds whistles, goal celebrations — must
# stand down.
func is_drill_mode() -> bool:
	return is_tutorial_mode or not drill_id.is_empty()


func local_time() -> float:
	return (SimClock.ticks_usec() - _session_start_us) / 1000000.0


# The tick clock starts over with the session's. Left on the last session's time
# (every player starts in free play), it runs ahead of this one's at half speed
# until the wall catches up, and a host refuses inputs stamped in its future.
func _restart_clocks(session_start_us: int) -> void:
	_session_start_us = session_start_us
	_sim_started = false
	_sim_resync_pending = false


# Lobby-phase transport attach: turns the running offline host session into an
# online one. Every hosted session now starts via start_offline (the unified
# Play flow) and goes online only when the lobby's visibility selector leaves
# Offline — this kicks off async Steam lobby creation and installs the host
# peer once the lobby_created callback lands. Callers wait on host_lobby_ready
# / host_lobby_failed (the selector shows a busy state meanwhile). Only valid
# from the lobby scene while no remote peers exist — there is no session state
# to migrate then, the offline session already runs the full host simulation.
# Host is still peer id 1, so all downstream RPC / slot / spawn code is
# unchanged.
func attach_online(public: bool) -> void:
	_restart_clocks(SimClock.ticks_usec())
	SteamManager.lobby_created.connect(_on_steam_lobby_created, CONNECT_ONE_SHOT)
	SteamManager.lobby_create_failed.connect(_on_steam_lobby_create_failed, CONNECT_ONE_SHOT)
	SteamManager.create_lobby(GameRules.MAX_CONNECTIONS, public)


# Inverse of attach_online, for the visibility selector's Offline position:
# drop the host peer and the Steam lobby and return to a pure offline session.
# The selector locks Offline out while human peers are connected, so there is
# nobody to announce to — teardown is silent. Lobby state (slots, bots,
# settings, votes) lives on the host and is untouched.
func detach_online() -> void:
	# A create still in flight (selector flipped back mid-spinner) must not
	# land a stale SteamMultiplayerPeer into the now-offline session.
	if SteamManager.lobby_created.is_connected(_on_steam_lobby_created):
		SteamManager.lobby_created.disconnect(_on_steam_lobby_created)
	if SteamManager.lobby_create_failed.is_connected(_on_steam_lobby_create_failed):
		SteamManager.lobby_create_failed.disconnect(_on_steam_lobby_create_failed)
	if multiplayer.multiplayer_peer != null and multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	_invalidate_peer_cache()
	SteamManager.leave_lobby()
	is_offline_mode = true
	_restart_clocks(0)

func _on_steam_lobby_created(_lobby_id: int) -> void:
	if SteamManager.lobby_create_failed.is_connected(_on_steam_lobby_create_failed):
		SteamManager.lobby_create_failed.disconnect(_on_steam_lobby_create_failed)
	# create_host's first arg is a virtual port (0 is fine); the optional second
	# arg is an ESteamNetworkingConfigValue options array (empty is fine).
	var peer := SteamMultiplayerPeer.new()
	var error := peer.create_host(0)
	if error != OK:
		push_error("Failed to start Steam host: " + str(error))
		host_lobby_failed.emit("Failed to create the host peer.")
		return
	_disable_nagle(peer)
	_install_host_peer(peer)


# Takes a hosted lobby online over `peer`, a transport already listening, in
# place of the Steam one attach_online creates. Same preconditions as
# attach_online. The loopback harness's way in: Steam does not run headless.
func attach_host_transport(peer: MultiplayerPeer) -> void:
	_restart_clocks(SimClock.ticks_usec())
	_install_host_peer(peer)


func _install_host_peer(peer: MultiplayerPeer) -> void:
	multiplayer.multiplayer_peer = peer
	_invalidate_peer_cache()
	is_offline_mode = false
	host_lobby_ready.emit()

func _on_steam_lobby_create_failed(reason: String) -> void:
	if SteamManager.lobby_created.is_connected(_on_steam_lobby_created):
		SteamManager.lobby_created.disconnect(_on_steam_lobby_created)
	host_lobby_failed.emit(reason)

# Client startup is two async phases: (1) join the Steam lobby, then (2) the
# normal connection handshake. Phase 1 resolves via SteamManager.lobby_joined;
# phase 2 is identical to the old ENet path (connected_to_server →
# _on_connected_to_server → client_connected + request_join).
func start_client_lobby(lobby_id: int) -> void:
	is_host = false
	game_initiated = true
	SteamManager.lobby_joined.connect(_on_steam_lobby_joined, CONNECT_ONE_SHOT)
	SteamManager.lobby_join_failed.connect(_on_steam_lobby_join_failed, CONNECT_ONE_SHOT)
	SteamManager.join_lobby(lobby_id)

func _on_steam_lobby_joined(lobby_id: int, owner_steam_id: int) -> void:
	if SteamManager.lobby_join_failed.is_connected(_on_steam_lobby_join_failed):
		SteamManager.lobby_join_failed.disconnect(_on_steam_lobby_join_failed)
	if SteamManager.is_party_away(lobby_id):
		var game: PackedStringArray = SteamManager.party_server(lobby_id)
		var server: String = game[0]
		travel_invite = game[1]
		if server.is_empty():
			client_lobby_failed.emit(tr(&"PARTY_AWAY"))
		else:
			invited_to_server.emit(server.get_slice(":", 0), server.get_slice(":", 1).to_int())
		return
	var peer := SteamMultiplayerPeer.new()
	var error := peer.create_client(owner_steam_id, 0)
	if error != OK:
		push_error("Failed to connect to Steam host: " + str(error))
		client_lobby_failed.emit("Failed to create the client peer.")
		return
	_disable_nagle(peer)
	_install_client_peer(peer)


# Joins a host over `peer`, a transport already connecting to it, in place of
# the Steam lobby join: the handshake from connected_to_server on is the same.
func start_client_transport(peer: MultiplayerPeer) -> void:
	is_host = false
	game_initiated = true
	_install_client_peer(peer)


func _install_client_peer(peer: MultiplayerPeer) -> void:
	multiplayer.multiplayer_peer = peer
	_invalidate_peer_cache()
	# Arm the handshake timeout only now that the peer exists, so a slow lobby
	# join can't false-trip it.
	_connect_timer = 0.0

# The two ends of a party's Steam connection, for a lobby already joined. Null
# when Steam refuses.
func steam_host_peer() -> MultiplayerPeer:
	var peer := SteamMultiplayerPeer.new()
	if peer.create_host(0) != OK:
		return null
	_disable_nagle(peer)
	return peer


func steam_client_peer(owner_steam_id: int) -> MultiplayerPeer:
	var peer := SteamMultiplayerPeer.new()
	if peer.create_client(owner_steam_id, 0) != OK:
		return null
	_disable_nagle(peer)
	return peer


# Disable Steam's Nagle batching so each send flushes immediately instead of
# being coalesced up to the Nagle timer (~ms scale). Steam's default coalescing
# clumps the steady world-state stream into bursts, which the client sees
# as irregular arrivals → interpolation-buffer dry-outs → extrapolation snaps on
# remote actors. Applied to both peers: the host's flag governs its world-state
# sends, the client's governs its input-batch sends. Guarded by has_method so a
# GodotSteam build without the accessor degrades to default behaviour rather
# than crashing — watch for the warning in the log if smoothing doesn't improve.
func _disable_nagle(peer: SteamMultiplayerPeer) -> void:
	if peer.has_method("set_no_nagle"):
		peer.set_no_nagle(true)
	else:
		push_warning("SteamMultiplayerPeer.set_no_nagle unavailable; Nagle stays on (snapshot arrival may clump).")

func _on_steam_lobby_join_failed(reason: String) -> void:
	if SteamManager.lobby_joined.is_connected(_on_steam_lobby_joined):
		SteamManager.lobby_joined.disconnect(_on_steam_lobby_joined)
	client_lobby_failed.emit(reason)

func on_game_scene_ready() -> void:
	scene_swap_pending = false
	if is_host:
		host_ready.emit()

# Local peer id, safe to call when no multiplayer peer is assigned (offline mode):
# returns 1 since the local player acts as the host.
func local_peer_id() -> int:
	if multiplayer.multiplayer_peer == null:
		return 1
	return multiplayer.get_unique_id()

# Connected remote peer ids, safe to call when no multiplayer peer is assigned:
# returns an empty array in offline mode.
#
# Cached: multiplayer.get_peers() builds a fresh PackedInt32Array per call, and
# this is called from ~10 sites including per-broadcast loops and a per-frame
# guard. The roster only changes on peer connect/disconnect or when the transport
# itself is swapped, so those are the invalidation points (_invalidate_peer_cache).
# Handing back the cache itself is safe: PackedInt32Array is copy-on-write, so a
# caller that mutates its copy forks the buffer instead of writing through.
var _peer_ids_cache := PackedInt32Array()
var _peer_ids_cache_valid: bool = false


func connected_peer_ids() -> PackedInt32Array:
	if multiplayer.multiplayer_peer == null:
		# Not cached: the null-peer answer is already allocation-free to state and
		# leaving the cache invalid means attaching a transport needs no extra
		# bookkeeping beyond the assignment sites.
		return PackedInt32Array()
	if not _peer_ids_cache_valid:
		_peer_ids_cache = multiplayer.get_peers()
		_peer_ids_cache_valid = true
	return _peer_ids_cache


func _invalidate_peer_cache() -> void:
	_peer_ids_cache_valid = false

# ── Network Signals ───────────────────────────────────────────────────────────
func _on_peer_connected(id: int) -> void:
	_invalidate_peer_cache()
	if is_host:
		_pending_handshake[id] = local_time()
		# Start the liveness clock at connect so the grace window covers the
		# handshake; the first clock-sync ping (within ~0.5s) refreshes it.
		_peer_last_seen[id] = local_time()

func _on_peer_disconnected(id: int) -> void:
	_invalidate_peer_cache()
	_pending_handshake.erase(id)
	_peer_last_seen.erase(id)
	_peer_handedness.erase(id)
	_peer_names.erase(id)
	_peer_numbers.erase(id)
	_peer_attributes.erase(id)
	_peer_tape_codes.erase(id)
	_peer_skin_tones.erase(id)
	_peer_gear_styles.erase(id)
	_peer_titles.erase(id)
	_peer_poses.erase(id)
	_peer_positions.erase(id)
	_peer_parties.erase(id)
	_peer_party_sizes.erase(id)
	pending_color_votes.erase(id)
	# NOTE: _peer_steam_ids is deliberately NOT erased before the emit below —
	# GameManager.on_player_disconnected (a synchronous listener) reads
	# get_peer_steam_id(id) to key the reconnect reservation. Erased after.
	peer_disconnected.emit(id)
	_peer_steam_ids.erase(id)
	_kicked_peers.erase(id)
	# Per-peer telemetry books, else a stale peer's ping lingers on scoreboards.
	_peer_ping_ms.erase(id)
	_peer_rtt_ema_ms.erase(id)
	_host_pings_out.erase(id)
	_peer_shot_sensitivity.erase(id)
	_last_smart_ping_ms.erase(id)
	_peer_loss_rates.erase(id)
	_peer_input_watermarks.erase(id)
	_peer_snapshot_acks.erase(id)
	_claim_rate_window_start.erase(id)
	_claim_rate_count.erase(id)
	_input_rate_window_start.erase(id)
	_input_rate_count.erase(id)
	_request_rate_window_start.erase(id)
	_request_rate_count.erase(id)
	# Notify all remaining clients so they remove the stale skater. Host-only:
	# the transport relays peer disconnects to clients too, and a client
	# attempting this authority RPC would just be refused with error spam.
	if is_host:
		for peer_id in connected_peer_ids():
			notify_player_disconnected.rpc_id(peer_id, id)

func _on_connected_to_server() -> void:
	_connect_timer = -1.0
	_restart_clocks(SimClock.ticks_usec())
	_clock_sync = _ClockSyncScript.new()
	_clock_sync.init_session(_session_start_us)
	_hold_saved_look()
	var local_attrs: PlayerAttributes = get_peer_attributes(local_peer_id())
	request_join.rpc_id(1, local_is_left_handed, local_player_name, local_jersey_number,
			local_attrs.height, local_attrs.weight, local_attrs.profile,
			local_attrs.curve, local_attrs.flex, local_attrs.length,
			SteamManager.steam_id, BuildInfo.PROTOCOL_VERSION,
			SteamManager.get_app_build_id(), PlayerPrefs.shot_power_sensitivity,
			PlayerPrefs.worn_tape_code(), PlayerPrefs.skin_tone,
			PlayerPrefs.worn_gear_style_code(), PlayerPrefs.preferred_position,
			Titles.coerce(PlayerPrefs.equipped_title), PlayerPrefs.share_gameplay_stats,
			PlayerPrefs.worn_pose_code(), travel_party, travel_party_size, travel_invite)
	_travel_as(0, 1)
	client_connected.emit()

# Client: the saved player into the local peer's OWN entry, not [1], which is the
# host from here: on_slot_assigned spawns the local skater from this one. The
# unique id is assigned before connected_to_server.
func _hold_saved_look() -> void:
	local_player_name = PlayerPrefs.player_name
	local_jersey_number = PlayerPrefs.jersey_number
	local_is_left_handed = PlayerPrefs.is_left_handed
	var look := PlayerLook.new()
	look.player_name = local_player_name
	look.jersey_number = local_jersey_number
	look.is_left_handed = local_is_left_handed
	look.attributes = PlayerPrefs.get_player_attributes()
	look.skin_tone = SkinToneRegistry.clamp_index(PlayerPrefs.skin_tone)
	look.tape_code = PlayerPrefs.worn_tape_code()
	look.gear_style_code = PlayerPrefs.worn_gear_style_code()
	look.title_id = Titles.coerce(PlayerPrefs.equipped_title)
	look.pose_code = PlayerPrefs.worn_pose_code()
	hold_look(local_peer_id(), look)
	_hold_position(local_peer_id(), PlayerPrefs.preferred_position)


func _on_connection_failed() -> void:
	push_error("Connection failed")
	if GameManager.party.trip.take_loss():
		return
	pending_error = tr(&"ERROR_CONNECTION_FAILED")
	GameManager.return_to_free_play()

func _on_server_disconnected() -> void:
	push_error("Server disconnected")
	# Telemetry end-reason: an unexpected transport loss is "host_lost" unless a
	# more specific handler (match ended, kicked) already claimed the session.
	if pending_session_end_reason.is_empty():
		pending_session_end_reason = "host_lost"
	if GameManager.party.trip.is_away():
		disconnected_from_server.emit()
		GameManager.party.trip.take_loss()
		return
	# Keep a more specific reason (host ended the match, kicked) if one
	# arrived just before the transport closed.
	if pending_error.is_empty():
		# Genuine, unexpected loss — offer a reconnect into the same lobby instead
		# of a toast. The host's reservation window may still be holding our slot.
		# Captured before reset()/_close() leaves the lobby and clears the id.
		if is_free_play_mode:
			# A party holds no seat to come back to.
			pending_error = tr(&"PARTY_ENDED")
		elif not is_host and SteamManager.current_lobby_id != 0:
			pending_reconnect_lobby_id = SteamManager.current_lobby_id
		else:
			pending_error = tr(&"ERROR_CONNECTION_LOST")
	disconnected_from_server.emit()
	GameManager.return_to_free_play()

func _exit_tree() -> void:
	_close()

func _close_peer() -> void:
	if multiplayer.multiplayer_peer != null and multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		multiplayer.multiplayer_peer.close()


func _close() -> void:
	_close_peer()
	# Close P2P sessions (above) before leaving the lobby that owns them.
	# Idempotent — a no-op in offline/free-play/tutorial where no lobby exists.
	# Every teardown path (reset, _exit_tree, return_to_free_play, join-cancel)
	# funnels through here, so this one call covers them all. The validity
	# guard matters only on process quit: autoloads free in reverse
	# registration order, so SteamManager (registered after us) is already
	# gone when our _exit_tree fires — SteamManager._exit_tree owns the
	# quit-path leave instead.
	if is_instance_valid(SteamManager):
		SteamManager.leave_lobby()

# The host's ping to each peer is a property of the link, not the match, so it
# survives here (reset() and a disconnect clear it): cleared, every reader saw
# "no sample" until the next ping two seconds into the new match.
func prepare_for_new_game() -> void:
	_input_batch_provider = Callable()
	_peer_loss_rates.clear()
	_peer_input_watermarks.clear()
	_claim_rate_window_start.clear()
	_claim_rate_count.clear()
	_input_rate_window_start.clear()
	_input_rate_count.clear()
	_request_rate_window_start.clear()
	_request_rate_count.clear()
	_input_timer = 0.0
	state_delta = 1.0 / Constants.STATE_RATE
	_state_tick_divisor = Constants.PHYSICS_TICK / Constants.STATE_RATE
	_state_tick_counter = 0
	_last_broadcast_us = 0
	_last_ws_seq_received = -1
	_ws_drop_window = 0
	_ws_recv_window = 0
	_ws_loss_window_timer = 0.0
	packet_loss_pct = 0.0
	_jitter_samples.clear()
	_last_ws_arrival_time = -1.0
	_pdv_floor = INF
	_pdv_mean = 0.0
	_pdv_dev = 0.0
	_interp_delay = Constants.NETWORK_INTERPOLATION_DELAY

func reset() -> void:
	_close()
	_reset_session()


# For a party changing what it is connected to: its Steam lobby outlives the
# connection.
func reset_keeping_lobby() -> void:
	_close_peer()
	_reset_session()


func _reset_session() -> void:
	# Pending Steam lobby one-shots from an aborted host/join attempt must not
	# survive the reset — a late lobby callback would otherwise assign a stale
	# SteamMultiplayerPeer into whatever session comes next.
	if SteamManager.lobby_created.is_connected(_on_steam_lobby_created):
		SteamManager.lobby_created.disconnect(_on_steam_lobby_created)
	if SteamManager.lobby_create_failed.is_connected(_on_steam_lobby_create_failed):
		SteamManager.lobby_create_failed.disconnect(_on_steam_lobby_create_failed)
	if SteamManager.lobby_joined.is_connected(_on_steam_lobby_joined):
		SteamManager.lobby_joined.disconnect(_on_steam_lobby_joined)
	if SteamManager.lobby_join_failed.is_connected(_on_steam_lobby_join_failed):
		SteamManager.lobby_join_failed.disconnect(_on_steam_lobby_join_failed)
	multiplayer.multiplayer_peer = null
	_invalidate_peer_cache()
	is_host = false
	game_initiated = false
	_pause_seq = 0
	pending_session_end_reason = ""
	is_offline_mode = false
	is_free_play_mode = false
	is_dedicated_server = false
	join_gate = Callable()
	may_list = Callable()
	is_standard_game = false
	goes_on = false
	match_config = null
	is_tutorial_mode = false
	drill_id = ""
	tutorial_id = ""
	_input_batch_provider = Callable()
	_pending_handshake.clear()
	_peer_last_seen.clear()
	_peer_handedness.clear()
	_peer_names.clear()
	_peer_numbers.clear()
	_peer_steam_ids.clear()
	_kicked_peers.clear()
	_peer_attributes.clear()
	_peer_attributes[1] = PlayerPrefs.get_player_attributes()
	_peer_tape_codes.clear()
	_peer_tape_codes[1] = PlayerPrefs.worn_tape_code()
	_peer_skin_tones.clear()
	_peer_skin_tones[1] = SkinToneRegistry.clamp_index(PlayerPrefs.skin_tone)
	_peer_gear_styles.clear()
	_peer_gear_styles[1] = PlayerPrefs.worn_gear_style_code()
	_peer_titles.clear()
	_peer_poses.clear()
	_peer_titles[1] = Titles.coerce(PlayerPrefs.equipped_title)
	_peer_poses[1] = PlayerPrefs.worn_pose_code()
	_peer_positions.clear()
	_peer_parties.clear()
	_peer_party_sizes.clear()
	_peer_positions[1] = PlayerPrefs.preferred_position
	pending_game_config = {}
	pending_lobby_slots = {}
	pending_lobby_roster = []
	pending_join_slot = {}
	pending_join_players = []
	scene_swap_pending = false
	pending_home_color_slot = TeamColorRegistry.DEFAULT_HOME_SLOT
	pending_away_color_slot = TeamColorRegistry.DEFAULT_AWAY_SLOT
	pending_color_votes = {}
	pending_bot_slots.clear()
	pending_bot_identities.clear()
	# Lobby match settings are session-scoped — reset to defaults so a new host
	# session doesn't pre-fill the previous match's period/rule config.
	pending_num_periods = GameRules.NUM_PERIODS
	pending_period_duration = GameRules.PERIOD_DURATION
	pending_ot_enabled = GameRules.OT_ENABLED
	pending_rule_set = GameRules.DEFAULT_RULE_SET
	pending_team_size = GameRules.DEFAULT_TEAM_SIZE
	pending_fighting = GameRules.FIGHTING_ENABLED
	pending_drop_in = true
	is_waiting_for_seat = false
	pending_goalies = []
	pending_team_options = []
	pending_bot_difficulty = BotSkillProfile.Difficulty.NORMAL
	pending_goalie_difficulty = GoalieSkillProfile.Difficulty.NORMAL
	_input_timer = 0.0
	state_delta = 1.0 / Constants.STATE_RATE
	_state_tick_divisor = Constants.PHYSICS_TICK / Constants.STATE_RATE
	_state_tick_counter = 0
	_last_broadcast_us = 0
	_connect_timer = -1.0
	_clock_sync = null
	_restart_clocks(0)
	_last_ws_seq_received = -1
	_replay_mode = false
	_replay_clock = 0.0
	_ws_drop_window = 0
	_ws_recv_window = 0
	_ws_loss_window_timer = 0.0
	packet_loss_pct = 0.0
	_peer_ping_ms.clear()
	_peer_rtt_ema_ms.clear()
	_host_pings_out.clear()
	_peers_not_sharing_stats.clear()
	_peer_shot_sensitivity.clear()
	_last_smart_ping_ms.clear()
	_peer_loss_rates.clear()
	_peer_input_watermarks.clear()
	_claim_rate_window_start.clear()
	_claim_rate_count.clear()
	_input_rate_window_start.clear()
	_input_rate_count.clear()
	_request_rate_window_start.clear()
	_request_rate_count.clear()
	_jitter_samples.clear()
	_last_ws_arrival_time = -1.0
	_pdv_floor = INF
	_pdv_mean = 0.0
	_pdv_dev = 0.0
	_interp_delay = Constants.NETWORK_INTERPOLATION_DELAY
	_event_log = SnapshotEventLog.new()
	_delta_sender.reset()
	_delta_receiver.reset()
	_peer_snapshot_acks.clear()
	NetworkSimManager.clear_pending()
	session_reset.emit()

# ── Process ───────────────────────────────────────────────────────────────────
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		if is_host:
			# Immediately resync clients — they've been without world state for the
			# duration of the OS freeze. Not during a replay: the host sends none.
			if not _replay_mode and not SimClock.is_held():
				_broadcast_state()
		else:
			# Reset the input timer so we don't burst-send stale inputs.
			_input_timer = 0.0

func _physics_process(_delta: float) -> void:
	_advance_sim_tick()
	# Single source of truth for the host-side integer tick counter. Increments
	# at the engine's physics rate (Constants.PHYSICS_TICK). AI agents salt their per-tick RNG
	# with this value; consumers must tolerate the counter being zero before
	# the host starts ticking and must not assume monotonicity across host
	# transfers (Phase 1 has no host transfer support anyway).
	#
	# `_state_tick_counter` also ticks here so the broadcast cadence keeps
	# pace with the engine's physics rate independent of whether GameManager
	# captured this tick (replay mode, missing puck, etc.). The actual
	# broadcast call is invoked by GameManager via try_broadcast() right
	# after StateBufferManager.capture(), so the world-state packet always
	# reads this tick's fresh state instead of the prior tick's snapshot.
	if is_host:
		host_tick += 1
		_state_tick_counter += 1

func _process(delta: float) -> void:
	# NetworkManager is an autoload, so _process fires every frame from launch —
	# including before any session starts and in headless GUT runs. Every block
	# below is session-only maintenance (connect timeout, clock sync, handshake /
	# liveness, pings, input batches, loss telemetry); none of it is meaningful
	# without a session, and game_initiated is set at the very start of every
	# start path (offline / host / client) before _connect_timer arms, so this
	# guard never suppresses the connection-timeout path. It also silences the
	# headless-test log noise from NetworkTelemetry.* static calls firing with no
	# active session. Cleared on leave (return to free play), so it re-gates.
	if not game_initiated:
		return
	# Cap delta to avoid timer bursting on the first frame after an OS freeze
	# (e.g. title bar right-click holding the message pump for several seconds).
	var capped_delta: float = minf(delta, 0.5)
	if _connect_timer >= 0.0:
		_connect_timer += capped_delta
		if _connect_timer >= CONNECT_TIMEOUT:
			push_error("Connection timed out after %ds" % CONNECT_TIMEOUT)
			if not GameManager.party.trip.take_loss():
				pending_error = tr(&"ERROR_CONNECTION_TIMED_OUT")
				GameManager.return_to_free_play()

	if not is_host and _clock_sync != null:
		if _clock_sync.tick(capped_delta):
			send_ping.rpc_id(1, local_time())

	if is_host and not _pending_handshake.is_empty():
		var now_s: float = local_time()
		for pid: int in _pending_handshake.keys():
			if now_s - _pending_handshake[pid] >= _HANDSHAKE_TIMEOUT_S:
				_pending_handshake.erase(pid)
				push_warning("Dropping peer %d: no request_join within %ds" % [pid, int(_HANDSHAKE_TIMEOUT_S)])
				if multiplayer.multiplayer_peer != null:
					multiplayer.multiplayer_peer.disconnect_peer(pid)

	if is_host and not _peer_last_seen.is_empty():
		var live_now: float = local_time()
		for pid: int in _peer_last_seen.keys():
			if live_now - _peer_last_seen[pid] >= _PEER_LIVENESS_TIMEOUT_S:
				_peer_last_seen.erase(pid)
				push_warning("Dropping peer %d: silent for %ds (liveness timeout)" % [pid, int(_PEER_LIVENESS_TIMEOUT_S)])
				if multiplayer.multiplayer_peer != null and pid in multiplayer.get_peers():
					multiplayer.multiplayer_peer.disconnect_peer(pid)

	_ping_timer += capped_delta
	if _ping_timer >= _PING_INTERVAL:
		_ping_timer = 0.0
		if is_host and not is_offline_mode:
			_send_host_pings()      # host times each peer's RTT itself
			_broadcast_all_pings()  # distribute the measured pings (display)

	if not is_host and _input_batch_provider.is_valid():
		_input_timer += capped_delta
		if _input_timer >= input_delta:
			# One batch per _process call, so below INPUT_RATE fps the remainder can
			# only grow — cap it at one interval or a long low-fps stretch banks
			# minutes of "owed" sends and the client double-sends (one per render
			# frame) long after the frame rate recovers. The 12/24-frame batch
			# redundancy already covers the low-fps cadence itself.
			_input_timer = minf(_input_timer - input_delta, input_delta)
			var batch_frames: int = 24 if get_peer_loss_rate() > 10.0 else 12
			var batch: Array[InputState] = _input_batch_scratch
			_input_batch_provider.call(batch, batch_frames)
			# Pre-sized once and written at offsets, rather than append_array-ing a
			# fresh PackedByteArray per input (a throwaway buffer per input per
			# batch, plus a realloc per append, INPUT_RATE times a second).
			var buf: PackedByteArray = _input_batch_buf
			buf.resize(INPUT_BATCH_HEADER + batch.size() * InputState.BYTES_SIZE)
			# u16 client-measured downstream loss in basis points (0..10000 = 0..100%),
			# u8 count. The client's own WS-seq-gap loss is authoritative for the
			# host->client link, so the host stores it directly instead of re-deriving
			# loss from an undersampled seq echo (see _peer_loss_rates).
			buf.encode_u16(0, clampi(roundi(packet_loss_pct * 100.0), 0, 65535))
			buf.encode_u8(2, batch.size())
			# The newest snapshot this client rebuilt: the host's delta baseline.
			buf.encode_u8(3, 1 if _delta_receiver.newest_seq >= 0 else 0)
			buf.encode_u16(4, maxi(_delta_receiver.newest_seq, 0))
			for i: int in batch.size():
				batch[i].write_bytes(buf, INPUT_BATCH_HEADER + i * InputState.BYTES_SIZE)
			NetworkTelemetry.record_input_sent()
			receive_input_batch.rpc_id(1, WirePacking.pack(buf, WirePacking.INPUT_MODE))
	# A spectator sends no input batches, so its snapshot ack (the host's delta
	# baseline) rides its own message, often enough to stay well inside the
	# host's baseline window. Held until the match has loaded, so that a first one
	# says it has (has_loaded_match).
	elif not is_host and not scene_swap_pending and _delta_receiver.newest_seq >= 0:
		_snapshot_ack_timer += capped_delta
		if _snapshot_ack_timer >= _SNAPSHOT_ACK_INTERVAL_S:
			_snapshot_ack_timer = 0.0
			receive_snapshot_ack.rpc_id(1, _delta_receiver.newest_seq)

	if not is_host:
		_ws_loss_window_timer += capped_delta
		if _ws_loss_window_timer >= 1.0:
			var total: int = _ws_recv_window + _ws_drop_window
			var measured: float = (float(_ws_drop_window) / float(total) * 100.0) if total > 0 else 0.0
			# EMA smoothing (α=0.3, ~3s memory) prevents a single bad second
			# from swinging the batch-size threshold.
			packet_loss_pct = lerpf(packet_loss_pct, measured, 0.3)
			NetworkTelemetry.record_packet_loss(packet_loss_pct)
			# Folded here rather than per packet — see receive_world_state.
			NetworkTelemetry.record_jitter_p95(get_jitter_p95() * 1000.0)
			_ws_drop_window = 0
			_ws_recv_window = 0
			_ws_loss_window_timer = 0.0

# Runtime broadcast-rate knob. No callers today — retained as the hook for
# future congestion response (see `_state_tick_divisor`).
func set_broadcast_rate(hz: float) -> void:
	state_delta = 1.0 / maxf(hz, 1.0)
	# `_physics_process` fires the broadcast every Nth physics tick. Round to
	# the nearest integer so any hz that doesn't divide PHYSICS_TICK evenly
	# still produces the closest cadence.
	# At PHYSICS_TICK Hz → every tick; at half of it → every 2nd tick.
	_state_tick_divisor = maxi(int(round(float(Constants.PHYSICS_TICK) / maxf(hz, 1.0))), 1)
	# Reset the counter so the new cadence starts cleanly from the next tick.
	_state_tick_counter = 0

# True on the tick whose end-of-tick try_broadcast() will actually fire (the
# cadence counter is due). Lets tick-path callers piggyback once-per-broadcast
# work — GameManager's stats dirty-flag flush — on the same cadence. The
# counter cycles on offline hosts too (is_offline_mode only gates the send in
# _broadcast_state), so offline flushes keep the same rhythm.
func is_broadcast_due() -> bool:
	return is_host and _state_tick_counter >= _state_tick_divisor


# Invoked end-of-tick by GameManager._capture_and_broadcast_post_physics, right
# after StateBufferManager.capture(). The cadence counter advances in
# `_physics_process` whether or not this runs, so a host stall's physics catch-up
# still emits one broadcast per eligible tick.
# Whether a gap between snapshots measures the send cadence. One past a second
# is a designed pause — a goal replay or an intermission stops the broadcast —
# and recorded it read as seconds of jitter: the host's interval p95 saturated,
# and a client's jitter window and arrival histogram after every pause.
static func is_cadence_gap(gap_s: float) -> bool:
	return gap_s < 1.0


func try_broadcast() -> void:
	if not is_host:
		return
	if _state_tick_counter < _state_tick_divisor:
		return
	_state_tick_counter = 0
	# Off the clock a pause holds, so one is no gap in the cadence.
	var now_us: int = SimClock.ticks_usec()
	if _last_broadcast_us != 0:
		var gap_us: int = now_us - _last_broadcast_us
		if is_cadence_gap(gap_us / 1000000.0):
			NetworkTelemetry.record_broadcast_interval_us(gap_us)
	_last_broadcast_us = now_us
	_broadcast_state()

func _broadcast_state() -> void:
	if not _world_state_provider.is_valid():
		return
	var state: PackedByteArray = _world_state_provider.call()
	if state.is_empty():
		return
	if is_offline_mode:
		return
	# The goalies' sim states ride behind the recorded snapshot, inside the delta
	# body (KeeperWireTail). Each keeper snaps his own state to his blob as it is
	# written, so this runs only here, online: offline play never meets the wire.
	# It runs at the end of the tick the snapshot captures (PostPhysicsNetHook,
	# after every actor and the puck), the instant a client re-seeds from, so the
	# host goes on from exactly the state the client rebuilds.
	var body: PackedByteArray = state.duplicate()
	if _keeper_wire_provider.is_valid():
		_keeper_wire_provider.call(body)
	else:
		var no_goalies: Array[GoalieController] = []
		KeeperWireTail.append(body, no_goalies)
	# Redundant carrier events ride the tail of every snapshot (SnapshotEventLog),
	# after the delta body: they change every packet and never take part in it.
	var events := PackedByteArray()
	_event_log.append_block(events, local_time())
	_delta_sender.begin(body)
	NetworkTelemetry.record_world_state_sent()
	# Peers acked to the same snapshot get the same packet.
	var packed_by_ack: Dictionary = {}
	for peer_id in connected_peer_ids():
		var ack: int = _peer_snapshot_acks.get(peer_id, -1)
		if not packed_by_ack.has(ack):
			packed_by_ack[ack] = WirePacking.pack(
					_delta_sender.packet_for(ack, events), WirePacking.SNAPSHOT_MODE)
		var packed: PackedByteArray = packed_by_ack[ack]
		receive_world_state.rpc_id(peer_id, packed)
		NetworkTelemetry.record_bytes_sent(packed.size())

# ── RPCs ──────────────────────────────────────────────────────────────────────
@rpc("any_peer", "reliable")
func request_join(is_left_handed: bool, player_name: String, jersey_number: int = 10,
		attr_height: int = PlayerAttributes.HEIGHT_MEDIUM, attr_weight: int = 0,
		attr_profile: int = PlayerAttributes.GEAR_BALANCED,
		attr_curve: int = PlayerAttributes.GEAR_BALANCED,
		attr_flex: int = PlayerAttributes.GEAR_BALANCED,
		attr_length: int = PlayerAttributes.GEAR_BALANCED,
		steam_id: int = 0, protocol_version: int = 0, build_id: int = 0,
		shot_power_sensitivity: float = 1.0,
		tape_code: int = StickTapeConfig.DEFAULT_CODE,
		skin_tone: int = SkinToneRegistry.DEFAULT_INDEX,
		gear_style_code: int = GearStyleConfig.DEFAULT_CODE,
		preferred_position: int = 0, title_id: String = "",
		shares_stats: bool = true, pose_code: int = FigurePoses.DEFAULT_CODE,
		party: int = 0, party_size: int = 1, invite: String = "") -> void:
	if not is_host:
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	# Protocol gate: the wire format is positional binary, so a mixed-version
	# session decodes garbage that passes the size checks. `protocol_version`
	# sits last with a default so a pre-handshake build (which omits the arg)
	# decodes as 0 and gets a clean rejection instead of a silent desync.
	if protocol_version != BuildInfo.PROTOCOL_VERSION:
		push_warning("Rejected join from peer %d: protocol %d, host expects %d"
				% [sender_id, protocol_version, BuildInfo.PROTOCOL_VERSION])
		kick_peer(sender_id, "Game version mismatch (host is on v%s).\nUpdate to the latest build to play together." % BuildInfo.VERSION)
		return
	# Build gate: a matching protocol only proves the wire decodes. A physics or
	# tuning change with the same wire format still desyncs the joiner's local
	# prediction against host authority. The Steam BuildID bumps on every upload
	# so it catches that automatically — no manual version discipline. Skipped
	# when either side is a dev / non-Steam build (BuildID 0), which manages its
	# own compatibility.
	var host_build_id: int = SteamManager.get_app_build_id()
	if build_id != 0 and host_build_id != 0 and build_id != host_build_id:
		push_warning("Rejected join from peer %d: build %d, host on build %d"
				% [sender_id, build_id, host_build_id])
		kick_peer(sender_id, "Build mismatch — you and the host are on different builds.\nUpdate to the latest build to play together.")
		return
	# Duplicate request_join (lost-ack resend or forged repeat) would re-emit
	# peer_joined and double-spawn the peer's skater — first join wins.
	if _peer_names.has(sender_id):
		return
	_pending_handshake.erase(sender_id)
	if join_gate.is_valid():
		var refusal: String = join_gate.call(sender_id, steam_id, invite)
		if not refusal.is_empty():
			kick_peer(sender_id, refusal)
			return
	_peer_handedness[sender_id] = is_left_handed
	_peer_steam_ids[sender_id] = steam_id
	_peer_names[sender_id] = _legal_name(player_name)
	_peer_numbers[sender_id] = clampi(jersey_number, 0, 99)
	# v4 builds have no power economy to validate — every axis is lateral, so
	# validation is pure coercion: the constructor clamps height/gear into range
	# and weight into the height's BMI band. A forged extreme build lands on the
	# nearest legal body instead of being rejected.
	_peer_attributes[sender_id] = PlayerAttributes.new(attr_height, attr_weight,
			attr_profile, attr_curve, attr_flex, attr_length)
	# clampf passes a NaN through, and a NaN sensitivity fires every wrister at its cap.
	_peer_shot_sensitivity[sender_id] = clampf(shot_power_sensitivity, 0.25, 4.0) \
			if is_finite(shot_power_sensitivity) else 1.0
	# Cosmetic tape job — round-trip coerces a forged code to a legal one.
	_peer_tape_codes[sender_id] = StickTapeConfig.from_code(tape_code).to_code()
	# Cosmetic skin tone — same coercion discipline (clamp to the palette).
	_peer_skin_tones[sender_id] = SkinToneRegistry.clamp_index(skin_tone)
	# Cosmetic gear style — round-trip coerces a forged code to a legal one.
	_peer_gear_styles[sender_id] = GearStyleConfig.from_code(gear_style_code).to_code()
	# Not checked against what the peer has earned (docs/game-pucks-plan.md, "No
	# anti-cheat"); an id this build does not know wears none.
	_peer_titles[sender_id] = Titles.coerce(title_id)
	_peer_poses[sender_id] = FigurePoses.coerce(pose_code)
	_hold_position(sender_id, preferred_position)
	_peer_parties[sender_id] = party
	_peer_party_sizes[sender_id] = clampi(party_size, 1, PlayerRules.MAX_PER_TEAM)
	_note_stat_sharing(sender_id, shares_stats)
	# Seed the host-measured RTT immediately instead of waiting up to a full
	# _PING_INTERVAL (2 s): until the first sample lands, claim-stamp
	# plausibility runs on the conservative 150 ms no-sample fallback — a
	# needlessly wide backdate window for the joiner's first scrambles.
	host_ping.rpc_id(sender_id, local_time())
	peer_joined.emit(sender_id)


# Host → rejected peer: carries the human-readable reason ahead of the
# disconnect so the join UI can show it (the disconnect alone is just a
# generic timeout from the client's perspective).
@rpc("authority", "reliable")
func notify_join_rejected(reason: String) -> void:
	pending_error = reason
	pending_session_end_reason = "kicked"
	join_rejected.emit(reason)


# Send a reject reason to a peer, then drop them. The reliable RPC needs a
# beat to flush before the disconnect, hence the deferred kick.
func kick_peer(peer_id: int, reason: String) -> void:
	_kicked_peers[peer_id] = true
	notify_join_rejected.rpc_id(peer_id, reason)
	get_tree().create_timer(_KICK_FLUSH_DELAY_S).timeout.connect(func() -> void:
		if multiplayer.multiplayer_peer != null and peer_id in multiplayer.get_peers():
			multiplayer.multiplayer_peer.disconnect_peer(peer_id))


# Drops a connection whose player is already back on another one, without
# waiting for a far end that is gone to answer. The engine emits no
# peer_disconnected for this, so the bookkeeping is called here.
func drop_replaced_peer(peer_id: int) -> void:
	if not peer_id in multiplayer.get_peers():
		return
	(multiplayer as SceneMultiplayer).disconnect_peer(peer_id)
	_on_peer_disconnected(peer_id)


# Host announces the match is over before tearing the session down, so clients
# toast ERROR_HOST_ENDED instead of a generic connection-loss message.
# Await it before reset()/quit() — the reliable RPC needs a beat to flush
# before the peer closes, same as kick_peer.
func announce_match_end() -> void:
	if not is_host or is_offline_mode or multiplayer.multiplayer_peer == null:
		return
	var sent: bool = false
	for peer_id: int in connected_peer_ids():
		notify_match_ended.rpc_id(peer_id)
		sent = true
	if sent:
		await get_tree().create_timer(_KICK_FLUSH_DELAY_S).timeout


# Client side of the graceful host shutdown: same routing as
# _on_server_disconnected, but with a reason that doesn't read like a crash.
@rpc("authority", "reliable")
func notify_match_ended() -> void:
	pending_error = tr(&"ERROR_HOST_ENDED")
	pending_session_end_reason = "host_ended"
	GameManager.return_to_free_play()

func get_peer_handedness(peer_id: int) -> bool:
	return _peer_handedness.get(peer_id, true)

func get_peer_name(peer_id: int) -> String:
	return _peer_names.get(peer_id, "Player")

func get_peer_number(peer_id: int) -> int:
	return _peer_numbers.get(peer_id, 10)

func get_peer_steam_id(peer_id: int) -> int:
	# `_peer_steam_ids` is filled in the request_join handler, which only ever runs
	# for REMOTE joiners — the local player never joins itself, so the map has no
	# entry for it. Resolve that one from SteamManager instead of reporting 0,
	# which otherwise makes the local player indistinguishable from a bot to
	# anything keying on Steam identity. Offline is the worst case — the local
	# player is the ONLY human there.
	if peer_id == local_peer_id():
		return SteamManager.steam_id
	return _peer_steam_ids.get(peer_id, 0)

# True if the host kicked this peer (vs. a voluntary/network drop). Valid only
# during the peer_disconnected emit; gates the reconnect reservation.
func was_peer_kicked(peer_id: int) -> bool:
	return _kicked_peers.has(peer_id)

# One-shot read of the abnormal-end reason for the telemetry row ("" if the
# session is ending voluntarily — the caller maps that to "quit"). Clears on
# read so a reason can never leak into a later session's report.
func take_session_end_reason() -> String:
	var reason: String = pending_session_end_reason
	pending_session_end_reason = ""
	return reason

func get_peer_attributes(peer_id: int) -> PlayerAttributes:
	var attrs: PlayerAttributes = _peer_attributes.get(peer_id, null)
	if attrs == null:
		return PlayerAttributes.neutral()
	return attrs

# A peer's replicated Shot Power Sensitivity (host-side). Defaults to 1.0 for a
# peer that predates the setting or hasn't sent one.
func get_peer_shot_sensitivity(peer_id: int) -> float:
	return _peer_shot_sensitivity.get(peer_id, 1.0)

# A peer's replicated tape job (packed StickTapeConfig code). Bots and absent
# peers read as the default team-taped look.
func get_peer_tape_code(peer_id: int) -> int:
	return _peer_tape_codes.get(peer_id, StickTapeConfig.DEFAULT_CODE)


func get_peer_skin_tone(peer_id: int) -> int:
	return _peer_skin_tones.get(peer_id, SkinToneRegistry.DEFAULT_INDEX)


func set_peer_skin_tone(peer_id: int, skin_tone: int) -> void:
	_peer_skin_tones[peer_id] = SkinToneRegistry.clamp_index(skin_tone)


# A peer's replicated gear style (packed GearStyleConfig code). Bots and absent
# peers read as the default kit look.
func get_peer_gear_style(peer_id: int) -> int:
	return _peer_gear_styles.get(peer_id, GearStyleConfig.DEFAULT_CODE)


func set_peer_gear_style(peer_id: int, gear_style_code: int) -> void:
	_peer_gear_styles[peer_id] = GearStyleConfig.from_code(gear_style_code).to_code()


# A peer's title (Titles id), "" for none and for bots and absent peers.
func get_peer_title(peer_id: int) -> String:
	return _peer_titles.get(peer_id, "")


func set_peer_title(peer_id: int, title_id: String) -> void:
	_peer_titles[peer_id] = Titles.coerce(title_id)


# Live title pick; share_local_look tells a party.
func apply_local_title(title_id: String) -> void:
	var coerced: String = Titles.coerce(title_id)
	_peer_titles[local_peer_id()] = coerced
	local_title_changed.emit(coerced)


func get_peer_poses(peer_id: int) -> int:
	return _peer_poses.get(peer_id, FigurePoses.DEFAULT_CODE)


func set_peer_poses(peer_id: int, pose_code: int) -> void:
	_peer_poses[peer_id] = FigurePoses.coerce(pose_code)


# Live pose pick, as the title.
func apply_local_poses(pose_code: int) -> void:
	var coerced: int = FigurePoses.coerce(pose_code)
	_peer_poses[local_peer_id()] = coerced
	local_poses_changed.emit(coerced)


# 0 for one who came alone.
func get_peer_party(peer_id: int) -> int:
	return _peer_parties.get(peer_id, 0)


func get_peer_party_size(peer_id: int) -> int:
	return _peer_party_sizes.get(peer_id, 1)


# A peer's preferred position (PlayerRules.POSITION_NAMES index). Absent
# peers read as C.
func get_peer_position(peer_id: int) -> int:
	return _peer_positions.get(peer_id, 0)


# Local position edit. No signal: the preference is only read at seat time
# (lobby join / re-seat), never live.
func apply_local_position(position: int) -> void:
	var coerced: int = clampi(position, 0, PlayerRules.POSITION_NAMES.size() - 1)
	_peer_positions[local_peer_id()] = coerced

# Client-side stash of a roster-synced peer's tape code (the host's own path
# is request_join). Coerced like every other wire entry point.
func set_peer_tape_code(peer_id: int, tape_code: int) -> void:
	_peer_tape_codes[peer_id] = StickTapeConfig.from_code(tape_code).to_code()

# Single entry point for in-session tape edits, mirroring apply_local_identity:
# writes the local peer's map entry and lets GameManager repaint the live
# skater. share_local_look tells a party.
func apply_local_tape(tape_code: int) -> void:
	var coerced: int = StickTapeConfig.from_code(tape_code).to_code()
	_peer_tape_codes[local_peer_id()] = coerced
	local_tape_changed.emit(coerced)


# Live skin-tone edit, mirroring apply_local_tape.
func apply_local_skin(skin_tone: int) -> void:
	var coerced: int = SkinToneRegistry.clamp_index(skin_tone)
	_peer_skin_tones[local_peer_id()] = coerced
	local_skin_changed.emit(coerced)


# Live gear-style edit (skate/glove color), as the tape and skin above.
func apply_local_gear_style(gear_style_code: int) -> void:
	var coerced: int = GearStyleConfig.from_code(gear_style_code).to_code()
	_peer_gear_styles[local_peer_id()] = coerced
	local_gear_style_changed.emit(coerced)

# Host-side override of a peer's locked attributes. Used by the reconnect path
# to restore the build the player held at their original join, so a mid-match
# drop + prefs edit + rejoin can't swap to a different attribute spread.
func set_peer_attributes(peer_id: int, attrs: PlayerAttributes) -> void:
	if attrs != null:
		_peer_attributes[peer_id] = attrs

# Where builds are locked: every peer simulates the numbers the match began with.
# A party's free play is not a match.
func is_in_online_match() -> bool:
	return game_initiated and not is_offline_mode and not is_free_play_mode

# Single entry point for in-session attribute edits, mirroring
# apply_local_identity. The player screen opens from the free-play side menu
# only; GameManager's handler is the online gate.
func apply_local_attributes(attrs: PlayerAttributes) -> void:
	if attrs == null:
		return
	_peer_attributes[local_peer_id()] = attrs
	local_attributes_changed.emit(attrs)


# ── A player changed in a party ───────────────────────────────────────────────
# Free play is no game, so anyone in a party may change his player. The machine
# he changed on applies it at once; this tells the host, who tells the others.

func held_look(peer_id: int) -> PlayerLook:
	var look := PlayerLook.new()
	look.player_name = get_peer_name(peer_id)
	look.jersey_number = get_peer_number(peer_id)
	look.is_left_handed = get_peer_handedness(peer_id)
	look.attributes = get_peer_attributes(peer_id)
	look.skin_tone = get_peer_skin_tone(peer_id)
	look.tape_code = get_peer_tape_code(peer_id)
	look.gear_style_code = get_peer_gear_style(peer_id)
	look.title_id = get_peer_title(peer_id)
	look.pose_code = get_peer_poses(peer_id)
	return look


func hold_look(peer_id: int, look: PlayerLook) -> void:
	_peer_names[peer_id] = look.player_name
	_peer_numbers[peer_id] = look.jersey_number
	_peer_handedness[peer_id] = look.is_left_handed
	_peer_attributes[peer_id] = look.attributes
	_peer_skin_tones[peer_id] = look.skin_tone
	_peer_tape_codes[peer_id] = look.tape_code
	_peer_gear_styles[peer_id] = look.gear_style_code
	_peer_titles[peer_id] = look.title_id
	_peer_poses[peer_id] = look.pose_code


# After the apply_local_* calls of one edit. Alone, there is nobody to tell.
func share_local_look() -> void:
	if not is_free_play_mode or connected_peer_ids().is_empty():
		return
	var look: PlayerLook = held_look(local_peer_id())
	if is_host:
		_tell_look(local_peer_id(), connected_peer_ids())
	else:
		request_player_look.rpc_id(1, look.player_name, look.title_id, look.picks(),
				get_peer_position(local_peer_id()))


@rpc("any_peer", "reliable")
func request_player_look(player_name: String, title_id: String, picks: PackedInt32Array,
		preferred_position: int) -> void:
	if is_host:
		_take_look(multiplayer.get_remote_sender_id(), player_name, title_id, picks,
				preferred_position)


# Host. A change that arrives once a game has started is refused, by sending back
# the player this machine is simulating.
func _take_look(peer_id: int, player_name: String, title_id: String, picks: PackedInt32Array,
		preferred_position: int) -> void:
	if not _peer_names.has(peer_id) or not _request_ok(peer_id):
		return
	var look: PlayerLook = PlayerLook.from_picks(_legal_name(player_name), title_id, picks)
	if look == null:
		return
	if not is_free_play_mode:
		_tell_look(peer_id, PackedInt32Array([peer_id]))
		return
	hold_look(peer_id, look)
	_hold_position(peer_id, preferred_position)
	var others: PackedInt32Array = connected_peer_ids().duplicate()
	others.erase(peer_id)
	_tell_look(peer_id, others)
	player_look_changed.emit(peer_id)


func _tell_look(peer_id: int, to: PackedInt32Array) -> void:
	var look: PlayerLook = held_look(peer_id)
	for remote_id: int in to:
		if remote_id in connected_peer_ids():
			notify_player_look.rpc_id(remote_id, peer_id, look.player_name, look.title_id,
					look.picks())


@rpc("authority", "reliable")
func notify_player_look(peer_id: int, player_name: String, title_id: String,
		picks: PackedInt32Array) -> void:
	var look: PlayerLook = PlayerLook.from_picks(player_name, title_id, picks)
	if look == null:
		return
	hold_look(peer_id, look)
	if peer_id == local_peer_id():
		local_player_name = look.player_name
		local_jersey_number = look.jersey_number
		local_is_left_handed = look.is_left_handed
	player_look_changed.emit(peer_id)


func _legal_name(player_name: String) -> String:
	var trimmed: String = player_name.strip_edges().left(NameFilter.MAX_LENGTH)
	return trimmed if NameFilter.is_alphanumeric(trimmed) and NameFilter.is_clean(trimmed) \
			else "Player"


func _hold_position(peer_id: int, position: int) -> void:
	_peer_positions[peer_id] = clampi(position, 0, PlayerRules.POSITION_NAMES.size() - 1)


# u16 downstream loss, u8 count, u8 has-ack, u16 newest rebuilt snapshot; then
# the inputs.
const INPUT_BATCH_HEADER: int = 6

# Cap on inputs per RPC, well above the 24-frame redundant window a client
# sends, so a malicious peer can't force the loop into hundreds of failed decode
# iterations by claiming count=255 with a short payload.
const _MAX_INPUTS_PER_BATCH: int = 120

@rpc("any_peer", "unreliable_ordered")
func receive_input_batch(data: PackedByteArray) -> void:
	if not is_host:
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	# Liveness: stamp actual receipt time (before any NetworkSimManager delay).
	_note_peer_alive(sender_id)
	if not _rate_ok(sender_id, _INPUT_BATCH_RATE_CAP_PER_S,
			_input_rate_window_start, _input_rate_count):
		return
	# Branch rather than hand NetworkSimManager a closure: with the sim disabled
	# (every real session) send() just callv's straight through, so the closure
	# and its args Array were allocated per packet for nothing.
	if NetworkSimManager.enabled:
		NetworkSimManager.send(_apply_input_batch, [data, sender_id], false)
	else:
		_apply_input_batch(data, sender_id)


func _apply_input_batch(packed: PackedByteArray, sid: int) -> void:
	var d: PackedByteArray = WirePacking.unpack(packed, WirePacking.INPUT_MAX_RAW,
			WirePacking.INPUT_MODE)
	if d.size() < INPUT_BATCH_HEADER:
		return
	# Client-reported downstream loss (basis points) — stored verbatim as
	# this peer's link loss (see _peer_loss_rates).
	_peer_loss_rates[sid] = float(d.decode_u16(0)) / 100.0
	if d.decode_u8(3) == 1:
		_note_snapshot_ack(sid, d.decode_u16(4))
	var count: int = d.decode_u8(2)
	if count > _MAX_INPUTS_PER_BATCH:
		push_warning("oversized input batch from peer %d: count=%d" % [sid, count])
		return
	# Clients ship a redundant trailing window (12-24 frames) so a lost packet is
	# covered by the next one — with one new frame per batch, all but one of the
	# 12-24 records is a duplicate the consumer's dedupe throws away. Peek each record's
	# host_timestamp (u32 at offset 0 of the record) against the watermark the
	# consumer reported and skip the decode entirely for stamps it already knows,
	# instead of allocating an InputState per record and discarding it one call
	# later. Compared in raw wire units — both sides came off this same u32 grid,
	# so the test is exact and costs no conversion per record.
	var watermark: int = _peer_input_watermarks.get(sid, -1)
	var inputs: Array[InputState] = []
	for i: int in count:
		var off: int = INPUT_BATCH_HEADER + i * InputState.BYTES_SIZE
		if off + InputState.BYTES_SIZE > d.size():
			break
		if d.decode_u32(off) <= watermark:
			continue
		inputs.append(InputState.from_bytes(d, off))
	input_batch_received.emit(sid, inputs)


# A spectator's newest rebuilt snapshot: what an input batch carries for a player.
@rpc("any_peer", "unreliable")
func receive_snapshot_ack(seq: int) -> void:
	if not is_host:
		return
	var sid: int = multiplayer.get_remote_sender_id()
	if not _rate_ok(sid, _INPUT_BATCH_RATE_CAP_PER_S, _input_rate_window_start, _input_rate_count):
		return
	_note_snapshot_ack(sid, seq & SnapshotDelta.SEQ_MASK)


# A peer's newest rebuilt snapshot, from its input batch. Kept only if newer:
# batches arrive unordered and an older ack would only shrink the baseline age.
func _note_snapshot_ack(peer_id: int, seq: int) -> void:
	var prev: int = _peer_snapshot_acks.get(peer_id, -1)
	if prev < 0 or SnapshotDelta.seq_ahead(seq, prev) > 0:
		_peer_snapshot_acks[peer_id] = seq


# Host: whether a spectator who joined the match under way has it on screen.
func has_loaded_match(peer_id: int) -> bool:
	return _peer_snapshot_acks.has(peer_id)


# The newest input stamp a peer's RemoteController has already processed or
# queued (see RemoteController.receive_input_batch). Reported by the consumer
# rather than tracked here, because only the consumer knows what it kept: an
# input this decoder emitted may still have been rejected downstream (clock
# warmup putting it past the future-slack window), and a watermark advanced on
# emit would then skip the redelivery that recovers it. Absent = nothing skipped.
func report_input_watermark(peer_id: int, host_timestamp: float) -> void:
	_peer_input_watermarks[peer_id] = roundi(
			maxf(host_timestamp, 0.0) * Constants.TIME_WIRE_SCALE)

@rpc("authority", "unreliable_ordered")
func receive_world_state(data: PackedByteArray) -> void:
	if is_host:
		return
	# Branch rather than build a closure per packet — same reasoning as
	# receive_input_batch: with the sim disabled, send() just calls straight
	# through, so the closure and its args Array were pure waste at the broadcast rate.
	if NetworkSimManager.enabled:
		NetworkSimManager.send(_apply_world_state, [data], false)
	else:
		_apply_world_state(data)


func _apply_world_state(packed: PackedByteArray) -> void:
	var s: PackedByteArray = _delta_receiver.read(WirePacking.unpack(
			packed, WirePacking.SNAPSHOT_MAX_RAW, WirePacking.SNAPSHOT_MODE))
	if s.is_empty():
		return
	var keepers_at: Vector2i = KeeperWireTail.bounds(s)
	if keepers_at.x < 0:
		return
	var keepers: PackedByteArray = s.slice(keepers_at.x, keepers_at.y)
	s = KeeperWireTail.without(s, keepers_at)
	# After the delta rebuild, which must still file this snapshot as a baseline.
	if s.size() >= WorldStateCodec.WS_SEQUENCE_OFFSET + 2 and ws_seq_is_stale(
			_last_ws_seq_received, s.decode_u16(WorldStateCodec.WS_SEQUENCE_OFFSET)):
		return
	var now: float = local_time()
	if _last_ws_arrival_time > 0.0 and is_cadence_gap(now - _last_ws_arrival_time) \
			and not SimClock.is_held():
		var expected_interval: float = 1.0 / Constants.STATE_RATE
		var gap: float = now - _last_ws_arrival_time
		var jitter: float = absf(gap - expected_interval)
		_jitter_samples.append(jitter)
		if _jitter_samples.size() > 40:
			_jitter_samples.pop_front()
		# The p95 is NOT folded here: get_jitter_p95 duplicates + sorts the
		# 40-sample buffer, and the value is only read at the 1 Hz telemetry
		# fold, so computing it per packet threw away 59 of every 60 results.
		# It is recorded from the same 1 Hz window as packet loss (_process).
		#
		# Raw inter-arrival gap histogram: distinguishes Steam Nagle
		# clumping (bimodal — a cluster of near-0 gaps then a big one)
		# from smooth path/relay jitter (spread around the broadcast interval).
		NetworkTelemetry.record_ws_arrival_gap(gap * 1000.0)
	_last_ws_arrival_time = now
	# PDV delay vs the synced host clock, off the world-state header's
	# host_capture_time. Clumping barely moves this, unlike the gap above. Not in
	# replay: estimated_host_time() is the clip's clock there, seconds in the past.
	if is_clock_ready() and not _replay_mode \
			and s.size() >= WorldStateCodec.WS_HOST_TIME_OFFSET + 4:
		_record_packet_delay(estimated_host_time()
				- float(s.decode_u32(WorldStateCodec.WS_HOST_TIME_OFFSET))
				/ Constants.TIME_WIRE_SCALE)
	if s.size() >= WorldStateCodec.WS_SEQUENCE_OFFSET + 2:
		_on_ws_sequence_received(s.decode_u16(WorldStateCodec.WS_SEQUENCE_OFFSET))
	# Advance the shared interpolation delay once per packet, before the
	# decode applies state to actors — so every interpolator this frame
	# reads the same freshly-adapted value.
	advance_interpolation_delay()
	# Apply the snapshot's trailing carrier-event block BEFORE the
	# world-state decode below, so a carrier change and the state it
	# corresponds to land in the same frame (a stronger ordering
	# guarantee than the reliable-RPC-vs-unreliable-snapshot race).
	_event_log.apply_block(s, multiplayer.get_unique_id(), _snapshot_event_dispatch)
	NetworkTelemetry.record_world_state()
	NetworkTelemetry.record_bytes_received(packed.size())
	if s.size() >= WorldStateCodec.WS_HOST_TIME_OFFSET + 4:
		keeper_wire_received.emit(keepers, float(s.decode_u32(WorldStateCodec.WS_HOST_TIME_OFFSET))
				/ Constants.TIME_WIRE_SCALE, s.decode_u16(WorldStateCodec.WS_SEQUENCE_OFFSET))
	world_state_received.emit(s)

# ── Clock Sync ────────────────────────────────────────────────────────────────
# Unreliable, both ways: a probe that waits on a retransmit, or queues behind
# other reliable traffic, comes back with that wait in its round trip and skews
# the offset by half of it. A lost probe only skips a sample.
@rpc("any_peer", "unreliable")
func send_ping(client_send_time: float) -> void:
	if not is_host:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	_note_peer_alive(peer_id)
	NetworkSimManager.send(_answer_ping, [client_send_time, peer_id], false)


func _answer_ping(client_send_time: float, peer_id: int) -> void:
	if SimClock.is_held():
		return
	receive_pong.rpc_id(peer_id, client_send_time, local_time())

@rpc("authority", "unreliable")
func receive_pong(client_send_time: float, host_time: float) -> void:
	if is_host or _clock_sync == null:
		return
	NetworkSimManager.send(
		func(cst: float, ht: float) -> void:
			if _probe_spans_pause(cst):
				return
			var was_ready: bool = _clock_sync.is_ready
			_clock_sync.record_pong(cst, ht, local_time())
			if not was_ready and _clock_sync.is_ready:
				clock_ready.emit(),
		[client_send_time, host_time], false)

# ── Host-measured peer RTT ────────────────────────────────────────────────────
# The host times a round trip to each peer ITSELF so lag-comp claim validation
# (is_claim_stamp_plausible, via get_peer_ping_ms) reads a ping the host measured
# rather than one the client self-reported: a self-reported RTT is a lever for
# widening a modified client's claim-stamp "timestamp-shopping" window, so no
# peer may ever report its own. Unreliable + routed through the net sim like the
# clock-sync pings: a dropped probe just skips one sample (the EMA tolerates gaps)
# and the dev latency sim is folded into the measurement.
func _send_host_pings() -> void:
	var t: float = local_time()
	for peer_id: int in connected_peer_ids():
		note_host_ping_sent(_host_pings_out, peer_id, t)
		host_ping.rpc_id(peer_id, t)


static func note_host_ping_sent(out: Dictionary[int, PackedFloat64Array],
		peer_id: int, sent: float) -> void:
	var pending: PackedFloat64Array = out.get(peer_id, PackedFloat64Array())
	if pending.size() >= _HOST_PINGS_OUT_MAX:
		pending.remove_at(0)
	pending.append(sent)
	out[peer_id] = pending


# A pong times a round trip only if it echoes a probe the host sent this peer
# and has not yet heard back: the echoed stamp is the peer's to write, so any
# other value would be a ping of its choosing. Each probe answers once.
static func take_host_ping(out: Dictionary[int, PackedFloat64Array],
		peer_id: int, echoed: float) -> bool:
	if not out.has(peer_id):
		return false
	var pending: PackedFloat64Array = out[peer_id]
	var at: int = pending.find(echoed)
	if at < 0:
		return false
	pending.remove_at(at)
	out[peer_id] = pending
	return true

@rpc("authority", "unreliable")
func host_ping(host_send_time: float) -> void:
	if is_host:
		return
	# Echo the host's own timestamp straight back so it can measure the round trip.
	NetworkSimManager.send(
		func(t: float) -> void:
			host_pong.rpc_id(1, t),
		[host_send_time], false)

@rpc("any_peer", "unreliable")
func host_pong(host_send_time: float) -> void:
	if not is_host:
		return
	# Capture the sender before the sim defers the callable (it loses RPC context).
	var peer_id: int = multiplayer.get_remote_sender_id()
	_note_peer_alive(peer_id)
	NetworkSimManager.send(
		func(pid: int, sent: float) -> void:
			if take_host_ping(_host_pings_out, pid, sent) and not _probe_spans_pause(sent):
				_record_host_measured_rtt(pid, (local_time() - sent) * 1000.0),
		[peer_id, host_send_time], false)

# A probe timed across a pause edge measured a clock that was held for part of
# its trip. `sent` is this peer's own local_time() at the send.
func _probe_spans_pause(sent: float) -> bool:
	if SimClock.is_held():
		return true
	var held_at: int = SimClock.last_hold_usec()
	return held_at >= 0 and sent <= (held_at - _session_start_us) / 1000000.0


func _record_host_measured_rtt(peer_id: int, sample_ms: float) -> void:
	if sample_ms < 0.0 or not is_finite(sample_ms):
		return
	var prev: float = _peer_rtt_ema_ms.get(peer_id, -1.0)
	var ema: float = sample_ms if prev < 0.0 else lerpf(prev, sample_ms, _PEER_RTT_EMA_ALPHA)
	_peer_rtt_ema_ms[peer_id] = ema
	_peer_ping_ms[peer_id] = int(roundf(ema))

# The claimant's CURRENT stamp lead (ms) — rides every claim so the host's
# self-view rewind matches the lead the client actually stamped its inputs with
# (bounded in LagCompRewind.clamped_lead_s).
func get_input_lead_ms() -> float:
	if _clock_sync == null:
		return INPUT_LEAD_SEC * 1000.0
	return _clock_sync.current_input_lead_s() * 1000.0


# Host → claimant: your pickup claim resolved to no-grant. Unreliable by
# design — a lost NACK just falls back to the existing provisional-pin
# timeout, and keeping it off the reliable channel means a rejection burst
# can't head-of-line block carrier events. Bots/host-local claims no-op.
func send_pickup_claim_nack(peer_id: int) -> void:
	if not is_host or not is_real_peer(peer_id):
		return
	notify_pickup_claim_rejected.rpc_id(peer_id)


@rpc("authority", "unreliable")
func notify_pickup_claim_rejected() -> void:
	if is_host:
		return
	NetworkSimManager.send(
		func() -> void: pickup_claim_rejected_received.emit(), [], false)


# ── Per-peer claim/input rate caps ───────────────────────────────────────────
# Cheap host-side flood insurance: every claim costs the host two
# StateBufferManager world-snapshot reconstructions and every input batch a
# decode loop, so a modified client spamming them is a CPU lever. Caps sit
# well above legitimate maxima (claims: client floors allow ~20/s per type →
# 60/s combined headroom; input batches: ≤INPUT_RATE (90/s) by the send-timer
# clamp → 200/s headroom) and drop silently beyond — a legit client can never hit them.
const _CLAIM_RATE_CAP_PER_S: int = 60
const _INPUT_BATCH_RATE_CAP_PER_S: int = 200
var _claim_rate_window_start: Dictionary[int, float] = {}
var _claim_rate_count: Dictionary[int, int] = {}
var _input_rate_window_start: Dictionary[int, float] = {}
var _input_rate_count: Dictionary[int, int] = {}
# The lobby and vote requests are a click each, and the host answers most with a
# reliable RPC to every peer, so one peer's flood is everyone's reliable channel.
const _REQUEST_RATE_CAP_PER_S: int = 10
var _request_rate_window_start: Dictionary[int, float] = {}
var _request_rate_count: Dictionary[int, int] = {}


func _rate_ok(peer_id: int, cap: int, window_start: Dictionary[int, float],
		count: Dictionary[int, int]) -> bool:
	var now: float = local_time()
	var start: float = window_start.get(peer_id, -1.0)
	if start < 0.0 or now - start >= 1.0:
		window_start[peer_id] = now
		count[peer_id] = 1
		return true
	var n: int = count.get(peer_id, 0) + 1
	count[peer_id] = n
	return n <= cap


func _request_ok(peer_id: int) -> bool:
	return _rate_ok(peer_id, _REQUEST_RATE_CAP_PER_S,
			_request_rate_window_start, _request_rate_count)


func send_pickup_claim(host_timestamp: float, interp_delay_ms: float,
		blade_curr: Vector3, blade_prev: Vector3) -> void:
	NetworkSimManager.send(
		func(ts: float, idms: float, ilms: float, bc: Vector3, bp: Vector3) -> void:
			receive_pickup_claim.rpc_id(1, ts, idms, ilms, bc, bp),
		[host_timestamp, interp_delay_ms, get_input_lead_ms(), blade_curr, blade_prev], true)

@rpc("any_peer", "reliable")
func receive_pickup_claim(host_timestamp: float, interp_delay_ms: float, input_lead_ms: float,
		blade_curr: Vector3, blade_prev: Vector3) -> void:
	if not is_host:
		return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not _rate_ok(peer_id, _CLAIM_RATE_CAP_PER_S, _claim_rate_window_start, _claim_rate_count):
		return
	# Stamp plausibility against the host's own ping for this peer — closes
	# the timestamp-shopping window the absolute age cap leaves open (see
	# LagCompRewind). Applied at the trust boundary so all claim resolvers
	# inherit it.
	if not LagCompRewind.is_claim_stamp_plausible(local_time(), host_timestamp, float(get_peer_ping_ms(peer_id))):
		NetworkTelemetry.record_claim_stamp_reject()
		send_pickup_claim_nack(peer_id)
		return
	input_lead_ms = LagCompRewind.plausible_input_lead_ms(input_lead_ms,
			float(get_peer_ping_ms(peer_id)))
	pickup_claim_received.emit(peer_id, host_timestamp, interp_delay_ms, input_lead_ms, blade_curr, blade_prev)

func send_poke_claim(host_timestamp: float, interp_delay_ms: float, expected_carrier_peer_id: int,
		blade_curr: Vector3, blade_prev: Vector3) -> void:
	NetworkSimManager.send(
		func(ts: float, idms: float, ilms: float, cpid: int, bc: Vector3, bp: Vector3) -> void:
			receive_poke_claim.rpc_id(1, ts, idms, ilms, cpid, bc, bp),
		[host_timestamp, interp_delay_ms, get_input_lead_ms(), expected_carrier_peer_id, blade_curr, blade_prev], true)

@rpc("any_peer", "reliable")
func receive_poke_claim(host_timestamp: float, interp_delay_ms: float, input_lead_ms: float,
		expected_carrier_peer_id: int, blade_curr: Vector3, blade_prev: Vector3) -> void:
	if not is_host:
		return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not _rate_ok(peer_id, _CLAIM_RATE_CAP_PER_S, _claim_rate_window_start, _claim_rate_count):
		return
	if not LagCompRewind.is_claim_stamp_plausible(local_time(), host_timestamp, float(get_peer_ping_ms(peer_id))):
		NetworkTelemetry.record_claim_stamp_reject()
		return
	input_lead_ms = LagCompRewind.plausible_input_lead_ms(input_lead_ms,
			float(get_peer_ping_ms(peer_id)))
	poke_claim_received.emit(peer_id, host_timestamp, interp_delay_ms, input_lead_ms, expected_carrier_peer_id, blade_curr, blade_prev)

func send_stick_lift_claim(host_timestamp: float, interp_delay_ms: float, expected_carrier_peer_id: int,
		blade_curr: Vector3) -> void:
	NetworkSimManager.send(
		func(ts: float, idms: float, ilms: float, cpid: int, bc: Vector3) -> void:
			receive_stick_lift_claim.rpc_id(1, ts, idms, ilms, cpid, bc),
		[host_timestamp, interp_delay_ms, get_input_lead_ms(), expected_carrier_peer_id, blade_curr], true)

@rpc("any_peer", "reliable")
func receive_stick_lift_claim(host_timestamp: float, interp_delay_ms: float, input_lead_ms: float,
		expected_carrier_peer_id: int, blade_curr: Vector3) -> void:
	if not is_host:
		return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not _rate_ok(peer_id, _CLAIM_RATE_CAP_PER_S, _claim_rate_window_start, _claim_rate_count):
		return
	if not LagCompRewind.is_claim_stamp_plausible(local_time(), host_timestamp, float(get_peer_ping_ms(peer_id))):
		NetworkTelemetry.record_claim_stamp_reject()
		return
	input_lead_ms = LagCompRewind.plausible_input_lead_ms(input_lead_ms,
			float(get_peer_ping_ms(peer_id)))
	stick_lift_claim_received.emit(peer_id, host_timestamp, interp_delay_ms, input_lead_ms, expected_carrier_peer_id, blade_curr)

func send_stick_tie_claim(host_timestamp: float, interp_delay_ms: float, target_peer_id: int,
		blade_curr: Vector3) -> void:
	NetworkSimManager.send(
		func(ts: float, idms: float, ilms: float, tpid: int, bc: Vector3) -> void:
			receive_stick_tie_claim.rpc_id(1, ts, idms, ilms, tpid, bc),
		[host_timestamp, interp_delay_ms, get_input_lead_ms(), target_peer_id, blade_curr], true)

@rpc("any_peer", "reliable")
func receive_stick_tie_claim(host_timestamp: float, interp_delay_ms: float, input_lead_ms: float,
		target_peer_id: int, blade_curr: Vector3) -> void:
	if not is_host:
		return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not _rate_ok(peer_id, _CLAIM_RATE_CAP_PER_S, _claim_rate_window_start, _claim_rate_count):
		return
	if not LagCompRewind.is_claim_stamp_plausible(local_time(), host_timestamp, float(get_peer_ping_ms(peer_id))):
		NetworkTelemetry.record_claim_stamp_reject()
		return
	input_lead_ms = LagCompRewind.plausible_input_lead_ms(input_lead_ms,
			float(get_peer_ping_ms(peer_id)))
	stick_tie_claim_received.emit(peer_id, host_timestamp, interp_delay_ms, input_lead_ms, target_peer_id, blade_curr)

func send_hit_claim(victim_peer_id: int, host_timestamp: float, interp_delay_ms: float) -> void:
	NetworkSimManager.send(
		func(vpid: int, ts: float, idms: float, ilms: float) -> void:
			receive_hit_claim.rpc_id(1, vpid, ts, idms, ilms),
		[victim_peer_id, host_timestamp, interp_delay_ms, get_input_lead_ms()], true)

@rpc("any_peer", "reliable")
func receive_hit_claim(victim_peer_id: int, host_timestamp: float, interp_delay_ms: float,
		input_lead_ms: float) -> void:
	if not is_host:
		return
	var hitter_peer_id: int = multiplayer.get_remote_sender_id()
	if not _rate_ok(hitter_peer_id, _CLAIM_RATE_CAP_PER_S, _claim_rate_window_start, _claim_rate_count):
		return
	if not LagCompRewind.is_claim_stamp_plausible(local_time(), host_timestamp, float(get_peer_ping_ms(hitter_peer_id))):
		NetworkTelemetry.record_claim_stamp_reject()
		return
	input_lead_ms = LagCompRewind.plausible_input_lead_ms(input_lead_ms,
			float(get_peer_ping_ms(hitter_peer_id)))
	hit_claim_received.emit(hitter_peer_id, victim_peer_id, host_timestamp, interp_delay_ms, input_lead_ms)

func start_replay_mode(initial_ts: float) -> void:
	_replay_mode = true
	_replay_clock = initial_ts
	# Mirror the flag onto every connected client so their recorder + .mreplay
	# writer gate identically, and so a client whose GoalReplayDriver never saw
	# the GOAL_SCORED phase byte starts one (see GameManager.
	# _on_remote_replay_mode_changed). The host stops
	# broadcasting world state for the duration of the cinematic
	# (GameManager._physics_process bails while is_replay_mode), so clients
	# receive no frames during replay — each peer drives its own clip locally.
	if is_host:
		for peer_id: int in connected_peer_ids():
			notify_replay_mode.rpc_id(peer_id, true)


func stop_replay_mode() -> void:
	_replay_mode = false
	_replay_clock = 0.0
	if is_host:
		for peer_id: int in connected_peer_ids():
			notify_replay_mode.rpc_id(peer_id, false)


# Toggle replay mode on THIS peer only, with no RPC mirror. The networked
# start/stop_replay_mode pair drives the live goal cinematic in lockstep across
# peers (host stops broadcasting, clients spin up their own GoalReplayDriver).
# The post-game background replay is different: the game is already over, each
# peer loops its OWN captured goals purely cosmetically, and there's nothing to
# synchronize — so it just needs the local flag (host: stop broadcasting/
# capturing; client: skip applying any stray frame in decode_world_state).
func set_replay_mode_local(active: bool, initial_ts: float = 0.0) -> void:
	_replay_mode = active
	_replay_clock = initial_ts if active else 0.0


@rpc("authority", "reliable")
func notify_replay_mode(active: bool) -> void:
	# Mirror other authority RPCs (receive_world_state, receive_pong, …)
	# that early-return on the host. Authority RPCs are only delivered to
	# remote peers, so the host wouldn't receive this in normal flow, but
	# the guard is defense-in-depth and matches the file's existing pattern.
	if is_host:
		return
	_replay_mode = active
	if not active:
		_replay_clock = 0.0
	# The client's local cinematic ends off this edge (inactive), and starts off
	# it (active) when the GOAL_SCORED phase byte that normally starts it was
	# lost.
	replay_mode_changed.emit(active)


# Ahead of the replay mode that starts the reel, on the same ordered channel.
func notify_intermission_to_all(window_s: float, reel: Array[Highlight]) -> void:
	if not is_host:
		return
	for peer_id: int in connected_peer_ids():
		notify_intermission_to(peer_id, window_s, reel)


func notify_intermission_to(peer_id: int, window_s: float, reel: Array[Highlight]) -> void:
	var types := PackedByteArray()
	var times := PackedFloat64Array()
	for h: Highlight in reel:
		types.append(h.type)
		times.append(h.ts)
	notify_intermission.rpc_id(peer_id, window_s, types, times)


@rpc("authority", "reliable")
func notify_intermission(window_s: float, types: PackedByteArray,
		times: PackedFloat64Array) -> void:
	if is_host:
		return
	intermission_received.emit(window_s, types, times)


# The host's pause, to every peer already in the match. Each takes the same
# pause on its own machine and holds its clock from one notice to the next.
func send_match_pause_to_all(state: int, countdown_s: float) -> void:
	if not is_host or is_offline_mode:
		return
	_pause_seq += 1
	for peer_id: int in connected_peer_ids():
		notify_match_pause.rpc_id(peer_id, state, countdown_s, local_time(), _pause_seq)


# To a peer that joined a pause already under way: the notice it missed.
func send_match_pause_to(peer_id: int, state: int, countdown_s: float) -> void:
	if not is_host or is_offline_mode:
		return
	notify_match_pause.rpc_id(peer_id, state, countdown_s, local_time(), maxi(_pause_seq, 1))


# `_host_time` is the host's clock at the stop, the same on every notice of one
# pause. Nothing reads it yet.
@rpc("authority", "reliable")
func notify_match_pause(state: int, countdown_s: float, _host_time: float, pause_seq: int) -> void:
	if is_host:
		return
	NetworkSimManager.send(_apply_match_pause, [state, countdown_s, pause_seq], true)


func _apply_match_pause(state: int, countdown_s: float, pause_seq: int) -> void:
	if pause_seq <= _pause_seq:
		return
	_pause_seq = pause_seq
	match_pause_received.emit(state, countdown_s)


# A client's clock after a resume is off by the difference between the pause
# notice's trip and the resume notice's.
func resync_clock_quickly() -> void:
	if _clock_sync != null:
		_clock_sync.resync_quickly()


func set_replay_clock(t: float) -> void:
	_replay_clock = t


func is_replay_mode() -> bool:
	return _replay_mode


# Client → host: register one vote-to-skip for the current goal replay.
# Offline / host calls register the vote locally; no RPC needed there.
func send_skip_replay_request() -> void:
	if is_host:
		return
	receive_skip_replay_request.rpc_id(1)


@rpc("any_peer", "reliable")
func receive_skip_replay_request() -> void:
	if not is_host or SimClock.is_held():
		return
	if not _request_ok(multiplayer.get_remote_sender_id()):
		return
	skip_replay_request_received.emit(multiplayer.get_remote_sender_id())


# Host → all clients: latest unanimous-skip tally. Sent on every accepted vote
# so the HUD prompt can show "(2/3)" → "(3/3)" live; clients also use the
# final (current == total) update as their cue to stop the local driver.
func notify_skip_replay_vote_to_all(current: int, total: int) -> void:
	if not is_host:
		return
	for peer_id in connected_peer_ids():
		notify_skip_replay_vote.rpc_id(peer_id, current, total)


@rpc("authority", "reliable")
func notify_skip_replay_vote(current: int, total: int) -> void:
	skip_replay_vote_updated.emit(current, total)


# Mirror a recorded replay event to every connected peer so client / spectator
# recorders carry the same event timeline as the host (shot release, puck
# pickups, body checks, audio cues). Called once per event from
# GameManager._record_replay_audio_event right after the host's local
# record_event(). Reliable because event timestamps drive replay-trim logic
# and we'd rather a dropped event delay slightly than be lost.
func notify_replay_event_to_all(host_ts: float, event: Dictionary) -> void:
	if not is_host:
		return
	for peer_id in connected_peer_ids():
		notify_replay_event.rpc_id(peer_id, host_ts, event)


@rpc("authority", "reliable")
func notify_replay_event(host_ts: float, event: Dictionary) -> void:
	if is_host:
		return  # authority RPCs are delivered only to remote peers; defense-in-depth
	replay_event_received.emit(host_ts, event)


func estimated_host_time() -> float:
	if _replay_mode:
		return _replay_clock
	if is_host:
		return local_time()
	if _clock_sync == null or not _clock_sync.is_ready:
		return 0.0
	return _clock_sync.estimated_host_time()

# Stamped from sim_time(), NOT estimated_host_time(): one input is produced per
# physics step, and only the tick clock guarantees consecutive stamps are a tick
# apart rather than colliding inside one rendered frame (see the sim clock above).
func estimated_input_stamp_time() -> float:
	if is_host:
		return sim_time()
	if _clock_sync == null or not _clock_sync.is_ready:
		return 0.0
	return sim_time() + _clock_sync.current_input_lead_s()

# One physics step. Called from _physics_process, which as an autoload runs
# before scene nodes — so a LocalController gathering input this step stamps
# against a clock that has already advanced.
func _advance_sim_tick() -> void:
	if not is_clock_ready():
		return
	if _clock_sync != null:
		_clock_sync.advance_input_lead()
	var wall: float = estimated_host_time()
	if not _sim_started:
		_sim_started = true
		_sim_ticks = 0
		_sim_offset = wall
		return
	_sim_ticks += 1
	var frame: int = Engine.get_process_frames()
	var first_step_of_frame: bool = frame != _sim_last_step_frame
	_sim_last_step_frame = frame
	var resync: bool = sim_resync_now(
			_sim_offset, _sim_ticks, wall, first_step_of_frame, _sim_resync_pending)
	_sim_resync_pending = sim_resync_carried(
			_sim_offset, _sim_ticks, wall, first_step_of_frame, _sim_resync_pending)
	_sim_offset = next_sim_offset(_sim_offset, _sim_ticks, wall, resync)


# Pure half of the slew, so the invariant that matters is unit-testable: whatever
# the wall clock does — including not advancing at all across a burst of steps —
# sim_time() must rise by at least TICK_DURATION - _SIM_SLEW_S per tick, so two
# inputs can never land on the same stamp. A large error is warmup or a step
# change in the NTP offset rather than drift; crawling at the slew rate would
# leave the input timeline wrong for tens of seconds, so it snaps instead. A
# snap back would regress the stamps, and the host drops an input at or behind
# the newest it has: that way the clock runs at _SIM_MIN_ADVANCE until the wall
# catches up.
#
# The snap is the caller's to time (`resync`), and it must not land mid-frame:
# a hitch is followed by a burst of catch-up steps that all read one wall
# instant, so a snap on the burst's first step leaves every later step of it a
# tick further ahead of the wall, under the bound, for the slew to pay back over
# seconds. `_advance_sim_tick` holds it to the first step of the next frame.
static func next_sim_offset(offset: float, ticks: int, wall: float,
		resync: bool = false) -> float:
	var err: float = (wall - float(ticks) * Constants.TICK_DURATION) - offset
	if resync:
		return offset + maxf(err, (_SIM_MIN_ADVANCE - 1.0) * Constants.TICK_DURATION)
	return offset + clampf(err, -_SIM_SLEW_S, _SIM_SLEW_S)


# Whether this step takes the snap: only a frame's first step, and only one a
# step of an earlier frame asked for. What is left of the error by then need
# only pass a tick: the burst that followed a hitch ate most of it, and the rest
# is a step the slew would take seconds over.
static func sim_resync_now(offset: float, ticks: int, wall: float,
		first_step_of_frame: bool, pending: bool) -> bool:
	return first_step_of_frame and pending \
			and _sim_error(offset, ticks, wall) > Constants.TICK_DURATION


# Whether a snap is owed to the next frame's first step after this one. A step
# back is paid off a part at a time (next_sim_offset), so it stays owed until it
# is within a tick.
static func sim_resync_carried(offset: float, ticks: int, wall: float,
		first_step_of_frame: bool, pending: bool) -> bool:
	var ahead_of_wall: bool = float(ticks) * Constants.TICK_DURATION + offset > wall
	if ahead_of_wall and pending:
		return _sim_error(offset, ticks, wall) > Constants.TICK_DURATION
	if _sim_error(offset, ticks, wall) > _SIM_RESYNC_S:
		return not sim_resync_now(offset, ticks, wall, first_step_of_frame, pending)
	return pending and not first_step_of_frame


static func _sim_error(offset: float, ticks: int, wall: float) -> float:
	return absf((wall - float(ticks) * Constants.TICK_DURATION) - offset)


# The instant this peer's CURRENT physics step occupies on the host's timeline.
# Advances exactly one tick per step. Use for anything produced or consumed once
# per tick (input stamps, the host's consumption gate, pop-overdue); use
# estimated_host_time() for render instants.
func sim_time() -> float:
	if not _sim_started:
		return estimated_host_time()
	return float(_sim_ticks) * Constants.TICK_DURATION + _sim_offset


func is_clock_ready() -> bool:
	return is_host or (_clock_sync != null and _clock_sync.is_ready)

func get_rtt_ms() -> float:
	if _clock_sync == null:
		return 0.0
	return _clock_sync.rtt_ms

func get_latest_rtt_ms() -> float:
	if _clock_sync == null:
		return 0.0
	return _clock_sync.latest_rtt_ms

func get_peer_ping_ms(peer_id: int) -> int:
	return _peer_ping_ms.get(peer_id, 0)

# Host: the stamp lead a remote is running, reconstructed from the ping the host
# measures to it — for the anchors that need it where no claim carries it.
func peer_input_lead_s(peer_id: int) -> float:
	return _ClockSyncScript.input_lead_for_rtt(float(get_peer_ping_ms(peer_id)))

func get_clock_offset_ms() -> float:
	if _clock_sync == null:
		return 0.0
	return _clock_sync._offset * 1000.0

# Magnitude of the last post-ready clock-offset correction (ms) — the clock
# stability signal the session telemetry folds. ~0 when settled.
func get_clock_correction_ms() -> float:
	if _clock_sync == null:
		return 0.0
	return _clock_sync.last_correction_ms

func _broadcast_all_pings() -> void:
	var pings: Dictionary[int, int] = {}
	for pid: int in _peer_ping_ms:
		pings[pid] = _peer_ping_ms[pid]
	for peer_id: int in connected_peer_ids():
		receive_all_pings.rpc_id(peer_id, pings)

@rpc("authority", "unreliable")
func receive_all_pings(pings: Dictionary) -> void:
	for pid: int in pings:
		_peer_ping_ms[pid] = pings[pid]

func on_queue_depth_received(depth: int) -> void:
	if is_host:
		return
	NetworkTelemetry.record_queue_depth(depth)

@rpc("authority", "reliable")
func assign_player_slot(team_slot: int, team_id: int, jersey_color: Color, helmet_color: Color, pants_color: Color) -> void:
	if team_id != GameRules.SPECTATOR_TEAM_ID:
		is_waiting_for_seat = false
	var scene := get_tree().current_scene
	if not is_host and (scene_swap_pending or scene == null or scene.scene_file_path != Constants.SCENE_HOCKEY):
		pending_join_slot = { "team_slot": team_slot, "team_id": team_id,
			"jersey_color": jersey_color, "helmet_color": helmet_color, "pants_color": pants_color }
		return
	slot_assigned.emit(team_slot, team_id, jersey_color, helmet_color, pants_color)

@rpc("authority", "reliable")
func spawn_remote_skater(peer_id: int, team_slot: int, team_id: int, jersey_color: Color, helmet_color: Color, pants_color: Color, is_left_handed: bool, player_name: String, jersey_number: int = 10,
		attr_height: int = PlayerAttributes.HEIGHT_MEDIUM, attr_weight: int = 0,
		attr_profile: int = PlayerAttributes.GEAR_BALANCED,
		attr_curve: int = PlayerAttributes.GEAR_BALANCED,
		attr_flex: int = PlayerAttributes.GEAR_BALANCED,
		attr_length: int = PlayerAttributes.GEAR_BALANCED,
		tape_code: int = StickTapeConfig.DEFAULT_CODE,
		skin_tone: int = SkinToneRegistry.DEFAULT_INDEX,
		gear_style_code: int = GearStyleConfig.DEFAULT_CODE, from_spectator: bool = false,
		title_id: String = "", pose_code: int = FigurePoses.DEFAULT_CODE) -> void:
	var attrs := PlayerAttributes.new(attr_height, attr_weight,
			attr_profile, attr_curve, attr_flex, attr_length)
	_peer_attributes[peer_id] = attrs
	_peer_tape_codes[peer_id] = StickTapeConfig.from_code(tape_code).to_code()
	_peer_skin_tones[peer_id] = SkinToneRegistry.clamp_index(skin_tone)
	_peer_gear_styles[peer_id] = GearStyleConfig.from_code(gear_style_code).to_code()
	_peer_titles[peer_id] = Titles.coerce(title_id)
	_peer_poses[peer_id] = FigurePoses.coerce(pose_code)
	remote_skater_spawn_requested.emit(peer_id, team_slot, team_id, jersey_color, helmet_color, pants_color, is_left_handed, player_name, jersey_number, attrs, from_spectator)

@rpc("authority", "reliable")
func sync_existing_players(player_data: Array) -> void:
	var scene := get_tree().current_scene
	if not is_host and (scene_swap_pending or scene == null or scene.scene_file_path != Constants.SCENE_HOCKEY):
		pending_join_players = player_data
		return
	existing_players_synced.emit(player_data)

func send_puck_picked_up(peer_id: int, settle_until_ms: int = 0, feed_packed: int = 0) -> void:
	# AI bots have no ENet connection — rpc_id would fail. Bots are driven
	# directly by the host's AIController, so no client-side notification
	# is needed.
	if not is_real_peer(peer_id):
		return
	var seq: int = _event_log.record(
			SnapshotEventLog.EventType.PICKED_UP, peer_id, settle_until_ms, local_time(), feed_packed)
	notify_puck_picked_up.rpc_id(peer_id, seq, settle_until_ms, feed_packed)

@rpc("authority", "reliable")
func notify_puck_picked_up(event_seq: int, settle_until_ms: int, feed_packed: int) -> void:
	NetworkSimManager.send(
		func(seq: int, ms: int, feed: int) -> void:
			if _event_log.try_apply_reliable(seq):
				local_puck_pickup_confirmed.emit(ms, feed),
		[event_seq, settle_until_ms, feed_packed], true)

func send_ghost_state_to_all(peer_id: int, is_ghost: bool) -> void:
	for remote_id: int in connected_peer_ids():
		notify_ghost_state.rpc_id(remote_id, peer_id, is_ghost)

@rpc("authority", "reliable")
func notify_ghost_state(peer_id: int, is_ghost: bool) -> void:
	NetworkSimManager.send(
		func(pid: int, g: bool) -> void: ghost_state_received.emit(pid, g),
		[peer_id, is_ghost], true)

# NHL delayed offside never ghosts, so is_ghost can't carry it: this is the
# host's GameStateMachine.must_tag_up flag for one peer, on every change.
func send_offside_state_to_all(peer_id: int, must_tag_up: bool) -> void:
	for remote_id: int in connected_peer_ids():
		notify_offside_state.rpc_id(remote_id, peer_id, must_tag_up)

@rpc("authority", "reliable")
func notify_offside_state(peer_id: int, must_tag_up: bool) -> void:
	NetworkSimManager.send(
		func(pid: int, t: bool) -> void: offside_state_received.emit(pid, t),
		[peer_id, must_tag_up], true)

func send_carrier_changed_to_all(new_carrier_peer_id: int) -> void:
	var seq: int = _event_log.record(
			SnapshotEventLog.EventType.CARRIER_CHANGED, SnapshotEventLog.TARGET_ALL,
			new_carrier_peer_id, local_time())
	for peer_id: int in connected_peer_ids():
		notify_carrier_changed.rpc_id(peer_id, seq, new_carrier_peer_id)
	remote_carrier_changed.emit(new_carrier_peer_id)

@rpc("authority", "reliable")
func notify_carrier_changed(event_seq: int, new_carrier_peer_id: int) -> void:
	NetworkSimManager.send(
		func(seq: int, id: int) -> void:
			if _event_log.try_apply_reliable(seq):
				remote_carrier_changed.emit(id),
		[event_seq, new_carrier_peer_id], true)

# `forced_lift_s` is how long a stick lift holds the victim's blade up (0 for
# any other strip); it rides as whole milliseconds.
func send_puck_stolen(victim_peer_id: int, forced_lift_s: float = 0.0) -> void:
	if not is_real_peer(victim_peer_id):
		return  # AI bot or sentinel — see send_puck_picked_up rationale.
	var forced_lift_ms: int = roundi(forced_lift_s * 1000.0)
	var seq: int = _event_log.record(
			SnapshotEventLog.EventType.STOLEN, victim_peer_id, forced_lift_ms, local_time())
	notify_puck_stolen.rpc_id(victim_peer_id, seq, forced_lift_ms)

@rpc("authority", "reliable")
func notify_puck_stolen(event_seq: int, forced_lift_ms: int) -> void:
	NetworkSimManager.send(
		func(seq: int, ms: int) -> void:
			if _event_log.try_apply_reliable(seq):
				local_puck_stolen.emit(ms / 1000.0),
		[event_seq, forced_lift_ms], true)

# `goal_ts`: when the puck crossed the line, on the host's clock.
func notify_goal_to_all(scoring_team_id: int, score0: int, score1: int, scorer_name: String, assist1_name: String, assist2_name: String, goal_ts: float) -> void:
	for peer_id in connected_peer_ids():
		notify_goal.rpc_id(peer_id, scoring_team_id, score0, score1, scorer_name, assist1_name, assist2_name, goal_ts)

func send_feat(peer_id: int, puck_id: String) -> void:
	if is_offline_mode or not is_real_peer(peer_id):
		return
	notify_feat.rpc_id(peer_id, puck_id)

@rpc("authority", "reliable")
func notify_feat(puck_id: String) -> void:
	NetworkSimManager.send(
		func(id: String) -> void:
			feat_received.emit(id),
		[puck_id], true)

func notify_puck_dropped_to_carrier(carrier_peer_id: int) -> void:
	if not is_real_peer(carrier_peer_id):
		return  # AI bot or sentinel — see send_puck_picked_up rationale.
	var seq: int = _event_log.record(
			SnapshotEventLog.EventType.DROPPED, carrier_peer_id, 0, local_time())
	notify_puck_dropped.rpc_id(carrier_peer_id, seq)

@rpc("authority", "reliable")
func notify_puck_dropped(event_seq: int) -> void:
	NetworkSimManager.send(
		func(seq: int) -> void:
			if _event_log.try_apply_reliable(seq):
				carrier_puck_dropped.emit(),
		[event_seq], true)

# Snapshot-path twin of the four reliable handlers above: SnapshotEventLog
# dispatches each fresh, targeted event from a packet's trailing block here.
# Emits the exact same signals, so the application layer can't tell (and
# doesn't care) which channel won the race.
func _dispatch_snapshot_event(type: int, arg: int, arg2: int) -> void:
	match type:
		SnapshotEventLog.EventType.CARRIER_CHANGED:
			remote_carrier_changed.emit(arg)
		SnapshotEventLog.EventType.PICKED_UP:
			local_puck_pickup_confirmed.emit(arg, arg2)
		SnapshotEventLog.EventType.STOLEN:
			local_puck_stolen.emit(arg / 1000.0)
		SnapshotEventLog.EventType.DROPPED:
			carrier_puck_dropped.emit()

# Host: takes a bot off the ice on every machine, this one included.
func send_bot_left(bot_peer_id: int) -> void:
	for peer_id: int in connected_peer_ids():
		notify_player_disconnected.rpc_id(peer_id, bot_peer_id)
	peer_disconnected.emit(bot_peer_id)


@rpc("authority", "reliable")
func notify_player_disconnected(peer_id: int) -> void:
	peer_disconnected.emit(peer_id)

@rpc("authority", "reliable")
func notify_goal(scoring_team_id: int, score0: int, score1: int, scorer_name: String, assist1_name: String, assist2_name: String, goal_ts: float) -> void:
	NetworkSimManager.send(
		func(tid: int, s0: int, s1: int, sn: String, a1: String, a2: String, ts: float) -> void:
			goal_received.emit(tid, s0, s1, sn, a1, a2, ts),
		[scoring_team_id, score0, score1, scorer_name, assist1_name, assist2_name, goal_ts], true)

func notify_puck_out_of_play_to_all() -> void:
	for peer_id: int in connected_peer_ids():
		notify_puck_out_of_play.rpc_id(peer_id)

@rpc("authority", "reliable")
func notify_puck_out_of_play() -> void:
	NetworkSimManager.send(func() -> void: puck_out_of_play_received.emit(), [], true)

func notify_icing_called_to_all() -> void:
	for peer_id: int in connected_peer_ids():
		notify_icing_called.rpc_id(peer_id)

@rpc("authority", "reliable")
func notify_icing_called() -> void:
	NetworkSimManager.send(func() -> void: icing_called_received.emit(), [], true)

func notify_puck_frozen_called_to_all() -> void:
	for peer_id in connected_peer_ids():
		notify_puck_frozen_called.rpc_id(peer_id)

@rpc("authority", "reliable")
func notify_puck_frozen_called() -> void:
	NetworkSimManager.send(func() -> void: puck_frozen_called_received.emit(), [], true)

# NHL hybrid icing: a race opened (icing_team_id) or ended (-1, and whether it
# was waved off), so every peer can show the race the host is judging.
func send_icing_race_to_all(icing_team_id: int, waved_off: bool) -> void:
	for peer_id: int in connected_peer_ids():
		notify_icing_race.rpc_id(peer_id, icing_team_id, waved_off)

@rpc("authority", "reliable")
func notify_icing_race(icing_team_id: int, waved_off: bool) -> void:
	NetworkSimManager.send(
		func(t: int, w: bool) -> void: icing_race_received.emit(t, w),
		[icing_team_id, waved_off], true)

func notify_goalie_freeze_called_to_all() -> void:
	for peer_id: int in connected_peer_ids():
		notify_goalie_freeze_called.rpc_id(peer_id)

@rpc("authority", "reliable")
func notify_goalie_freeze_called() -> void:
	NetworkSimManager.send(func() -> void: goalie_freeze_called_received.emit(), [], true)

func notify_fight_challenge_to_all(challenger_peer_id: int, target_peer_id: int) -> void:
	for peer_id: int in connected_peer_ids():
		notify_fight_challenge.rpc_id(peer_id, challenger_peer_id, target_peer_id)

@rpc("authority", "reliable")
func notify_fight_challenge(challenger_peer_id: int, target_peer_id: int) -> void:
	NetworkSimManager.send(
		func(c: int, t: int) -> void: fight_challenge_received.emit(c, t),
		[challenger_peer_id, target_peer_id], true)

func notify_fight_challenge_lapsed_to_all(challenger_peer_id: int) -> void:
	for peer_id: int in connected_peer_ids():
		notify_fight_challenge_lapsed.rpc_id(peer_id, challenger_peer_id)

@rpc("authority", "reliable")
func notify_fight_challenge_lapsed(challenger_peer_id: int) -> void:
	NetworkSimManager.send(
		func(c: int) -> void: fight_challenge_lapsed_received.emit(c),
		[challenger_peer_id], true)

# The referee's delayed call going up against `peer_id` (PenaltyRules.Foul).
func notify_penalty_called_to_all(peer_id: int, foul: int) -> void:
	for to_peer: int in connected_peer_ids():
		notify_penalty_called.rpc_id(to_peer, peer_id, foul)

@rpc("authority", "reliable")
func notify_penalty_called(peer_id: int, foul: int) -> void:
	NetworkSimManager.send(
		func(p: int, f: int) -> void: penalty_called_received.emit(p, f),
		[peer_id, foul], true)

# The whistle for a penalty: the delayed call coming due, or (`shot_missed`) a
# penalty shot ending without a goal.
func notify_penalty_whistled_to_all(shot_missed: bool) -> void:
	for to_peer: int in connected_peer_ids():
		notify_penalty_whistled.rpc_id(to_peer, shot_missed)

@rpc("authority", "reliable")
func notify_penalty_whistled(shot_missed: bool) -> void:
	NetworkSimManager.send(
		func(m: bool) -> void: penalty_whistled_received.emit(m), [shot_missed], true)

# The whole PenaltyLedger (to_wire), sent whenever it changes and to a joiner.
func send_penalty_ledger_to_all(wire: Array) -> void:
	for to_peer: int in connected_peer_ids():
		notify_penalty_ledger.rpc_id(to_peer, wire)

func send_penalty_ledger(to_peer: int, wire: Array) -> void:
	notify_penalty_ledger.rpc_id(to_peer, wire)

@rpc("authority", "reliable")
func notify_penalty_ledger(wire: Array) -> void:
	NetworkSimManager.send(
		func(w: Array) -> void: penalty_ledger_received.emit(w), [wire], true)

func notify_fight_called_to_all(a_peer_id: int, b_peer_id: int) -> void:
	for peer_id: int in connected_peer_ids():
		notify_fight_called.rpc_id(peer_id, a_peer_id, b_peer_id)

@rpc("authority", "reliable")
func notify_fight_called(a_peer_id: int, b_peer_id: int) -> void:
	NetworkSimManager.send(
		func(a: int, b: int) -> void: fight_called_received.emit(a, b),
		[a_peer_id, b_peer_id], true)

func notify_punch_landed_to_all(victim_peer_id: int, intensity: float, dir_x: float,
		dir_z: float) -> void:
	for peer_id: int in connected_peer_ids():
		notify_punch_landed.rpc_id(peer_id, victim_peer_id, intensity, dir_x, dir_z)

@rpc("authority", "reliable")
func notify_punch_landed(victim_peer_id: int, intensity: float, dir_x: float, dir_z: float) -> void:
	NetworkSimManager.send(
		func(v: int, t: float, x: float, z: float) -> void: punch_landed_received.emit(v, t, x, z),
		[victim_peer_id, intensity, dir_x, dir_z], true)

func notify_offside_called_to_all() -> void:
	for peer_id: int in connected_peer_ids():
		notify_offside_called.rpc_id(peer_id)

@rpc("authority", "reliable")
func notify_offside_called() -> void:
	NetworkSimManager.send(func() -> void: offside_called_received.emit(), [], true)

func send_faceoff_positions(positions: Array, preroll: float) -> void:
	for peer_id in connected_peer_ids():
		notify_faceoff_positions.rpc_id(peer_id, positions, preroll)

@rpc("authority", "reliable")
func notify_faceoff_positions(positions: Array, preroll: float) -> void:
	NetworkSimManager.send(func(p: Array, r: float) -> void: faceoff_positions_received.emit(p, r),
			[positions, preroll], true)

func notify_reset_to_all(new_game_id: String = "") -> void:
	for peer_id in connected_peer_ids():
		notify_game_reset.rpc_id(peer_id, new_game_id)

@rpc("authority", "reliable")
func notify_game_reset(new_game_id: String = "") -> void:
	game_reset_received.emit(new_game_id)

func send_stats_to_all(data: Array) -> void:
	for peer_id in connected_peer_ids():
		receive_stats.rpc_id(peer_id, data)

@rpc("authority", "call_remote", "reliable")
func receive_stats(data: Array) -> void:
	stats_received.emit(data)

# The game's FINAL stats, sent once at the horn. Identical payload to
# receive_stats — what it adds is the promise that nothing will change again, so
# a client can run its end-of-game stat sweep (achievements, Steam career stats,
# the Supabase career row) off it.
#
# Clients otherwise learn a game ended from the world-state phase byte, which is
# unreliable_ordered and shares no ordering with this reliable channel: a stats
# packet still in flight at the horn (a buzzer-beater goal, the last hit) would
# lose its retransmit race and be missing from everything the client uploads.
# Sending the stats WITH the end-of-game signal, rather than a marker after them,
# is what makes that independent of delivery order.
func send_final_stats_to_all(data: Array) -> void:
	for peer_id in connected_peer_ids():
		receive_final_stats.rpc_id(peer_id, data)

@rpc("authority", "call_remote", "reliable")
func receive_final_stats(data: Array) -> void:
	final_stats_received.emit(data)

# The game's shot log (analytics B1), shipped once at game-over. Only the host
# accumulates it (AdvancedStatsTracker), so clients need it pushed to render
# their own post-game shot map / xG-flow. One reliable send, not a per-tick
# broadcast — it's a few dozen records once per match.
func send_shot_events_to_all(data: Array) -> void:
	for peer_id in connected_peer_ids():
		receive_shot_events.rpc_id(peer_id, data)

@rpc("authority", "call_remote", "reliable")
func receive_shot_events(data: Array) -> void:
	shot_events_received.emit(data)

@rpc("any_peer", "reliable")
func request_slot_swap(new_team_id: int, new_slot: int) -> void:
	if not is_host or SimClock.is_held():
		return
	if not _request_ok(multiplayer.get_remote_sender_id()):
		return
	slot_swap_requested.emit(multiplayer.get_remote_sender_id(), new_team_id, new_slot)

@rpc("authority", "reliable")
func confirm_slot_swap(peer_id: int, old_team_id: int, old_slot: int,
		new_team_id: int, new_slot: int,
		jersey: Color, helmet: Color, pants: Color) -> void:
	slot_swap_confirmed.emit(peer_id, old_team_id, old_slot, new_team_id, new_slot, jersey, helmet, pants)

# ── Sending ───────────────────────────────────────────────────────────────────
func send_slot_assignment(peer_id: int, team_slot: int, team_id: int, jersey_color: Color, helmet_color: Color, pants_color: Color) -> void:
	assign_player_slot.rpc_id(peer_id, team_slot, team_id, jersey_color, helmet_color, pants_color)

func send_spawn_remote_skater(peer_id: int, team_slot: int, team_id: int, jersey_color: Color, helmet_color: Color, pants_color: Color, is_left_handed: bool, player_name: String, jersey_number: int = 10, attributes: PlayerAttributes = null, from_spectator: bool = false) -> void:
	# Offline mode: no peers to broadcast to, and rpc() with no
	# multiplayer peer pushes an error. Bot spawn still happens locally
	# via _registry.spawn_bot in the caller; this RPC is purely the
	# fan-out so connected clients see the bot.
	if is_offline_mode:
		return
	var attrs: PlayerAttributes = attributes if attributes != null else PlayerAttributes.neutral()
	spawn_remote_skater.rpc(peer_id, team_slot, team_id, jersey_color, helmet_color, pants_color, is_left_handed, player_name, jersey_number,
			attrs.height, attrs.weight, attrs.profile, attrs.curve, attrs.flex, attrs.length,
			get_peer_tape_code(peer_id), get_peer_skin_tone(peer_id),
			get_peer_gear_style(peer_id), from_spectator, get_peer_title(peer_id),
			get_peer_poses(peer_id))

func send_sync_existing_players(peer_id: int, player_data: Array) -> void:
	sync_existing_players.rpc_id(peer_id, player_data)

func send_request_slot_swap(new_team_id: int, new_slot: int) -> void:
	if SimClock.is_held():
		return
	if is_host:
		slot_swap_requested.emit(local_peer_id(), new_team_id, new_slot)
	else:
		request_slot_swap.rpc_id(1, new_team_id, new_slot)

func send_confirm_slot_swap(peer_id: int, old_team_id: int, old_slot: int,
		new_team_id: int, new_slot: int,
		jersey: Color, helmet: Color, pants: Color) -> void:
	for remote_id: int in connected_peer_ids():
		confirm_slot_swap.rpc_id(remote_id, peer_id, old_team_id, old_slot,
				new_team_id, new_slot, jersey, helmet, pants)
	slot_swap_confirmed.emit(peer_id, old_team_id, old_slot, new_team_id, new_slot, jersey, helmet, pants)

@rpc("any_peer", "reliable")
func request_player_ready(is_ready: bool) -> void:
	if not is_host:
		return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not _request_ok(peer_id):
		return
	for remote_id: int in connected_peer_ids():
		notify_player_ready.rpc_id(remote_id, peer_id, is_ready)
	player_ready_changed.emit(peer_id, is_ready)

@rpc("authority", "reliable")
func notify_player_ready(peer_id: int, is_ready: bool) -> void:
	player_ready_changed.emit(peer_id, is_ready)

# ── Stat sharing ──────────────────────────────────────────────────────────────
# The host uploads the match's shot log, every player's shots in it, so each
# player's own choice about sharing has to reach the host: its own setting says
# nothing for them. Kept past a disconnect, since the log outlives the player.
var _peers_not_sharing_stats: Dictionary[int, bool] = {}


func peer_shares_stats(peer_id: int) -> bool:
	return not _peers_not_sharing_stats.has(peer_id)


func _note_stat_sharing(peer_id: int, shares: bool) -> void:
	if shares:
		_peers_not_sharing_stats.erase(peer_id)
	else:
		_peers_not_sharing_stats[peer_id] = true


# A client's setting changed mid-session. The host's own never travels: it
# gates the whole upload (GameManager._report_match_end).
func send_stat_sharing(shares: bool) -> void:
	if is_host or is_offline_mode or multiplayer.multiplayer_peer == null \
			or multiplayer.multiplayer_peer.get_connection_status() \
			!= MultiplayerPeer.CONNECTION_CONNECTED:
		return
	request_stat_sharing.rpc_id(1, shares)


@rpc("any_peer", "reliable")
func request_stat_sharing(shares: bool) -> void:
	if not is_host:
		return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if _request_ok(peer_id):
		_note_stat_sharing(peer_id, shares)


func send_player_ready(is_ready: bool) -> void:
	if is_host:
		player_ready_changed.emit(local_peer_id(), is_ready)
	else:
		request_player_ready.rpc_id(1, is_ready)

# `vote` is a RematchVoteRules.Choice — NONE withdraws, REMATCH/LOBBY are the
# two flavors of the shared end-of-game "play again" vote (HUD resolves the
# pool via RematchVoteRules; the host acts on the outcome).
@rpc("any_peer", "reliable")
func request_rematch_vote(vote: int) -> void:
	if not is_host or not _request_ok(multiplayer.get_remote_sender_id()):
		return
	rematch_vote_requested.emit(multiplayer.get_remote_sender_id(), vote)

# Host: puts a vote in every peer's pool. A remote's vote reaches here only
# through GameManager's gate on rematch_vote_requested.
func relay_rematch_vote(peer_id: int, vote: int) -> void:
	for remote_id: int in connected_peer_ids():
		notify_rematch_vote.rpc_id(remote_id, peer_id, vote)
	rematch_vote_changed.emit(peer_id, vote)

@rpc("authority", "reliable")
func notify_rematch_vote(peer_id: int, vote: int) -> void:
	rematch_vote_changed.emit(peer_id, vote)

func send_rematch_vote(vote: int) -> void:
	if is_host:
		relay_rematch_vote(local_peer_id(), vote)
	else:
		request_rematch_vote.rpc_id(1, vote)

# Voter-pool size for the end-of-game vote, host-broadcast (the skip-replay
# pattern: host counts, peers display). Clients can't compute it themselves —
# from-lobby spectators are only ever tracked host-side, so a client-local
# "peers minus spectators" undercounts the subtraction.
@rpc("authority", "reliable")
func notify_rematch_voters(total: int) -> void:
	rematch_voters_changed.emit(total)

func send_rematch_voters_to_all(total: int) -> void:
	for peer_id: int in connected_peer_ids():
		notify_rematch_voters.rpc_id(peer_id, total)
	rematch_voters_changed.emit(total)

signal join_in_progress(config: Dictionary)

@rpc("authority", "reliable")
func notify_join_in_progress(p_num_periods: int, p_period_duration: float,
		p_ot_enabled: bool, p_ot_duration: float,
		p_home_color_slot: int = TeamColorRegistry.DEFAULT_HOME_SLOT,
		p_away_color_slot: int = TeamColorRegistry.DEFAULT_AWAY_SLOT,
		p_rule_set: int = GameRules.DEFAULT_RULE_SET,
		p_game_id: String = "",
		p_team_size: int = GameRules.DEFAULT_TEAM_SIZE,
		p_fighting: bool = GameRules.FIGHTING_ENABLED,
		p_goalies: Array = [], p_free_play: bool = false, p_standard: bool = false,
		p_waiting: bool = false, p_goes_on: bool = false) -> void:
	goes_on = p_goes_on
	is_waiting_for_seat = p_waiting
	is_free_play_mode = p_free_play
	is_standard_game = p_standard
	pending_home_color_slot = p_home_color_slot
	pending_away_color_slot = p_away_color_slot
	pending_rule_set = p_rule_set
	pending_team_size = p_team_size
	pending_fighting = p_fighting
	pending_goalies = p_goalies
	# The Hockey scene is about to be (re)loaded for this join — stash any
	# slot/roster RPCs that land before the new scene's _ready.
	scene_swap_pending = true
	join_in_progress.emit({
		"num_periods": p_num_periods,
		"period_duration": p_period_duration,
		"ot_enabled": p_ot_enabled,
		"ot_duration": p_ot_duration,
		"home_color_slot": p_home_color_slot,
		"away_color_slot": p_away_color_slot,
		"rule_set": p_rule_set,
		"game_id": p_game_id,
		"team_size": p_team_size,
		"fighting": p_fighting,
	})

# `waiting`: he watches until a seat comes free at a whistle.
func send_join_in_progress(peer_id: int, config: Dictionary, waiting: bool = false) -> void:
	var hslot: int = int(config.get("home_color_slot", pending_home_color_slot))
	var aslot: int = int(config.get("away_color_slot", pending_away_color_slot))
	var rs: int = config.get("rule_set", pending_rule_set)
	var gid: String = config.get("game_id", "")
	var ts: int = config.get("team_size", pending_team_size)
	var fight: bool = config.get("fighting", pending_fighting)
	_grant_load_grace(peer_id)
	notify_join_in_progress.rpc_id(peer_id,
		config.num_periods, config.period_duration,
		config.ot_enabled, config.ot_duration, hslot, aslot, rs, gid, ts, fight,
		_goalies_of(hslot, aslot), is_free_play_mode, is_standard_game, waiting, goes_on)

@rpc("authority", "reliable")
func notify_game_start(p_num_periods: int, p_period_duration: float,
		p_ot_enabled: bool, p_ot_duration: float,
		p_home_color_slot: int = TeamColorRegistry.DEFAULT_HOME_SLOT,
		p_away_color_slot: int = TeamColorRegistry.DEFAULT_AWAY_SLOT,
		p_rule_set: int = GameRules.DEFAULT_RULE_SET,
		p_game_id: String = "",
		p_team_size: int = GameRules.DEFAULT_TEAM_SIZE,
		p_fighting: bool = GameRules.FIGHTING_ENABLED,
		p_goalies: Array = [], p_standard: bool = false, p_goes_on: bool = false) -> void:
	goes_on = p_goes_on
	is_waiting_for_seat = false
	is_standard_game = p_standard
	pending_home_color_slot = p_home_color_slot
	pending_away_color_slot = p_away_color_slot
	pending_rule_set = p_rule_set
	pending_team_size = p_team_size
	pending_fighting = p_fighting
	pending_goalies = p_goalies
	# Lobby → Hockey transition incoming; same stash-forcing as join-in-progress.
	scene_swap_pending = true
	game_started.emit({
		"num_periods": p_num_periods,
		"period_duration": p_period_duration,
		"ot_enabled": p_ot_enabled,
		"ot_duration": p_ot_duration,
		"home_color_slot": p_home_color_slot,
		"away_color_slot": p_away_color_slot,
		"rule_set": p_rule_set,
		"game_id": p_game_id,
		"team_size": p_team_size,
		"fighting": p_fighting,
	})

@rpc("authority", "reliable")
func sync_lobby_roster(roster: Array) -> void:
	pending_lobby_roster = roster
	lobby_roster_synced.emit(roster)

func _note_peer_alive(peer_id: int) -> void:
	if _peer_last_seen.has(peer_id):
		_peer_last_seen[peer_id] = maxf(_peer_last_seen[peer_id], local_time())


func _grant_load_grace(peer_id: int) -> void:
	if _peer_last_seen.has(peer_id):
		_peer_last_seen[peer_id] = maxf(_peer_last_seen[peer_id],
				local_time() + _PEER_LOAD_GRACE_S)


func send_game_start(config: Dictionary, standard: bool = false, then_goes_on: bool = false) -> void:
	is_standard_game = standard
	goes_on = then_goes_on
	var hslot: int = int(config.get("home_color_slot", TeamColorRegistry.DEFAULT_HOME_SLOT))
	var aslot: int = int(config.get("away_color_slot", TeamColorRegistry.DEFAULT_AWAY_SLOT))
	var rs: int = config.get("rule_set", GameRules.DEFAULT_RULE_SET)
	var gid: String = config.get("game_id", "")
	var ts: int = config.get("team_size", GameRules.DEFAULT_TEAM_SIZE)
	var fight: bool = config.get("fighting", GameRules.FIGHTING_ENABLED)
	pending_home_color_slot = hslot
	pending_away_color_slot = aslot
	pending_rule_set = rs
	pending_team_size = ts
	pending_fighting = fight
	for peer_id: int in connected_peer_ids():
		_grant_load_grace(peer_id)
		notify_game_start.rpc_id(peer_id,
			config.num_periods, config.period_duration,
			config.ot_enabled, config.ot_duration, hslot, aslot, rs, gid, ts, fight,
			_goalies_of(hslot, aslot), standard, goes_on)
	game_started.emit(config)

# The goalie of `team_id`, playing as the club in `color_slot`: { name, number }.
# The host's roster file names him, so a client goes by what the host sent.
func goalie_of(team_id: int, color_slot: int) -> Dictionary:
	var own: Dictionary = BotIdentityRegistry.club_goalie(TeamColorRegistry.get_preset_name(color_slot))
	if is_host or team_id >= pending_goalies.size():
		return own
	return BotIdentityRegistry.normalize_goalie(pending_goalies[team_id], own)


func _goalies_of(home_color_slot: int, away_color_slot: int) -> Array:
	return [goalie_of(0, home_color_slot), goalie_of(1, away_color_slot)]


func send_lobby_roster(peer_id: int, roster: Array) -> void:
	sync_lobby_roster.rpc_id(peer_id, roster)

@rpc("any_peer", "reliable")
func request_color_vote(color_slot: int) -> void:
	if not is_host:
		return
	# Host receives a peer's vote, mirrors it locally, then fans out to all
	# peers (including the sender) so everyone holds the same vote map.
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not _request_ok(peer_id):
		return
	pending_color_votes[peer_id] = color_slot
	for remote_id: int in connected_peer_ids():
		notify_color_vote.rpc_id(remote_id, peer_id, color_slot)
	color_vote_changed.emit(peer_id, color_slot)

@rpc("authority", "reliable")
func notify_color_vote(peer_id: int, color_slot: int) -> void:
	pending_color_votes[peer_id] = color_slot
	color_vote_changed.emit(peer_id, color_slot)

@rpc("authority", "reliable")
func sync_color_votes(votes: Dictionary) -> void:
	pending_color_votes = votes.duplicate()
	color_votes_synced.emit(pending_color_votes)

func send_color_vote(color_slot: int) -> void:
	if is_host:
		var pid: int = local_peer_id()
		pending_color_votes[pid] = color_slot
		for remote_id: int in connected_peer_ids():
			notify_color_vote.rpc_id(remote_id, pid, color_slot)
		color_vote_changed.emit(pid, color_slot)
	else:
		request_color_vote.rpc_id(1, color_slot)

func send_color_votes_to(peer_id: int, votes: Dictionary) -> void:
	sync_color_votes.rpc_id(peer_id, votes)

# ── Host-picked team colors ──────────────────────────────────────────────────
# The lobby's dynamic teams column lets the host set a team's palette directly
# while no human occupies it (occupied teams resolve from votes instead).
# Broadcast so clients' lobby previews track the host's pick; the colors that
# actually ship are still resolved host-side into the game_start config.

@rpc("authority", "reliable")
func notify_team_colors(home_slot: int, away_slot: int) -> void:
	pending_home_color_slot = home_slot
	pending_away_color_slot = away_slot
	team_colors_changed.emit(home_slot, away_slot)

func send_team_colors(home_slot: int, away_slot: int) -> void:
	if not is_host:
		return
	pending_home_color_slot = home_slot
	pending_away_color_slot = away_slot
	for remote_id: int in connected_peer_ids():
		notify_team_colors.rpc_id(remote_id, home_slot, away_slot)

func send_team_colors_to(peer_id: int, home_slot: int, away_slot: int) -> void:
	notify_team_colors.rpc_id(peer_id, home_slot, away_slot)

# ── Team options ─────────────────────────────────────────────────────────────

signal team_options_changed

@rpc("authority", "reliable")
func notify_team_options(options: Array) -> void:
	pending_team_options.assign(options.map(TeamOptions.from_variant))
	team_options_changed.emit()

func send_team_options(options: Array[TeamOptions]) -> void:
	if not is_host:
		return
	pending_team_options = options
	for peer_id: int in connected_peer_ids():
		send_team_options_to(peer_id)

func send_team_options_to(peer_id: int) -> void:
	notify_team_options.rpc_id(peer_id, pending_team_options.map(
			func(side: TeamOptions) -> Dictionary: return side.to_dict()))

# What `team_id` plays with as `club`: what was set for it, else the club's own.
func team_options_of(team_id: int, club: int) -> TeamOptions:
	if team_id < pending_team_options.size() and pending_team_options[team_id].club == club:
		return pending_team_options[team_id]
	return TeamOptions.of_club(club)

# ── Bot slot toggles ─────────────────────────────────────────────────────────
# Phase 1 keeps authoring host-only: only the host UI calls send_bot_slot. The
# RPC plumbing mirrors color votes so clients stay in sync and a future phase
# can let clients request toggles (request_bot_slot) without redesigning.

@rpc("authority", "reliable")
func notify_bot_slot(slot_key: int, is_bot: bool, identity: Dictionary = {}) -> void:
	if is_bot:
		pending_bot_slots[slot_key] = true
		pending_bot_identities[slot_key] = identity
	else:
		pending_bot_slots.erase(slot_key)
		pending_bot_identities.erase(slot_key)
	bot_slot_changed.emit(slot_key, is_bot)

@rpc("authority", "reliable")
func sync_bot_slots(bot_slots: Dictionary, identities: Dictionary = {}) -> void:
	pending_bot_slots = {}
	pending_bot_identities = {}
	for k: int in bot_slots:
		if bot_slots[k]:
			pending_bot_slots[k] = true
			if identities.has(k):
				pending_bot_identities[k] = identities[k]
	bot_slots_synced.emit(pending_bot_slots)

func send_bot_slot(slot_key: int, is_bot: bool) -> void:
	# Host-authored. Client-side calls are silently dropped in Phase 1 to
	# match the host-only design; the surrounding UI gates the button on
	# is_host so this branch shouldn't fire under normal flow.
	if not is_host:
		return
	var identity: Dictionary = {}
	if is_bot:
		pending_bot_slots[slot_key] = true
		# Pick a fresh identity that isn't already in use in another bot slot.
		var used_names: Array[String] = []
		for k: int in pending_bot_identities:
			used_names.append(pending_bot_identities[k].get("name", ""))
		identity = BotIdentityRegistry.pick_for_slot(slot_key, used_names)
		pending_bot_identities[slot_key] = identity
	else:
		pending_bot_slots.erase(slot_key)
		pending_bot_identities.erase(slot_key)
	for remote_id: int in connected_peer_ids():
		notify_bot_slot.rpc_id(remote_id, slot_key, is_bot, identity)
	bot_slot_changed.emit(slot_key, is_bot)

# Host: puts the clubs' own players in the bot seats (BotIdentityRegistry.cast),
# leaving alone every bot who already belongs. Emits nothing: the lobby calls it
# as it redraws.
func cast_bots(home_color_slot: int, away_color_slot: int, team_size: int) -> void:
	if not is_host:
		return
	var recast: Array[int] = []
	var used_names: Array[String] = []
	for key: int in pending_bot_slots:
		if LobbySlotKey.slot(key) >= team_size:
			continue
		var club: String = TeamColorRegistry.get_preset_name(
				home_color_slot if LobbySlotKey.team_id(key) == 0 else away_color_slot)
		var have: Dictionary = pending_bot_identities.get(key, {})
		if BotIdentityRegistry.suits(have, club, LobbySlotKey.slot(key), team_size):
			used_names.append(have.name)
		else:
			recast.append(key)
	for key: int in recast:
		var club: String = TeamColorRegistry.get_preset_name(
				home_color_slot if LobbySlotKey.team_id(key) == 0 else away_color_slot)
		var identity: Dictionary = BotIdentityRegistry.cast(club, key, team_size, used_names)
		pending_bot_identities[key] = identity
		used_names.append(identity.name)
		for remote_id: int in connected_peer_ids():
			notify_bot_slot.rpc_id(remote_id, key, true, identity)

func send_bot_slots_to(peer_id: int, bot_slots: Dictionary, identities: Dictionary = {}) -> void:
	sync_bot_slots.rpc_id(peer_id, bot_slots, identities)

@rpc("authority", "reliable")
func notify_lobby_settings(num_periods: int, period_duration: float, ot_enabled: bool,
		rule_set: int = GameRules.DEFAULT_RULE_SET,
		team_size: int = GameRules.DEFAULT_TEAM_SIZE,
		bot_difficulty: int = BotSkillProfile.Difficulty.NORMAL,
		goalie_difficulty: int = GoalieSkillProfile.Difficulty.NORMAL,
		fighting: bool = GameRules.FIGHTING_ENABLED, drop_in: bool = true) -> void:
	pending_num_periods = num_periods
	pending_period_duration = period_duration
	pending_ot_enabled = ot_enabled
	pending_rule_set = rule_set
	pending_team_size = team_size
	pending_bot_difficulty = bot_difficulty
	pending_goalie_difficulty = goalie_difficulty
	pending_fighting = fighting
	pending_drop_in = drop_in
	lobby_settings_synced.emit(num_periods, period_duration, ot_enabled, rule_set, team_size,
			bot_difficulty, goalie_difficulty, fighting, drop_in)

func send_lobby_settings(num_periods: int, period_duration: float, ot_enabled: bool, rule_set: int,
		team_size: int, bot_difficulty: int, goalie_difficulty: int, fighting: bool,
		drop_in: bool) -> void:
	pending_num_periods = num_periods
	pending_period_duration = period_duration
	pending_ot_enabled = ot_enabled
	pending_rule_set = rule_set
	pending_team_size = team_size
	pending_bot_difficulty = bot_difficulty
	pending_goalie_difficulty = goalie_difficulty
	pending_fighting = fighting
	pending_drop_in = drop_in
	for peer_id: int in connected_peer_ids():
		notify_lobby_settings.rpc_id(peer_id, num_periods, period_duration, ot_enabled, rule_set,
				team_size, bot_difficulty, goalie_difficulty, fighting, drop_in)

func send_lobby_settings_to(peer_id: int, num_periods: int, period_duration: float, ot_enabled: bool,
		rule_set: int, team_size: int, bot_difficulty: int, goalie_difficulty: int,
		fighting: bool, drop_in: bool) -> void:
	notify_lobby_settings.rpc_id(peer_id, num_periods, period_duration, ot_enabled, rule_set,
			team_size, bot_difficulty, goalie_difficulty, fighting, drop_in)

@rpc("authority", "reliable")
func sync_tournament(data: Dictionary) -> void:
	tournament_synced.emit(data)

func send_tournament_to(peer_id: int, data: Dictionary) -> void:
	sync_tournament.rpc_id(peer_id, data)

func send_tournament_to_all(data: Dictionary) -> void:
	for peer_id: int in connected_peer_ids():
		sync_tournament.rpc_id(peer_id, data)

# Client of a server: this machine's tournament or season, for the server to play
# the next game of.
func hand_over_tournament(data: Dictionary) -> void:
	take_tournament.rpc_id(1, data)

@rpc("any_peer", "reliable")
func take_tournament(data: Dictionary) -> void:
	if not is_dedicated_server:
		return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if _request_ok(peer_id):
		tournament_handed_over.emit(peer_id, data)

@rpc("authority", "reliable")
func notify_return_to_lobby(roster: Array) -> void:
	is_free_play_mode = false
	pending_lobby_roster = roster
	return_to_lobby_received.emit(roster)

func send_return_to_lobby_to_all(roster: Array) -> void:
	for peer_id: int in connected_peer_ids():
		_grant_load_grace(peer_id)
		notify_return_to_lobby.rpc_id(peer_id, roster)
	is_free_play_mode = false
	pending_lobby_roster = roster
	return_to_lobby_received.emit(roster)

@rpc("authority", "reliable")
func notify_party_free_play(home_color_slot: int, away_color_slot: int, goalies: Array) -> void:
	pending_goalies = goalies
	# Slot and roster RPCs that land before the new scene's _ready are stashed.
	scene_swap_pending = true
	_enter_party_free_play(home_color_slot, away_color_slot)
	# A change the last game's start refused is allowed again.
	_hold_saved_look()
	share_local_look()

# Host: `slots` is where each peer skates, as pending_lobby_slots holds it.
func send_party_free_play(slots: Dictionary) -> void:
	var home: int = _resolve_preferred_home_slot()
	var away: int = _pick_random_away_slot(home)
	for peer_id: int in connected_peer_ids():
		_grant_load_grace(peer_id)
		notify_party_free_play.rpc_id(peer_id, home, away, _goalies_of(home, away))
	pending_lobby_slots = slots
	_enter_party_free_play(home, away)

# What the lobby or match being left had set up goes with it.
func _enter_party_free_play(home_color_slot: int, away_color_slot: int) -> void:
	pending_home_color_slot = home_color_slot
	pending_away_color_slot = away_color_slot
	pending_color_votes = {}
	pending_bot_slots.clear()
	pending_bot_identities.clear()
	pending_team_options = []
	is_standard_game = false
	goes_on = false
	match_config = null
	_arm_free_play()
	party_free_play_received.emit()

func get_jitter_p95() -> float:
	if _jitter_samples.is_empty():
		return 0.0
	var sorted: Array = _jitter_samples.duplicate()
	sorted.sort()
	return sorted[NetworkTelemetry.percentile_index(sorted.size(), 0.95)]

# Records one world-state packet's delay vs the synced host clock. floor is the
# de-clumped path delay (drops instantly to a better delay, rises slowly toward
# worse); mean/dev are Jacobson EWMAs of the excess over floor. Because each
# packet is timed against its own capture stamp, a burst of packets landing
# together does NOT inflate the spread — that's what separates clumping from
# genuine path jitter.
func _record_packet_delay(d: float) -> void:
	const GAIN: float = 0.125       # Jacobson 1/8: ~8-sample memory, spike decays geometrically
	const FLOOR_RISE: float = 0.01
	if d < _pdv_floor:
		_pdv_floor = d
	else:
		_pdv_floor += (d - _pdv_floor) * FLOOR_RISE
	var excess: float = maxf(0.0, d - _pdv_floor)
	_pdv_mean += (excess - _pdv_mean) * GAIN
	_pdv_dev += (absf(excess - _pdv_mean) - _pdv_dev) * GAIN

# PDV jitter estimate (ms): EWMA mean excess + 4×mean-deviation (the
# Jacobson/RFC-6298 safety multiple) over the de-clumped delay.
func get_packet_delay_spread_ms() -> float:
	return (_pdv_mean + 4.0 * _pdv_dev) * 1000.0

func get_packet_delay_floor_ms() -> float:
	return maxf(_pdv_floor, 0.0) * 1000.0 if is_finite(_pdv_floor) else 0.0

func get_target_interpolation_delay() -> float:
	# Cached once per physics frame: get_jitter_p95() duplicates + sorts the sample
	# buffer, and this is read by the per-packet shared-delay advance and the F3
	# overlay. (Claim-sends report the ADAPTED get_interpolation_delay instead —
	# the value that actually positioned the rendered entity — so the host's
	# remote-view rewind matches what the client saw.) The target drifts slowly
	# (adapt clamps ±1.5/+10 ms per packet), so a frame of staleness is irrelevant.
	var frame: int = Engine.get_physics_frames()
	if frame != _target_interp_frame:
		_target_interp_frame = frame
		_target_interp_cached = _compute_target_interpolation_delay()
	return _target_interp_cached

func _compute_target_interpolation_delay() -> float:
	if not is_clock_ready():
		return Constants.NETWORK_INTERPOLATION_DELAY
	var rtt: float = get_rtt_ms() / 1000.0
	var rtt_half: float = rtt / 2.0
	var broadcast_interval: float = 1.0 / Constants.STATE_RATE
	# Minimum is RTT/2 + one full broadcast interval so render_time always has
	# a buffered state ahead of it between packet arrivals. The jitter margin on
	# top is the DE-CLUMPED packet-delay spread, used at 1.0x because it already
	# measures path jitter rather than arrival bunching; transient clumps are
	# absorbed by adapt_interpolation_delay's asymmetric up-clamp instead of by a
	# fat static baseline. Rationale, the F3 canary, and the one-line revert are
	# in CLAUDE.md in this directory.
	var jitter_margin: float = get_packet_delay_spread_ms() / 1000.0
	var target: float = rtt_half + broadcast_interval + jitter_margin
	return clampf(target, maxf(rtt_half + broadcast_interval, 0.016), 0.200)

const _INTERP_UP_PER_S: float = 0.6
const _INTERP_DOWN_PER_S: float = 0.09

func adapt_interpolation_delay(current: float) -> float:
	var target: float = get_target_interpolation_delay()
	var change: float = lerpf(current, target, 0.15) - current
	# Asymmetric clamp: react fast to sustained jitter, relax gently from one-offs.
	# Stepped once per packet, so the rates are per second divided by STATE_RATE:
	#   up 600 ms/s catches a 150ms sustained RTT spike in ~250ms. Without this
	#     aggressive up-rate, extrapolation fires repeatedly on all remote skaters
	#     during the catch-up window (visible micro-stutter).
	#   down 90 ms/s recovers a 60ms buffer over-inflation in ~660ms — inside the
	#     industry norm band (~80-150 ms/sec). Faster risks undershoot if the
	#     jitter returns inside the recovery window.
	# If the up-rate proves too slow on a jittery link the canary is
	# extrapolation_pct climbing after RTT spikes — raise the up-rate, don't
	# re-raise the broadcast rate.
	return current + clampf(change, -_INTERP_DOWN_PER_S / Constants.STATE_RATE,
			_INTERP_UP_PER_S / Constants.STATE_RATE)

# ── Shared interpolation delay ──────────────────────────────────────────────
# One delay drives every remote interpolator (remote skaters, loose puck,
# goalie) so they all render at estimated_host_time() - _interp_delay — the SAME
# instant — keeping relative timing (puck-on-stick, save-vs-puck) exact instead
# of letting independently-adapting per-actor delays drift apart. Advanced once
# per received world-state packet in receive_world_state (the per-packet cadence
# the adapt rates are tuned for; multiple actors reading the same value cost
# nothing).
var _interp_delay: float = Constants.NETWORK_INTERPOLATION_DELAY

func advance_interpolation_delay() -> void:
	_interp_delay = adapt_interpolation_delay(_interp_delay)

func get_interpolation_delay() -> float:
	return _interp_delay

func get_peer_loss_rate(peer_id: int = -1) -> float:
	if is_host:
		return _peer_loss_rates.get(peer_id, 0.0)
	return packet_loss_pct

# A snapshot no newer than the last one applied, by at most a reorder's depth.
# The actor buffers and the event watermark each refuse stale data themselves,
# but the game-state block (score, phase, clock) is applied as it comes, so a
# reordered packet would step the phase back and forth. The window is short
# because the sequence restarts with each match: a restart must read as new.
const _WS_REORDER_WINDOW: int = 16

static func ws_seq_is_stale(last: int, seq: int) -> bool:
	if last < 0:
		return false
	return ((last - seq) + 65536) % 65536 <= _WS_REORDER_WINDOW


func _on_ws_sequence_received(seq: int) -> void:
	if _last_ws_seq_received >= 0:
		var gap: int = (seq - _last_ws_seq_received - 1 + 65536) % 65536
		# A duplicate or reordered packet reads as a near-full wrap (gap ≈ 65535)
		# and would count as ~65k drops for the window. The real transport
		# (unreliable_ordered) filters those before this handler, but the dev
		# NetworkSimManager delivers with independent per-packet jitter and CAN
		# reorder — treat a half-window "gap" as reorder and count nothing.
		if gap < 32768:
			_ws_drop_window += gap
	_ws_recv_window += 1
	_last_ws_seq_received = seq

# ── Registration ──────────────────────────────────────────────────────────────
func set_world_state_provider(provider: Callable) -> void:
	_world_state_provider = provider

func set_keeper_wire_provider(provider: Callable) -> void:
	_keeper_wire_provider = provider

func set_input_batch_provider(provider: Callable) -> void:
	_input_batch_provider = provider

# ── One-shot cue broadcasts (sounds/VFX) ─────────────────────────────────────
# All notify_* cue RPCs below are RELIABLE on purpose: each is a single
# transient event with no retransmit redundancy of its own (unlike world state,
# which repeats at the broadcast rate, or carrier events, which ride the
# snapshot event block as a second channel), so an unreliable drop deletes the
# cue outright and that client hears permanent silence. They're rare
# (edge-latched per contact) and tiny, so reliable delivery costs nothing
# measurable, and a cue arriving one retransmit late still beats one that never
# arrives.
func send_board_hit_to_all(position: Vector3, speed: float, impact: float) -> void:
	for peer_id: int in connected_peer_ids():
		notify_board_hit.rpc_id(peer_id, position, speed, impact)

@rpc("authority", "reliable")
func notify_board_hit(position: Vector3, speed: float, impact: float) -> void:
	NetworkSimManager.send(
			func(pos: Vector3, spd: float, hit: float) -> void: board_hit_received.emit(pos, spd, hit),
			[position, speed, impact], true)

func send_goal_body_hit_to_all(position: Vector3, speed: float) -> void:
	for peer_id: int in connected_peer_ids():
		notify_goal_body_hit.rpc_id(peer_id, position, speed)

@rpc("authority", "reliable")
func notify_goal_body_hit(position: Vector3, speed: float) -> void:
	NetworkSimManager.send(func(pos: Vector3, spd: float) -> void: goal_body_hit_received.emit(pos, spd), [position, speed], true)

func send_post_hit_to_all(position: Vector3, speed: float) -> void:
	for peer_id: int in connected_peer_ids():
		notify_post_hit.rpc_id(peer_id, position, speed)

@rpc("authority", "reliable")
func notify_post_hit(position: Vector3, speed: float) -> void:
	NetworkSimManager.send(func(pos: Vector3, spd: float) -> void: post_hit_received.emit(pos, spd), [position, speed], true)

func send_goalie_hit_to_all(position: Vector3, speed: float) -> void:
	for peer_id: int in connected_peer_ids():
		notify_goalie_hit.rpc_id(peer_id, position, speed)

@rpc("authority", "reliable")
func notify_goalie_hit(position: Vector3, speed: float) -> void:
	NetworkSimManager.send(func(pos: Vector3, spd: float) -> void: goalie_hit_received.emit(pos, spd), [position, speed], true)

func send_deflection_to_all(position: Vector3, speed: float, exit_speed: float) -> void:
	for peer_id: int in connected_peer_ids():
		notify_deflection.rpc_id(peer_id, position, speed, exit_speed)

@rpc("authority", "reliable")
func notify_deflection(position: Vector3, speed: float, exit_speed: float) -> void:
	NetworkSimManager.send(
			func(pos: Vector3, spd: float, left_at: float) -> void:
				deflection_received.emit(pos, spd, left_at),
			[position, speed, exit_speed], true)

func send_body_block_to_all(position: Vector3, speed: float) -> void:
	for peer_id: int in connected_peer_ids():
		notify_body_block.rpc_id(peer_id, position, speed)

@rpc("authority", "reliable")
func notify_body_block(position: Vector3, speed: float) -> void:
	NetworkSimManager.send(func(pos: Vector3, spd: float) -> void: body_block_received.emit(pos, spd), [position, speed], true)

func send_puck_strip_to_all(position: Vector3, speed: float) -> void:
	for peer_id: int in connected_peer_ids():
		notify_puck_strip.rpc_id(peer_id, position, speed)

@rpc("authority", "reliable")
func notify_puck_strip(position: Vector3, speed: float) -> void:
	NetworkSimManager.send(func(pos: Vector3, spd: float) -> void: puck_strip_received.emit(pos, spd), [position, speed], true)

func send_body_check_to_all(hitter_peer_id: int, victim_peer_id: int,
		force: float, hit_dir: Vector3) -> void:
	for peer_id: int in connected_peer_ids():
		notify_body_check.rpc_id(peer_id, hitter_peer_id, victim_peer_id, force, hit_dir)

# hitter_peer_id is on the wire because the check-delivery body pose (the
# hitter's shoulder drive) fires from this same broadcast, so it lands the
# identical frame as the burst/thud on every machine.
@rpc("authority", "reliable")
func notify_body_check(hitter_peer_id: int, victim_peer_id: int,
		force: float, hit_dir: Vector3) -> void:
	NetworkSimManager.send(
			func(hid: int, vid: int, f: float, d: Vector3) -> void:
				body_check_landed.emit(hid, vid, f, d),
			[hitter_peer_id, victim_peer_id, force, hit_dir], true)

func send_board_slam_to_all(peer_id: int, contact: Vector3, force: float) -> void:
	for pid: int in connected_peer_ids():
		notify_board_slam.rpc_id(pid, peer_id, contact, force)

@rpc("authority", "reliable")
func notify_board_slam(peer_id: int, contact: Vector3, force: float) -> void:
	NetworkSimManager.send(
			func(pid: int, at: Vector3, f: float) -> void: board_slam_received.emit(pid, at, f),
			[peer_id, contact, force], true)

func send_stick_lift_to_all(position: Vector3, speed: float) -> void:
	for peer_id: int in connected_peer_ids():
		notify_stick_lift.rpc_id(peer_id, position, speed)

@rpc("authority", "reliable")
func notify_stick_lift(position: Vector3, speed: float) -> void:
	NetworkSimManager.send(func(pos: Vector3, spd: float) -> void: stick_lift_received.emit(pos, spd), [position, speed], true)

# Nudge (self-tap) cue. Host-authoritative, like the shot cue: the nudger already
# played it locally the instant they tapped, so the host excludes them and every
# other peer hears it here. `except_peer_id` is the nudger (host's own nudges
# and bots pass -1).
func send_nudge_to_all(position: Vector3, except_peer_id: int = -1) -> void:
	for peer_id: int in connected_peer_ids():
		if peer_id == except_peer_id:
			continue
		notify_nudge.rpc_id(peer_id, position)

@rpc("authority", "reliable")
func notify_nudge(position: Vector3) -> void:
	NetworkSimManager.send(func(pos: Vector3) -> void: nudge_received.emit(pos), [position], true)

# Shot SFX (wrister/slapper). Unlike puck-collision SFX, the shooter already
# plays the cue locally the instant they release (LocalController path), so the
# host excludes them from the broadcast to avoid a double-hit; every other peer
# hears it here. `except_peer_id` is the shooter (host's own shots pass -1).
func send_shot_to_all(position: Vector3, is_slapper: bool, power: float, except_peer_id: int = -1) -> void:
	for peer_id: int in connected_peer_ids():
		if peer_id == except_peer_id:
			continue
		notify_shot.rpc_id(peer_id, position, is_slapper, power)

@rpc("authority", "reliable")
func notify_shot(position: Vector3, is_slapper: bool, power: float) -> void:
	NetworkSimManager.send(
		func(pos: Vector3, slap: bool, pwr: float) -> void: shot_sound_received.emit(pos, slap, pwr),
		[position, is_slapper, power], true)

func send_spectator_demoted_to_all(peer_id: int) -> void:
	for remote_id: int in connected_peer_ids():
		notify_spectator_demoted.rpc_id(remote_id, peer_id)
	spectator_demoted_received.emit(peer_id)

@rpc("authority", "reliable")
func notify_spectator_demoted(peer_id: int) -> void:
	spectator_demoted_received.emit(peer_id)

# ── Smart ping (team message) ────────────────────────────────────────────────
# A client sends its resolved ping to the host, which validates it (type range +
# per-peer cooldown) and raises smart_ping_requested; SmartPingCoordinator finds
# whom it is for and has it broadcast to ALL peers including the sender, with a
# self-emit — so offline / free play degrades to the local emit
# (connected_peer_ids() is empty) and bots still obey.
# Reliable: a ping is a discrete message; a dropped one is a lost order.
# Display filtering (team-only) and the order are SmartPingCoordinator's.

var _last_smart_ping_ms: Dictionary = {}   # peer_id -> Time.get_ticks_msec()


func send_smart_ping(ping_type: int, target_peer_id: int) -> void:
	# On a client a mirror of the host's cooldown, so a spammed key doesn't even
	# hit the wire; the host re-checks against its own clock regardless.
	if not PingRules.is_valid_type(ping_type) or not _smart_ping_allowed(local_peer_id()):
		return
	if is_host:
		smart_ping_requested.emit(local_peer_id(), ping_type, target_peer_id)
	else:
		request_smart_ping.rpc_id(1, ping_type, target_peer_id)


@rpc("any_peer", "reliable")
func request_smart_ping(ping_type: int, target_peer_id: int) -> void:
	if not is_host:
		return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if SimClock.is_held():
		return
	if not PingRules.is_valid_type(ping_type) or not _smart_ping_allowed(peer_id):
		return
	smart_ping_requested.emit(peer_id, ping_type, target_peer_id)


func broadcast_smart_ping(sender_peer_id: int, ping_type: int, target_peer_id: int,
		addressee_peer_id: int) -> void:
	if not is_host:
		return
	for remote_id: int in connected_peer_ids():
		notify_smart_ping.rpc_id(remote_id, sender_peer_id, ping_type, target_peer_id,
				addressee_peer_id)
	smart_ping_received.emit(sender_peer_id, ping_type, target_peer_id, addressee_peer_id)


@rpc("authority", "reliable")
func notify_smart_ping(sender_peer_id: int, ping_type: int,
		target_peer_id: int, addressee_peer_id: int) -> void:
	NetworkSimManager.send(
			func(pid: int, t: int, tgt: int, told: int) -> void:
				smart_ping_received.emit(pid, t, tgt, told),
			[sender_peer_id, ping_type, target_peer_id, addressee_peer_id], true)


# Host: tells one player where he belongs on defence (DefensiveGuide). Sent on a
# change alone, so reliable: a dropped one would leave him on the last job.
func send_defensive_duty(peer_id: int, duty: AIDefensiveDuty) -> void:
	if not is_host:
		return
	if peer_id == local_peer_id():
		defensive_duty_received.emit(duty)
	elif connected_peer_ids().has(peer_id):
		notify_defensive_duty.rpc_id(peer_id, duty.kind, duty.man_peer, duty.post.x, duty.post.z)


@rpc("authority", "reliable")
func notify_defensive_duty(kind: int, man_peer_id: int, post_x: float, post_z: float) -> void:
	NetworkSimManager.send(
			func(k: int, man: int, x: float, z: float) -> void:
				var duty := AIDefensiveDuty.new()
				duty.kind = k
				duty.man_peer = man
				duty.post = Vector3(x, 0.0, z)
				defensive_duty_received.emit(duty),
			[kind, man_peer_id, post_x, post_z], true)


# Host: tells every peer which bot took a ping as its order, itself included.
func send_smart_ping_ack(obeyer_peer_id: int, pinger_peer_id: int) -> void:
	if not is_host:
		return
	for remote_id: int in connected_peer_ids():
		notify_smart_ping_ack.rpc_id(remote_id, obeyer_peer_id, pinger_peer_id)
	smart_ping_acknowledged.emit(obeyer_peer_id, pinger_peer_id)


@rpc("authority", "reliable")
func notify_smart_ping_ack(obeyer_peer_id: int, pinger_peer_id: int) -> void:
	NetworkSimManager.send(
			func(obeyer: int, pinger: int) -> void:
				smart_ping_acknowledged.emit(obeyer, pinger),
			[obeyer_peer_id, pinger_peer_id], true)


# Per-peer anti-spam gate; passing records the attempt. Wall clock is fine
# here — pings are cosmetic-plus-directive events, not simulation inputs.
func _smart_ping_allowed(peer_id: int) -> bool:
	var now_ms: int = Time.get_ticks_msec()
	var last_ms: int = _last_smart_ping_ms.get(peer_id, -(1 << 30))
	if now_ms - last_ms < int(PingRules.COOLDOWN_S * 1000.0):
		return false
	_last_smart_ping_ms[peer_id] = now_ms
	return true


# ── A party at a server ───────────────────────────────────────────────────────
# Leader to members: everyone connects to the server at this address.
func send_party_to_server(host: String, port: int, visits: bool) -> void:
	var others: PackedInt32Array = connected_peer_ids()
	if visits:
		_travel_as(_own_party(), others.size() + 1)
	for peer_id: int in others:
		go_to_server.rpc_id(peer_id, host, port, travel_party, travel_party_size)


# `party` 0 is their own game, which has their seats already.
@rpc("authority", "reliable")
func go_to_server(host: String, port: int, party: int, players: int) -> void:
	_travel_as(party, players)
	sent_to_server.emit(host, port, party != 0)


# Leader to members: everyone into somebody else's Steam lobby.
func send_party_to_lobby(lobby_id: int) -> void:
	var others: PackedInt32Array = connected_peer_ids()
	_travel_as(_own_party(), others.size() + 1)
	for peer_id: int in others:
		go_to_lobby.rpc_id(peer_id, lobby_id, travel_party, travel_party_size)


func _travel_as(party: int, players: int) -> void:
	travel_party = party
	travel_party_size = players


# Any id will do for a leader without Steam: nobody else at the game has it.
func _own_party() -> int:
	return SteamManager.steam_id if SteamManager.steam_id != 0 else local_peer_id()


@rpc("authority", "reliable")
func go_to_lobby(lobby_id: int, party: int, players: int) -> void:
	_travel_as(party, players)
	sent_to_lobby.emit(lobby_id)


# Client of a server: ends the match for the whole party, if the server's config
# says this player may.
func ask_party_home() -> void:
	request_party_home.rpc_id(1)


@rpc("any_peer", "reliable")
func request_party_home() -> void:
	if not is_host:
		return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if _request_ok(peer_id):
		party_home_requested.emit(peer_id)


func send_party_home() -> void:
	var everyone: Array[int] = []
	everyone.assign(connected_peer_ids())
	send_home(everyone)
	sent_party_home.emit()


func send_home(peer_ids: Array[int]) -> void:
	for peer_id: int in peer_ids:
		go_home.rpc_id(peer_id)


@rpc("authority", "reliable")
func go_home() -> void:
	called_home.emit()


# Client of a server: puts a player out, if the server's config says this player
# may.
func ask_to_remove(peer_id: int) -> void:
	request_removal.rpc_id(1, peer_id)


@rpc("any_peer", "reliable")
func request_removal(peer_id: int) -> void:
	if not is_host:
		return
	var by_peer_id: int = multiplayer.get_remote_sender_id()
	if _request_ok(by_peer_id) and peer_id in connected_peer_ids():
		removal_requested.emit(by_peer_id, peer_id)


# Server: the match as the Open Games screen is to show it, for whichever player
# owns the Steam lobby it is listed under.
func send_listing(listing: String) -> void:
	for peer_id: int in connected_peer_ids():
		take_listing.rpc_id(peer_id, listing, not may_list.is_valid() or bool(may_list.call(peer_id)))


@rpc("authority", "reliable")
func take_listing(listing: String, is_ours_to_list: bool) -> void:
	listing_received.emit(listing, is_ours_to_list)
