class_name FileReplayDriver
extends Node

# Scene-level driver for full-game .mreplay playback. Companion to
# GoalReplayDriver — both consume the same ReplayPlaybackEngine, but where
# GoalReplayDriver runs on the live host and freezes the simulation,
# FileReplayDriver runs in the offline ReplayViewer scene, walks an
# arbitrary virtual clock (with seek + speed control), and drives actors
# that have no networking attached.
#
# Setup expects a roster + frame list parsed from ReplayFileReader.read().
# World-state frames feed the playback engine; event frames (kind=="goal",
# "player_joined", "player_left", …) replay through event_emitted at their
# host_ts so the viewer can update HUD banners and roster on the fly.
#
# Testing: the clock, seek and event contract run actor-less in
# test_file_replay_driver_seeks; posing LIVE scene actors through
# ReplayPlaybackEngine is integration-only.

@export var playback_speed: float = 1.0

# Brackets larger than this are treated as recording gaps (e.g. host's
# goal-replay window — broadcasts pause for ~8 s). Without special handling
# the interpolator would drift actors smoothly across the gap; instead we
# hold the FROM frame for _GAP_DWELL_S of virtual time so the moment that
# triggered the gap registers, then jump straight to the post-gap timestamp.
# Normal-play brackets are well under this (45 Hz = ~22 ms, throttled to
# REPLAY_FILE_RATE on disk, ~44 ms; jitter adds tens of ms on top). Dead-puck
# phases record only their first frame, so their brackets ARE gaps by design.
const GAP_THRESHOLD_S: float = 0.5
# Dwell scales with playback_speed (uses virtual clock, not wall time) so
# at 4× the dwell flies by — consistent with the rest of playback where
# speed multiplies everything.
const _GAP_DWELL_S: float = 0.5
# Playing stretches, the last frame of one is held this long before the wipe to
# the next, which then takes COVER_TIME to hide it: the reels' beat in all.
const _STRETCH_HOLD_S: float = IntermissionReelRules.CLIP_GAP_S - ReplayStinger.COVER_TIME
# A stretch this close ahead is played into rather than wiped to.
const _PLAY_INTO_S: float = 1.5

# Events the clock crosses while PLAYING. A seek emits none of the events it
# jumps over, in either direction: their sounds and bursts belong to moments
# the viewer never showed.
signal event_emitted(event: Dictionary)
# Fires after a seek that jumped over a player_joined / player_left, either
# way, so the viewer can rebuild the roster as of the new clock: tear down,
# respawn the header roster, apply the roster events ≤ t (the list handed
# over, which carries every event kind up to the clock). A seek that crosses
# none leaves the actors standing, which is what keeps a short step from
# respawning them.
signal roster_rebuild_requested(events_through_t: Array)
# Fires after every seek (each step of a slider drag included), once the frame
# at the new clock is posed when paused. Whatever was still sounding or drifting
# from the old clock is the listener's to cut.
signal seeked
signal paused_changed(paused: bool)
signal game_state_changed(game_state: Dictionary)
signal playback_ended
# Playing stretches, the clock is stopped short of `next`, for the listener to
# cover the screen and call go_to_next_stretch.
signal stretch_awaited(next: Highlight)
# Fires right after a frame is applied whose world state jumped discontinuously
# from the previously shown one: a seek, a recording-gap skip, or a faceoff
# reset (dead-puck teleport to the dot). Tracking cameras should CUT to the new
# action on this — smoothly panning across a teleport reads as the camera
# drifting off the play (e.g. lingering on the goalie while the faceoff frame
# is already up).
signal playback_discontinuity

var _codec: WorldStateCodec = null
# peer_id → PlayerRecord; built by the viewer from the .mreplay header roster.
# Avoids the heavyweight PlayerRegistry setup (state machine + teams + spawn
# wireup) that the live game uses.
var _records: Dictionary = {}
var _puck: Puck = null
var _goalie_controllers: Array[GoalieController] = []

# Filtered frame stream — index-aligned arrays keep the frame lookup hot
# without the per-frame Dictionary access cost.
var _frames: Array[PackedByteArray] = []
var _timestamps: Array[float] = []
# Goal events sorted by host_ts; replayed once each as virtual_clock crosses.
var _events: Array[Dictionary] = []
var _next_event_idx: int = 0

var _virtual_clock: float = 0.0
var _start_ts: float = 0.0
var _end_ts: float = 0.0
var _paused: bool = true
var _last_emitted_game_state: Dictionary = {}

# Which frames bracket the virtual clock, decoded once per bracket. Also holds
# the forward-scan hint, so a normally-advancing clock costs O(1) per lookup.
var _cursor := ReplayFrameCursor.new()

# Set by a seek that crosses a roster event; cleared by commit_drag (or by a
# same-call seek when allow_rebuild=true). The viewer's roster rebuild
# queue_frees and respawns every actor, so doing it per-pixel during a slider
# drag produces a visible strobe. seek_drag() defers the rebuild until
# drag_ended.
var _has_pending_rebuild: bool = false

# Armed by seeks, gap skips, and the faceoff-reset bracket advance; consumed
# (emitted as playback_discontinuity) at the end of the next successful
# _apply_current_frame, so listeners always see the post-jump world state.
var _pending_discontinuity: bool = false
# Phase of the currently-applied bracket's FROM frame — detects the advance
# onto a faceoff-reset keyframe (see _apply_current_frame). -1 until the
# first bracket decodes.
var _last_from_phase: int = -1

# The only parts of the recording to play, in order and apart (play_only); empty
# to play all of it.
var _stretches: Array[Highlight] = []
# Wall seconds until the next stretch is awaited, and whether it is already;
# negative while the clock is running.
var _stretch_hold_s: float = -1.0
var _is_awaiting_stretch: bool = false
var _is_dragging: bool = false


func setup(codec: WorldStateCodec,
		records: Dictionary,
		puck: Puck,
		goalie_controllers: Array,
		decoded_frames: Array) -> void:
	_codec = codec
	_cursor.bind(codec)
	_records = records
	_puck = puck
	_goalie_controllers = []
	for gc: GoalieController in goalie_controllers:
		_goalie_controllers.append(gc)
	_frames.clear()
	_timestamps.clear()
	_events.clear()
	# Each stream is read as sorted (the cursor's scan, the event index), and a
	# file may hold records a fraction of a millisecond out of order: a late
	# stamp is raised to the one before it.
	var frame_ts: float = -INF
	var event_ts: float = -INF
	for entry: Dictionary in decoded_frames:
		var kind: int = entry.kind
		if kind == ReplayFileWriter.KIND_WORLD_STATE:
			frame_ts = maxf(entry.host_ts, frame_ts)
			_frames.append(entry.payload)
			_timestamps.append(frame_ts)
		elif kind == ReplayFileWriter.KIND_EVENT:
			var parsed: Variant = JSON.parse_string(
					(entry.payload as PackedByteArray).get_string_from_utf8())
			if parsed is Dictionary:
				event_ts = maxf(entry.host_ts, event_ts)
				_events.append({"host_ts": event_ts, "data": parsed as Dictionary})
	if _frames.is_empty():
		return
	_start_ts = _timestamps[0]
	_end_ts = _timestamps[_timestamps.size() - 1]
	_virtual_clock = _start_ts
	# Mirror the virtual clock into NetworkManager._replay_clock so any code
	# path that consults estimated_host_time() during file replay (debug
	# overlays, draw callbacks, future ghost handling) sees the playback
	# timeline rather than 0. Sync the same way GoalReplayDriver does.
	NetworkManager.set_replay_clock(_virtual_clock)
	_paused = true


# ── Playback controls ────────────────────────────────────────────────────────

func play() -> void:
	if _frames.is_empty():
		return
	if not _stretches.is_empty() and _next_stretch() == null:
		_seek_internal(_stretches[0].from_ts, true)
	elif _virtual_clock >= _end_ts:
		# End-of-replay restart — full backward seek with immediate rebuild.
		_seek_internal(_start_ts, true)
	_set_paused(false)


func pause() -> void:
	_set_paused(true)


func _set_paused(paused: bool) -> void:
	if _paused == paused:
		return
	_paused = paused
	paused_changed.emit(paused)


func toggle_pause() -> void:
	if _paused:
		play()
	else:
		pause()


func is_paused() -> bool:
	return _paused


func seek(t: float) -> void:
	_seek_internal(clampf(t, _start_ts, _end_ts), true)


# Seconds of recorded time, signed. Unlike step_frame this is a fixed delta, so
# it lands inside a recording gap as readily as on a frame; playback's own gap
# skip carries the clock out of it.
func step_seconds(seconds: float) -> void:
	seek(_virtual_clock + seconds)


# Frame-step while paused. direction>0 jumps to the next recorded world-state
# frame, direction<0 to the previous. Uses the recorded host_ts (rather than a
# fixed delta) so gaps in the recording don't show up as a stalled step —
# stepping across the host's goal-replay window jumps in one press.
func step_frame(direction: int) -> void:
	if _frames.is_empty() or direction == 0:
		return
	var idx: int = _cursor.find_index(_timestamps, _virtual_clock)
	if idx < 0:
		idx = 0
	# Backward from an in-bracket clock should land on the bracket's FROM
	# frame (idx itself), not idx-1. Forward always jumps a full bracket.
	var target_idx: int
	if direction > 0:
		target_idx = idx + 1
	else:
		target_idx = idx if _virtual_clock > _timestamps[idx] else idx - 1
	target_idx = clampi(target_idx, 0, _timestamps.size() - 1)
	seek(_timestamps[target_idx])


# Lightweight seek used while the user is dragging the seek slider. Walks
# the clock and refreshes the visible frame, but defers the roster rebuild
# (queue_free + respawn of every actor — visible strobe at slider step
# granularity). drag_ended must call commit_drag() to flush the pending
# rebuild once at the final drag position.
func seek_drag(t: float) -> void:
	_is_dragging = true
	_seek_internal(clampf(t, _start_ts, _end_ts), false)


# Flush a pending roster rebuild queued by seek_drag. Idempotent — no-op if
# nothing is pending (e.g. the drag never went backward, or commit was
# already called).
func commit_drag() -> void:
	_is_dragging = false
	_maybe_emit_pending_rebuild()


func _seek_internal(t: float, allow_rebuild: bool) -> void:
	if roster_changes_between(_events, _virtual_clock, t):
		_has_pending_rebuild = true
	_pending_discontinuity = true
	_stop_waiting()
	_virtual_clock = t
	_cursor.reset()
	_next_event_idx = _find_next_event_idx(_virtual_clock)
	# Posed inline, playing or paused: a paused _process never would, and a
	# frame drawn before the next one must not show the old clock's world.
	_apply_current_frame(0.0)
	if allow_rebuild:
		_maybe_emit_pending_rebuild()
	seeked.emit()


# Whether a player joined or left between two clocks, in either order: the
# roster standing at one is then not the roster at the other.
static func roster_changes_between(events: Array[Dictionary], a: float, b: float) -> bool:
	var lo: float = minf(a, b)
	var hi: float = maxf(a, b)
	for event: Dictionary in events:
		if event.host_ts <= lo:
			continue
		if event.host_ts > hi:
			break
		var kind: String = (event.data as Dictionary).get("kind", "")
		if kind == "player_joined" or kind == "player_left":
			return true
	return false


func _maybe_emit_pending_rebuild() -> void:
	if not _has_pending_rebuild:
		return
	_has_pending_rebuild = false
	var snapshot: Array = []
	for i: int in _next_event_idx:
		snapshot.append(_events[i].data)
	roster_rebuild_requested.emit(snapshot)
	# The rebuild spawns every skater on his faceoff spot; pose them before a
	# frame can draw them there.
	_apply_current_frame(0.0)


# ── Playing only parts of it ─────────────────────────────────────────────────

# From here on only `stretches` play: the clock, wherever it stands or is put,
# goes on to the next of them. Empty plays the whole recording again.
func play_only(stretches: Array[Highlight]) -> void:
	_stretches = stretches
	_stop_waiting()


# Answers stretch_awaited. A seek, or play_only, in between has called it off.
func go_to_next_stretch() -> void:
	if not _is_awaiting_stretch:
		return
	var next: Highlight = _next_stretch()
	if next != null:
		seek(next.from_ts)


# The stretch the clock is in or before; null after the last.
func _next_stretch() -> Highlight:
	for stretch: Highlight in _stretches:
		if stretch.to_ts > _virtual_clock:
			return stretch
	return null


func _stop_waiting() -> void:
	_stretch_hold_s = -1.0
	_is_awaiting_stretch = false


# Steps the wait between two stretches. False when there is none, and the clock
# runs.
func _wait_for_stretch(delta: float) -> bool:
	if _stretches.is_empty() or _is_dragging or _is_awaiting_stretch:
		return _is_awaiting_stretch
	var next: Highlight = _next_stretch()
	if next == null:
		_set_paused(true)
		playback_ended.emit()
		return true
	if _stretch_hold_s < 0.0:
		if _virtual_clock >= next.from_ts - _PLAY_INTO_S:
			return false
		_stretch_hold_s = _STRETCH_HOLD_S if _is_on_a_stretchs_end() else 0.0
	_stretch_hold_s -= delta
	if _stretch_hold_s <= 0.0:
		_is_awaiting_stretch = true
		stretch_awaited.emit(next)
	return true


func _is_on_a_stretchs_end() -> bool:
	for stretch: Highlight in _stretches:
		if stretch.to_ts == _virtual_clock:
			return true
	return false


# ── Read accessors for the viewer HUD ────────────────────────────────────────

func get_virtual_clock() -> float:
	return _virtual_clock


func get_start_ts() -> float:
	return _start_ts


func get_duration() -> float:
	return _end_ts - _start_ts


# Every recorded event as { host_ts, data }, sorted by host_ts. The driver's
# own list, handed out uncopied because the HUD reads it every frame: read it,
# never write it.
func get_events() -> Array[Dictionary]:
	return _events


# One of find_highlights as a clip GoalReplayDriver can air, less its credit and
# the wipe's colors.
func cut_clip(highlight: Highlight) -> Dictionary:
	if highlight.type != Highlight.Type.GOAL:
		return ReplayFileClips.play(_frames, _timestamps, _events, highlight)
	return ReplayFileClips.goal(_frames, _timestamps, _events,
			ReplayFileClips.goal_of(_events, highlight))


# `roster` is the file header's.
func find_highlights(roster: Array) -> Array[Highlight]:
	return ReplayHighlightTrack.find(_frames, _timestamps, _events, roster)


# ── Driving ──────────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	if _paused or _frames.is_empty():
		return
	if _wait_for_stretch(delta):
		return
	var stretch: Highlight = _next_stretch() if not _is_dragging else null
	_virtual_clock += delta * playback_speed
	_skip_recording_gaps()
	if stretch != null:
		_virtual_clock = minf(_virtual_clock, stretch.to_ts)
	# Pass the virtual-time advance (playback-speed-scaled), not the wall-frame
	# delta, so the skater leg gait strides in cadence with on-screen motion at
	# any playback speed. Seeks call _apply_current_frame(0.0) — no advance.
	var sim_delta: float = delta * playback_speed
	if _virtual_clock >= _end_ts:
		_virtual_clock = _end_ts
		_apply_current_frame(sim_delta)
		_emit_due_events()
		_set_paused(true)
		playback_ended.emit()
		return
	_apply_current_frame(sim_delta)
	_emit_due_events()


# When the virtual clock would otherwise sit on a gap bracket (host paused
# broadcasting during a goal-replay cinematic, or any future broadcast
# pause), jump straight to the post-gap timestamp so the viewer doesn't
# stare at a frozen goal-moment frame for 8 wall-clock seconds. Goal
# events are still surfaced because _emit_due_events catches anything
# with host_ts <= the new virtual_clock on the next tick.
func _skip_recording_gaps() -> void:
	var idx: int = _cursor.find_index(_timestamps, _virtual_clock)
	if idx < 0 or idx >= _frames.size() - 1:
		return
	var bracket_dt: float = _timestamps[idx + 1] - _timestamps[idx]
	if bracket_dt <= GAP_THRESHOLD_S:
		return
	# Hold the FROM frame for _GAP_DWELL_S of virtual time so the moment
	# that triggered the gap (goal, period end) registers visually before
	# the snap.
	if _virtual_clock - _timestamps[idx] < _GAP_DWELL_S:
		return
	_virtual_clock = _timestamps[idx + 1]
	_pending_discontinuity = true


func _apply_current_frame(sim_delta: float) -> void:
	# Keep NetworkManager._replay_clock in lockstep with the virtual clock
	# so estimated_host_time() reflects playback position rather than 0.
	# Mirrors GoalReplayDriver._process. Set every apply (rather than once
	# per _process tick) so seek-while-paused keeps the clock fresh too.
	NetworkManager.set_replay_clock(_virtual_clock)
	if not _cursor.seek(_frames, _timestamps, _virtual_clock):
		return
	if _cursor.bracket_changed():
		# Advancing onto a FACEOFF_PREP keyframe is the moment the world
		# teleports to the faceoff layout — a discontinuity even when the
		# preceding bracket was short (whistle faceoffs: the reset frame
		# arrives one normal ~33 ms bracket after the last live frame, so
		# the gap-skip path above never sees it).
		var from_phase: int = _snap_phase(_cursor.from_snap())
		if from_phase == GamePhase.Phase.FACEOFF_PREP \
				and _last_from_phase != GamePhase.Phase.FACEOFF_PREP:
			_pending_discontinuity = true
		_last_from_phase = from_phase
	# The viewer's own tween policy, which is why it doesn't take the cursor's
	# alpha: hold the FROM frame across a recording gap or a faceoff reset and
	# let the jump land as a clean cut, rather than sweeping every actor across
	# the rink in one bracket.
	var bracket_dt: float = _cursor.bracket_dt()
	var t: float = 0.0
	if bracket_dt > 0.0 and bracket_dt <= GAP_THRESHOLD_S and not _is_faceoff_reset_bracket():
		t = _cursor.alpha()
	ReplayPlaybackEngine.apply_interpolated_snapshot(
			_cursor.from_snap(), _cursor.to_snap(), t, bracket_dt, sim_delta,
			_records, _puck, _goalie_controllers)
	# Emit game-state changes (score / phase / period / clock) so the viewer
	# HUD doesn't have to poll every tick. Compare-and-emit avoids spamming
	# subscribers with the same dict every frame.
	var gs: Dictionary = _cursor.to_snap().get("game_state", {})
	if not gs.is_empty() and gs != _last_emitted_game_state:
		_last_emitted_game_state = gs
		game_state_changed.emit(gs)
	if _pending_discontinuity:
		_pending_discontinuity = false
		playback_discontinuity.emit()


# A bracket whose TO frame enters FACEOFF_PREP spans the dead-puck reset (puck
# teleported to the dot, skaters relocated to their approach starts). Tweening
# across it would sweep every actor through the rink in one bracket — hold the
# FROM frame instead and let the reset land as a clean cut when the clock
# reaches the keyframe.
func _is_faceoff_reset_bracket() -> bool:
	var to_phase: int = _snap_phase(_cursor.to_snap())
	return to_phase == GamePhase.Phase.FACEOFF_PREP \
			and _snap_phase(_cursor.from_snap()) != to_phase


static func _snap_phase(snap: Dictionary) -> int:
	var gs: Variant = snap.get("game_state")
	if gs is Dictionary:
		return int((gs as Dictionary).get("phase", -1))
	return -1


func _emit_due_events() -> void:
	while _next_event_idx < _events.size() and _events[_next_event_idx].host_ts <= _virtual_clock:
		event_emitted.emit(_events[_next_event_idx].data)
		_next_event_idx += 1


func _find_next_event_idx(t: float) -> int:
	for i: int in _events.size():
		if _events[i].host_ts > t:
			return i
	return _events.size()
