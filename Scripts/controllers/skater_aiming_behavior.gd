class_name SkaterAimingBehavior
extends RefCounted

# ── Wrister charge state ──────────────────────────────────────────────────────
# Cursor (intent) position in SCREEN-space, packed into a Vector3 as
# (screen.x, 0, screen.y) — the previous tick's, which the cursor-speed EMA
# differences against. Screen space is the camera-immune frame — pixel motion
# captures pure mouse drag intent regardless of camera lag, body rotation, or
# skater locomotion.
# Public (no underscore): LocalController saves and restores it across
# reconcile() replay alongside the rest of the charge state.
var prev_intent_pos: Vector3 = Vector3.ZERO
# EMA of the raw SCREEN-space cursor speed (px/s) — THE wrister power signal.
# Unfiltered hand motion, NOT the ROM-clamped, speed-capped blade speed: flick
# fast = hard, sweep slow = soft. Saved/restored across reconcile
# like the rest of the charge state.
var cursor_speed_ema: float = 0.0
# World position of the blade/puck at the MOMENT the wrister charge began (mouse
# down), captured in reset_wrister. A human shot's aim ORIGIN is this point
# carried along with the body (wrister_origin_at): the frozen puck rides with the
# skater, and the release fires from where it sits. Pinned at stroke start rather
# than read off the live blade, which swings with the address and the coil.
# Saved/restored across reconcile like the rest of the charge state (set once on
# the entry edge; restored so replay can't re-perturb).
var wrister_origin_world: Vector3 = Vector3.ZERO
# Skater world position (XZ, y = 0) at that same charge-start moment — the
# reference the frozen puck rides along from. Saved/restored across reconcile
# alongside wrister_origin_world.
var wrister_origin_skater_pos: Vector3 = Vector3.ZERO

# ── Slapper charge state ──────────────────────────────────────────────────────
var slapper_charge_timer: float = 0.0
# False through a carried slapshot's set-up, while the blade is still taking the
# puck to the strike spot and the charge has not started. Saved/restored across
# reconcile with the charge timer.
var slapper_setup_done: bool = true
# The shot line a carried slapshot's feet set up on (world XZ, unit), from the
# set-up's end; ZERO while the aim is free. Saved/restored with the set-up flag.
var slapper_stance_line: Vector2 = Vector2.ZERO
var one_timer_window_timer: float = 0.0
# Seconds until a committed one-timer's blade lands, and how long the whole swing
# was given. Saved/restored across reconcile like the other shot timers: the
# replay loop ticks the first.
var one_timer_retention_timer: float = 0.0
var one_timer_swing_s: float = 0.0
# Where the swing is going to meet a loose feed, in the skater's frame like the
# strike spot; not finite for a swing that meets nothing. Saved/restored with it.
var one_timer_contact_local: Vector2 = Vector2.INF

# ── Wrister ───────────────────────────────────────────────────────────────────

func reset_wrister(initial_intent_pos: Vector3,
		initial_origin_world: Vector3 = Vector3.ZERO,
		initial_origin_skater_pos: Vector3 = Vector3.ZERO) -> void:
	cursor_speed_ema = 0.0
	prev_intent_pos = initial_intent_pos
	wrister_origin_world = initial_origin_world
	wrister_origin_skater_pos = initial_origin_skater_pos


# Where the frozen puck sits now, for a skater at `skater_pos`: the pin carried
# by the body's travel since the charge began. Translation only — the facing is
# frozen through the wind-up.
func wrister_origin_at(skater_pos: Vector3) -> Vector3:
	return wrister_origin_world + Vector3(skater_pos.x - wrister_origin_skater_pos.x, 0.0,
			skater_pos.z - wrister_origin_skater_pos.z)


# Raw screen-space cursor speed (px/s), EMA-smoothed — THE wrister power signal.
func tick_wrister_charge(intent_pos: Vector3, delta: float,
		cursor_speed_smoothing: float) -> void:
	if delta > 0.0:
		var screen_delta := intent_pos - prev_intent_pos
		screen_delta.y = 0.0
		var inst_speed: float = screen_delta.length() / delta
		var a: float = clampf(cursor_speed_smoothing * delta, 0.0, 1.0)
		cursor_speed_ema = lerpf(cursor_speed_ema, inst_speed, a)
	prev_intent_pos = intent_pos


# ── Slapper ───────────────────────────────────────────────────────────────────

func reset_slapper() -> void:
	slapper_charge_timer = 0.0
	slapper_setup_done = true
	slapper_stance_line = Vector2.ZERO
	one_timer_window_timer = 0.0
	one_timer_retention_timer = 0.0
	one_timer_swing_s = 0.0
	one_timer_contact_local = Vector2.INF


func tick_slapper(delta: float) -> void:
	slapper_charge_timer += delta


func tick_one_timer_window(delta: float) -> void:
	if one_timer_window_timer > 0.0:
		one_timer_window_timer -= delta


func tick_one_timer_retention(delta: float) -> void:
	if one_timer_retention_timer > 0.0:
		one_timer_retention_timer -= delta
