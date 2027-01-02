# Protocol version history

`BuildInfo.PROTOCOL_VERSION` is checked in the `request_join` handshake and
stamped on Steam lobbies. This file is the record of what each bump changed and
why — reference material, read when you need to know what a given version means.

**The rules for when to bump live in `Scripts/game/build_info.gd`.** Add an entry
here whenever you bump, in the same format.

# v2: wire timestamps f32 seconds -> u32 0.1ms units (world-state header,
#     skater last_processed_ts, input host_timestamp).
# v3: added notify_match_ended RPC (graceful host shutdown) — Godot identifies
#     RPCs by index in the name-sorted method list, so adding one shifts every
#     index after it and breaks cross-build RPC routing.
# v4: puck wire Y widened s8 -> s16 (was clipping elevated/saucer shots at the
#     s8 ±1.27 m range); puck block grew 12 -> 13 bytes.
# v5: sprint/stamina — skater wire block 37->38 bytes (u8 stamina + sprint_locked
#     flag bit); input flags reuse the previously-reserved bit [4] for sprint_held.
# v6: attributes 4 -> 6 (Speed/Agility/Hands/Size/Physical/Shot) — request_join /
#     spawn_remote_skater now carry six int levels instead of four.
# v7: request_join carries the joiner's SteamID64 so the host can match a
#     reconnecting peer (new peer_id) to a reserved slot and restore their
#     team/slot/stats.
# v8: request_join carries the joiner's Steam BuildID. Matching PROTOCOL_VERSION
#     only proves the wire decodes; a physics/tuning change with the same wire
#     format still desyncs client prediction against host authority. The Steam
#     BuildID bumps on every upload, so the host rejects mismatched builds
#     (skipped when either side is a dev / non-Steam build, BuildID 0).
# v9: input mouse_screen_pos wire encoding u16 -> s16 (same 2 bytes). The u16
#     clamp floored the attack_up team-1 negated cursor to (0,0), so the host
#     derived zero wrister charge / null aim for those shooters and fired drags
#     as taps. Signed encoding round-trips the negation.
# v10: world-state wire fixes. Skater block 38->39B: adds stagger_timer (u8 @0.01s)
#     — it was never serialized, so a client victim's predicted body-check stagger
#     was wiped to 0 on the next reconcile (full-thrust replay vs penalised host).
#     Goalie block 35->41B: glove/blocker offsets s8->s16 (Y reach 1.55m exceeded
#     the s8 ±1.27m range, clipping above-crossbar reaches ~28cm low), and rotation_y
#     is wrapped into (-PI,PI] before quantizing (the -Z goalie's facing pinned flat).
# v11: elevation binary -> 3-level loft. Input flags bits [6..7] (were the
#     elevation_up/down edges) now carry an absolute 2-bit elevation_level;
#     skater world-state flags byte repacked (shot_state 4 -> 3 bits,
#     elevation_level 2 bits at [3..4], ghost/blade_up/sprint_locked shifted).
# v12: stats packet grew — PlayerStats.to_array() 5 -> 9 (hits_taken, takeaways,
#      giveaways, faceoff_wins), so STATS_PLAYER_RECORD_SIZE 6 -> 10.
# v13: goalie block 41 -> 43 B — pad yaw (the rebound-steering toe-out) joins
#      the wire so remote clients render the angled pads the host's rebound
#      physics actually plays off.
# v14: added request_update_attributes RPC (lobby build changes) — a new @rpc
#     method shifts the name-sorted RPC index of every method after it (see v3),
#     so a bump is required even though request_join's wire format is unchanged.
# v15: skater block 39 -> 40 B — movement-intent byte (8-way move octant +
#     moving + brake bits) so client-rendered remotes play the input-driven
#     gait reads (glide on no keys, intent crossovers, brake-gated stop).
# v16: intent byte gains bit [5] — resolved sprint_active, so client-rendered
#     remotes play the sprint gait (longer strides, deeper sit, forward lean —
#     the on-screen opponent-stamina tell). Block size unchanged.
# v17: latency pass. (a) Input batching 60 -> 120 Hz; ClockSync.BATCH_INTERVAL
#     now derives from Constants.INPUT_RATE, shrinking INPUT_LEAD_SEC
#     33.3 -> 25 ms — the lead is a host/client convention baked into every
#     lag-comp rewind (LagCompRewind.self_view_time), so mixed builds would
#     skew claim arbitration by 8.3 ms. (b) World-state packets carry a
#     trailing carrier-event block (SnapshotEventLog: u8 count last, 13 B
#     records before it) so carrier events survive reliable-packet loss
#     without a retransmit-RTT stall; the four carrier RPCs
#     (notify_carrier_changed / notify_puck_picked_up / notify_puck_stolen /
#     notify_puck_dropped) gained a leading event_seq arg for cross-channel
#     dedupe.
# v18: stats packet grew — PlayerStats.to_array() 9 -> 10 (faceoff_losses,
#     the opposing centre's charge on a draw, so faceoff win % has a real
#     denominator), so STATS_PLAYER_RECORD_SIZE 10 -> 11.
# v19: notify_body_check carries hitter_peer_id ahead of the victim, so every
#     machine fires the hitter's check-delivery body pose off the same
#     broadcast that drives the burst/thud.
# v20: request_join carries the joiner's Shot Power Sensitivity (trailing f32),
#     so the host fires a remote human's pure-mouse wrister at the same power
#     their own client predicted with its local sensitivity.
# v21: notify_goalie_freeze_called RPC (NHL goalie cover whistle).
# v22: notify_team_colors RPC — the unified-Play lobby's host-picked palettes
#     for humanless teams replicate to clients' lobby previews.
# v23: smart-ping RPCs (request_smart_ping / notify_smart_ping) — the
#     context-sensitive team message + bot-directive broadcast. New @rpc
#     methods shift the name-sorted RPC indices (see v14), so a bump is
#     required even though existing wire formats are unchanged.
# v24: stats packet grew — PlayerStats.to_array() 10 -> 11 (game_winning_goals,
#     host-stamped at the final horn for the Three Stars GWG bonus), so
#     STATS_PLAYER_RECORD_SIZE 11 -> 12.
# v25: rematch vote widened bool -> int (RematchVoteRules.Choice) so the
#     end-of-game vote carries a flavor — REMATCH or return-to-LOBBY — through
#     the same request/notify pair (a mixed-build vote would decode the wrong
#     variant type), plus a new notify_rematch_voters RPC (host-broadcast voter
#     total, the skip-vote pattern) shifting the name-sorted RPC indices.
# v26: input flags gain bit [12] — hit_held (the body-check / hit button, C).
#     Reuses a previously-zero bit in the existing u16 flags, so BYTES_SIZE is
#     unchanged, but the wire semantics differ (a mixed-build host would read a
#     new client's hit intent as noise), so a bump is required. Not yet consumed
#     by any behavior — wired ahead of the hit-system redesign.
# v27: skater world-state block 40 -> 41 B — adds knockdown_timer (u8 @0.01s) after
#     stagger_timer, so a hard body check that knocks the victim down replicates and
#     the local victim's predicted knockdown survives reconcile (same rail/reason as
#     stagger's v10 add).
# v28: intent byte gains bit [6] — hit_committed (the body-check brace/delivery
#     signal, moved off brake onto the Hit button). No block-size change (spare bit),
#     but a client now reads a remote victim's brace and a remote attacker's
#     full-vs-passive delivery from it, so a bump is required.
# v29: two new host-broadcast cue RPCs (notify_post_hit / notify_goalie_hit) so a
#     puck off the post or a pad/goalie save is heard by every peer, not only those
#     whose local puck prediction registered the contact (matching the existing
#     deflection / board / body-block broadcasts). New RPC methods shift the
#     name-sorted RPC indices, so a mixed-build pair would call the wrong method.
# v30: stats packet grew — PlayerStats.to_array() 11 -> 14 (one_timer_goals,
#      tip_goals, ot_goals: host-tagged goal-flavor / overtime-winner counters
#      driving the One-Timer / Redirect / Overtime Hero achievements), so
#      STATS_PLAYER_RECORD_SIZE 12 -> 15.
# v31: pickup / poke / stick-lift claim RPCs carry the client's own blade geometry
#     (client-authoritative "aim"): pickup adds blade_curr + blade_prev + top_hand,
#     poke adds blade_curr + blade_prev, stick-lift adds blade_curr. The host now
#     validates against the client-sent blade (reach-clamped to the server body)
#     instead of reconstructing it from its self-view snapshot, so a legit grab the
#     host's reconstruction was rejecting (the grab-then-lose bug) now confirms. A
#     mixed-build host would read the extra Vector3 args as garbage, so a bump is
#     required.
# v32: 5v5 mode — notify_lobby_settings / notify_game_start /
#      notify_join_in_progress each grew a positional team_size arg, and
#      team_slot's range widened to 0..4 (LD/RD lobby positions).
# v33: notify_lobby_settings grew bot_difficulty + goalie_difficulty args so
#      clients' dimmed lobby dropdowns mirror the host's AI difficulty picks
#      (display only — the AI is host-simulated from the host's PlayerPrefs).
# v34: input-batch header u16 repurposed — was the client's last-received
#      world-state seq (an echo the host diffed to estimate loss, which
#      undersampled and inflated a clean link to ~50%); now carries the client's
#      OWN measured downstream loss in basis points, stored verbatim as the peer
#      loss. Same header size, but a mixed-build host would read the field as a
#      seq and mis-estimate loss, so a bump is required.
# v35: host-measured peer RTT. The forgeable client report_ping RPC (a self-
#      reported RTT the host trusted for lag-comp claim-stamp validation) is
#      replaced by a host-initiated round trip (host_ping -> peer echoes
#      host_pong -> host measures + EMA-smooths). Adding/removing @rpc methods
#      shifts the name-sorted RPC index of every method after them (see v14/v23),
#      so a bump is required even though no serialized wire format changed.
# v36: attributes model replaced — request_join / request_update_attributes carry
#      the new height + three-tier build (4 ints: height/skating/skill/checking)
#      instead of the old six 1..5 attributes. Host validates with is_legal_build
#      (one-strong-one-weak) instead of the point-buy budget. Fewer positional
#      args on both RPCs, so a mixed-build pair decodes garbage — bump required.
# v37: attributes v4 (body + gear) — request_join / request_update_attributes /
#      spawn_remote_skater carry 6 ints (height, weight, profile, curve, flex,
#      length) instead of the 4-int height+tier build. Validation is pure
#      coercion (lateral axes, no legal-shape check). Positional arg counts
#      changed on all three RPCs — bump required.
# v38: deterministic puck goes authoritative + Phase-3 client prediction. The
#      host's loose puck is now the analytic sim in EVERY build (not just dev),
#      clients predict it to host-present with the same shared step, and the
#      host rewinds loose-puck claims (pickup / one-timer range) to the claim
#      stamp instead of the interpolated past (LagCompRewind.puck_view_time).
#      No serialized format changed, but a v37 peer would render/validate
#      against different puck physics and a mismatched claim-rewind convention,
#      so mixed lobbies must be refused.
# v39: adaptive input lead. The client's stamp lead becomes INPUT_LEAD_SEC + a
#      servo-adapted extra (ClockSync measures pop-overdue from the snapshot
#      ack stream), and the four blade/hit claim RPCs gain an input_lead_ms arg
#      so LagCompRewind.self_view_time rewinds with the lead the claimant
#      actually stamped with (bounded host-side). Positional arg counts changed
#      on all four claim RPCs — bump required.
# v40: pickup-claim NACK. New authority RPC notify_pickup_claim_rejected —
#      the host tells a claimant its pickup claim resolved to no-grant (stamp
#      reject, geometry miss, deflect verdict, contest loss) so the client's
#      optimistic pin rolls back immediately instead of waiting out the
#      RTT-scaled timeout. Adding an @rpc method shifts the rpc-config
#      ordering both peers hash, so mixed builds must be refused.
# v41: input block 23 -> 24 B — gamepad committed wrister power reaches the host.
#      Flags gain bit [13] (commit_wrister_power) plus a new u8 power byte @23
#      (bot_wrister_power_t, 1/255 steps). A pad CLIENT previously predicted power
#      from its right-stick push while the host, seeing neither field, re-derived
#      it from the pad's PARKED cursor (~0 speed) and fired at the floor — a
#      predicted snipe vs. an authoritative floater on every pad wrister online.
#      Both the size change and the new flag semantics make mixed builds unsafe.
# v42: world-state broadcast rate 120 -> 60 Hz (Constants.STATE_RATE). No packet
#      layout change, but STATE_RATE is a shared TIMING convention baked into
#      both sides: the interpolation-delay target (rtt/2 + broadcast_interval +
#      PDV), the client's arrival-jitter expected_interval, and the host's
#      claim-carried interp-delay plausibility ceiling all derive from it. A
#      mixed pair would size its cushion and validate claims against the wrong
#      interval, so the lobby must be rate-homogeneous.
# v43: analytics A1 — the per-player stats record gains two host-authoritative
#      broadcast counters (shot_attempts, shot_attempts_blocked → Corsi/Fenwick),
#      widening STATS_PLAYER_RECORD_SIZE 15 → 17. A v42 peer would misalign the
#      stats player-block walk, so mixed builds must be refused.
# v44: analytics A2 — the stats record gains a float xg_for (individual expected
#      goals), widening STATS_PLAYER_RECORD_SIZE 17 → 18. Same misalignment risk
#      against a v43 peer, so mixed builds must be refused.
# v45: analytics B1 — new authority RPC receive_shot_events: the host pushes the
#      game's shot log at game-over so clients can render their own post-game
#      shot map. Adding an @rpc method shifts the rpc-config ordering both peers
#      hash, so mixed builds must be refused.
# v46: the height dial extends to 6'8" (80"). Height already rode the wire as a
#      plain int, but the VALUE 80 is new: an older peer coerces it back to 79
#      and would then simulate a different mass, top speed and reach than the
#      host, diverging prediction. Mixed builds must be refused.
# v47: shot_events carries the release CONTEXT — the defending goalie's stance,
#      unset fraction, challenge radius, lateral position and screen delay, plus
#      the shooter's speed, seconds since the goalie's last save, and the
#      release's lateral pace. ShotEvent.WIRE_SIZE 10 -> 18, which
#      receive_shot_events ships host->client at game-over. A v46 client size-
#      checks each record in from_array and would silently drop every one,
#      rendering an empty post-game shot map. Mixed builds must be refused.
# v48: player-owned tape jobs — request_join / spawn_remote_skater and the
#      sync_existing_players entries carry a packed StickTapeConfig code
#      (blade tape color + coverage, knob color, handle style).
# v49: skin tone as identity — the same three payloads grow a SkinToneRegistry
#      index next to the tape code.
# v50: gear cosmetics + preferred position — the join/spawn/sync payloads grow
#      a packed GearStyleConfig code (skate boot color + glove color,
#      TapeColorRegistry indices), and request_join additionally carries the
#      joiner's preferred position (POSITION_NAMES index) for lobby seating.
#      The lobby-only update_lobby_attributes/update_lobby_tape RPCs were
#      removed with the lobby build editor, shifting the RPC ordering.
# v51: four loft levels — the input's loft field widens to 2 bits (FLAT/LOW/
#      MID/HIGH) and each level is a set launch angle from the blade curve's
#      ladder. No codec change, but a v50 peer reads the new HIGH level as
#      FLAT and replays a different shot, so mixed builds must be refused.
# v52: one-timer retention — shot_state's legal range grows to 8, filling the
#      field's headroom. A v51 peer decodes the new state as an unknown one
#      and mispredicts the swing, so mixed builds must be refused.
# v53: skates and gloves are MODELS, not accent colors — the packed
#      GearStyleConfig code's low two fields now carry GearModelRegistry
#      indices (whole designs painting boot / collar / band and glove body /
#      cuff) where they carried TapeColorRegistry color picks. Same code
#      width, new meaning: a v52 peer would read a model index as a color
#      index and dress every player in the wrong gear, so mixed builds must
#      be refused.
# v54: stick models — the packed GearStyleConfig code grows a fourth field
#      (bits 15–19): a StickModelRegistry index, the stick's shaft/blade
#      colorway. Same payload shape (still one int), but a v53 peer masks the
#      field off and silently renders every custom stick as the house design,
#      so mixed builds must be refused.
# v55: helmet face gear — the packed GearStyleConfig code grows a fifth field
#      (bits 20–24): a GearModelRegistry face option (bare / visor / cage /
#      fishbowl) rendered on the helmet. Same payload shape (still one int),
#      but a v54 peer masks the field off and renders every face bare, so
#      mixed builds must be refused.
# v56: wrister address on the wire — the movement-intent byte's spare bit 7
#      carries which side of the still puck the frozen blade addresses during
#      a wrister aim (face-normal sign; meaningful only while shot_state ==
#      WRISTER_AIM), so render-only clients show the shooter's re-address
#      tell. A v55 peer sends the bit always-clear and every aiming shooter
#      would read as addressing one fixed side — a *wrong* defensive tell,
#      worse than none, so mixed builds must be refused.
# v57: `release_puck_one_timer` RPC removed. The one-timer is now derived from
#      the replayed input stream on the host like every other release, so no
#      shot RPC is left anywhere in the protocol. Godot hashes the rpc-config
#      ordering, so dropping a method breaks cross-build RPC routing even
#      though no remaining wire format changed — mixed builds must be refused.
# v58: `receive_final_stats` RPC added — the game's settled counters, sent once
#      at the horn, doubling as a client's cue to run its end-of-game stat
#      sweep. Clients previously swept on the world-state phase byte, which is
#      unreliable_ordered and unordered against the reliable stats channel, so
#      a buzzer-beater goal or a last hit could still be in flight and miss
#      the achievements, Steam stats, and career row. Adding an @rpc method
#      shifts the rpc-config ordering both peers hash, so mixed builds must be
#      refused even though no existing wire format changed.
# v59: clock unification — every rendered entity moves to
#      estimated_host_time() + input lead, the instant the client's own
#      predicted body already occupies. Remote skaters carry the lead in their
#      forward-predict depth and the loose puck predicts to the same target;
#      the host reproduces both from the claim-carried `input_lead_ms` that has
#      ridden the four claim RPCs since v39. NO wire format changes — but a
#      mixed lobby would silently disagree about which instant a claim names
#      (an old client renders remotes and the puck a lead behind a new host's
#      rewind, and vice versa), which is a mis-adjudication rather than a
#      decode error, so mixed builds must be refused.
# v60: goalie `state_enum` gains HALF_BUTTERFLY_LEFT / HALF_BUTTERFLY_RIGHT
#      (appended, same u8). Clients derive the goalie's body and head heights
#      from the state, and the bot shot model reads its stance family off it,
#      so an older peer would render and read the new values as unknown
#      states — the legal range of an existing field changed, so mixed builds
#      must be refused.

# v61: the balance lean on the wire. It pivots at the ice and translates the
#      UpperBody frame the wire's blade and top hand are local to, so it moved
#      into the tick (stepped by SkaterController, reconcile-snapped) and the
#      skater block grew 41 -> 49 bytes: balance_tilt and its spring rate,
#      4 x s16. Replay FORMAT_VERSION 8.
# v62: the torso's lean on the wire — the pose coordinator's smoothed reach
#      lean (pitch, roll) and skating posture, 3 x s16, which receivers used to
#      re-derive by snapping to targets the simulator eases toward (~0.15 rad,
#      ~0.25 m of blade off in a hard turn). Skater block 49 -> 55 bytes.
#      Replay FORMAT_VERSION 9.
# v63: the body check's recoil direction on the wire, one u8 bearing; remotes
#      reeled every plain stagger backward and guessed a knockdown's fall
#      direction from the slide. Skater block 55 -> 56 bytes. Replay
#      FORMAT_VERSION 10.
# v64: the input lead is rtt/2 + a fixed margin instead of a servo, so the
#      claim-carried input_lead_ms may now reach INPUT_LEAD_SEC + 100 ms (was
#      + 50 ms), and the host rebuilds a remote's lead from its own ping for the
#      one-timer and release anchors. No byte layout changed.
# v65: sprint and stamina removed for the skating stance
#      (docs/skating-stance-plan.md). Skater block 56 -> 55 bytes: the u8
#      stamina is gone and the flags byte's sprint_locked bit 7 is spare. Intent
#      bit 5 now carries stance_active (was sprint_active) and input flag bit
#      [4] stance_held (was sprint_held); both now feed the forward prediction
#      as the posture, with hit_commit. Replay FORMAT_VERSION 11.
# v66: added notify_offside_state(peer_id, must_tag_up) RPC — the host tells
#      every peer when an NHL-ruleset player starts or stops owing a tag-up, for
#      the offside banner and teammate name plates (NHL never ghosts, so
#      is_ghost could not carry it).
# v67: notify_faceoff_positions(positions, preroll) — the host now holds the
#      faceoff countdown until the last skater has skated in, and sends that
#      hold, since a client cannot measure remote skaters' glides itself.
# v68: added notify_icing_race(icing_team_id, waved_off) RPC — the host tells
#      every peer when an NHL hybrid-icing race opens and how it ended, for the
#      icing race banner.
# v69: PlayerStats gained `icings` (appended to to_array), so the stats player
#      record is 19 values (peer_id + 18).
# v70: the stick lift moves to its own button (docs/defensive-play-plan.md,
#      Phase 1). Input flag bits [14] stick_check_held and [15]
#      stick_check_pressed spend the last of the u16. Skater block 55 -> 56
#      bytes: one u8 packing the lift phase (bits 0-2) and the whole ticks spent
#      in it (bits 3-7). Replay FORMAT_VERSION 12.
# v71: the stick tie (docs/defensive-play-plan.md, Phase 2). The lift phase
#      gains TIE (value 6, its elapsed packed in 8-tick units); the skater flags
#      byte's spare bit 7 carries stick_tied, so the byte is full and the block
#      stays 56 bytes. New RPC receive_stick_tie_claim. The replay format is
#      unchanged: bit 7 was always written 0.
# v72: board play (docs/defensive-play-plan.md, Phase 3). Skater block 56 -> 58
#      bytes: pin_timer u8@0.01 s and pin_strength u8@1/255, which the forward
#      prediction reads on the render and the rewind (BoardPinRules
#      .forward_correction). New RPC notify_puck_frozen_called. Replay
#      FORMAT_VERSION 13.
# v73: the stick tie becomes two sticks tied together (docs/defensive-play-plan.md,
#      Tie revision). The lift phase drops RECOVER, so REARM and TIE move down
#      one (TIE is 5), and TIE's elapsed packs in whole ticks like every other
#      phase. stick_tied is now set on both tied players, whose blades the
#      reconcile replays under the tie's speed cap. No byte layout changed.
#      Replay FORMAT_VERSION 14.
# v74: the board pin becomes a locked position contest (docs/defensive-play-plan.md,
#      Pin revision). Skater byte 56 carries pin_role (BoardPinRules.Role) where
#      pin_timer was; byte 57 is still pin_strength. Both locked players carry
#      their role. The forward prediction applies BoardPinRules.forward_cap (the
#      role's along-wall slide cap) on the render and the rewind, in place of
#      forward_correction's bleed. The block stays 58 bytes. Replay
#      FORMAT_VERSION 15.
# v75: the dive (docs/defensive-play-plan.md, Phase 4). Skater byte 56 becomes
#      the body-lock byte: pin_role in bits 0-1 and diving in bit 2. A dive's
#      down window rides knockdown_timer and recoil_dir. The forward prediction
#      of any downed snapshot (knockdown or dive) is now a friction-only slide
#      (SkaterMovementRules.slide_forward) on the render and the rewind alike,
#      in place of integrate_forward on its last intent. Replay FORMAT_VERSION 16.
# v76: hair — the packed GearStyleConfig code grows three fields (bits 25–39):
#      a HairStyleRegistry hair style, facial-hair style and hair colour, worn
#      under the helmet. Same payload shape (still one int, now past 32 bits),
#      but a v75 peer masks the fields off and renders every player with the
#      stock haircut, so mixed builds must be refused. The replay format is
#      unchanged: the header already carries the whole code, and an older file
#      decodes to the stock look.
# v77: stick settling — notify_puck_picked_up gains settle_until_ms (the
#      catch's settle-lock deadline, host time in ms, 0 = none), and the
#      snapshot event block's PICKED_UP record carries it in its previously
#      unused arg. A v76 peer drops the deadline and never settles, so its
#      inputs would act where the host's replay of them is locked; mixed
#      builds must be refused. Replay format unchanged.
# v78: the cross-check (docs/physicality-plan.md, Phase B), thrown by a chord
#      already on the input record (hit_held with stick_check_pressed), so the
#      input stays 24 B. The skater block grows a byte (58 -> 59 B):
#      cross_check u8, phase in bits 0-1 and ticks elapsed in bits 2-7. Two new
#      RPCs (receive_cross_check_claim, notify_cross_check) shift the rpc
#      ordering. Replay FORMAT_VERSION 17.
# v79: spawn_remote_skater carries from_spectator, so a client marks a promoted
#      spectator before the spawn and every peer announces the same roster move.
#      An RPC signature change, so mixed builds must be refused.
# v80: the eight puck-contact cue RPCs (notify_board_hit, notify_goal_body_hit,
#      notify_post_hit, notify_goalie_hit, notify_deflection, notify_body_block,
#      notify_puck_strip, notify_stick_lift) carry the speed the host measured at
#      the contact, which sets the cue's volume. A client used to read its own
#      puck.linear_velocity, which prediction never writes. RPC signature change;
#      mixed builds must be refused. Replay format unchanged.
# v81: the lobby roster carries each seated player's look, so the lobby's bench
#      figures are the players. Every sync_lobby_roster / notify_return_to_lobby
#      entry grows four fields after is_ready (PlayerLook.cosmetics_to_wire):
#      the build as PlayerAttributes.to_dict, skin tone, tape code and gear
#      style code, all from the host's join-time copy. A v80 peer reads the
#      first seven fields and seats every human on its bench in a default look,
#      so mixed builds must be refused. The replay format is unchanged.
# v82: the skater block's blade-side bit (intent bit 7, v56's wrister address)
#      also carries the carry side during SKATING_WITH_PUCK, so a client draws
#      a remote carrier's blade and puck on the host's side instead of deciding
#      the side again (Skater.apply_wire_blade_side). Same layout; a v81 peer
#      reads the bit only in WRISTER_AIM and decides the side itself, so mixed
#      builds must be refused. Replay FORMAT_VERSION 18: a v17 replay's carry
#      frames hold +1 in the bit, which would pin every replayed carry to one
#      side.
# v83: the pickup grant carries the feed — the puck's velocity in the
#      carrier's frame at the catch, two s16 cm/s in one s32
#      (SnapshotEventLog.pack_feed) — which a caught one-timer strikes.
#      notify_puck_picked_up gains the argument and every SnapshotEventLog
#      record grows an s32 arg2 (13 -> 17 B). An RPC signature and packet
#      layout change, so mixed builds must be refused. Replay format unchanged:
#      the event block is appended after the recorder's copy.
# v84: stagger_timer's legal range grows from [0, 1.0] to [0, 1.8] s — a full
#      check runs it into the rocked band (BodyCheckRules.is_rocked), which
#      jars the stick off the ice and takes the stance and commit. Same
#      layout (u8 at 0.01 s); a v83 peer reads a rocked timer as a plain full
#      stagger and predicts a skater with his stick and legs, so mixed builds
#      must be refused.
# v85: the knockdown is the victim's balance (BodyBalanceRules), not a fixed
#      impulse line, and a contact's transfer and outcomes are both bodies'
#      (SkaterCollisionRules.contact_transfer, a committed checker delivering
#      whichever body is faster; each body's own Δv judged; the strip and the
#      credit the checker's). Same layout; a v84 peer predicts the old
#      knockdowns and the old one-sided contacts, so mixed builds must be
#      refused.
# v86: a knockdown lasts the fall to the ice, a lie and the get-up
#      (KnockdownFallRules.first_impact_time + BodyCheckRules
#      .lie_seconds_from_overshoot + the get-up), so knockdown_timer's legal
#      range grows from 1.9 s to ~2.3 s and every window changes length. Same
#      layout; a v85 peer predicts the old windows.
# v87: the cross-check winds up: its throw (CrossCheckRules.Phase.THROW, was
#      EXTEND) draws the shaft in over LOAD_S before the PUSH_S punch, and only
#      the punch can land (can_land reads the elapsed time). Same layout and
#      phase values; a v86 peer lands and claims a push 0.12 s early.
# v88: the cross-check is retired (docs/net-front-battles-plan.md, Phase 3);
#      the press is how a man is moved off his spot. The skater block shrinks a
#      byte (59 -> 58 B, the cross_check u8 gone) and two RPCs
#      (receive_cross_check_claim, notify_cross_check) leave the rpc ordering.
#      Replay FORMAT_VERSION 19.
# v89: the goalie block carries the rebuilt keeper's pose (KeeperPoseCodec:
#      every target his skeleton solves from, 130 B) in place of the old
#      goalie's 31 B of part offsets, so a client and a replay pose the body,
#      and its save boxes, the host saved with. GOALIE_BLOCK_SIZE 43 -> 142;
#      a snapshot for 6 players + 2 goalies grows 491 -> 689 B (10 players:
#      941 B), still one unreliable Steam message. Packet layout change, so
#      mixed builds must be refused. Replay FORMAT_VERSION 20: the embedded
#      world state's goalie block changed size.
# v90: the physics tick is 90 Hz and the world-state broadcast 45 Hz (was
#      120 / 60). Input stamps are a tick apart and the host consumes one a
#      tick, the input lead's margin is 1.5 ticks (16.7 ms), and the stick
#      check's elapsed byte counts ticks at the new rate. Nothing changed size,
#      so a v89 peer would decode cleanly and desync; mixed builds must be
#      refused. Replay FORMAT_VERSION unchanged: an older replay's stick-check
#      timing reads a third long, which is cosmetic.
# v91: the skater block's body-lock byte carries slapshot_pinned in bit 3
#      (Skater.is_slapshot_pinning: the carried puck held on the ice through a
#      wind-up and through the recovery after one is called off), so a client's
#      remote carrier and a replay hold the puck where the host did instead of
#      under the raised blade. The spot rides no bytes: the decoder takes it
#      from the same packet's puck. Same size; a v90 peer ignores the bit, but
#      mixed builds must be refused. Replay FORMAT_VERSION unchanged: an older replay reads
#      the bit as clear, and its wind-ups are still recognized by shot state.
# v92: receive_pickup_claim drops its trailing top_hand Vector3 (the client's
#      top-hand grip). The host's catch read is the blade's distance off the
#      puck's path (PuckReceptionRules.path_offset), which never read the shaft.
#      The RPC's argument count changed, so mixed builds must be refused.
#      Replay FORMAT_VERSION unchanged: claims are not recorded.
# v93: the world-state snapshot and the input batch are compressed at the RPC
#      boundary (WirePacking: a u16 raw size and a zstd / deflate body). A v92
#      peer would decode the packed bytes as a raw layout, so mixed builds must
#      be refused. Replay FORMAT_VERSION unchanged: recorders keep raw frames.
# v94: snapshots go as deltas against the newest one each client acked
#      (SnapshotDelta: a u8 kind, a u16 connection-scoped seq and, for a delta,
#      the u16 baseline seq, before the body), and the input batch header grows
#      to 6 B to carry that ack (u8 has-ack, u16 seq). Mixed builds must be
#      refused. Replay FORMAT_VERSION unchanged: recorders keep raw frames.
# v95: receive_snapshot_ack RPC added — a spectator's delta ack, since it sends
#      no input batches. The RPC set changed, so mixed builds must be refused.
# v96: the goalies' whole sim states ride every snapshot (KeeperWireTail, a
#      KeeperWire blob per goalie: KeeperController.wire at the Q16 scales,
#      the host snapping his own state to it), appended after the world-state
#      body inside the delta and ahead of the carrier-event block, so a client
#      can re-seed a keeper of its own from it (#903). A v95 peer would read the
#      blobs as world state, so mixed builds must be refused. Replay
#      FORMAT_VERSION unchanged: the recorders' frames never hold the blobs.
# v97: the keeper's blob carries his tier (GoalieSkillProfile.tier), which a
#      client never learned, so a client's predicted keeper (KeeperPredictor)
#      plays the host's. One byte more in the blob, so mixed builds must be
#      refused. Replay FORMAT_VERSION unchanged.
# v98: the keeper's blob ends in a u32 digest of his discrete state
#      (KeeperWire.discrete_digest), which a client's predictor compares
#      before confirming a snapshot within the box tolerance. A v97 peer would
#      read the digest as bits past the blob's end, so mixed builds must be
#      refused. Replay FORMAT_VERSION unchanged.
# v99: fighting, phase 1. The input record grows 24 -> 25 bytes (a second flag
#      byte, fight_pressed in bit 0); the lobby settings and game-config RPCs
#      carry the Fighting toggle; new reliable RPCs notify_fight_challenge,
#      notify_fight_called and notify_fight_challenge_lapsed shift the RPC
#      index set; GamePhase gains FIGHT (ordinal 7) on the world-state phase
#      byte. Replay FORMAT_VERSION unchanged: the recorders store snapshots,
#      not inputs, and FIGHT is appended so every older file's phases still
#      read the same.
# v100: fighting, phase 2. The skater's body-lock byte carries fight_role
#      (FightRules.Role) in bits 4-5, which every machine draws a fighter's
#      gear off and guard up from. A v99 peer reads the bits as zero and draws
#      a fighter holding his stick, so mixed builds must be refused. Replay
#      FORMAT_VERSION unchanged: the byte was there, and an older file's bits
#      are zero.
# v101: fighting, phase 3. The skater block grows 58 -> 59 bytes: a fight
#      byte with what the holding hand holds (FightHoldRules.Grip, 2 bits) and
#      which arm punches (FightHoldRules.Side, 1 bit). The fists ride the
#      existing hand and blade markers. Replay FORMAT_VERSION 20 -> 21, since
#      the recorded frames carry the block.
# v102: fighting, phase 4. The skater block's fight byte carries the rattle
#      (FightPunchRules, seconds @0.1 s) in bits 3-7, and the new reliable RPC
#      notify_punch_landed shifts the RPC index set. Replay FORMAT_VERSION
#      unchanged at 21: the bits were zero, and still are in a file older
#      than this.
# v103: Game Pucks (docs/game-pucks-plan.md), one bump for the branch's
#      wire changes, none of which shipped on its own:
#      - PlayerStats gained `interceptions`, `fights` and `fight_wins`
#        (appended to to_array), three values more in the stats player record.
#      - Titles: request_join and spawn_remote_skater carry the Titles id the
#        player wears as a trailing String; the lobby roster entry's look
#        (PlayerLook.cosmetics_to_wire) appends it, and the existing-player
#        sync carries it. Replay header rosters gain an optional "title_id".
#      - A new host→peer RPC, notify_feat(puck_id), shifts the RPC index set.
#      - The tape palette gains TEAM_SECOND at index 11 (the kit's secondary
#        colour) for the tape and lace codes.
#      - Two tape spans (StickTapeConfig.Span.SPACED, BOTTOM_STRIP) fill the
#        span's 3 bits, and the tape code grows a toe-cap colour (5 bits).
#      - Sticks are patterns: the gear code's stick_model is a
#        StickModelRegistry pattern, and the tape code grows a paint flag and
#        five 5-bit zone colours above the toe colour (46 bits in all).
#      An older peer reads none of this, so mixed builds must be refused.
#      Replay FORMAT_VERSION unchanged: an older replay's codes decode as
#      before and its header simply lacks the title.
# v104: hitting and the boards, one bump for the branch's wire changes, none of
#      which shipped on its own. The skater block stays 59 bytes with a new
#      layout:
#      - The board pin is gone: its pin_strength byte and the body-state byte's
#        bits 0-1 (pin_role) leave the block. A man is held on the boards by the
#        press's squeeze instead (BoardWallRules), which every machine lays from
#        state already replicated.
#      - A check-drive byte takes the pin strength's place: the timed check's
#        phase and ticks into it (CheckDriveRules.pack), which a contact reads
#        on both bodies (full transfer and the legs' kick inside the drive, the
#        held share past it) and the local reconcile adopts. The hit button's
#        meaning changed with it: a contact outside the drive lands at
#        CheckDriveRules.HELD_SHARE of the transfer.
#      - The body-state byte's bit 6 is `stumbling`: a down window that is a
#        stumble, on a knee (BodyCheckRules.flat_overshoot), where it was always
#        a knockdown flat on the ice, and the knockdown's own line moved up to
#        flat_overshoot.
#      A v103 peer would read the check drive as a pin strength and predict a
#      different outcome for the same hit, so mixed builds must be refused.
#      Replay FORMAT_VERSION 21 -> 22: the frames hold the block.
# v105: added the sync_tournament RPC (host -> client: the session's bracket, so
#      a client's lobby and game-over screen can show it). A new @rpc method
#      shifts the method table, so mixed builds must be refused. No match-time
#      wire change.
# v106: penalties (docs/penalties-plan.md), one bump for the
#      branch. Three reliable RPCs join the method set, which shifts the
#      rpc-config ordering both peers hash:
#      - notify_penalty_called: the referee's delayed call against a peer.
#      - notify_penalty_whistled(shot_missed): the whistle when his team has
#        the puck, or a penalty shot ending without a goal.
#      - notify_penalty_ledger: the whole PenaltyLedger (to_wire: peer, team,
#        foul, state, ms left, and the peer fouled, per entry), sent on every
#        change and to a joiner. A client seats the box and sidelines the
#        skaters watching a penalty shot from it, and runs the same faceoff
#        cast as the host only if it knows who is boxed.
#      No phase was added: a penalty shot is set up and taken in the
#      faceoff's own phases. One snapshot bit was: body-state bit 0 is
#      `boxed`, a skater out of sight in the penalty box, which only a
#      replay reads (a live client seats the box from the ledger, and he
#      rides the existing ghost bit).
#      The stats sync (reliable) grows with them: PlayerStats.to_array goes
#      from 21 fields to 30 (pim, pp_goals, sh_goals, penalty_shot_goals,
#      pp_assists, pp_opportunities, pp_on_ice_goals, pk_opportunities,
#      pk_on_ice_goals_against), and each team's power plays and power-play
#      goals follow the team shots in its footer.
#      A v105 peer would cast a boxed centre onto the dot, never lock or hide
#      a boxed skater, skate freely through a penalty shot and refuse every
#      stats payload as malformed, so mixed builds must be refused.
#      Replay FORMAT_VERSION unchanged: the bit was zero in every v22 frame,
#      so an older file plays as it did.
# v107: interceptions fold into takeaways, NHL-style (a turnover is one event:
#      a pass picked off is the defender's takeaway and charges the passer
#      nothing). PlayerStats.to_array drops `interceptions` (index 18), so it
#      goes from 30 fields to 29 and every later field shifts down one. A v106
#      peer would refuse every stats payload as malformed, so mixed builds
#      must be refused. Replay FORMAT_VERSION unchanged: a replay's box score
#      is a dictionary in its footer, and an older file's `interceptions`
#      reads as takeaways.
# v108: penalty time is seconds. PlayerStats.to_array's index 20 (`pim`,
#      two a minor) becomes `pim_seconds`, a minor's length on the match's
#      clock for each penalty assessed. Same size, new unit: a client uploads
#      its career row from the stats the host sends, so a v107 host would put
#      two a minor into a v108 client's seconds, and mixed builds must be
#      refused. Replay FORMAT_VERSION unchanged: no replay reader reads it.
# v109: the keeper's wire set (KeeperWireTail) grows by the pad he has out
#      (KeeperPadOut: the side asked, the side out and how far, three s16)
#      and his hands set low (KeeperHandsLow: the height asked and the one
#      they are set for, two s16) and his knee shuffle's steps
#      (KeeperKneeShuffle: the side he goes, how far through a pair of steps
#      and how far in, three s16), and two of its fields gain a value: his mover a scoot on his knees
#      (KeeperMotor.Mover.KNEES) and his route's first move the same
#      (KeeperRoute.Do.KNEE_SHUFFLE). A v108 client would read a blob of the
#      wrong length and fall back to drawing him interpolated, and a v108
#      host's blob would re-seed a v109 client's keeper from misaligned
#      fields, so mixed builds must be refused. Replay FORMAT_VERSION
#      unchanged: a replay poses him from the goalie block, which no field of
#      this changes.
# v110: added notify_smart_ping_ack (reliable, host to all): the bot that took
#      a smart ping as its order and the pinger, so every teammate's screen
#      can show the bot answering. A new @rpc method shifts the rpc-config
#      ordering, so mixed builds must be refused. Replay FORMAT_VERSION
#      unchanged: pings are not recorded.
# v111: added notify_board_slam (reliable, host to all): a skater crashing into
#      the boards with no check involved, so every screen plays the boards'
#      reaction. A new @rpc method shifts the rpc-config ordering, so mixed
#      builds must be refused. Replay FORMAT_VERSION unchanged: the replay's
#      new "board_slam" event is a kind an older reader skips.
# v112: notify_board_hit carries the puck's speed square into the boards beside
#      its speed, so every screen rattles the glass for a puck driven into it
#      and not for one rimmed along it. The speed the board, post, net,
#      goalie and body-block cues carry is now the puck's as it met them, not
#      as it left. notify_deflection carries how far the blade changed the
#      puck's velocity, and beside it the speed the puck left at, which still
#      picks the cue's pitch. RPC signature changes; mixed builds must be
#      refused. Replay FORMAT_VERSION unchanged.
# v113: a downed body sheds more through its get-up than lying
#      (SkaterController.knockdown_getup_friction), on the tick, on a client's
#      forward-predicted render of it and on the host's rewind
#      (slide_down_forward). Nothing on the wire changed, so a mixed pair would
#      predict a get-up's slide apart silently; mixed builds must be refused.
#      Replay FORMAT_VERSION unchanged.
# v114: request_join carries whether the joiner shares gameplay stats, and
#      request_stat_sharing (reliable, client to host) carries a change to it
#      mid-session: the host uploads the match's shot log and leaves out the
#      shots of a player who does not share. An RPC signature change and a new
#      @rpc method; mixed builds must be refused. The same release changed
#      what a host adjudicates with nothing on the wire: a rewound snapshot
#      carries knockdown_timer, a client's replay projects a remote past
#      150 ms (RemoteController._SAMPLE_PREDICT_MAX_S), and a lobby seat
#      request off the wire must name a real seat. Replay FORMAT_VERSION
#      unchanged.
# v115: the poses a player strikes on the star graphics (FigurePoses): one
#      packed int on request_join, spawn_remote_skater, a lobby roster entry
#      and a joiner's roster entry (both after the title; the joiner's
#      carrier flag moves to field 20).
#      RPC signature changes. Replay FORMAT_VERSION unchanged.
# v116: the goalie's block carries whether he is committed to a slide across for
#      a one-timer (KeeperPositioning.crossing) and how much later he reads a
#      shot released as he goes across (KeeperShotRead._unset_s). An older
#      build decodes the block out of step; mixed builds must be refused.
# v117: the keeper's wire set (KeeperWireTail) grows by his trip out of his net
#      to play the puck (KeeperTrip), his stride (KeeperGlide) and who played
#      the puck last and from how far out. A v116 client would read a blob of
#      the wrong length, so mixed builds must be refused. Replay FORMAT_VERSION
#      unchanged: a replay poses him from the goalie block, which no field of
#      this changes.
# v118: a smart ping goes to the host as its type and target, and comes back with
#      the teammate it is for in place of a spot on the ice; PingRules.Type loses
#      GO_THERE and gains the wheel's calls. notify_defensive_duty is new, which
#      shifts every RPC index after it. Mixed builds must be refused. Replay
#      FORMAT_VERSION unchanged.
# v119: notify_intermission (reliable, host to clients) carries a break's length
#      and which plays its reel shows; the length is no longer a constant both
#      ends know. A new @rpc method; mixed builds must be refused. Replay
#      FORMAT_VERSION unchanged.
# v120: notify_game_start and notify_join_in_progress each grew a goalies arg,
#      the two goalies' names and numbers from the host's roster file.
#      notify_team_options is new: what the host set for each side in the lobby
#      (TeamOptions). Mixed builds must be refused. Replay FORMAT_VERSION unchanged: the header's
#      "goalies" is optional.
# v121: sync_tournament can carry a season (SeasonState.to_dict) in place of a
#      tournament. A v120 client would read it as no tournament and offer seats
#      and votes the host refuses. No RPC changed; mixed builds must be refused.
#      Replay FORMAT_VERSION unchanged.
# v122: a season's dict in sync_tournament carries its stat books, and the season
#      lobby's guests draw their own screens from them. A v121 client would show
#      the old table screen and none of the stats. No RPC changed; mixed builds
#      must be refused. Replay FORMAT_VERSION unchanged.
# v123: parties. notify_join_in_progress grew a free_play arg, so a joiner of a
#      friend's free play comes up in it, and it and notify_game_start grew a
#      standard arg, for a game with no lobby to go back to.
#      notify_party_free_play is new: the host takes everyone connected back to
#      free play. Mixed builds must be refused. Replay FORMAT_VERSION unchanged.
# v124: a player can be changed in a party's free play. request_player_look (client
#      to host) and notify_player_look (host to clients) are new. Mixed builds
#      must be refused. Replay FORMAT_VERSION unchanged.
# v125: a party goes to a server and back. go_to_server (leader to members),
#      request_party_home (client to server) and go_home (server to clients) are
#      new, which shifts every RPC index after them. Mixed builds must be refused.
#      Replay FORMAT_VERSION unchanged.
# v126: a client learns when a goal was scored. notify_goal grew goal_ts, the
#      instant the puck crossed the line on the host's clock, which a client's
#      goal replay times its slow motion and its cuts off. Mixed builds must be
#      refused. Replay FORMAT_VERSION unchanged.
# v127: public games, and parties that travel to them. request_join carries the
#      joiner's party, its size and an invite code, and go_to_server the first two.
#      notify_lobby_settings grew drop_in, notify_join_in_progress waiting (for a
#      bot's seat) and goes_on, and notify_game_start goes_on. go_to_lobby (leader to
#      members), take_listing (server to clients), request_removal (client to server)
#      and take_tournament (client to server) are new, which shifts every RPC index
#      after them. Mixed builds must be refused. Replay FORMAT_VERSION unchanged.
# v128: a party keeps its own Steam lobby at a stranger's game. go_to_server carries
#      one address (a server's, or "steam:<SteamID64>" for a player's machine),
#      whether it is a visit and how many go. request_join's party is the Steam
#      lobby's id. go_to_lobby is gone and sync_steam_ids (host to clients, every
#      player there) is new, which shifts the RPC indices. Mixed builds must be
#      refused. Replay FORMAT_VERSION unchanged.
# v129: the hip flip. The input record's second flag byte carries
#      hip_flip_pressed in bit 1, and the skater block's body state byte the flip
#      under way: bit 1 that there is one, bit 7 that it is to forward. No size
#      change, but a v128 host would never turn a client that predicts the
#      turn; mixed builds must be refused. Replay FORMAT_VERSION unchanged:
#      playback draws the facing and reads neither bit.
# v130: faces. The int that carried a skin tone (request_join, the spawn and
#      roster messages, a player's shared look) is a packed FaceConfig. A bare tone
#      is a valid code, but a v129 peer would clamp a packed one to its deepest
#      tone; mixed builds must be refused. Replay FORMAT_VERSION unchanged: the
#      roster keeps its `skin_tone` key.
# v131: an input margin measured for each client (docs/adaptive-input-margin-plan.md).
#      The input batch header grows a u8, the margin in the stamps in 0.25 ms steps
#      (6 -> 7 bytes), host_ping carries the margin the host asks for, and a claim's
#      input_lead_ms may run from 11.1 ms to 144.4. Mixed builds must be refused.
#      Replay FORMAT_VERSION unchanged.
# v132: the release snap. A wrister or a quick pass rides the blade for a few ticks
#      after the button (SkaterStateMachine.State.RELEASE_SNAP, the ninth shot
#      state). shot_state moves out of the skater block's flags byte into one of
#      its own, 4 bits, beside the ticks until the puck leaves (59 -> 60 B).
#      Mixed builds must be refused. Replay FORMAT_VERSION 22 -> 23: the recorded
#      frames carry the block.
# v133: committed releases are announced. The puck block grows from 13 to 25 B: after
#      the carrier index, the shot or pass settled but still on the blade (ticks
#      until it leaves and whether it is a slapshot, who lets it go, where from, its
#      velocity), which every other client plays on its tick. notify_shot carries
#      the shooter's peer id. Mixed builds must be refused. Replay FORMAT_VERSION
#      23 -> 24: the recorded frames carry the block.
