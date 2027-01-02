extends GutTest

# WorldStateCodec — round-trip serialization tests.
# World-state encode/decode uses live controllers and scene actors, so
# those aren't covered here. Stats are pure Array<->Dictionary conversions
# and fully testable.

var codec: WorldStateCodec
var registry: PlayerRegistry
var sm: GameStateMachine


func before_each() -> void:
	sm = GameStateMachine.new()
	registry = PlayerRegistry.new()
	codec = WorldStateCodec.new()
	# Puck / controller / goalie getters aren't needed for stats tests.
	codec.setup(registry, sm, Callable(), Callable(), Callable(), null)


func _add_player(peer_id: int, team_id: int, g: int = 0, a: int = 0, sog: int = 0, hits: int = 0, blk: int = 0) -> PlayerRecord:
	var team := Team.new()
	team.team_id = team_id
	var record := PlayerRecord.new(peer_id, 0, false, team)
	record.stats = PlayerStats.new()
	record.stats.goals         = g
	record.stats.assists       = a
	record.stats.shots_on_goal = sog
	record.stats.hits          = hits
	record.stats.shots_blocked = blk
	registry._players[peer_id] = record
	return record


# ── Stats round-trip ─────────────────────────────────────────────────────────

func test_stats_round_trip_preserves_per_player_counters() -> void:
	_add_player(10, 0, 2, 1, 5, 3, 2)
	_add_player(11, 1, 0, 0, 4, 1, 7)
	sm.team_shots[0] = 5
	sm.team_shots[1] = 4
	sm.period_scores[0][0] = 2
	sm.period_scores[1][0] = 0

	var encoded: Array = codec.encode_stats()

	# Fresh registry + state machine, then decode into them
	sm.team_shots[0] = 0
	sm.team_shots[1] = 0
	registry._players[10].stats = PlayerStats.new()
	registry._players[11].stats = PlayerStats.new()
	sm.period_scores[0][0] = 0
	sm.period_scores[1][0] = 0

	codec.decode_stats(encoded)

	assert_eq(registry._players[10].stats.goals, 2)
	assert_eq(registry._players[10].stats.assists, 1)
	assert_eq(registry._players[10].stats.shots_on_goal, 5)
	assert_eq(registry._players[10].stats.hits, 3)
	assert_eq(registry._players[10].stats.shots_blocked, 2)
	assert_eq(registry._players[11].stats.shots_on_goal, 4)
	assert_eq(registry._players[11].stats.shots_blocked, 7)
	assert_eq(sm.team_shots[0], 5)
	assert_eq(sm.team_shots[1], 4)
	assert_eq(sm.period_scores[0][0], 2)
	assert_eq(sm.period_scores[1][0], 0)


func test_stats_round_trip_carries_each_teams_power_plays() -> void:
	_add_player(10, 0, 2, 1, 5, 3, 2)
	sm.power_plays = [3, 1]
	sm.power_play_goals = [2, 0]
	sm.period_scores[0][0] = 2
	var encoded: Array = codec.encode_stats()
	sm.power_plays = [0, 0]
	sm.power_play_goals = [0, 0]
	sm.period_scores[0][0] = 0
	codec.decode_stats(encoded)
	assert_eq(sm.power_plays, [3, 1])
	assert_eq(sm.power_play_goals, [2, 0])
	assert_eq(sm.period_scores[0][0], 2, "the footer behind them still lines up")


func test_decode_stats_preserves_locally_tracked_toi() -> void:
	# Regression: TOI is tracked locally per-peer and never crosses the wire.
	# Decoding must update the existing stats object in place, not replace it,
	# or a client's accumulated time-on-ice is wiped to zero on every packet.
	_add_player(10, 0, 1, 0, 2, 0, 0)
	var encoded: Array = codec.encode_stats()
	# Client has been accumulating TOI locally between packets.
	registry._players[10].stats.toi_seconds = 42.5
	codec.decode_stats(encoded)
	assert_eq(registry._players[10].stats.toi_seconds, 42.5,
			"decode_stats must not reset locally tracked toi_seconds")
	assert_eq(registry._players[10].stats.shots_on_goal, 2,
			"wire counters still apply through the in-place update")


func test_decode_stats_skips_unknown_peer_ids() -> void:
	_add_player(10, 0, 1, 0, 0, 0)
	var encoded: Array = codec.encode_stats()
	# Drop the known player; decode should no-op on missing peer_id but still
	# apply team_shots/period_scores afterwards.
	registry._players.erase(10)
	codec.decode_stats(encoded)
	# Team shots/period_scores are at the tail — they should land regardless.
	assert_eq(sm.team_shots[0], 0)
	assert_eq(sm.team_shots[1], 0)


func test_decode_stats_emits_shots_on_goal_signal() -> void:
	_add_player(10, 0)
	sm.team_shots[0] = 3
	sm.team_shots[1] = 1
	var encoded: Array = codec.encode_stats()
	watch_signals(codec)
	codec.decode_stats(encoded)
	assert_signal_emitted_with_parameters(codec, "shots_on_goal_changed", [3, 1])


# ── Wire-format tail sentinel ─────────────────────────────────────────────────

func test_encode_stats_ends_with_num_periods_sentinel() -> void:
	_add_player(10, 0)
	var encoded: Array = codec.encode_stats()
	assert_eq(encoded[-1], sm.period_scores[0].size(),
			"trailing sentinel encodes the period count")


# ── Goalie round-trip: the root and the keeper's pose ────────────────────────

func _make_goalie_state() -> GoalieNetworkState:
	var s := GoalieNetworkState.new()
	s.position_x = 1.23
	s.position_z = -25.47
	s.rotation_y = 0.42
	s.state_enum = 3
	s.five_hole_openness = 0.65
	s.velocity_x = -2.1
	s.velocity_z = 1.7
	KeeperPoses.rvh(s.pose, 1.0)
	s.pose.glove_hand = Vector3(-0.6, 1.55, -0.1)
	s.pose.glove_from_chest = false
	return s


func test_goalie_round_trip_preserves_fields_within_quantization() -> void:
	var orig := _make_goalie_state()
	var encoded: PackedByteArray = WorldStateCodec._encode_goalie_quantized(orig)
	assert_eq(encoded.size(), WorldStateCodec.GOALIE_BLOCK_SIZE,
			"encoded block matches declared size")
	var decoded: GoalieNetworkState = WorldStateCodec._decode_goalie_quantized(encoded)
	# Root: position s16@1cm, rot_y s16@π/32767, fho u8, vel s16@0.02m/s
	assert_almost_eq(decoded.position_x, orig.position_x, 0.011)
	assert_almost_eq(decoded.position_z, orig.position_z, 0.011)
	assert_almost_eq(decoded.rotation_y, orig.rotation_y, 0.001)
	assert_eq(decoded.state_enum, orig.state_enum)
	assert_almost_eq(decoded.five_hole_openness, orig.five_hole_openness, 0.005)
	assert_almost_eq(decoded.velocity_x, orig.velocity_x, 0.025)
	assert_almost_eq(decoded.velocity_z, orig.velocity_z, 0.025)
	# The pose (KeeperPoseCodec): positions at a millimetre, directions at a
	# hundredth per component, angles at π/32767.
	var p: KeeperPose = decoded.pose
	assert_almost_eq(p.pelvis, orig.pose.pelvis, Vector3.ONE * 0.0006)
	assert_almost_eq(p.pelvis_rot, orig.pose.pelvis_rot, Vector3.ONE * 0.0002)
	for i: int in 2:
		assert_almost_eq(p.legs[i].ankle, orig.pose.legs[i].ankle, Vector3.ONE * 0.0006)
		assert_almost_eq(p.legs[i].knee, orig.pose.legs[i].knee, Vector3.ONE * 0.0006)
		assert_almost_eq(p.legs[i].shin_front, orig.pose.legs[i].shin_front, Vector3.ONE * 0.006)
		assert_eq(p.legs[i].knee_pinned, orig.pose.legs[i].knee_pinned)
		assert_eq(p.legs[i].foot_mode, orig.pose.legs[i].foot_mode)
	assert_almost_eq(p.glove_hand, orig.pose.glove_hand, Vector3.ONE * 0.0006,
			"the glove above the crossbar comes back where it was")
	assert_almost_eq(p.blade_center, orig.pose.blade_center, Vector3.ONE * 0.0006)
	assert_almost_eq(p.blade_yaw, orig.pose.blade_yaw, 0.0002)


func test_goalie_zero_state_round_trips() -> void:
	# Rest state — confirms quantization handles zero inputs without truncation
	# artifacts.
	var orig := GoalieNetworkState.new()
	orig.pose.pelvis = Vector3.ZERO
	var encoded: PackedByteArray = WorldStateCodec._encode_goalie_quantized(orig)
	var decoded: GoalieNetworkState = WorldStateCodec._decode_goalie_quantized(encoded)
	assert_eq(decoded.position_x, 0.0)
	assert_eq(decoded.pose.pelvis, Vector3.ZERO)
	assert_eq(decoded.pose.blocker_grip, Vector3.ZERO)
	assert_eq(decoded.pose.blade_yaw, 0.0)


# ── Puck wire block: pos + vel (carrier handled separately) ───────────────────

func test_puck_round_trip_preserves_elevated_y() -> void:
	# Y on the wire is s16 (not s8): an elevated/saucer shot above the old s8
	# ±1.27 m range must survive the round-trip instead of clipping flat.
	var orig := PuckNetworkState.new()
	orig.position = Vector3(12.3, 2.5, -8.7)
	orig.velocity = Vector3(18.0, 4.0, -22.5)
	var encoded: PackedByteArray = WorldStateCodec._encode_puck_quantized(orig)
	assert_eq(encoded.size(), 12, "puck pos+vel block is 12 bytes")
	var decoded: PuckNetworkState = WorldStateCodec._decode_puck_quantized(encoded)
	# Position s16@1cm, velocity s16@0.02m/s.
	assert_almost_eq(decoded.position.x, orig.position.x, 0.011)
	assert_almost_eq(decoded.position.y, orig.position.y, 0.011)  # would clip to 1.27 under s8
	assert_almost_eq(decoded.position.z, orig.position.z, 0.011)
	assert_almost_eq(decoded.velocity.x, orig.velocity.x, 0.021)
	assert_almost_eq(decoded.velocity.y, orig.velocity.y, 0.021)
	assert_almost_eq(decoded.velocity.z, orig.velocity.z, 0.021)


# ── Skater flags: elevation_level | ghost | blade_up, and the shot byte ───────
# The first three share the flags byte and shot_state the shot byte. This exercises every combination so a new
# bit can't silently clobber a neighbour.

func test_skater_flags_round_trip_all_combinations() -> void:
	for shot_state: int in [0, 3, 6]:
		for elevation_level: int in [0, 1, 2]:
			for ghost: bool in [false, true]:
				for blade_up: bool in [false, true]:
					var s := SkaterNetworkState.new()
					s.shot_state      = shot_state
					s.elevation_level = elevation_level
					s.is_ghost        = ghost
					s.blade_up        = blade_up
					var enc: PackedByteArray = WorldStateCodec._encode_skater_quantized(s)
					var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(enc)
					var ctx := "shot=%d elev=%d ghost=%s up=%s" % [shot_state, elevation_level, ghost, blade_up]
					assert_eq(dec.shot_state, shot_state, ctx)
					assert_eq(dec.elevation_level, elevation_level, ctx)
					assert_eq(dec.is_ghost, ghost, ctx)
					assert_eq(dec.blade_up, blade_up, ctx)


func test_skater_move_intent_round_trips_all_octants() -> void:
	# The intent byte (v15) quantizes the WASD vector to 8 directions —
	# lossless for keyboard input. Every octant + brake + stance (v65) + idle
	# round-trips, and the flag bits can't clobber each other.
	for oct: int in range(8):
		var a: float = float(oct) * (PI / 4.0)
		var s := SkaterNetworkState.new()
		s.move_intent = Vector2(sin(a), cos(a))
		s.brake_intent = (oct % 2 == 0)
		s.stance_active = (oct % 3 == 0)
		s.hit_committed = (oct % 2 == 1)  # v28 bit [6]; interleaved so it can't alias brake/stance
		s.blade_side = 1 if oct % 3 == 1 else -1  # v56 bit [7]
		var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
				WorldStateCodec._encode_skater_quantized(s))
		assert_almost_eq(dec.move_intent.x, s.move_intent.x, 0.001, "octant %d x" % oct)
		assert_almost_eq(dec.move_intent.y, s.move_intent.y, 0.001, "octant %d y" % oct)
		assert_eq(dec.brake_intent, s.brake_intent, "octant %d brake" % oct)
		assert_eq(dec.stance_active, s.stance_active, "octant %d stance" % oct)
		assert_eq(dec.hit_committed, s.hit_committed, "octant %d hit-commit" % oct)
		assert_eq(dec.blade_side, s.blade_side,
				"octant %d wrister address" % oct)


func test_quantize_move_intent_matches_wire_round_trip() -> void:
	# quantize_move_intent is the standalone form of the v15 intent octant —
	# the host-side stage-3 claim rewind runs it on raw buffered intent (bots
	# are analog) so the host integrates the same vector clients decoded. Pin
	# it to the REAL encode→decode transform across octant-aligned, analog
	# off-octant, sub-unit, and deadzone inputs so the two can't drift apart.
	var cases: Array[Vector2] = [
		Vector2(0.0, 1.0), Vector2(1.0, 0.0), Vector2(-1.0, 0.0), Vector2(0.0, -1.0),
		Vector2(1.0, 1.0).normalized(),
		Vector2(0.3, 0.9),      # analog, off-octant — snaps to nearest octant unit
		Vector2(-0.7, 0.2),     # analog, off-octant
		Vector2(0.2, 0.2),      # sub-unit but above deadzone
		Vector2(0.03, 0.02),    # inside deadzone -> ZERO
		Vector2.ZERO,
	]
	for v: Vector2 in cases:
		var s := SkaterNetworkState.new()
		s.move_intent = v
		var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
				WorldStateCodec._encode_skater_quantized(s))
		var q: Vector2 = WorldStateCodec.quantize_move_intent(v)
		assert_almost_eq(q.x, dec.move_intent.x, 0.0001, "%s x" % v)
		assert_almost_eq(q.y, dec.move_intent.y, 0.0001, "%s y" % v)


func test_skater_idle_intent_round_trips_zero() -> void:
	var s := SkaterNetworkState.new()
	s.move_intent = Vector2.ZERO
	s.brake_intent = true
	s.stance_active = true
	var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
			WorldStateCodec._encode_skater_quantized(s))
	assert_eq(dec.move_intent, Vector2.ZERO)
	assert_true(dec.brake_intent)
	assert_true(dec.stance_active)


# The balance lean places the UpperBody frame the wire's blade and hand are
# local to, so a receiver must land on the sender's lean to the wire's precision.
func test_skater_balance_lean_round_trips() -> void:
	for tilt: Vector2 in [Vector2.ZERO, Vector2(0.52, -0.31), Vector2(-0.52, 0.52)]:
		var s := SkaterNetworkState.new()
		s.balance_tilt = tilt
		s.balance_tilt_vel = Vector2(-tilt.y, tilt.x) * 9.0
		s.blade_side = -1  # the byte before it, so an offset slip shows
		var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
				WorldStateCodec._encode_skater_quantized(s))
		assert_almost_eq(dec.balance_tilt.x, tilt.x, 1e-4, "lean x %s" % tilt)
		assert_almost_eq(dec.balance_tilt.y, tilt.y, 1e-4, "lean z %s" % tilt)
		assert_almost_eq(dec.balance_tilt_vel.x, s.balance_tilt_vel.x, 1e-3, "rate x %s" % tilt)
		assert_almost_eq(dec.balance_tilt_vel.y, s.balance_tilt_vel.y, 1e-3, "rate z %s" % tilt)
		assert_eq(dec.blade_side, -1, "the intent byte is untouched")


# The torso's tilt is the rest of the frame the wire's blade is local to.
func test_skater_torso_lean_round_trips() -> void:
	for lean: Vector2 in [Vector2.ZERO, Vector2(-0.35, 0.2), Vector2(0.6, -0.4)]:
		var s := SkaterNetworkState.new()
		s.torso_lean = lean
		s.posture_lean = -lean.x * 0.5
		s.balance_tilt_vel = Vector2(-7.0, 3.0)  # the field before it
		var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
				WorldStateCodec._encode_skater_quantized(s))
		assert_almost_eq(dec.torso_lean.x, lean.x, 1e-4, "reach pitch %s" % lean)
		assert_almost_eq(dec.torso_lean.y, lean.y, 1e-4, "reach roll %s" % lean)
		assert_almost_eq(dec.posture_lean, s.posture_lean, 1e-4, "posture %s" % lean)
		assert_almost_eq(dec.balance_tilt_vel.y, 3.0, 1e-3, "the lean's rate is untouched")


# One byte of bearing: within half a step (TAU / 512) of the sent direction, and
# the untouched default (backward) is exact.
func test_skater_recoil_dir_round_trips() -> void:
	for dir: Vector2 in [Vector2(0.0, 1.0), Vector2(0.0, -1.0), Vector2(1.0, 0.0),
			Vector2(-0.6, 0.8), Vector2(0.28, -0.96)]:
		var s := SkaterNetworkState.new()
		s.recoil_dir = dir
		s.posture_lean = -0.3  # the field before it
		var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
				WorldStateCodec._encode_skater_quantized(s))
		assert_lt(absf(dec.recoil_dir.angle_to(dir)), TAU / 512.0 + 1e-6, "bearing %s" % dir)
		assert_almost_eq(dec.recoil_dir.length(), 1.0, 1e-6, "unit %s" % dir)
		assert_almost_eq(dec.posture_lean, -0.3, 1e-4, "the posture is untouched")
	var blank: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
			WorldStateCodec._encode_skater_quantized(SkaterNetworkState.new()))
	assert_eq(blank.recoil_dir, Vector2(0.0, 1.0), "backward survives exactly")


# ── decode_for_replay: side-effect-free world-state decode ────────────────────
# The replay viewer / goal-replay driver decode packets through decode_for_replay
# instead of decode_world_state precisely because it must NOT mutate the live
# state machine. These build a world-state buffer by hand (the live encoder pulls
# from live scene controllers, untestable headless) using the same documented
# layout and the static quantizers the round-trip tests above already validate.

func _append_s32(buf: PackedByteArray, v: int) -> void:
	var t := PackedByteArray()
	t.resize(4)
	t.encode_s32(0, v)
	buf.append_array(t)


# skaters: Array of { id: int, state: SkaterNetworkState } in wire order.
# carrier_idx is the raw on-wire byte (0xFF = no carrier).
func _build_ws(
		host_ts: float,
		skaters: Array,
		puck: PuckNetworkState,
		carrier_idx: int,
		goalies: Array,
		game_state: Dictionary) -> PackedByteArray:
	var buf := PackedByteArray()
	var header := PackedByteArray()
	header.resize(WorldStateCodec.WS_HEADER_SIZE)
	header.encode_u16(0, 1)  # ws_sequence
	header.encode_u32(2, roundi(host_ts * Constants.TIME_WIRE_SCALE))
	header.encode_u8(6, skaters.size())
	buf.append_array(header)
	for entry: Dictionary in skaters:
		_append_s32(buf, entry.id)
		buf.append_array(WorldStateCodec._encode_skater_quantized(entry.state))
		buf.append(0)  # queue_depth (ignored by replay decode)
	buf.append_array(WorldStateCodec._encode_puck_quantized(puck))  # 12 B
	buf.append(carrier_idx & 0xFF)
	var release := PackedByteArray()
	release.resize(WorldStateCodec.RELEASE_BYTES)
	WorldStateCodec._write_release(release, 0, puck, 0xFF)
	buf.append_array(release)
	buf.append(goalies.size())
	for g: GoalieNetworkState in goalies:
		buf.append_array(WorldStateCodec._encode_goalie_quantized(g))  # 43 B
	var gs := PackedByteArray()
	gs.resize(WorldStateCodec.GAME_STATE_BLOCK_SIZE)
	gs.encode_u8(0, game_state.score0)
	gs.encode_u8(1, game_state.score1)
	gs.encode_u8(2, game_state.phase)
	gs.encode_u8(3, game_state.period)
	gs.encode_u16(4, game_state.time_remaining)
	buf.append_array(gs)
	return buf


func _make_skater(x: float) -> SkaterNetworkState:
	var s := SkaterNetworkState.new()
	s.position = Vector3(x, 0.5, -x)
	s.velocity = Vector3(1.0, 0.0, -2.0)
	s.stagger_timer = 0.5
	return s


func test_decode_for_replay_round_trips_full_packet() -> void:
	var puck := PuckNetworkState.new()
	puck.position = Vector3(3.0, 0.2, -4.0)
	puck.velocity = Vector3(5.0, 0.0, 1.0)
	var goalie := _make_goalie_state()
	var buf := _build_ws(12.5,
			[{id = 10, state = _make_skater(2.0)}, {id = 11, state = _make_skater(-6.0)}],
			puck, 1, [goalie],
			{score0 = 2, score1 = 1, phase = 3, period = 2, time_remaining = 600})

	var out: Dictionary = codec.decode_for_replay(buf)

	assert_false(out.is_empty(), "valid packet decodes")
	assert_almost_eq(out.host_ts, 12.5, 0.001, "host_ts survives 0.1ms quantization")
	# Skaters keyed by peer_id, decoded poses within s16@1cm tolerance.
	assert_eq((out.skaters as Dictionary).size(), 2)
	assert_true(out.skaters.has(10) and out.skaters.has(11))
	assert_almost_eq(out.skaters[10].position.x, 2.0, 0.011)
	assert_almost_eq(out.skaters[11].position.x, -6.0, 0.011)
	# carrier_idx 1 → second decoded peer (11).
	assert_eq(out.carrier_peer_id, 11)
	# Puck + goalies.
	assert_almost_eq(out.puck.position.x, 3.0, 0.011)
	assert_eq((out.goalies as Array).size(), 1)
	assert_almost_eq(out.goalies[0].position_x, goalie.position_x, 0.011)
	# Game-state block (HUD fields) — note time_remaining rides as a raw u16.
	assert_eq(out.game_state.score0, 2)
	assert_eq(out.game_state.score1, 1)
	assert_eq(out.game_state.phase, 3)
	assert_eq(out.game_state.period, 2)
	assert_eq(out.game_state.time_remaining, 600.0)


# The pin's spot rides no bytes of its own: each skater gets where the same
# packet's puck lay off him.
func test_decode_for_replay_derives_each_pin_offset_from_the_puck() -> void:
	var puck := PuckNetworkState.new()
	puck.position = Vector3(3.0, 0.0, -4.0)
	var buf := _build_ws(1.0,
			[{id = 10, state = _make_skater(2.0)}, {id = 11, state = _make_skater(-6.0)}],
			puck, 0, [],
			{score0 = 0, score1 = 0, phase = 0, period = 1, time_remaining = 0})
	var out: Dictionary = codec.decode_for_replay(buf)
	for id: int in [10, 11]:
		var s: SkaterNetworkState = out.skaters[id]
		assert_almost_eq(s.slapshot_pin_offset,
				Vector2(3.0 - s.position.x, -4.0 - s.position.z), Vector2(0.001, 0.001),
				"skater %d: the puck off him, in the world frame" % id)


func test_decode_for_replay_no_carrier_sentinel() -> void:
	var buf := _build_ws(1.0,
			[{id = 10, state = _make_skater(1.0)}],
			PuckNetworkState.new(), 0xFF, [],
			{score0 = 0, score1 = 0, phase = 0, period = 1, time_remaining = 0})
	var out: Dictionary = codec.decode_for_replay(buf)
	assert_eq(out.carrier_peer_id, -1, "0xFF sentinel decodes to no carrier")


func test_decode_for_replay_out_of_range_carrier_idx_is_no_carrier() -> void:
	# A carrier_idx beyond the decoded peer count must not index out of bounds.
	var buf := _build_ws(1.0,
			[{id = 10, state = _make_skater(1.0)}, {id = 11, state = _make_skater(2.0)}],
			PuckNetworkState.new(), 5, [],
			{score0 = 0, score1 = 0, phase = 0, period = 1, time_remaining = 0})
	var out: Dictionary = codec.decode_for_replay(buf)
	assert_eq(out.carrier_peer_id, -1)


func test_decode_for_replay_zero_skaters_zero_goalies() -> void:
	var buf := _build_ws(2.0, [], PuckNetworkState.new(), 0xFF, [],
			{score0 = 0, score1 = 0, phase = 1, period = 1, time_remaining = 1200})
	var out: Dictionary = codec.decode_for_replay(buf)
	assert_false(out.is_empty(), "empty-roster packet still decodes puck + game state")
	assert_eq((out.skaters as Dictionary).size(), 0)
	assert_eq((out.goalies as Array).size(), 0)
	assert_eq(out.game_state.time_remaining, 1200.0)


func test_decode_for_replay_rejects_short_header() -> void:
	var buf := PackedByteArray()
	buf.resize(WorldStateCodec.WS_HEADER_SIZE - 1)
	assert_true(codec.decode_for_replay(buf).is_empty(), "sub-header buffer rejected")


func test_decode_for_replay_rejects_truncated_body() -> void:
	# Header claims 2 skaters but no body follows — the min-size guard must bail
	# before reading past the buffer.
	var buf := PackedByteArray()
	buf.resize(WorldStateCodec.WS_HEADER_SIZE)
	buf.encode_u8(6, 2)  # num_skaters
	assert_true(codec.decode_for_replay(buf).is_empty(), "truncated body rejected")


func test_decode_for_replay_rejects_overrun_goalie_count() -> void:
	# A crafted packet with a huge num_goalies but no goalie payload must be
	# refused wholesale, not partially decoded off a stale offset (the guard
	# protects the replay viewer from malformed .mreplay files).
	var buf := _build_ws(1.0, [], PuckNetworkState.new(), 0xFF, [],
			{score0 = 0, score1 = 0, phase = 0, period = 1, time_remaining = 0})
	# num_goalies sits just before the 6-byte game-state tail.
	buf.encode_u8(buf.size() - WorldStateCodec.GAME_STATE_BLOCK_SIZE - 1, 255)
	assert_true(codec.decode_for_replay(buf).is_empty(), "overrun goalie count rejected")


# ── v10 wire additions ────────────────────────────────────────────────────────

func test_skater_stick_check_round_trips_every_phase() -> void:
	for phase: int in StickCheckRules.Phase.values():
		var s := SkaterNetworkState.new()
		s.stick_check_phase = phase
		s.stick_check_elapsed = 0.1
		var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
				WorldStateCodec._encode_skater_quantized(s))
		assert_eq(dec.stick_check_phase, phase, "phase %d" % phase)
		var tol: float = 4.0 / 120.0 if phase == StickCheckRules.Phase.TIE else 0.5 / 120.0
		assert_almost_eq(dec.stick_check_elapsed, 0.1, tol, "elapsed, phase %d" % phase)


func test_skater_stick_tied_round_trips_beside_every_flag() -> void:
	for tied: bool in [false, true]:
		var s := SkaterNetworkState.new()
		s.stick_tied = tied
		s.is_ghost = true
		s.blade_up = true
		s.shot_state = 7
		s.elevation_level = 3
		var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
				WorldStateCodec._encode_skater_quantized(s))
		assert_eq(dec.stick_tied, tied)
		assert_true(dec.is_ghost and dec.blade_up, "the neighbouring bits survive")
		assert_eq(dec.shot_state, 7)
		assert_eq(dec.elevation_level, 3)


func test_the_body_state_bits_do_not_disturb_each_other() -> void:
	for bits: int in 48:
		var s := SkaterNetworkState.new()
		s.diving = bits & 1 != 0
		s.slapshot_pinned = bits & 2 != 0
		s.stumbling = bits & 4 != 0
		s.boxed = bits & 8 != 0
		s.hip_flip = (bits >> 4) as FacingRules.Flip
		s.fight_role = FightRules.Role.NONE if bits & 1 != 0 else FightRules.Role.FIGHTING
		var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
				WorldStateCodec._encode_skater_quantized(s))
		assert_eq(dec.diving, s.diving)
		assert_eq(dec.slapshot_pinned, s.slapshot_pinned)
		assert_eq(dec.stumbling, s.stumbling)
		assert_eq(dec.boxed, s.boxed)
		assert_eq(dec.hip_flip, s.hip_flip)
		assert_eq(dec.fight_role, s.fight_role)


func test_skater_check_drive_round_trips() -> void:
	for phase: int in [CheckDriveRules.Phase.IDLE, CheckDriveRules.Phase.DRIVE,
			CheckDriveRules.Phase.SPENT]:
		var s := SkaterNetworkState.new()
		s.check_drive_phase = phase
		s.check_drive_elapsed = 0.2
		s.stumbling = true
		var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
				WorldStateCodec._encode_skater_quantized(s))
		assert_eq(dec.check_drive_phase, phase)
		assert_almost_eq(dec.check_drive_elapsed, 0.2, 0.5 * Constants.TICK_DURATION + 1e-6)
		assert_true(dec.stumbling, "the byte before it is untouched")


func test_skater_fight_role_rides_the_body_lock_byte() -> void:
	for role: int in [FightRules.Role.NONE, FightRules.Role.CHALLENGING,
			FightRules.Role.FIGHTING]:
		var s := SkaterNetworkState.new()
		s.stumbling = true
		s.diving = true
		s.slapshot_pinned = true
		s.fight_role = role
		var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
				WorldStateCodec._encode_skater_quantized(s))
		assert_eq(dec.fight_role, role)
		assert_true(dec.stumbling, "the fight bits leave the stumble alone")
		assert_true(dec.diving and dec.slapshot_pinned, "and the dive and the slapshot pin")


func test_skater_fight_hands_ride_their_own_byte() -> void:
	for grip: int in [FightHoldRules.Grip.NONE, FightHoldRules.Grip.JERSEY,
			FightHoldRules.Grip.ARM_TOP, FightHoldRules.Grip.ARM_BOTTOM]:
		for side: int in [FightHoldRules.Side.TOP, FightHoldRules.Side.BOTTOM]:
			var s := SkaterNetworkState.new()
			s.fight_role = FightRules.Role.FIGHTING
			s.check_drive_phase = CheckDriveRules.Phase.DRIVE
			s.fight_grip = grip
			s.fight_punch_side = side
			var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
					WorldStateCodec._encode_skater_quantized(s))
			assert_eq(dec.fight_grip, grip)
			assert_eq(dec.fight_punch_side, side)
			assert_eq(dec.fight_role, FightRules.Role.FIGHTING)
			assert_eq(dec.check_drive_phase, CheckDriveRules.Phase.DRIVE,
					"the byte before it is untouched")


func test_skater_rattle_rides_the_fight_byte_beside_the_hands() -> void:
	for rattle: float in [0.0, 0.4, 1.7, FightPunchRules.RATTLE_MAX_S]:
		var s := SkaterNetworkState.new()
		s.fight_grip = FightHoldRules.Grip.ARM_BOTTOM
		s.fight_punch_side = FightHoldRules.Side.BOTTOM
		s.fight_rattle = rattle
		var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
				WorldStateCodec._encode_skater_quantized(s))
		assert_almost_eq(dec.fight_rattle, rattle, 0.051)
		assert_eq(dec.fight_grip, FightHoldRules.Grip.ARM_BOTTOM)
		assert_eq(dec.fight_punch_side, FightHoldRules.Side.BOTTOM)


func test_skater_stagger_round_trips() -> void:
	# stagger_timer was never on the wire, so a client victim's predicted stagger
	# was wiped to 0 on the next reconcile. u8 @0.01s must now round-trip it.
	for v: float in [0.0, 0.3, 1.0, 2.5]:
		var s := SkaterNetworkState.new()
		s.stagger_timer = v
		var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
				WorldStateCodec._encode_skater_quantized(s))
		assert_almost_eq(dec.stagger_timer, v, 0.01, "stagger %f round-trips within u8 @0.01s" % v)

func test_skater_knockdown_round_trips() -> void:
	# v27: knockdown_timer joins the wire on the same rail as stagger, so the local
	# victim's predicted knockdown survives reconcile. u8 @0.01s.
	for v: float in [0.0, 0.7, 1.5, 2.5]:
		var s := SkaterNetworkState.new()
		s.knockdown_timer = v
		var dec: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
				WorldStateCodec._encode_skater_quantized(s))
		assert_almost_eq(dec.knockdown_timer, v, 0.01, "knockdown %f round-trips within u8 @0.01s" % v)

func test_goalie_rotation_y_wraps_past_pi() -> void:
	# The -Z goalie's facing lerps around base PI past +PI; the old raw clamp pinned
	# it flat at PI. wrapf must fold it to the equivalent (-PI,PI] before quantizing,
	# so the decoded facing points the SAME way (cos/sin match), not straight out.
	var s := GoalieNetworkState.new()
	s.rotation_y = PI + 1.0   # ~4.14 rad; wraps to ~-2.14
	var dec: GoalieNetworkState = WorldStateCodec._decode_goalie_quantized(
			WorldStateCodec._encode_goalie_quantized(s))
	assert_almost_eq(cos(dec.rotation_y), cos(PI + 1.0), 0.002, "wrapped facing same direction (cos)")
	assert_almost_eq(sin(dec.rotation_y), sin(PI + 1.0), 0.002, "wrapped facing same direction (sin)")


# ── Offset writers (allocation-free encode path) ─────────────────────────────
# encode_world_state fills ONE pre-sized packet via _write_*_quantized instead
# of allocating a PackedByteArray per block. Two load-bearing assumptions get
# pinned here, because a silent break in either corrupts every broadcast:
#   1. Godot 4 passes Packed arrays to functions BY REFERENCE — if that ever
#      became by-value the writers would fill a throwaway copy and the packet
#      would ship as zeros.
#   2. Copy-on-write protects a RETAINED reference (the replay recorder keeps
#      last frame's packet) when the reused buffer is rewritten next frame.

func _sample_skater() -> SkaterNetworkState:
	var s := SkaterNetworkState.new()
	s.position = Vector3(1.5, 0.25, -3.25)
	s.velocity = Vector3(2.0, 0.0, -1.5)
	s.blade_position = Vector3(1.9, 0.1, -3.0)
	s.top_hand_position = Vector3(1.6, 1.0, -3.1)
	s.facing = Vector2(0.0, 1.0)
	s.upper_body_rotation_y = 0.5
	s.shot_charge = 0.5
	s.stagger_timer = 0.2
	s.knockdown_timer = 0.1
	s.move_intent = Vector2(0.0, 1.0)
	s.stance_active = true
	return s


func _sample_goalie() -> GoalieNetworkState:
	var g := GoalieNetworkState.new()
	g.position_x = 0.4
	g.position_z = -27.0
	g.rotation_y = 0.3
	g.state_enum = GoalieStateMachine.State.BUTTERFLY as int
	g.velocity_x = 1.2
	g.velocity_z = -0.4
	return g


func _sample_puck() -> PuckNetworkState:
	var p := PuckNetworkState.new()
	p.position = Vector3(2.0, 0.5, -8.0)
	p.velocity = Vector3(-4.0, 1.0, 12.0)
	return p


func test_write_skater_matches_allocating_encoder_and_advances_block_size() -> void:
	var s := _sample_skater()
	var buf := PackedByteArray()
	buf.resize(WorldStateCodec.SKATER_STATE_BYTES)
	var end_o: int = WorldStateCodec._write_skater_quantized(buf, 0, s)
	assert_eq(end_o, WorldStateCodec.SKATER_STATE_BYTES, "advances exactly one block")
	# By-reference check: the CALLER's buffer holds the bytes.
	assert_eq(buf, WorldStateCodec._encode_skater_quantized(s), "byte-identical to the allocating encoder")


func test_write_puck_matches_allocating_encoder() -> void:
	var p := _sample_puck()
	var buf := PackedByteArray()
	buf.resize(12)
	assert_eq(WorldStateCodec._write_puck_quantized(buf, 0, p), 12, "advances the 12 B pos+vel block")
	assert_eq(buf, WorldStateCodec._encode_puck_quantized(p), "byte-identical to the allocating encoder")


func test_write_goalie_matches_allocating_encoder() -> void:
	var g := _sample_goalie()
	var buf := PackedByteArray()
	buf.resize(WorldStateCodec.GOALIE_BLOCK_SIZE)
	assert_eq(WorldStateCodec._write_goalie_quantized(buf, 0, g), WorldStateCodec.GOALIE_BLOCK_SIZE,
			"advances exactly one goalie block")
	assert_eq(buf, WorldStateCodec._encode_goalie_quantized(g), "byte-identical to the allocating encoder")


func test_writers_pack_back_to_back_without_gap_or_overlap() -> void:
	# The real packet layout: two skaters then a goalie, written at running
	# offsets into one buffer, must equal the concatenation of the standalone
	# blocks. Catches an off-by-one in any writer's returned offset.
	var s := _sample_skater()
	var g := _sample_goalie()
	var total: int = WorldStateCodec.SKATER_STATE_BYTES * 2 + WorldStateCodec.GOALIE_BLOCK_SIZE
	var buf := PackedByteArray()
	buf.resize(total)
	var o: int = 0
	o = WorldStateCodec._write_skater_quantized(buf, o, s)
	o = WorldStateCodec._write_skater_quantized(buf, o, s)
	o = WorldStateCodec._write_goalie_quantized(buf, o, g)
	assert_eq(o, total, "running offset lands exactly at the end")
	var expected := PackedByteArray()
	expected.append_array(WorldStateCodec._encode_skater_quantized(s))
	expected.append_array(WorldStateCodec._encode_skater_quantized(s))
	expected.append_array(WorldStateCodec._encode_goalie_quantized(g))
	assert_eq(buf, expected, "offset-packed buffer equals concatenated blocks")


func test_retained_reference_to_a_rewritten_buffer_is_not_protected() -> void:
	# WHY encode_world_state allocates a fresh packet each frame instead of
	# reusing one. Consumers RETAIN the returned packet (goal-replay recorder
	# ring, .mreplay writer). A retained reference is NOT copy-on-write
	# protected against an in-place rewrite of the same buffer — it sees the new
	# bytes. Reusing a member buffer would therefore have silently rewritten
	# every recorded replay frame to the newest packet.
	#
	# This asserts the HAZARD, deliberately: if a Godot version ever made this
	# CoW-safe, this test fails and the reuse optimisation becomes available.
	var first := _sample_skater()
	var reused := PackedByteArray()
	reused.resize(WorldStateCodec.SKATER_STATE_BYTES)
	WorldStateCodec._write_skater_quantized(reused, 0, first)
	var retained: PackedByteArray = reused  # what a recorder would keep
	var second := _sample_skater()
	second.position = Vector3(-9.0, 0.0, 12.0)
	WorldStateCodec._write_skater_quantized(reused, 0, second)
	assert_eq(retained, WorldStateCodec._encode_skater_quantized(second),
			"retained reference followed the rewrite — reuse is unsafe, allocate fresh")


func test_each_encode_returns_an_independent_packet() -> void:
	# The safety property the codec actually relies on: separately-encoded
	# packets never alias, so a retained frame keeps its own bytes.
	var a := _sample_skater()
	var packet_a: PackedByteArray = WorldStateCodec._encode_skater_quantized(a)
	var snapshot: PackedByteArray = packet_a.duplicate()
	var b_state := _sample_skater()
	b_state.position = Vector3(5.0, 0.0, -5.0)
	var packet_b: PackedByteArray = WorldStateCodec._encode_skater_quantized(b_state)
	assert_eq(packet_a, snapshot, "the first packet is untouched by encoding a second")
	assert_ne(packet_a, packet_b, "distinct states produce distinct packets")


func test_the_shot_byte_carries_every_state_and_the_snap_left() -> void:
	for state: int in SkaterStateMachine.State.values():
		for left: int in [0, 1, ReleaseSnap.MAX_TICKS]:
			var s := SkaterNetworkState.new()
			s.shot_state = state
			s.snap_ticks_left = left
			var back: SkaterNetworkState = WorldStateCodec._decode_skater_quantized(
					WorldStateCodec._encode_skater_quantized(s))
			assert_eq(back.shot_state, state)
			assert_eq(back.snap_ticks_left, left)


func test_a_committed_release_round_trips() -> void:
	var puck := PuckNetworkState.new()
	puck.release_ticks_left = 6
	puck.release_position = Vector2(-7.31, 22.04)
	puck.release_velocity = Vector3(-21.3, 4.1, 17.2)
	puck.release_is_slapper = true
	var b := PackedByteArray()
	b.resize(WorldStateCodec.RELEASE_BYTES)
	assert_eq(WorldStateCodec._write_release(b, 0, puck, 1), WorldStateCodec.RELEASE_BYTES)
	var got := PuckNetworkState.new()
	var peers: Array[int] = [10, 11]
	assert_eq(WorldStateCodec._read_release(b, 0, got, peers), WorldStateCodec.RELEASE_BYTES)
	assert_eq(got.releaser_peer_id, 11)
	assert_eq(got.release_ticks_left, 6)
	assert_true(got.release_is_slapper)
	assert_almost_eq(got.release_position, puck.release_position, Vector2.ONE * 0.006)
	assert_almost_eq(got.release_velocity, puck.release_velocity, Vector3.ONE * 0.011)


func test_no_release_decodes_to_none() -> void:
	var b := PackedByteArray()
	b.resize(WorldStateCodec.RELEASE_BYTES)
	WorldStateCodec._write_release(b, 0, PuckNetworkState.new(), 0xFF)
	var got := PuckNetworkState.new()
	var peers: Array[int] = [10]
	WorldStateCodec._read_release(b, 0, got, peers)
	assert_eq(got.releaser_peer_id, -1)
	assert_eq(got.release_ticks_left, 0)
