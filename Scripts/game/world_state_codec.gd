class_name WorldStateCodec
extends RefCounted

# Handles the flat PackedByteArray serialization format that `NetworkManager`
# ferries between host and clients — the one place the wire format lives, so
# the application layer speaks in typed network-state objects.
#
# Two wire formats are defined here:
#
# 1. World state  (STATE_RATE = 45 Hz, unreliable_ordered) — single flat
#    PackedByteArray, sized once and written at offsets (see encode_world_state):
#      u16 ws_sequence, u32 host_capture_time (0.1ms units), u8 num_skaters
#      [u32 peer_id, skater_bytes(59), u8 queue_depth] × num_skaters
#      puck_bytes(25)
#      u8 num_goalies, [goalie_bytes(142)] × num_goalies
#      u8 score0, u8 score1, u8 phase, u8 period, u16 time_remaining
#
#    Total for 6 players + 2 goalies: 701 bytes (10 players: 961), plus
#    NetworkManager's trailing carrier-event block (1 B idle, +17 B per event in
#    the last second, up to 16). That is the raw layout every reader sees;
#    NetworkManager compresses it for the wire (WirePacking, ~656 B at 10). This matters: Steam (unlike ENet)
#    does NOT fragment unreliable messages, so an oversized snapshot would be
#    dropped at send rather than split across datagrams.
#
#    Quantization layout:
#      Skater  (60 B): pos s16/s8/s16@1cm, vel 3×s16@0.02m/s,
#                      blade 3×s16@1cm, top_hand 3×s16@1cm,
#                      facing u16 (0–TAU→0–65535), upper_body_rot s16 (−π–π→−32767–32767),
#                      facing_angular_velocity s16@PI*10 rad/s, upper_body_angular_velocity s16@PI*10 rad/s,
#                      last_processed_ts u32@0.1ms,
#                      flags u8 (elevation_level[1:0]+ghost[2]+blade_up[3]+stick_tied[4] v71),
#                      shot_charge u8, stagger_timer u8@0.01s,
#                      knockdown_timer u8@0.01s,
#                      intent u8 (move octant[2:0]+moving[3]+brake[4] v15, stance[5] v65, hit_commit[6] v28),
#                      balance_tilt 2×s16@π/32767 rad, balance_tilt_vel 2×s16@20/32767 rad/s (v61),
#                      torso_lean 2×s16 + posture_lean s16, all @π/32767 rad (v62),
#                      recoil_dir u8 (bearing 0–TAU→0–256, 0 = backward) (v63),
#                      stick_check u8 (phase[2:0] + ticks elapsed[7:3]) (v70),
#                      body state u8 (boxed[0] (v106) + diving[2] (v75)
#                                     + slapshot_pinned[3] (v91)
#                                     + fight_role[5:4] FightRules.Role (v100)
#                                     + stumbling[6] (v104)
#                                     + hip flip under way[1] + to forward[7] (v129)),
#                      check_drive u8 (phase[1:0] + ticks elapsed[7:2]) (v104),
#                      fight u8 (grip[1:0] FightHoldRules.Grip + punch_side[2]
#                                FightHoldRules.Side (v101) + rattle[7:3] @0.1 s
#                                (v102)),
#                      shot u8 (shot_state[3:0] + release snap ticks left[7:4]) (v132)
#      Puck    (25 B): pos s16/s16/s16@1cm, vel 3×s16@0.02m/s, carrier_idx u8 (0xFF=none),
#                      then the committed release (v133): u8 (ticks left[3:0] + slapper[4]),
#                      releaser_idx u8 (0xFF=none), pos_x/z s16@1cm, vel 3×s16@0.02m/s;
#                      all but releaser_idx zero with none
#      Goalie (142 B): root (12 B) + the keeper's pose (KeeperPoseCodec, 130 B).
#                      Root: pos_x/z s16@1cm, rot_y s16@π/32767, state u8,
#                      fho u8, vel_x/z s16@0.02m/s. The pose is every target
#                      his skeleton solves from, so a client and a replay
#                      rebuild the body, and its save boxes, the host saved
#                      with; clients render the goalie purely from the
#                      interpolated host pose (no client-side goalie AI — see
#                      Scripts/networking/CLAUDE.md).
#
# 2. Stats  (reliable, event-driven):
#      [pid, PlayerStats.to_array()] × N players
#      team_shots[0], team_shots[1]
#      power_plays[0], power_plays[1], power_play_goals[0], power_play_goals[1]
#      period_scores[0][0..P-1], period_scores[1][0..P-1]
#      num_periods (trailing sentinel)
#
# Emits signals for any state-change the decode detects; GameManager relays
# them to the rest of the game.

signal phase_changed(new_phase: int)
signal game_over_triggered()
signal period_synced(period: int)
signal clock_updated(time_remaining: float)
signal shots_on_goal_changed(sog_0: int, sog_1: int)
signal queue_depth_feedback(depth: int)

# World-state header layout. Named because three files outside this one read
# fields out of it by byte offset — NetworkManager (sequence, and host time for
# the PDV sample) and GameManager (host time for the recorder). Reordering the
# header while those literals stayed put would not fail to decode; it would
# decode the wrong field and carry on.
# Units are u32 0.1 ms (Constants.TIME_WIRE_SCALE) — see Scripts/networking/CLAUDE.md.
const WS_SEQUENCE_OFFSET: int = 0     # u16
const WS_HOST_TIME_OFFSET: int = 2    # u32, 0.1 ms units
const WS_SKATER_COUNT_OFFSET: int = 6  # u8
const WS_HEADER_SIZE: int = 7
const SKATER_STATE_BYTES: int = 60  # inner skater state block; every encode/decode
                                    # site must read it from here, or a grown block
                                    # silently truncates instead of failing
# Wire range of the balance lean's spring rate, rad/s.
const _TILT_VEL_RANGE: float = 20.0
const SKATER_BLOCK_SIZE: int = SKATER_STATE_BYTES + 5  # + u32 peer_id + u8 queue_depth
const PUCK_BLOCK_SIZE: int = 25    # 12B pos+vel + 1B carrier_idx + 12B committed release
const RELEASE_BYTES: int = 12
const GOALIE_BLOCK_SIZE: int = 12 + KeeperPoseCodec.SIZE  # root + the keeper's pose
const GAME_STATE_BLOCK_SIZE: int = 6  # 4×u8 + u16 time_remaining
const _STATS_TEAM_FIELDS: int = 6
const STATS_PLAYER_RECORD_SIZE: int = 30  # peer_id + PlayerStats.to_array() (29)

var _ws_sequence: int = 0
var _last_period: int = -1
var _last_clock_second: int = -1

var _registry: PlayerRegistry = null
var _state_machine: GameStateMachine = null
var _puck_getter: Callable = Callable()
var _puck_controller_getter: Callable = Callable()  # decode side only
var _goalie_controllers_getter: Callable = Callable()
var _state_buffer: StateBufferManager = null


func setup(
		registry: PlayerRegistry,
		state_machine: GameStateMachine,
		puck_getter: Callable,
		puck_controller_getter: Callable,
		goalie_controllers_getter: Callable,
		state_buffer: StateBufferManager) -> void:
	_registry = registry
	_state_machine = state_machine
	_puck_getter = puck_getter
	_puck_controller_getter = puck_controller_getter
	_goalie_controllers_getter = goalie_controllers_getter
	_state_buffer = state_buffer


# ── World state ──────────────────────────────────────────────────────────────

# Peer-id list rebuilt per broadcast — clear+append reuses capacity rather than
# allocating a fresh array per call. Also the carrier index space: carrier_idx is
# a position in THIS list. Safe to reuse because it never leaves the codec
# (unlike the packet — see below).
var _peers_scratch: Array[int] = []
# The decode-side twin of _peers_scratch: packet-order peer ids, which are the
# index space carrier_idx resolves against. Same reuse argument — it is consumed
# entirely within decode_world_state and never escapes.
var _decoded_peers_scratch: Array[int] = []
# The local skater's block, held until the rest of the packet is buffered.
var _local_controller: LocalController = null
var _local_state: SkaterNetworkState = null
var _local_depth: int = 0


# The packet is sized ONCE and written at offsets — one allocation per
# broadcast. Assembling it by appending a block at a time (header, per-skater id
# and state, puck, per-goalie, game state) is ~26 throwaway PackedByteArrays per
# packet at 5v5, on the host's PHYSICS thread, and host stalls are what back up
# the client input queue into the drain → reconcile chain.
#
# The buffer is allocated FRESH each call and deliberately NOT reused across
# frames: consumers RETAIN the returned packet (the goal-replay recorder rings
# it, the .mreplay writer queues it), and a retained reference to a rewritten
# buffer is NOT copy-on-write protected — rewriting it in place silently
# rewrites every retained frame. Pinned by
# test_retained_reference_to_a_rewritten_buffer_is_not_protected.
func encode_world_state() -> PackedByteArray:
	if _state_buffer == null or not _state_buffer.is_ready() or _state_machine == null:
		return PackedByteArray()
	_peers_scratch.clear()
	for peer_id: int in _registry.all():
		_peers_scratch.append(peer_id)
	var goalie_controllers: Array = _goalie_controllers_getter.call()
	var num_skaters: int = _peers_scratch.size()
	var num_goalies: int = goalie_controllers.size()
	var b := PackedByteArray()
	b.resize(WS_HEADER_SIZE + num_skaters * SKATER_BLOCK_SIZE
			+ PUCK_BLOCK_SIZE + 1 + num_goalies * GOALIE_BLOCK_SIZE
			+ GAME_STATE_BLOCK_SIZE)
	# Header: u16 sequence + u32 host_capture_time (0.1ms units) + u8 skater count
	b.encode_u16(WS_SEQUENCE_OFFSET, _ws_sequence)
	_ws_sequence = (_ws_sequence + 1) & 0xFFFF
	b.encode_u32(WS_HOST_TIME_OFFSET,
			roundi(maxf(NetworkManager.local_time(), 0.0) * Constants.TIME_WIRE_SCALE))
	b.encode_u8(WS_SKATER_COUNT_OFFSET, num_skaters)
	var o: int = WS_HEADER_SIZE
	# Skaters: u32 peer_id + SKATER_STATE_BYTES state + u8 queue_depth
	for peer_id: int in _peers_scratch:
		var record: PlayerRecord = _registry.get_record(peer_id)
		var depth: int = 0
		if record != null and not record.is_local:
			depth = record.controller.get_queue_depth()
			# Host-side telemetry of its own pending-input depth (the client echo
			# folds 0 on host rows). Read with input_drains_per_sec: draining a
			# DEEP queue means the drain is eating the lead margin's cushion;
			# draining a SHALLOW one means inputs genuinely arrive late.
			#
			# Sampled for NETWORKED peers only. Bots are non-local too, and their
			# base get_queue_depth() returns a structural 0 — folding those into
			# the average scales it by the human share of the roster, so the same
			# link reads a different depth in a 6-bot lobby than a full one, and
			# the value can't be compared against the input lead it measures. The
			# depth still goes on the wire for every skater; only the fold is
			# narrowed.
			if record.controller is RemoteController:
				NetworkTelemetry.record_host_queue_depth(depth)
		# encode_s32 (not u32) so negative AI bot peer_ids round-trip correctly.
		# For real ENet peer ids (always positive) the encoded bytes are
		# identical to u32, so this is wire-compatible with existing builds.
		b.encode_s32(o, peer_id); o += 4
		o = _write_skater_quantized(b, o, _state_buffer.latest_skater_state(peer_id))
		b.encode_u8(o, clampi(depth, 0, 255)); o += 1
	# Puck: 12B pos+vel + 1B carrier index (0xFF = no carrier) + the committed release.
	# Carrier is encoded as the index of the carrier's peer_id in the peers array
	# above so the client can resolve it without a separate peer_id lookup.
	var puck_state := _state_buffer.latest_puck_state()
	o = _write_puck_quantized(b, o, puck_state)
	b.encode_u8(o, _wire_peer_index(puck_state.carrier_peer_id)); o += 1
	o = _write_release(b, o, puck_state, _wire_peer_index(puck_state.releaser_peer_id))
	# Goalies: u8 count + n × GOALIE_BLOCK_SIZE
	b.encode_u8(o, num_goalies); o += 1
	for gc: GoalieController in goalie_controllers:
		o = _write_goalie_quantized(b, o, _state_buffer.latest_goalie_state(gc.team_id))
	# Game state: 4×u8 + u16
	b.encode_u8(o, clampi(_state_machine.scores[0], 0, 255))
	b.encode_u8(o + 1, clampi(_state_machine.scores[1], 0, 255))
	b.encode_u8(o + 2, _state_machine.current_phase)
	b.encode_u8(o + 3, clampi(_state_machine.current_period, 0, 255))
	b.encode_u16(o + 4, clampi(int(ceil(_state_machine.time_remaining)), 0, 65535))
	return b


func decode_world_state(data: PackedByteArray) -> void:
	var goalie_controllers: Array = _goalie_controllers_getter.call()
	if data.size() < WS_HEADER_SIZE:
		push_warning("WorldStateCodec: packet too small (%d bytes)" % data.size())
		return
	var o: int = 0
	o += 2  # ws_sequence already consumed by NetworkManager for loss tracking
	var host_ts: float = float(data.decode_u32(o)) / Constants.TIME_WIRE_SCALE; o += 4
	var num_skaters: int = data.decode_u8(o); o += 1
	var min_size: int = WS_HEADER_SIZE + num_skaters * SKATER_BLOCK_SIZE + PUCK_BLOCK_SIZE + 1 + GAME_STATE_BLOCK_SIZE
	if data.size() < min_size:
		push_warning("WorldStateCodec: truncated (got %d, need %d)" % [data.size(), min_size])
		return
	# During the goal-replay cinematic, GoalReplayDriver owns actor positions
	# locally. Broadcast packets keep arriving (frozen state from the host),
	# but applying them would fight the driver's apply_replay_state writes.
	# Skip actor application; still walk the byte cursor so the trailing
	# game-state block lands at the right offset.
	var skip_actors: bool = NetworkManager.is_replay_mode()
	# Skaters — collect peer_ids in packet order so we can resolve the puck carrier
	# index below. The roster scratch is cleared and refilled per packet.
	var decoded_peers: Array[int] = _decoded_peers_scratch
	decoded_peers.clear()
	var puck_xz: Vector2 = _decode_puck_xz(data, o + num_skaters * SKATER_BLOCK_SIZE)
	for _i: int in num_skaters:
		# decode_s32 to match the encoder; negative ids are AI bots.
		var peer_id: int = data.decode_s32(o); o += 4
		decoded_peers.append(peer_id)
		var skater_off: int = o; o += SKATER_STATE_BYTES
		var depth: int = data.decode_u8(o); o += 1
		if skip_actors:
			continue
		var record: PlayerRecord = _registry.get_record(peer_id)
		if record == null:
			continue
		var skater_state := _decode_skater_quantized(data, skater_off)
		_fill_pin_offset(skater_state, puck_xz)
		if record.is_local and not NetworkManager.is_replay_mode():
			_local_controller = record.controller as LocalController
			_local_state = skater_state
			_local_depth = depth
		else:
			record.controller.apply_network_state(skater_state, host_ts)
	# Puck: 12B pos+vel + 1B carrier index + the committed release. 0xFF is the "no carrier"
	# sentinel — checked explicitly so a future bump of MAX_CONNECTIONS
	# past 255 doesn't silently alias the sentinel onto a real index.
	var puck_state := _decode_puck_quantized(data, o); o += 12
	puck_state.carrier_peer_id = _peer_at(decoded_peers, data.decode_u8(o)); o += 1
	o = _read_release(data, o, puck_state, decoded_peers)
	if not skip_actors:
		var puck_controller: PuckController = _puck_controller_getter.call() as PuckController
		if puck_controller != null:
			puck_controller.apply_state(puck_state, host_ts)
	# Goalies
	var num_goalies: int = data.decode_u8(o); o += 1
	for gi: int in mini(num_goalies, goalie_controllers.size()):
		if o + GOALIE_BLOCK_SIZE > data.size():
			push_warning("WorldStateCodec: truncated goalie block %d" % gi)
			_reconcile_local()
			return
		if not skip_actors:
			goalie_controllers[gi].apply_state(_decode_goalie_quantized(data, o), host_ts)
		o += GOALIE_BLOCK_SIZE
	o += maxi(0, num_goalies - goalie_controllers.size()) * GOALIE_BLOCK_SIZE
	_reconcile_local()
	# Game state
	if data.size() < o + GAME_STATE_BLOCK_SIZE:
		return
	var score0: int = data.decode_u8(o)
	var score1: int = data.decode_u8(o + 1)
	var new_phase: GamePhase.Phase = data.decode_u8(o + 2) as GamePhase.Phase
	var period: int = data.decode_u8(o + 3)
	var t_remaining: float = float(data.decode_u16(o + 4))
	_apply_game_state(score0, score1, new_phase, period, t_remaining)


# The local reconcile runs once every remote, the puck and the goalies of this
# packet are buffered: its replay samples remotes (contacts, the press) out of
# their buffers, and a remote decoded after the local block would otherwise be
# read a broadcast stale, by packet order.
func _reconcile_local() -> void:
	if _local_controller == null:
		return
	var controller: LocalController = _local_controller
	var state: SkaterNetworkState = _local_state
	_local_controller = null
	_local_state = null
	if is_instance_valid(controller):
		controller.reconcile(state)
		queue_depth_feedback.emit(_local_depth)


func _apply_game_state(score0: int, score1: int, new_phase: GamePhase.Phase,
		period: int, t_remaining: float) -> void:
	var phase_changed_this_tick: bool = _state_machine.apply_remote_state(
			score0, score1, new_phase, period, t_remaining)
	if phase_changed_this_tick:
		var puck: Puck = _puck_getter.call() as Puck
		if puck != null:
			puck.pickup_locked = PhaseRules.is_puck_pickup_locked_phase(new_phase)
		if new_phase == GamePhase.Phase.GAME_OVER:
			game_over_triggered.emit()
		phase_changed.emit(new_phase)
	if period != _last_period:
		_last_period = period
		period_synced.emit(period)
	# Emit only when the displayed second changes (mirrors the host's 1 Hz
	# gate in GameManager). Emitting per packet rebuilds the HUD clock label and
	# dirties its theme cache at the packet rate for an unchanged display.
	var whole_second: int = int(ceilf(t_remaining))
	if whole_second != _last_clock_second:
		_last_clock_second = whole_second
		clock_updated.emit(t_remaining)


# The game phase a recorded packet holds, read without decoding the rest of it;
# -1 for one decode_for_replay would refuse.
static func phase_of(data: PackedByteArray) -> int:
	if data.size() < WS_HEADER_SIZE:
		return -1
	var goalies_at: int = WS_HEADER_SIZE \
			+ data.decode_u8(WS_HEADER_SIZE - 1) * SKATER_BLOCK_SIZE + PUCK_BLOCK_SIZE
	if data.size() < goalies_at + 1 + GAME_STATE_BLOCK_SIZE:
		return -1
	var game_state_at: int = goalies_at + 1 + data.decode_u8(goalies_at) * GOALIE_BLOCK_SIZE
	if data.size() < game_state_at + GAME_STATE_BLOCK_SIZE:
		return -1
	return data.decode_u8(game_state_at + 2)


# ── Replay decode (host-side, no side effects) ───────────────────────────────

# Decodes a recorded packet into typed actor states without touching the game
# state machine, controllers, or signals. GoalReplayDriver uses this on the
# host because decode_world_state is designed for clients receiving authoritative
# state — calling it here would slam the live state machine (phase, score) back
# to whatever the recorded packet contained.
#
# Returns:
#   {
#     host_ts:         float,
#     skaters:         Dictionary[int, SkaterNetworkState],   # peer_id → state
#     puck:            PuckNetworkState (or null on malformed input),
#     carrier_peer_id: int,                                   # -1 if no carrier
#     goalies:         Array[GoalieNetworkState],             # team index order
#     game_state:      { score0, score1, phase, period, time_remaining }
#   }
# Or {} if the packet is too small to decode.
func decode_for_replay(data: PackedByteArray) -> Dictionary:
	if data.size() < WS_HEADER_SIZE:
		return {}
	var o: int = 0
	o += 2  # ws_sequence
	var host_ts: float = float(data.decode_u32(o)) / Constants.TIME_WIRE_SCALE; o += 4
	var num_skaters: int = data.decode_u8(o); o += 1
	var min_size: int = WS_HEADER_SIZE + num_skaters * SKATER_BLOCK_SIZE + PUCK_BLOCK_SIZE + 1 + GAME_STATE_BLOCK_SIZE
	if data.size() < min_size:
		return {}

	var skaters: Dictionary = {}
	var decoded_peers: Array[int] = []
	var puck_xz: Vector2 = _decode_puck_xz(data, o + num_skaters * SKATER_BLOCK_SIZE)
	for _i: int in num_skaters:
		var peer_id: int = data.decode_s32(o); o += 4
		decoded_peers.append(peer_id)
		var skater_off: int = o; o += SKATER_STATE_BYTES
		o += 1  # queue_depth (not needed for replay)
		var skater_state := _decode_skater_quantized(data, skater_off)
		_fill_pin_offset(skater_state, puck_xz)
		skaters[peer_id] = skater_state

	var puck_state := _decode_puck_quantized(data, o); o += 12
	var carrier_peer_id: int = _peer_at(decoded_peers, data.decode_u8(o)); o += 1
	# Playback runs on what happened, not on what was about to.
	o += RELEASE_BYTES

	var num_goalies: int = data.decode_u8(o); o += 1
	# Validate up-front so a maliciously-crafted file with num_goalies = 255
	# and a short payload doesn't partially decode goalies and then read the
	# game-state block from a stale offset past EOF. Refuse the whole packet
	# if the claimed goalie count overruns the buffer.
	if o + num_goalies * GOALIE_BLOCK_SIZE + GAME_STATE_BLOCK_SIZE > data.size():
		return {}
	var goalies: Array[GoalieNetworkState] = []
	for _gi: int in num_goalies:
		goalies.append(_decode_goalie_quantized(data, o))
		o += GOALIE_BLOCK_SIZE

	# Game state block follows the goalies. The viewer needs score / phase /
	# period / clock to render the HUD; live decode_world_state side-effects
	# game state into the live state machine, so that path can't be reused.
	var game_state: Dictionary = {
		"score0": data.decode_u8(o),
		"score1": data.decode_u8(o + 1),
		"phase": data.decode_u8(o + 2),
		"period": data.decode_u8(o + 3),
		"time_remaining": float(data.decode_u16(o + 4)),
	}

	return {
		host_ts = host_ts,
		skaters = skaters,
		puck = puck_state,
		carrier_peer_id = carrier_peer_id,
		goalies = goalies,
		game_state = game_state,
	}


# ── Stats ────────────────────────────────────────────────────────────────────

func encode_stats() -> Array:
	var data: Array = []
	var players := _registry.all()
	for pid: int in players:
		data.append(pid)
		data.append_array(players[pid].stats.to_array())
	data.append(_state_machine.team_shots[0])
	data.append(_state_machine.team_shots[1])
	data.append_array(_state_machine.power_plays)
	data.append_array(_state_machine.power_play_goals)
	for team_id: int in 2:
		data.append_array(_state_machine.period_scores[team_id])
	data.append(_state_machine.period_scores[0].size())  # sentinel
	return data


func decode_stats(data: Array) -> void:
	# Defensive decode: this only arrives from the host (authority RPC), but a
	# version-skewed host sends a shape whose unguarded index walk script-errors
	# on every stats sync — turning "mixed versions" into error spam. Bail with
	# a warning instead; the protocol handshake is the real gate.
	if data.is_empty() or typeof(data[-1]) != TYPE_INT:
		push_warning("WorldStateCodec: malformed stats payload (empty or non-int footer)")
		return
	var num_periods: int = data[-1]
	# shots×2 + power plays×2 + their goals×2 + scores×2P + sentinel
	var footer_size: int = _STATS_TEAM_FIELDS + 2 * num_periods + 1
	if num_periods < 0 or num_periods > 64 or data.size() < footer_size:
		push_warning("WorldStateCodec: malformed stats payload (periods=%d, size=%d)" % [num_periods, data.size()])
		return
	var players_end: int = data.size() - footer_size
	if players_end % STATS_PLAYER_RECORD_SIZE != 0 \
			or typeof(data[players_end]) != TYPE_INT or typeof(data[players_end + 1]) != TYPE_INT:
		push_warning("WorldStateCodec: malformed stats payload (player block %d not a multiple of %d)"
				% [players_end, STATS_PLAYER_RECORD_SIZE])
		return
	var i: int = 0
	while i < players_end:
		var pid: int = data[i]
		var record: PlayerRecord = _registry.get_record(pid)
		if record != null:
			# Update in place rather than reassigning: record.stats carries
			# toi_seconds, which is tracked locally and absent from the wire.
			# A fresh from_array() object would reset it to zero every packet.
			if record.stats == null:
				record.stats = PlayerStats.new()
			record.stats.update_from_array(
					data.slice(i + 1, i + STATS_PLAYER_RECORD_SIZE))
			record.awaits_stats = false
		i += STATS_PLAYER_RECORD_SIZE
	_state_machine.team_shots[0] = data[i]
	_state_machine.team_shots[1] = data[i + 1]
	_state_machine.power_plays[0] = data[i + 2]
	_state_machine.power_plays[1] = data[i + 3]
	_state_machine.power_play_goals[0] = data[i + 4]
	_state_machine.power_play_goals[1] = data[i + 5]
	i += _STATS_TEAM_FIELDS
	while _state_machine.period_scores[0].size() < num_periods:
		_state_machine.period_scores[0].append(0)
		_state_machine.period_scores[1].append(0)
	for team_id: int in 2:
		for p: int in num_periods:
			_state_machine.period_scores[team_id][p] = data[i]
			i += 1
	shots_on_goal_changed.emit(
			_state_machine.team_shots[0], _state_machine.team_shots[1])


# ── Quantization helpers ──────────────────────────────────────────────────────

# Skater: SKATER_STATE_BYTES (60) bytes
# Offsets: pos(0..4) vel(5..10) blade(11..16) top_hand(17..22)
#          facing(23..24) ubrot(25..26) fav(27..28) ubav(29..30) lp_ts(31..34)
#          flags(35) charge(36) stagger(37) knockdown(38) intent(39)
#          tilt(40..43) tilt_vel(44..47) torso(48..51) posture(52..53) recoil(54)
#          stick_check(55) body_state(56) check_drive(57) fight(58) shot(59)
# Writes the skater block into `b` at `o`, returning the next offset. Godot 4
# passes Packed arrays to functions BY REFERENCE, so these writes land in the
# caller's buffer — that is what lets the hot path fill one pre-sized packet
# instead of allocating a block per actor.
static func _write_skater_quantized(b: PackedByteArray, o: int, s: SkaterNetworkState) -> int:
	b.encode_s16(o, clampi(roundi(s.position.x * 100.0), -32768, 32767)); o += 2
	b.encode_s8(o, clampi(roundi(s.position.y * 100.0), -128, 127)); o += 1
	b.encode_s16(o, clampi(roundi(s.position.z * 100.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.velocity.x * 50.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.velocity.y * 50.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.velocity.z * 50.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.blade_position.x * 100.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.blade_position.y * 100.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.blade_position.z * 100.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.top_hand_position.x * 100.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.top_hand_position.y * 100.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.top_hand_position.z * 100.0), -32768, 32767)); o += 2
	var angle: float = atan2(s.facing.x, s.facing.y)
	if angle < 0.0:
		angle += TAU
	b.encode_u16(o, roundi(angle / TAU * 65535.0) & 0xFFFF); o += 2
	b.encode_s16(o, clampi(roundi(s.upper_body_rotation_y / PI * 32767.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.facing_angular_velocity / (PI * 10.0) * 32767.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.upper_body_angular_velocity / (PI * 10.0) * 32767.0), -32768, 32767)); o += 2
	b.encode_u32(o, roundi(maxf(s.last_processed_host_timestamp, 0.0) * Constants.TIME_WIRE_SCALE)); o += 4
	# Flags byte: bits 0-1 elevation_level (0..2), bit 2 ghost, bit 3 blade_up,
	# bit 4 stick_tied (v71), bits 5-7 spare.
	var flags: int = clampi(s.elevation_level, 0, 3) \
			| (0x04 if s.is_ghost else 0) \
			| (0x08 if s.blade_up else 0) \
			| (0x10 if s.stick_tied else 0)
	b.encode_u8(o, flags); o += 1
	b.encode_u8(o, clampi(roundi(s.shot_charge * 255.0), 0, 255)); o += 1
	# Body-check stagger seconds remaining, u8 @ 0.01 s (0..2.55 s covers
	# stagger_max_seconds 1.0 plus the rocked band's 0.8 with headroom). Without it the client victim's
	# predicted stagger is wiped to 0 on the next reconcile — full-thrust replay
	# vs the host's penalised sim, a reconcile storm for the whole stagger window.
	b.encode_u8(o, clampi(roundi(s.stagger_timer * 100.0), 0, 255)); o += 1
	# Body-check knockdown seconds remaining, u8 @ 0.01 s (0..2.55 s covers the
	# longest window, ~2.3 s of fall, lie and get-up; test_body_check_rules holds it). Same rail/reason as stagger above:
	# without it the local victim's predicted knockdown is wiped on the next reconcile.
	b.encode_u8(o, clampi(roundi(s.knockdown_timer * 100.0), 0, 255)); o += 1
	# Movement-intent byte (v15): bits [0..2] move-direction octant, bit [3]
	# moving, bit [4] brake held, bit [5] stance active (v65), bit [6] hit-commit
	# (v28, the body-check brace/delivery signal), bit [7] blade side (v56 — which
	# face of the still puck the frozen blade addresses during a wrister aim; v82 —
	# the carry side during a carry, either through a release snap; garbage in any other shot_state). WASD is 8-way, so the octant quantization is lossless; the
	# gait reads intent (glide / crossover anticipation / brake-gated hockey
	# stop / stance) on client-rendered remotes from this.
	var intent: int = 0
	if s.move_intent.length_squared() > 0.0025:
		var oct: int = wrapi(roundi(atan2(s.move_intent.x, s.move_intent.y) / (PI / 4.0)), 0, 8)
		intent = oct | 0x08
	if s.brake_intent:
		intent |= 0x10
	if s.stance_active:
		intent |= 0x20
	if s.hit_committed:
		intent |= 0x40
	if s.blade_side > 0:
		intent |= 0x80
	b.encode_u8(o, intent); o += 1
	# Balance lean (v61), s16 @ π/32767 rad per axis — the lean stays under 20°,
	# and every machine must place the UpperBody frame the blade is local to
	# from the same value — and its spring rate, s16 @ 20/32767 rad/s.
	b.encode_s16(o, clampi(roundi(s.balance_tilt.x / PI * 32767.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.balance_tilt.y / PI * 32767.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.balance_tilt_vel.x / _TILT_VEL_RANGE * 32767.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.balance_tilt_vel.y / _TILT_VEL_RANGE * 32767.0), -32768, 32767)); o += 2
	# Torso lean (v62), s16 @ π/32767 rad: UpperBody's tilt, which the local
	# blade hangs under.
	b.encode_s16(o, clampi(roundi(s.torso_lean.x / PI * 32767.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.torso_lean.y / PI * 32767.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.posture_lean / PI * 32767.0), -32768, 32767)); o += 2
	# Recoil direction (v63) as a bearing off backward (+y), 1.4° a step: the reel
	# peaks near 13°, so a half step tilts the torso by well under 0.2°.
	b.encode_u8(o, posmod(roundi(atan2(s.recoil_dir.x, s.recoil_dir.y) / TAU * 256.0), 256)); o += 1
	b.encode_u8(o, StickCheckRules.pack(s.stick_check_phase, s.stick_check_elapsed)); o += 1
	b.encode_u8(o, (0x01 if s.boxed else 0) | (0x04 if s.diving else 0)
			| (0x08 if s.slapshot_pinned else 0)
			| ((s.fight_role & 0x03) << 4) | (0x40 if s.stumbling else 0)
			| (0x02 if s.hip_flip != FacingRules.Flip.NONE else 0)
			| (0x80 if s.hip_flip == FacingRules.Flip.FORWARD else 0)); o += 1
	b.encode_u8(o, CheckDriveRules.pack(s.check_drive_phase, s.check_drive_elapsed)); o += 1
	b.encode_u8(o, (s.fight_grip & 0x03) | ((s.fight_punch_side & 0x01) << 2)
			| (clampi(roundi(s.fight_rattle * 10.0), 0, 31) << 3)); o += 1
	b.encode_u8(o, (s.shot_state & 0x0F)
			| (clampi(s.snap_ticks_left, 0, ReleaseSnap.MAX_TICKS) << 4)); o += 1
	return o


# Allocating wrapper: the standalone round-trip API the codec tests drive. The
# broadcast path writes in place through _write_skater_quantized (encode_world_state).
static func _encode_skater_quantized(s: SkaterNetworkState) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(SKATER_STATE_BYTES)
	_write_skater_quantized(b, 0, s)
	return b


# The exact encode→decode round trip of the v15 move-intent octant above, as a
# standalone value transform. The host-side claim rewind runs it on the raw
# buffered intent before forward-integrating, so the host integrates the
# SAME vector clients decoded off the wire: human WASD is 8-way (lossless), but
# bot steering intents are analog — un-quantized they'd diverge from the octant
# unit vector every client rendered (direction off by up to 22.5°, magnitude
# inflated to 1.0). Keep in lockstep with the encoder/decoder above.
static func quantize_move_intent(v: Vector2) -> Vector2:
	if v.length_squared() <= 0.0025:
		return Vector2.ZERO
	var a: float = float(wrapi(roundi(atan2(v.x, v.y) / (PI / 4.0)), 0, 8)) * (PI / 4.0)
	return Vector2(sin(a), cos(a))


# `offset` mirrors _write_skater_quantized: the packet decodes in place at a
# cursor rather than being sliced into a per-actor copy first (~600 throwaway
# PackedByteArrays/s across skaters, puck and goalies at the broadcast rate).
static func _decode_skater_quantized(b: PackedByteArray, offset: int = 0) -> SkaterNetworkState:
	if b.size() < offset + SKATER_STATE_BYTES:
		push_warning("WorldStateCodec: truncated skater block (%d bytes)" % (b.size() - offset))
		return SkaterNetworkState.new()
	var s := SkaterNetworkState.new()
	var o: int = offset
	s.position.x = b.decode_s16(o) / 100.0; o += 2
	s.position.y = b.decode_s8(o) / 100.0; o += 1
	s.position.z = b.decode_s16(o) / 100.0; o += 2
	s.velocity.x = b.decode_s16(o) / 50.0; o += 2
	s.velocity.y = b.decode_s16(o) / 50.0; o += 2
	s.velocity.z = b.decode_s16(o) / 50.0; o += 2
	s.blade_position.x = b.decode_s16(o) / 100.0; o += 2
	s.blade_position.y = b.decode_s16(o) / 100.0; o += 2
	s.blade_position.z = b.decode_s16(o) / 100.0; o += 2
	s.top_hand_position.x = b.decode_s16(o) / 100.0; o += 2
	s.top_hand_position.y = b.decode_s16(o) / 100.0; o += 2
	s.top_hand_position.z = b.decode_s16(o) / 100.0; o += 2
	var angle: float = b.decode_u16(o) / 65535.0 * TAU; o += 2
	s.facing = Vector2(sin(angle), cos(angle))
	s.upper_body_rotation_y = b.decode_s16(o) / 32767.0 * PI; o += 2
	s.facing_angular_velocity = b.decode_s16(o) / 32767.0 * (PI * 10.0); o += 2
	s.upper_body_angular_velocity = b.decode_s16(o) / 32767.0 * (PI * 10.0); o += 2
	s.last_processed_host_timestamp = float(b.decode_u32(o)) / Constants.TIME_WIRE_SCALE; o += 4
	var flags: int = b.decode_u8(o); o += 1
	s.elevation_level = flags & 0x3
	s.is_ghost = (flags & 0x04) != 0
	s.blade_up = (flags & 0x08) != 0
	s.stick_tied = (flags & 0x10) != 0
	s.shot_charge = b.decode_u8(o) / 255.0; o += 1
	s.stagger_timer = b.decode_u8(o) / 100.0; o += 1
	s.knockdown_timer = b.decode_u8(o) / 100.0; o += 1
	var intent: int = b.decode_u8(o)
	if intent & 0x08:
		var a: float = float(intent & 0x07) * (PI / 4.0)
		s.move_intent = Vector2(sin(a), cos(a))
	else:
		s.move_intent = Vector2.ZERO
	s.brake_intent = (intent & 0x10) != 0
	s.stance_active = (intent & 0x20) != 0
	s.hit_committed = (intent & 0x40) != 0
	s.blade_side = 1 if (intent & 0x80) != 0 else -1
	o += 1
	s.balance_tilt.x = b.decode_s16(o) / 32767.0 * PI; o += 2
	s.balance_tilt.y = b.decode_s16(o) / 32767.0 * PI; o += 2
	s.balance_tilt_vel.x = b.decode_s16(o) / 32767.0 * _TILT_VEL_RANGE; o += 2
	s.balance_tilt_vel.y = b.decode_s16(o) / 32767.0 * _TILT_VEL_RANGE; o += 2
	s.torso_lean.x = b.decode_s16(o) / 32767.0 * PI; o += 2
	s.torso_lean.y = b.decode_s16(o) / 32767.0 * PI; o += 2
	s.posture_lean = b.decode_s16(o) / 32767.0 * PI; o += 2
	var recoil_bearing: float = b.decode_u8(o) / 256.0 * TAU; o += 1
	s.recoil_dir = Vector2(sin(recoil_bearing), cos(recoil_bearing))
	var stick_check: int = b.decode_u8(o); o += 1
	s.stick_check_phase = StickCheckRules.unpack_phase(stick_check)
	s.stick_check_elapsed = StickCheckRules.unpack_elapsed(stick_check)
	var lock: int = b.decode_u8(o); o += 1
	s.boxed = (lock & 0x01) != 0
	s.diving = (lock & 0x04) != 0
	s.slapshot_pinned = (lock & 0x08) != 0
	var fight: int = (lock >> 4) & 0x03
	s.fight_role = fight if fight <= FightRules.Role.FIGHTING else FightRules.Role.NONE
	s.stumbling = (lock & 0x40) != 0
	if (lock & 0x02) != 0:
		s.hip_flip = FacingRules.Flip.FORWARD if (lock & 0x80) != 0 else FacingRules.Flip.BACKWARD
	var check_drive: int = b.decode_u8(o); o += 1
	s.check_drive_phase = CheckDriveRules.unpack_phase(check_drive)
	s.check_drive_elapsed = CheckDriveRules.unpack_elapsed(check_drive)
	var fight_hands: int = b.decode_u8(o); o += 1
	s.fight_grip = fight_hands & 0x03
	s.fight_punch_side = (fight_hands >> 2) & 0x01
	s.fight_rattle = float((fight_hands >> 3) & 0x1F) / 10.0
	var shot: int = b.decode_u8(o)
	s.shot_state = shot & 0x0F
	s.snap_ticks_left = shot >> 4
	return s


# Puck: 12 bytes (pos + vel only; carrier index handled separately in encode/decode_world_state)
# Offsets: pos(0..5) vel(6..11)
# Offset writer (see _write_skater_quantized). Writes the 12 B pos+vel block;
# the trailing carrier_idx byte is written by encode_world_state.
static func _write_puck_quantized(b: PackedByteArray, o: int, s: PuckNetworkState) -> int:
	b.encode_s16(o, clampi(roundi(s.position.x * 100.0), -32768, 32767)); o += 2
	# s16 (not s8) on Y: elevated/saucer shots exceed the s8 ±1.27 m range and
	# would clip flat on the wire. s16 @1cm covers the puck's ~3 m max_height.
	b.encode_s16(o, clampi(roundi(s.position.y * 100.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.position.z * 100.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.velocity.x * 50.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.velocity.y * 50.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.velocity.z * 50.0), -32768, 32767)); o += 2
	return o


# Allocating wrapper for the codec tests (see _encode_skater_quantized).
static func _encode_puck_quantized(s: PuckNetworkState) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(12)
	_write_puck_quantized(b, 0, s)
	return b


static func _decode_puck_quantized(b: PackedByteArray, offset: int = 0) -> PuckNetworkState:
	if b.size() < offset + 12:
		push_warning("WorldStateCodec: truncated puck block (%d bytes)" % (b.size() - offset))
		return PuckNetworkState.new()
	var s := PuckNetworkState.new()
	var o: int = offset
	s.position.x = b.decode_s16(o) / 100.0; o += 2
	s.position.y = b.decode_s16(o) / 100.0; o += 2
	s.position.z = b.decode_s16(o) / 100.0; o += 2
	s.velocity.x = b.decode_s16(o) / 50.0; o += 2
	s.velocity.y = b.decode_s16(o) / 50.0; o += 2
	s.velocity.z = b.decode_s16(o) / 50.0
	return s


# The release committed but still on the blade, behind the carrier index.
static func _write_release(b: PackedByteArray, o: int, s: PuckNetworkState, releaser: int) -> int:
	if s.release_ticks_left <= 0 or releaser == 0xFF:
		b.encode_u8(o + 1, 0xFF)
		return o + RELEASE_BYTES
	b.encode_u8(o, mini(s.release_ticks_left, ReleaseSnap.MAX_TICKS)
			| (0x10 if s.release_is_slapper else 0))
	b.encode_u8(o + 1, releaser)
	b.encode_s16(o + 2, clampi(roundi(s.release_position.x * 100.0), -32768, 32767))
	b.encode_s16(o + 4, clampi(roundi(s.release_position.y * 100.0), -32768, 32767))
	b.encode_s16(o + 6, clampi(roundi(s.release_velocity.x * 50.0), -32768, 32767))
	b.encode_s16(o + 8, clampi(roundi(s.release_velocity.y * 50.0), -32768, 32767))
	b.encode_s16(o + 10, clampi(roundi(s.release_velocity.z * 50.0), -32768, 32767))
	return o + RELEASE_BYTES


static func _read_release(b: PackedByteArray, o: int, s: PuckNetworkState,
		peers: Array[int]) -> int:
	s.releaser_peer_id = _peer_at(peers, b.decode_u8(o + 1))
	if s.releaser_peer_id == -1:
		return o + RELEASE_BYTES
	var head: int = b.decode_u8(o)
	s.release_ticks_left = head & 0x0F
	s.release_is_slapper = (head & 0x10) != 0
	s.release_position = Vector2(b.decode_s16(o + 2) / 100.0, b.decode_s16(o + 4) / 100.0)
	s.release_velocity = Vector3(b.decode_s16(o + 6) / 50.0, b.decode_s16(o + 8) / 50.0,
			b.decode_s16(o + 10) / 50.0)
	return o + RELEASE_BYTES


# A peer as its place in the packet's skater list, 0xFF for none.
func _wire_peer_index(peer_id: int) -> int:
	var idx: int = _peers_scratch.find(peer_id) if peer_id != -1 else -1
	return idx if idx >= 0 else 0xFF


static func _peer_at(peers: Array[int], idx: int) -> int:
	return -1 if idx == 0xFF or idx >= peers.size() else peers[idx]


# The puck block's ground position alone, for the skaters decoded ahead of it.
static func _decode_puck_xz(b: PackedByteArray, offset: int) -> Vector2:
	return Vector2(b.decode_s16(offset) / 100.0, b.decode_s16(offset + 4) / 100.0)


static func _fill_pin_offset(s: SkaterNetworkState, puck_xz: Vector2) -> void:
	s.slapshot_pin_offset = puck_xz - Vector2(s.position.x, s.position.z)


# Goalie: the 12-byte root, then his pose. See top-of-file layout comment.
# Root offsets: pos_x(0..1) pos_z(2..3) rot_y(4..5) state(6) fho(7) vel_x(8..9) vel_z(10..11)
# Offset writer (see _write_skater_quantized).
static func _write_goalie_quantized(b: PackedByteArray, o: int, s: GoalieNetworkState) -> int:
	b.encode_s16(o, clampi(roundi(s.position_x * 100.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.position_z * 100.0), -32768, 32767)); o += 2
	# Wrap into (-PI, PI] BEFORE quantizing: the -Z goalie's facing lerps around
	# base angle PI up to ~4.36 rad, which a raw clamp would pin flat at PI —
	# rendering that goalie dead-straight on every turn one way.
	b.encode_s16(o, clampi(roundi(wrapf(s.rotation_y, -PI, PI) / PI * 32767.0), -32768, 32767)); o += 2
	b.encode_u8(o, s.state_enum); o += 1
	b.encode_u8(o, clampi(roundi(s.five_hole_openness * 255.0), 0, 255)); o += 1
	b.encode_s16(o, clampi(roundi(s.velocity_x * 50.0), -32768, 32767)); o += 2
	b.encode_s16(o, clampi(roundi(s.velocity_z * 50.0), -32768, 32767)); o += 2
	KeeperPoseCodec.write(s.pose, b, o)
	return o + KeeperPoseCodec.SIZE


# Allocating wrapper for the codec tests (see _encode_skater_quantized).
static func _encode_goalie_quantized(s: GoalieNetworkState) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(GOALIE_BLOCK_SIZE)
	_write_goalie_quantized(b, 0, s)
	return b


static func _decode_goalie_quantized(b: PackedByteArray, offset: int = 0) -> GoalieNetworkState:
	if b.size() < offset + GOALIE_BLOCK_SIZE:
		push_warning("WorldStateCodec: truncated goalie block (%d bytes)" % (b.size() - offset))
		return GoalieNetworkState.new()
	var s := GoalieNetworkState.new()
	var o: int = offset
	s.position_x = b.decode_s16(o) / 100.0; o += 2
	s.position_z = b.decode_s16(o) / 100.0; o += 2
	s.rotation_y = b.decode_s16(o) / 32767.0 * PI; o += 2
	s.state_enum = b.decode_u8(o); o += 1
	s.five_hole_openness = b.decode_u8(o) / 255.0; o += 1
	s.velocity_x = b.decode_s16(o) / 50.0; o += 2
	s.velocity_z = b.decode_s16(o) / 50.0; o += 2
	KeeperPoseCodec.read(b, o, s.pose)
	return s


