class_name Puck
extends Node3D

# The live puck's group — how the ice's cue field finds it without a reference
# handed down from the orchestrator (the replay viewer spawns its own).
const GROUP: StringName = &"puck"

signal puck_released()
# `checker` is the defender who took the puck (poke / stick-lift / body-check),
# or null when no skater caused it (a goalie poke — no skater takeaway credit).
signal puck_stripped(ex_carrier: Skater, checker: Skater)
signal puck_touched_loose(skater: Skater)  # blade redirect (deflection, tip-in)
signal puck_body_blocked(skater: Skater)   # puck absorbed by a player's body
signal puck_touched_goalie(goalie: Goalie)  # puck contacted a goalie StaticBody3D part while uncarried
# He closed his hand on it — the one save outcome that ends the play.
# Host-only; the goalie controller answers by pinning the puck in the glove.
signal puck_caught_by_goalie(goalie: Goalie)
signal puck_touched_post  # puck contacted any HockeyGoal geometry while uncarried
signal puck_hit_boards     # uncarried puck struck rink boards at meaningful speed
signal puck_hit_goal_body  # uncarried puck struck net panel or skirt (non-pipe goal geometry)

@export var max_speed: float = 38.0
# How hard the contact whose signal is being emitted was (m/s), good while it
# is. For the boards, post, net, goalie and a body block it is the puck's speed
# as it met them: its velocity by then is the rebound's, and a hard hit dies on
# what it strikes. For a blade on the loose puck it is how far the blade changed
# the puck's velocity, which is small for a tip and large for a swing.
var contact_speed: float = 0.0
# How much of the speed it last met the boards at was square into them (m/s): a
# rim along them has next to none, however fast the puck. Host only.
var board_impact_speed: float = 0.0
@export var reattach_cooldown: float = 0.5
@export var nudge_cooldown: float = 0.18  # short re-grab denial after a self nudge tap
@export var ice_height: float = GameRules.PUCK_COLLISION_HALF_HEIGHT  # disc bottom rests on y=0
@export var pickup_max_speed: float = 8.0
# Catch ceiling in the RECEIVER'S frame (puck velocity − skater velocity): 22 ≈
# 49 mph closing catches with the blade at the rim of its reach, and
# alignment_receive_bonus lifts it to 30 with the blade on the puck's line
# (PuckReceptionRules.path_offset). Calibrated to real reception, not to game
# pass speeds — force math on PuckReceptionRules.should_receive.
@export var deflect_min_speed: float = 22.0
# A catch whose reception load is above settle_clean_load leaves the receiver
# settling — no on-puck action — for up to settle_max_s at the ceiling. 0.30 is
# clean to ~12 m/s at the rim, ~16 on the line (docs/stick-settling-plan.md).
var settle_clean_load: float = 0.30
var settle_max_s: float = 0.40
# Past bobble_load (less bobble_edge_share of it at the rim of the reach —
# PuckReceptionRules.bobble_load_at) the catch fails softly instead
# (apply_reception_bobble). 0.67 is ~24.6 m/s with the blade on the puck's line,
# ~14 at the rim — the NHL failed-reception means (13–22) fall between
# (docs/stick-settling-plan.md).
var bobble_load: float = 0.67
var bobble_edge_share: float = 0.4
# A bobble's exit (PuckCollisionRules.bobble_velocity): the cupped face keeps
# 0.35 of the glance, the hands let 0.45 of the deflect through — ~2.5 m/s off
# him for any 16–28 m/s pass, a metre clear of his blade when his lockout ends.
var bobble_tangential_retain: float = 0.35
var bobble_pace_retain: float = 0.45
# The hop a hard pass driven into the face pops it with (squeeze_lift_speed on
# the into-face closing speed): a glancing bobble barely leaves the ice, a
# square 18 m/s one hops ~16 cm.
var bobble_lift_threshold: float = 6.0
var bobble_lift_gain: float = 0.15
var bobble_lift_max_speed: float = 1.9
# The hop (PuckReceptionRules.hop_height) that alone fills a blade's catch
# capacity. At 7 cm a soft saucer's first bounce (2–3 cm) only settles, and
# anything that hops over a blade bobbles when met on its way up or down.
var hop_catch_ceiling: float = 0.07
# A puck bobbled for its hop, not its pace, drops close: at least this fast off
# him, in a hop this share of the last one's speed off the ice, his again after
# the lockout.
# Half the speed is a quarter of the height, so a second try nearly always holds.
var live_bobble_min_pace: float = 2.5
var live_bobble_hop_retain: float = 0.5
var live_bobble_cooldown: float = 0.22
@export var alignment_receive_bonus: float = 8.0
# Passive-blade deflection via a normal/tangential decomposition (see
# PuckCollisionRules.deflect_velocity). The component INTO the blade face rebounds
# with a restitution; the component ALONG the face (a glance) is preserved. From
# one model this yields both real outcomes: a SQUARE hit off a hard puck dies in
# front (a bobble — see bobble_speed_threshold), while a GLANCING hit keeps its
# pace and only bends its line (a true tip/redirect). No angle cap is needed — the
# only way to reverse the puck is a square hit, and a square hard hit is killed by
# the low restitution, so there is no fast carom to clamp.
#   restitution eases from the soft/slow value toward the hard value as puck speed
#   climbs to deflect_speed_ref, so a squared blade smothers a slapper instead of
#   pinballing it. The falloff SHAPE is measured reality: puck COR decreases
#   roughly linearly with impact speed (0.50 at 15 mph → 0.34 at 85, rigid plate,
#   room temp) and frozen game-temp pucks plateau near 0.27 (WSU Sports Science
#   Lab, "Experimental Characterization of Ice Hockey Sticks and Pucks"). This
#   lerp evaluates to ≈0.27 right at deflect_min_speed — matching the frozen-puck
#   measurement where natural deflects begin — and bottoms below it because a
#   hand-held blade absorbs more than the rigid plate the lab measured against.
@export var deflect_normal_restitution: float = 0.6       # soft/slow puck bounces off the face
@export var deflect_normal_restitution_min: float = 0.15  # hard puck (at/above ref) barely rebounds — it dies; < 0 disables falloff
@export var deflect_tangential_retain: float = 0.85       # glancing slide is largely kept (a redirect keeps pace)
@export var deflect_speed_ref: float = 30.0               # speed (m/s) at which restitution bottoms out
@export var deflect_cooldown: float = 0.3
# The most a deliberate tip turns the puck, with the blade held square beside
# the body (PuckCollisionRules.tip_turn): about the most a real redirect takes.
var deflect_max_turn_deg: float = 25.0
# Signed per-loft-level redirect for a deliberate deflect, expressed as a fixed
# VERTICAL LAUNCH SPEED (m/s) — the SAME loft model shots use (ShotMechanics.loft_y),
# not a fixed angle. Fixed-angle ties the tip's apex to the incoming puck's pace
# (apex ∝ pace²), so a hard tip sails over the net; a fixed launch speed gives a
# CONSISTENT apex regardless of pace, and the redirect keeps its horizontal pace
# minus what's carved into the lift (energy-conserving, like a lofted shot).
# The loft level picks which one (PuckCollisionRules.deflect_loft_speed). The
# three up-tips are sized to put a tip off the ice 5 m from the goal line (a man
# 4 m out, his blade a metre ahead of him), at the ~23 m/s a typical tip keeps of
# a point shot, on the shot ladder's targets at the goal line: over the
# butterfly pad (0.41 m), the armpit (0.70 m), upstairs (0.99 m).
# Farther or slower tips arrive higher, a puck met in the air higher still, so a
# HIGH tip from the top of the slot can clear the bar.
@export var deflect_low_loft_speed: float = 2.9
@export var deflect_mid_loft_speed: float = 4.2
@export var deflect_high_loft_speed: float = 5.5
@export var deflect_down_loft_speed: float = 3.5   # drive an airborne puck down to the ice
# A deflect whose resulting speed lands below this reads as a BOBBLE — the blade
# smothered the puck (knocked it down) rather than redirecting it. The deflector
# gets the short bobble_cooldown so they can gather their own knockdown, instead
# of the full deflect_cooldown lockout; a genuine redirect (faster exit) keeps the
# lockout.
@export var bobble_speed_threshold: float = 11.0
@export var bobble_cooldown: float = 0.12
# The hit (PuckCollisionRules.hit_velocity). The swung face throws the puck off
# harder than a held one gives it back, since the hands drive through it: a
# still puck leaves a full swing (the build's max_blade_speed, 10 m/s) at 13
# m/s, a touch under the quick pass: no wind-up and no stance buys no more.
var hit_restitution: float = 0.3
# Share of a feed's pace across the swing a hit keeps, as a one-timer's does.
var hit_feed_grip: float = 0.25
# The hands' swing pace (m/s, over the body's) from which the swing's face
# starts to play the puck, and at which it is all the swing's. Below the first
# a blade is only held out; a deliberate swing is well past the second.
var hit_swing_min_speed: float = 1.5
var hit_swing_full_speed: float = 4.0
# The most pace a hit gives (m/s), however hard the feed it met: well short of
# a wrister's, so the one-timer stays the hard finish off a feed.
var hit_max_speed: float = 20.0
# A hopping puck comes off a hit hopping higher than it came, by this much of its
# launch speed, up to the cap (a ~30 cm hop): whacking a live puck keeps it live.
var hit_hop_gain: float = 1.35
var hit_hop_max_speed: float = 2.4
# How long a skater's feet leave a puck they just played alone.
var feet_cooldown: float = 0.25
# Poke exit speed scales with the blade-contest momentum (see
# PuckCollisionRules.poke_strip_velocity): a soft poke floors at min, a hard sweep
# squirts the puck up to max.
@export var poke_strip_min_speed: float = 3.0
@export var poke_strip_max_speed: float = 9.0
@export var poke_carrier_vel_blend: float = 0.5
@export var poke_checker_cooldown: float = 0.1
# Pinch hop for every stick-on-stick contest — pokes here, contested pickups via
# PuckController (PuckCollisionRules.pinch_lift_speed). Closing speed in m/s: a
# 5 m/s squeeze stays near the ice (~3 cm apex), a committed 8 m/s poke pops it
# ~14 cm, and one blade at max_blade_speed (10) into a still one hits the cap,
# a ~25 cm hop that is off the ice for ~0.45 s.
var pinch_lift_threshold: float = 2.5
var pinch_lift_gain: float = 0.3
var pinch_lift_max_speed: float = 2.2
# Delivered victim-impulse (BodyCheckRules.puck_strip_impulse — the REAL applied
# knockback |Δv|, via SkaterCollisionRules.victim_kick) needed to knock the puck
# off the carrier. Deliberately EQUAL to the full-check point on the stagger ladder
# (SkaterController.stagger_ref_impulse, 1.35): a hit hard enough to count as a
# full-strength check is exactly a hit hard enough to strip the puck. The
# equal-mass baseline lands there at ~4 m/s closing (medium build, 0.65 transfer)
# while mass moves it honestly: a heavier checker strips at lower closing speed, a
# lighter one needs more. Below it (down to stagger_min 0.6) a hit still staggers
# the carrier but leaves the puck on his stick — a jarring bump, not a turnover.
@export var body_check_strip_threshold: float = 1.35
@export var body_check_puck_speed: float = 3.0           # soft-strip trickle pace along the hit line
@export var body_check_loose_speed: float = 0.8          # forward carry a full-strength hit leaves (puck drops loose at contact)
# Delivered impulse at which the strip fully deadens the puck (jarred dead at the
# carrier's feet). Sits inside the reachable knockdown band so a solid
# knockdown-grade check kills the puck dead: at the 0.65 transfer, a ref up near
# 5.5 needs ~17 m/s closing and the deadening ramp never engages in real play.
@export var body_check_strip_ref_impulse: float = 3.5    # delivered impulse that fully deadens the strip (puck jarred dead)
@export var hit_pickup_cooldown: float = 0.6              # seconds victim cannot pick up after a hard hit
@export var hit_pickup_cooldown_threshold: float = 1.35   # delivered victim-impulse needed to apply hit pickup cooldown (see body_check_strip_threshold)
# A body block is a contact (PuckCollisionRules.body_block_velocity): the share of
# the frozen puck's rigid-wall COR a skater's padding keeps, and the puck's grip
# on his jersey. Between the goalie's chest (0.25) and leg pad (0.55) — padding
# over a body that gives. A committed shot-block crouch is set to absorb, so it
# keeps less.
var body_block_cor_scale: float = 0.40
var body_block_active_cor_scale: float = 0.25
var body_block_friction: float = 0.50
@export var body_block_cooldown: float = 0.1
# How fast a puck carried into a shot-blocker's body leaves it: a trickle, as
# one pressed into the goalie's gear leaves his (goalie_press_release_speed).
var block_strip_speed: float = 1.5
# Vertical clamp: PuckAuthorityRules.advance_loose_puck caps the puck's Y at
# ice_height + max_height and kills any remaining upward velocity. 3 m clears the
# side glass (HockeyRink wall_height 1.07 + glass_height 1.52 ≈ 2.6 m), so a hard
# deflection can visibly clear it without ever leaving the play area — the board carom is a height-independent XZ clamp, so height alone never
# lets the puck out of the rink.
@export var max_height: float = 3.0

# A puck further outside the rink boundary than this in a single step is a
# deliberate teleport (drill managers stash the puck at (100, 100) between
# attempts) and the analytic drive leaves it parked — the drill owns puck
# placement. Anything inside it is contained by construction: the shared step
# clamps the center to the rink's rounded rectangle every sub-step.
const CONTAINMENT_TELEPORT_SKIP: float = 2.0

var carrier: Skater = null
# Where the puck lay when `carrier` took it (host). The carrier's first pinned
# tick sweeps its net collision from here, so a pin can't start life on the far
# side of the twine from the puck it was picked up from. Kept apart from
# global_position because a lag-comp claim lands after the carrier's controller
# has run, so the puck is pinned once before the collision first sees it.
var picked_up_from: Vector3 = Vector3.ZERO
var pickup_locked: bool = false
# Host time of the last release/nudge — the last moment this puck was teleported
# onto a blade and given a wholesale new velocity. Host-side only; it exists so a
# lag-comped claim can ask "has the puck been played since the instant I saw it?"
# (ShotReleaseRules.one_timer_claim_is_stale). A claim rewinds to its own stamp,
# so it can otherwise pass its geometry gate against a puck that has since been
# fired somewhere else entirely — and then undo that shot. -1 = never played.
var last_played_time: float = -1.0
# The puck's velocity store — plain state, not an engine-integrated property.
# The analytic drive (host) and the gameplay interactions (deflects, pokes,
# strips, sweeps) read and write it. On clients PuckController owns motion and
# this holds whatever the last prediction/seed wrote (position is the
# replicated truth).
var linear_velocity: Vector3 = Vector3.ZERO
# Per-skater puck pickup cooldowns. Keyed by Skater.get_instance_id() rather
# than the Skater object directly so that the typed Dictionary's erase()
# validator doesn't reject freed-instance keys when a skater is queue_freed
# (e.g. tutorial puppet bot teardown) before the per-tick cleanup loop drops
# its stale entry. Public API still takes a Skater; the int conversion is
# internal.
#
# Values are ABSOLUTE expiry timestamps in the host's local_time() base — the
# same base StateBufferManager stamps its rewind snapshots with. Storing expiry
# (rather than a per-tick countdown) is what lets the lag-comp pickup resolver
# ask "was this skater on cooldown at their view-time?" via is_on_cooldown_at,
# consistent with how it rewinds is_ghost / shot_state. It also puts the cooldown
# clock on the same wall-time as the snapshot buffer instead of fixed-delta sim
# seconds (the two diverge under host dilation).
var _cooldown_timers: Dictionary[int, float] = {}
# Skater instance id → when his feet may play the puck again.
var _feet_ready_at: Dictionary[int, float] = {}
# Time source for cooldown expiry (host local_time). Injected by PuckController so
# the actor stays engine-clock-agnostic; falls back to monotonic wall-time for
# standalone use (tests that never run a lag-comp query).
var _now_provider: Callable = Callable()
# Reused scratch for the per-tick cooldown expiry sweep — cleared (capacity
# retained) each tick instead of reallocated, since cooldowns are active through
# most of live play (every touch arms a ~0.5s reattach window).
var _expired_cooldowns: Array[int] = []
var _is_server: bool = false
var _pending_reset: bool = false
var _pending_reset_xz: Vector2 = Vector2.ZERO
var _pending_reset_height: float = 0.0
# Full velocity queued by release()/nudge() for the analytic drive's next tick
# (get_release_velocity returns it until consumed), so same-frame consumers of
# the puck_released signal — and the drive itself — see the full XYZ launch
# vector (incl. loft vy) even though the release ran before the physics step.
var _pending_elevation_vel: Vector3 = Vector3.ZERO
# Callable (Skater) -> int team_id, or -1 if the skater isn't registered. Set
# by GameManager at spawn time so Puck doesn't reach upward for team checks.
var _team_resolver: Callable = Callable()

func set_team_resolver(resolver: Callable) -> void:
	_team_resolver = resolver

# The skater this peer draws carrying the puck (null while loose) — the host's
# carrier, or a client's pin. Only cosmetics read it (the spin, the on-ice
# cues, the minimap); unset, it is `carrier`.
var _carrier_view: Callable = Callable()
var _spin: PuckSpinRig = null

func set_carrier_view(view: Callable) -> void:
	_carrier_view = view

func drawn_carrier() -> Skater:
	var holder: Variant = _carrier_view.call() if _carrier_view.is_valid() else carrier
	return holder as Skater if is_instance_valid(holder) else null

# _init (not _ready) so a bare Puck.new() in tests has a working queue without
# entering the tree.
func _init() -> void:
	_event_types.resize(CONTACT_QUEUE_CAPACITY)
	_event_floats.resize(CONTACT_QUEUE_CAPACITY)
	_event_objs_a.resize(CONTACT_QUEUE_CAPACITY)
	_event_objs_b.resize(CONTACT_QUEUE_CAPACITY)


func _queue_contact_event(event_type: ContactEvent, obj_a: Object = null,
		obj_b: Object = null, value: float = 0.0) -> void:
	if _event_count >= CONTACT_QUEUE_CAPACITY:
		push_warning("Puck contact-event queue full — dropping event %d" % event_type)
		return
	_event_types[_event_count] = event_type
	_event_objs_a[_event_count] = obj_a
	_event_objs_b[_event_count] = obj_b
	_event_floats[_event_count] = value
	_event_count += 1


# Emits every queued contact signal in emission order. An event queued outside the
# physics frame (a lag-comp deflect applied on RPC arrival) drains on the NEXT
# frame's hook — still ahead of the first snapshot that reflects its state change —
# so its skater can have been freed in between; stale refs are skipped rather than
# emitted. A listener that queues a further event during the drain is serviced in
# the same pass (the loop re-reads _event_count), still ahead of the capture.
func drain_contact_events() -> void:
	var i: int = 0
	while i < _event_count:
		# Variant, not Object: assigning a freed instance to a typed Object var
		# raises a debug error before is_instance_valid can rule on it. Payload-
		# carrying events gate on is_instance_valid themselves (a freed instance
		# also compares == null, so a shared null-or-valid check can't tell an
		# intentionally payload-less event from a stale one).
		var obj: Variant = _event_objs_a[i]
		contact_speed = _event_floats[i]
		match _event_types[i]:
			ContactEvent.BOARDS:
				puck_hit_boards.emit()
			ContactEvent.POST:
				puck_touched_post.emit()
			ContactEvent.NET:
				puck_hit_goal_body.emit()
			ContactEvent.GOALIE_TOUCH:
				if is_instance_valid(obj):
					puck_touched_goalie.emit(obj as Goalie)
			ContactEvent.GOALIE_CATCH:
				if is_instance_valid(obj):
					puck_caught_by_goalie.emit(obj as Goalie)
			ContactEvent.LOOSE_TOUCH:
				if is_instance_valid(obj):
					puck_touched_loose.emit(obj as Skater)
			ContactEvent.BODY_BLOCK:
				if is_instance_valid(obj):
					puck_body_blocked.emit(obj as Skater)
		i += 1
	for j: int in _event_count:
		_event_objs_a[j] = null
		_event_objs_b[j] = null
	_event_count = 0

# ── Analytic host drive (the ONE puck simulation) ─────────────────────────────
# Host-only. The loose puck is integrated by PuckAuthorityRules (friction, gravity,
# board caroms), reflected off the goal frame by PuckGeometryCollision (posts /
# crossbar / top + back/side net) and answered by GoalieContactDetector +
# GoalieSaveRules.resolve_contact. The drive detects every contact itself and queues
# the feedback signals for the pre-capture drain (see the deferred contact-event
# queue below).
var _goalie_provider: Callable = Callable()  # returns Array of live Goalie nodes for contact detection
# Sub-step ranges/counts and the goalie-detect gate live on PuckAuthorityRules —
# SHARED with the client's Phase-3 prediction so both sides step identically.
# Caller-owned scratch so the per-tick drive allocates nothing.
var _frame_result: PuckGeometryCollision.Result = null
var _goalie_contact: GoalieContactDetector.Contact = null
var _vfx: PuckVFX = null
var _goalie_scratch: SweptDiscOBB.Result = null
var _save_result: GoalieSaveRules.ContactResult = null
# The same contact off his gear held still: what his own motion adds is the
# difference (GoalieSaveRules.keep_out_of_own_net).
var _save_still: GoalieSaveRules.ContactResult = null
var _tick_result: PuckAuthorityRules.TickResult = null
# NativePuckStep (null = extension absent, GDScript step below). Configured in
# _ready via the shared factory so host drive and client prediction match.
var _native_step: RefCounted = null
# Per-tick goalie-box gather scratches (GoalieContactDetector.gather_boxes) —
# reused so the near-net tick allocates nothing.
var _gather_packed := PackedFloat32Array()
var _gather_parts: Array = []
var _gather_goalies: Array = []
var _gather_velocities := PackedVector3Array()
# Drill obstacles (the tutorial/drill saucer board). Empty in a match — the
# analytic step tests is_empty() first, so a match tick pays one array read.
var _obstacles: Array[PuckObstacleCollision.Obstacle] = []
var _obstacle_result: PuckObstacleCollision.Result = null
var _obstacle_scratch: SweptDiscOBB.Result = null
# Scratch for the same-end goalie filter in _drive_analytic — reused per tick.
var _end_goalies: Array = []
# Shared read-only empty (const arrays are frozen) — the no-goalies-in-range default
# every open-ice tick, instead of allocating a fresh `[]` per tick.
const _NO_GOALIES: Array = []
# Edge-trigger latches for the drive's contact signals: true = the matching contact
# occurred LAST tick, so a sustained contact re-fires nothing. The analytic tests are
# level-triggered, so the latch is what supplies the edge.
var _contact_latch_boards: bool = false
var _contact_latch_post: bool = false
var _contact_latch_net: bool = false
var _contact_latch_goalie: bool = false

# ── Deferred contact-event queue ──────────────────────────────────────────────
# Contact signals raised inside the timed physics sections (_drive_analytic
# here; the deflect / body-block checks PuckController drives) are latched here
# instead of fanning out synchronously — each emit reaches sounds, VFX, RPC sends,
# stat tracking and replay recording, all of it otherwise paid inside the tick's
# timed section. GameManager drains the queue (drain_contact_events) at physics
# priority 2, in emission order, in the SAME physics frame, immediately BEFORE the
# snapshot capture + broadcast, so clients observe the same event-vs-state ordering
# a synchronous emit gives them.
#
# puck_stripped / puck_released stay synchronous: their listeners read call-scoped
# transient state on the same stack (PuckController.stick_lift_forced_seconds, the
# queued release velocity read by the dump-release check).
#
# Preallocated parallel arrays (allocation-free per tick); each slot carries the
# event type, up to two object refs and one float payload (current events use only
# the first object slot). Overflow policy: DROP-NEWEST with a push_warning — the
# capacity covers every emitter's per-tick maximum several times over, so overflow
# means a runaway emitter, and dropping the newest keeps the already-queued
# (older) events and their ordering intact.
enum ContactEvent { BOARDS, POST, NET, GOALIE_TOUCH, GOALIE_CATCH, LOOSE_TOUCH, BODY_BLOCK }
const CONTACT_QUEUE_CAPACITY: int = 16
var _event_types := PackedInt32Array()
var _event_objs_a: Array = []
var _event_objs_b: Array = []
var _event_floats := PackedFloat32Array()
var _event_count: int = 0
var _replay_hold: bool = false
# An external authority is actively positioning the puck THIS tick (the goalie
# pinning it under a glove / smother — see GoalieController). Distinct from
# pickup_locked, which means "blades can't play it" and is true for every dead-puck
# phase (goal celebration, period end, whistle) — during those NOBODY owns the
# transform, so the loose puck should keep coasting (bounce in the net after a goal,
# slide after the buzzer). Only motion_pinned and _replay_hold freeze the drive.
var motion_pinned: bool = false
var _held: bool = false


# Raised by the goal / post-game replay drivers for the playback's duration: the
# driver scrubs recorded frames onto the live actors, and the analytic drive must
# not keep simulating the loose puck underneath (it would slide away and resume
# from wherever it drifted when playback ends).
func set_replay_hold(active: bool) -> void:
	_replay_hold = active

func set_goalie_provider(provider: Callable) -> void:
	_goalie_provider = provider

func _ready() -> void:
	add_to_group(GROUP)
	process_physics_priority = 1  # Run after Skater's integration so blade world pos is current
	_native_step = NativePuckStepFactory.make_configured()

	# Swap the scene's cylinder for the shared beveled low-poly puck
	# (cosmetic — the puck's physics radius is GameRules', not this mesh's).
	PuckMeshBuilder.apply_puck(self)
	_spin = PuckSpinRig.new(get_node_or_null("MeshInstance3D") as Node3D)

	if not SkaterCameraCull.nobody_watching:
		_vfx = PuckVFX.new()
		_vfx.name = "VFX"
		add_child(_vfx)

	# Ice-pinned tracking shadow so the small disc stays readable and airborne
	# pucks show their landing spot. Cosmetic; renders on every peer.
	var shadow := PuckShadow.new()
	shadow.name = "Shadow"
	add_child(shadow)

# ── Server Mode ───────────────────────────────────────────────────────────────
func set_server_mode(is_server: bool) -> void:
	_is_server = is_server
	# The host drives the loose puck analytically every tick — build the drive's
	# reusable scratch once (the per-tick path must allocate nothing).
	if is_server and _frame_result == null:
		_frame_result = PuckGeometryCollision.Result.new()
		_goalie_contact = GoalieContactDetector.Contact.new()
		_goalie_scratch = SweptDiscOBB.Result.new()
		_save_result = GoalieSaveRules.ContactResult.new()
		_save_still = GoalieSaveRules.ContactResult.new()
		_tick_result = PuckAuthorityRules.TickResult.new()
		_obstacle_result = PuckObstacleCollision.Result.new()
		_obstacle_scratch = SweptDiscOBB.Result.new()

# ── Drill obstacles ───────────────────────────────────────────────────────────
# Registered by TutorialWall while a drill stages its saucer board. The list is
# the single store both step paths read (host drive here, client prediction in
# PuckController), so they cannot disagree about where the board is.
#
# PUCK ONLY, by decision rather than by omission: a knee-high board is skate-
# over-able, and the drills only need the flat shot stopped. The skater's own
# analytic contact set (rink, net, goalie, other skaters) is deliberately not
# widened for it.
func add_obstacle(obstacle: PuckObstacleCollision.Obstacle) -> void:
	if obstacle != null and not _obstacles.has(obstacle):
		_obstacles.append(obstacle)


func remove_obstacle(obstacle: PuckObstacleCollision.Obstacle) -> void:
	_obstacles.erase(obstacle)


func get_obstacles() -> Array[PuckObstacleCollision.Obstacle]:
	return _obstacles


# ── Contract for PuckController ───────────────────────────────────────────────
func get_puck_position() -> Vector3:
	return global_position

func get_puck_velocity() -> Vector3:
	return linear_velocity

func set_puck_position(pos: Vector3) -> void:
	global_position = pos

func set_puck_velocity(vel: Vector3) -> void:
	linear_velocity = vel

# Immediately parks a LOOSE puck at rest at `pos` — used to restage the puck
# between offline-drill attempts. Unlike reset() the position lands THIS frame
# (no deferred _pending_reset) and no puck_released signal fires; unlike a bare
# set_puck_position + velocity=0 it also clears any queued release/elevation
# velocity, so a fast missed puck can't carry momentum into the next rep (the
# "velocity carries over" annoyance).
func stage_at(pos: Vector3) -> void:
	if carrier != null:
		drop()
	global_position = pos
	linear_velocity = Vector3.ZERO
	_pending_elevation_vel = Vector3.ZERO
	_held = false
	# Drop the interpolation history so the restage isn't drawn as a smear from
	# wherever the puck was (see SkaterController.teleport_to).
	reset_physics_interpolation()

# Direct-velocity launch used by the tutorial's staged pucks. Applies the
# same _pending_elevation_vel treatment as release() so the drive's next tick
# (and same-frame get_release_velocity readers) get the full XYZ vector.
func apply_release_velocity(vel: Vector3) -> void:
	linear_velocity = vel
	if vel.y > 0.0:
		_pending_elevation_vel = vel

func get_carrier() -> Skater:
	return carrier

# Returns linear_velocity, OR _pending_elevation_vel when release()/nudge() has
# just queued a launch the drive hasn't consumed yet. Use this from same-frame
# consumers of the puck_released signal — `linear_velocity` may still read the
# pre-release (carried ≈ zero) value in that window.
func get_release_velocity() -> Vector3:
	if not _pending_elevation_vel.is_zero_approx():
		return _pending_elevation_vel
	return linear_velocity

func set_carrier(skater: Skater) -> void:
	carrier = skater
	picked_up_from = global_position


# Where a carried puck is pinned this tick: the carry target, inverse-offset from
# the blade's actual position when the IK shifted the marker for forehand/backhand
# carry, so the puck stays at the cursor while the blade renders to one side (and
# tells the heel→toe seat story around it, mesh-only). Carrier required.
func pinned_position() -> Vector3:
	var pin: Vector3 = carrier.get_carry_target_global()
	pin.y = ice_height
	return pin

func clear_carrier() -> void:
	carrier = null

# ── Cooldown Helpers ──────────────────────────────────────────────────────────
# Host local_time() (injected) so cooldown expiry shares the snapshot-buffer base.
func set_time_provider(provider: Callable) -> void:
	_now_provider = provider

func _now() -> float:
	return _now_provider.call() if _now_provider.is_valid() else Time.get_ticks_msec() / 1000.0

func is_on_cooldown(skater: Skater) -> bool:
	return is_on_cooldown_at(skater, _now())

# Was the skater on cooldown at an arbitrary host-time `at`? Used by the lag-comp
# pickup resolver to judge eligibility at the claimant's view-time rather than at
# present time (up to one-way latency later), matching its rewound is_ghost /
# shot_state checks.
func is_on_cooldown_at(skater: Skater, at: float) -> bool:
	return _cooldown_timers.get(skater.get_instance_id(), -1.0) > at

func _set_cooldown(skater: Skater, duration: float) -> void:
	# Take the max with any existing entry so a shorter cooldown set immediately
	# after a longer one (e.g. body_block_cooldown 0.1s right after reattach 0.5s)
	# never shortens the in-flight cooldown. Values are absolute expiry times, so
	# a lingering already-expired entry (expiry < now) is correctly superseded.
	var id: int = skater.get_instance_id()
	_cooldown_timers[id] = maxf(_cooldown_timers.get(id, -1.0), _now() + duration)

func set_skater_cooldown(skater: Skater, duration: float) -> void:
	_set_cooldown(skater, duration)

func remove_skater_cooldown(skater: Skater) -> void:
	_cooldown_timers.erase(skater.get_instance_id())

# ── Physics ───────────────────────────────────────────────────────────────────
# `before` is the puck's velocity as the blade met it; linear_velocity is
# already what the blade left it with.
func _queue_blade_touch(skater: Skater, before: Vector3) -> void:
	_queue_contact_event(ContactEvent.LOOSE_TOUCH, skater, null,
			(linear_velocity - before).length())


func apply_blade_deflect(skater: Skater) -> void:
	var before: Vector3 = linear_velocity
	linear_velocity = deflect_exit(skater, before, is_airborne())
	var is_bobble: bool = linear_velocity.length() < bobble_speed_threshold
	_set_cooldown(skater, bobble_cooldown if is_bobble else deflect_cooldown)
	_queue_blade_touch(skater, before)


# The velocity a puck moving at `vel` leaves `skater`'s blade with on a deflect.
# Reads the skater and this puck's tuning only, so a client predicts its own
# blade's deflect with it.
func deflect_exit(skater: Skater, vel: Vector3, airborne: bool) -> Vector3:
	return _lofted(PuckCollisionRules.deflect_velocity(
			vel, _tip_face(skater, vel),
			deflect_normal_restitution, deflect_normal_restitution_min,
			deflect_tangential_retain, deflect_speed_ref), skater, airborne)

# `flat_vel` lifted (or driven down) as the skater's loft level names it
# (PuckCollisionRules.deflect_loft_speed): a fixed vertical launch speed carved
# out of the horizontal pace by the shot loft solve (ShotMechanics.loft_y), total
# speed unchanged. A puck knocked dead stays on the ice.
func _lofted(flat_vel: Vector3, skater: Skater, airborne: bool) -> Vector3:
	var loft_vy: float = PuckCollisionRules.deflect_loft_speed(
			skater.elevation_level,
			deflect_low_loft_speed, deflect_mid_loft_speed, deflect_high_loft_speed,
			deflect_down_loft_speed, airborne)
	var horiz_speed: float = flat_vel.length()
	if is_zero_approx(loft_vy) or horiz_speed <= 0.001:
		return flat_vel
	var y_ratio: float = ShotMechanics.loft_y(horiz_speed, absf(loft_vy)) * signf(loft_vy)
	var flat_dir: Vector3 = Vector3(flat_vel.x, 0.0, flat_vel.z).normalized()
	return Vector3(flat_dir.x, y_ratio, flat_dir.z).normalized() * horiz_speed


# A blade swung at the loose puck (Skater.hit_intent): struck off it rather
# than caught, along the swing.
func apply_blade_hit(skater: Skater) -> void:
	var before: Vector3 = linear_velocity
	linear_velocity = hit_exit(skater, before,
			PuckReceptionRules.hop_height(global_position, before))
	_set_cooldown(skater, deflect_cooldown)
	_queue_blade_touch(skater, before)


# `hop` is the puck's PuckReceptionRules.hop_height as he met it. A hit lifts by
# the loft level or the hop, whichever is more, and never drives a puck down.
func hit_exit(skater: Skater, vel: Vector3, hop: float) -> Vector3:
	var closing: Vector3 = vel - skater.swing_velocity
	closing.y = 0.0
	var out: Vector3 = _lofted(PuckCollisionRules.hit_velocity(
			vel, skater.swing_velocity, skater.velocity,
			skater.get_blade_face_normal(closing),
			PuckCollisionRules.deflect_restitution(closing.length(),
					deflect_normal_restitution, deflect_normal_restitution_min, deflect_speed_ref),
			deflect_tangential_retain, hit_restitution, hit_feed_grip,
			hit_swing_min_speed, hit_swing_full_speed, hit_max_speed), skater, false)
	out.y = maxf(out.y, minf(hit_hop_gain * sqrt(2.0 * GameRules.GRAVITY_M_S2 * hop),
			hit_hop_max_speed))
	return out


# A loose puck off `skater`'s feet (FeetRules). Only his feet wait on it again:
# his stick may play it at once, since that is where he kicks it.
func apply_feet(skater: Skater, normal: Vector3, can_kick: bool) -> void:
	var before: Vector3 = linear_velocity
	linear_velocity = feet_exit(skater, global_position, before, normal, can_kick)
	_feet_ready_at[skater.get_instance_id()] = _now() + feet_cooldown
	_queue_blade_touch(skater, before)


func feet_exit(skater: Skater, at: Vector3, vel: Vector3, normal: Vector3,
		can_kick: bool) -> Vector3:
	return FeetRules.exit_velocity(vel, skater.velocity, normal, at,
			skater.get_blade_contact_global(), can_kick)


func feet_ready_at(skater: Skater, at: float) -> bool:
	return _feet_ready_at.get(skater.get_instance_id(), -1.0) <= at


# The face a puck moving at `vel` comes off. A deliberate tip (Q) presents the
# face that turns it toward the side the blade is held on
# (PuckCollisionRules.tip_turn); any other touch takes the face square across
# the shaft.
func _tip_face(skater: Skater, vel: Vector3) -> Vector3:
	if not skater.deflect_intent:
		return skater.get_blade_face_normal(vel)
	var turn: float = PuckCollisionRules.tip_turn(vel,
			skater.get_blade_contact_global() - skater.global_position,
			deg_to_rad(deflect_max_turn_deg))
	return PuckCollisionRules.aimed_face_normal(vel, turn,
			deflect_normal_restitution, deflect_normal_restitution_min,
			deflect_tangential_retain, deflect_speed_ref)


# A catch the hands nearly held (PuckReceptionRules.bobble_load_at): the face
# takes the impact in the RECEIVER'S frame and the puck leaves mostly off its
# normal, moving with him and hopping by how hard it was driven into the face.
# The impact blew his hands open as a ceiling catch does, so he can't play it
# again for the full settle_max_s — never a shorter wait than holding the catch
# would have cost him. Anyone else can.
func apply_reception_bobble(skater: Skater) -> void:
	var before: Vector3 = linear_velocity
	linear_velocity = bobble_exit(skater, before, global_position)
	_set_cooldown(skater, bobble_lockout_s(skater, before))
	_queue_blade_touch(skater, before)


# `at` is where the puck was as he met it.
func bobble_exit(skater: Skater, vel: Vector3, at: Vector3) -> Vector3:
	var rel: Vector3 = vel - skater.velocity
	rel.y = 0.0
	var face: Vector3 = skater.get_blade_face_normal(rel)
	var out: Vector3 = PuckCollisionRules.bobble_velocity(rel, face,
			deflect_normal_restitution, deflect_normal_restitution_min, deflect_speed_ref,
			bobble_tangential_retain, bobble_pace_retain)
	out.y = PuckCollisionRules.squeeze_lift_speed(-rel.dot(face),
			bobble_lift_threshold, bobble_lift_gain, bobble_lift_max_speed)
	if _bobbled_for_its_hop(skater, rel):
		# Off the ice, not off the height he met it at: popped again from there,
		# two sticks juggle it at the blade plane.
		var rise: float = PuckReceptionRules.hop_height(at, vel) \
				* live_bobble_hop_retain * live_bobble_hop_retain - (at.y - ice_height)
		var lift: float = maxf(out.y, sqrt(2.0 * GameRules.GRAVITY_M_S2 * maxf(rise, 0.0)))
		out.y = 0.0
		out = PuckCollisionRules.live_bobble_velocity(out, face, live_bobble_min_pace)
		out.y = lift
	return Vector3(skater.velocity.x, 0.0, skater.velocity.z) + out


# How long `skater` cannot play the puck moving at `vel` he just bobbled.
func bobble_lockout_s(skater: Skater, vel: Vector3) -> float:
	return live_bobble_cooldown if _bobbled_for_its_hop(skater, vel - skater.velocity) \
			else settle_max_s


# Whether a puck he bobbled at `rel` (his frame) closed too slowly for a flat one
# to have bobbled anywhere on his reach.
func _bobbled_for_its_hop(skater: Skater, rel: Vector3) -> bool:
	return Vector2(rel.x, rel.z).length() < deflect_min_speed * skater.reception_ceiling_mult \
			* sqrt(PuckReceptionRules.bobble_load_at(1.0, bobble_load, bobble_edge_share))


# A tied blade's touch: the same deflect off the face, laid flat and cut to
# StickCheckRules.TIE_BOBBLE_RETAIN of its pace, so the puck dies at the tied
# player's feet. Deterministic — the face decides where, the tie decides how far.
func apply_tied_bobble(skater: Skater) -> void:
	var before: Vector3 = linear_velocity
	linear_velocity = tied_bobble_exit(skater, before)
	_set_cooldown(skater, bobble_cooldown)
	_queue_blade_touch(skater, before)


func tied_bobble_exit(skater: Skater, vel: Vector3) -> Vector3:
	var v: Vector3 = PuckCollisionRules.deflect_velocity(
			vel, skater.get_blade_face_normal(vel),
			deflect_normal_restitution, deflect_normal_restitution_min,
			deflect_tangential_retain, deflect_speed_ref)
	return Vector3(v.x, 0.0, v.z) * StickCheckRules.TIE_BOBBLE_RETAIN

# `contact_normal` is the outward horizontal normal at the swept contact —
# PuckInteractionRules.body_block_contact_normal, taken on the same segment the
# block was detected against. The caller owns it because only the caller has the
# segment; a normal re-derived here from the puck's committed position points the
# wrong way whenever the puck crossed the body inside the tick.
func on_body_block(blocker: Skater, contact_normal: Vector3) -> void:
	if not _is_server:
		return
	if pickup_locked:
		return
	if blocker.is_ghost:
		return
	if carrier != null:
		return  # only deflect loose/airborne pucks, not carried ones
	var met_at: float = linear_velocity.length()
	linear_velocity = body_block_exit(blocker, linear_velocity, contact_normal)
	_set_cooldown(blocker, body_block_cooldown)
	_queue_contact_event(ContactEvent.BODY_BLOCK, blocker, null, met_at)


# The velocity a puck travelling at `vel` leaves `blocker`'s body with. Pure, so
# a client's prediction of its own block leaves as the host's does.
func body_block_exit(blocker: Skater, vel: Vector3, contact_normal: Vector3) -> Vector3:
	if contact_normal.length() < 0.001:
		contact_normal = -blocker.global_transform.basis.z
	contact_normal = Vector3(contact_normal.x, 0.0, contact_normal.z).normalized()
	var cor_scale: float = body_block_active_cor_scale \
			if blocker.current_shot_state == SkaterStateMachine.State.SHOT_BLOCKING \
			else body_block_cor_scale
	return PuckCollisionRules.body_block_velocity(vel, contact_normal, cor_scale,
			body_block_friction)

func on_body_check(checker: Skater, victim: Skater, impact_force: float, hit_direction: Vector3) -> void:
	if not _is_server:
		return
	if checker.is_ghost or victim.is_ghost:
		return
	# Gate on the impulse actually DELIVERED to the victim (folds in the contact's
	# transfer, both skaters' mass, and the closing speed) rather than the raw
	# checker-weight × speed impact_force — so the same hit dislodges the puck for
	# an enforcer but not for a lighter player. Matches the stagger's hardness
	# measure; see BodyCheckRules.puck_strip_impulse. The transfer is the
	# contact's own (Skater.contact_transfer_with — commit, possession, brace), the
	# same number the knockback landed at.
	var transfer: float = checker.contact_transfer_with(victim)
	var drive_kick: float = checker.drive_kick_on(victim)
	var strip_impulse: float = BodyCheckRules.puck_strip_impulse(
			impact_force, checker.weight, transfer, victim.weight) + drive_kick
	# Crushed square into the boards he takes the whole hit, as his stagger does.
	strip_impulse = BoardWallRules.backstop_hit_strength(strip_impulse,
			impact_force / maxf(checker.weight, 0.001), transfer,
			Vector2(hit_direction.x, hit_direction.z),
			BoardWallRules.wall_normal(victim.global_position, victim.collision_radius(),
					BoardWallRules.BACKSTOP_MARGIN_M),
			checker.weight, victim.weight, drive_kick)
	if strip_impulse < hit_pickup_cooldown_threshold:
		return
	# Hard hits temporarily deny the victim a pickup, even if they weren't carrying.
	_set_cooldown(victim, hit_pickup_cooldown)
	if carrier == null or carrier != victim:
		return
	if pickup_locked:
		return
	if strip_impulse < body_check_strip_threshold:
		return
	# 0..1 hardness from the strip threshold (barely strips) up to ref (jarred dead),
	# so a bigger hit deadens the loose puck more — see body_check_strip_velocity.
	var strip_intensity: float = clampf(
			(strip_impulse - body_check_strip_threshold)
			/ maxf(body_check_strip_ref_impulse - body_check_strip_threshold, 0.001),
			0.0, 1.0)
	_body_check_strip(checker, hit_direction, strip_intensity)

func _body_check_strip(checker: Skater, hit_direction: Vector3, strip_intensity: float) -> void:
	var ex_carrier: Skater = carrier
	clear_carrier()
	linear_velocity = PuckCollisionRules.body_check_strip_velocity(
			hit_direction, body_check_puck_speed, body_check_loose_speed, strip_intensity)
	_set_cooldown(ex_carrier, reattach_cooldown)
	_set_cooldown(checker, poke_checker_cooldown)
	puck_stripped.emit(ex_carrier, checker)
	puck_released.emit()

func apply_poke_check(checker_skater: Skater) -> void:
	var ex_carrier: Skater = carrier  # capture before clear_carrier()
	clear_carrier()
	linear_velocity = poke_exit(checker_skater, ex_carrier)
	_set_cooldown(ex_carrier, reattach_cooldown)
	_set_cooldown(checker_skater, poke_checker_cooldown)
	puck_stripped.emit(ex_carrier, checker_skater)
	puck_released.emit()

# The velocity a puck poked off `ex_carrier` by `checker_skater` leaves with.
func poke_exit(checker_skater: Skater, ex_carrier: Skater) -> Vector3:
	var fallback_dir: Vector3 = -ex_carrier.global_transform.basis.z
	var exit: Vector3 = PuckCollisionRules.poke_strip_velocity(
			checker_skater.blade_world_velocity,
			ex_carrier.blade_world_velocity,
			ex_carrier.global_position,
			checker_skater.global_position,
			poke_carrier_vel_blend,
			poke_strip_min_speed,
			poke_strip_max_speed,
			fallback_dir)
	# The checker's PRE-sweep blade: a poke is detected on the swept segment, so
	# the live blade may already be past the puck, flipping the squeeze line.
	exit.y = _pinch_lift(checker_skater.blade_world_velocity,
			ex_carrier.blade_world_velocity,
			checker_skater.get_prev_blade_contact_global(),
			ex_carrier.get_blade_contact_global())
	return exit


# A puck carried into a shot-blocker's body (PuckController._check_interactions)
# is squeezed off the stick and left beside him, leaving along `contact_normal`,
# the outward horizontal normal of the contact. His cooldown lasts until it has
# slid clear of his body, which would otherwise block it on its way out.
func apply_block_strip(blocker: Skater, contact_normal: Vector3) -> void:
	var ex_carrier: Skater = carrier
	clear_carrier()
	linear_velocity = Vector3(contact_normal.x, 0.0, contact_normal.z).normalized() \
			* block_strip_speed
	var from_axis: Vector3 = global_position - blocker.global_position
	var depth: float = blocker.get_body_block_radius() + GameRules.PUCK_COLLISION_RADIUS \
			- Vector2(from_axis.x, from_axis.z).length()
	_set_cooldown(ex_carrier, reattach_cooldown)
	_set_cooldown(blocker, body_block_cooldown + maxf(depth, 0.0) / block_strip_speed)
	puck_stripped.emit(ex_carrier, blocker)
	puck_released.emit()


# A carrier crashed into the boards hard enough to lose it
# (SkaterController._on_boards_slammed): the puck carries on the way he was
# going, `travel`, as a check's strip carries it along the hit, `intensity` 0..1
# from a trickle to jarred dead. Nobody took it, so nobody is credited.
func on_board_slam(skater: Skater, travel: Vector3, intensity: float) -> void:
	if not _is_server or carrier == null or carrier != skater or pickup_locked:
		return
	var heading := Vector3(travel.x, 0.0, travel.z)
	if heading.length_squared() < 1e-6:
		return
	clear_carrier()
	linear_velocity = PuckCollisionRules.body_check_strip_velocity(heading.normalized(),
			body_check_puck_speed, body_check_loose_speed, intensity)
	_set_cooldown(skater, reattach_cooldown)
	puck_stripped.emit(skater, null)
	puck_released.emit()


# A goalie's poke check (KeeperController): his blade at `blade_pos`, moving at
# `blade_vel`, knocks the puck off its carrier as a skater's poke does. No skater
# took it, so nobody is credited and nobody is held off it but the carrier.
func apply_goalie_poke_check(blade_pos: Vector3, blade_vel: Vector3) -> void:
	var ex_carrier: Skater = carrier
	var away: Vector3 = ex_carrier.global_position - blade_pos
	away.y = 0.0
	clear_carrier()
	linear_velocity = PuckCollisionRules.poke_strip_velocity(
			blade_vel,
			ex_carrier.blade_world_velocity,
			ex_carrier.global_position,
			blade_pos,
			poke_carrier_vel_blend,
			poke_strip_min_speed,
			poke_strip_max_speed,
			away if away.length_squared() > 1e-6 else Vector3.FORWARD)
	linear_velocity.y = _pinch_lift(blade_vel, ex_carrier.blade_world_velocity,
			blade_pos, ex_carrier.get_blade_contact_global())
	_set_cooldown(ex_carrier, reattach_cooldown)
	puck_stripped.emit(ex_carrier, null)
	puck_released.emit()

# A goalie's clear (KeeperController): his stick sweeps the loose puck away
# along the ice at `velocity`, a touch of his gear as any contact with it is.
func apply_goalie_clear(goalie: Goalie, velocity: Vector3) -> void:
	linear_velocity = Vector3(velocity.x, 0.0, velocity.z)
	_queue_contact_event(ContactEvent.GOALIE_TOUCH, goalie, null, linear_velocity.length())

# A goalie's stick stopping the puck dead behind his net (KeeperController), a
# touch of his gear at the pace it came in with.
func apply_goalie_stop(goalie: Goalie) -> void:
	var incoming: float = linear_velocity.length()
	linear_velocity = Vector3.ZERO
	_queue_contact_event(ContactEvent.GOALIE_TOUCH, goalie, null, incoming)

# Stick-lift strip: unlike a poke (which squirts the puck off the blade contact),
# a lifted stick just leaves the puck where it was being carried — so it keeps
# travelling in the carrier's direction at the carrier's speed, as if the carry
# simply continued without the stick on it. Horizontal only; a stationary
# carrier's puck stays put. The ex-carrier can't re-grab for `regrab_cooldown`,
# and the lifter gets no checker cooldown at all: their blade dropping back onto
# the puck is the take. Same signals as apply_poke_check so the carrier-clear,
# stats, and victim-notify paths fire identically.
func apply_stick_lift_strip(checker_skater: Skater, regrab_cooldown: float) -> void:
	var ex_carrier: Skater = carrier  # capture before clear_carrier()
	clear_carrier()
	linear_velocity = Vector3(ex_carrier.velocity.x, 0.0, ex_carrier.velocity.z)
	_set_cooldown(ex_carrier, maxf(reattach_cooldown, regrab_cooldown))
	puck_stripped.emit(ex_carrier, checker_skater)
	puck_released.emit()


func _pinch_lift(checker_vel: Vector3, carrier_vel: Vector3,
		checker_pos: Vector3, carrier_pos: Vector3) -> float:
	return PuckCollisionRules.pinch_lift_speed(checker_vel, carrier_vel,
			checker_pos, carrier_pos,
			pinch_lift_threshold, pinch_lift_gain, pinch_lift_max_speed)


# Where a shot off `shooter`'s stick leaves from (its height is the caller's).
# A slapshot's blade is lifted overhead at the release, so its puck leaves from
# the ice pin it was set on; everything else from mid-blade — also where the
# wrister's aim line is anchored (SkaterStateMachine._enter_wrister_aim). The
# heel→toe seat tells live on the blade MESH only, so nothing they show moves
# this origin. The client's own prediction seeds from here too
# (PuckController.notify_local_release), so never derive the origin elsewhere.
func release_origin(shooter: Skater) -> Vector3:
	if shooter.is_slapshot_pinning():
		return shooter.get_carry_target_global()
	return shooter.get_blade_contact_global()


# A lifted puck starts clear of the ice.
func release_height(rise: float) -> float:
	return ice_height + 0.1 if rise > 0.0 else ice_height


func release(direction: Vector3, power: float) -> void:
	var ex_carrier: Skater = carrier
	if ex_carrier != null:
		global_position = release_origin(ex_carrier)
	# Whoever fires a shot must let this seat the puck and must NOT reposition it
	# afterwards: an origin computed by the caller silently un-does the slapshot's
	# pin and fires from under the raised blade.
	global_position.y = release_height(direction.y)
	_pending_elevation_vel = direction * power
	clear_carrier()
	last_played_time = _now()
	if ex_carrier != null:
		_set_cooldown(ex_carrier, reattach_cooldown)
	puck_released.emit()

# Nudge: a soft self-pass off the carrier's own blade. Unlike release()
# (a shot, direction × power from the blade) the velocity is a full vector the
# controller computed from the carrier's momentum + a small stick-direction
# push. Grounded only, and the ex-carrier gets only the short nudge_cooldown so
# they can re-collect the puck past the defender. Reuses _pending_elevation_vel so the drive's next tick launches with
# the full nudge vector.
func nudge(velocity: Vector3) -> void:
	var ex_carrier: Skater = carrier
	if ex_carrier != null:
		global_position = ex_carrier.get_blade_contact_global()
	global_position.y = ice_height
	var v := velocity
	v.y = 0.0
	_pending_elevation_vel = v
	clear_carrier()
	last_played_time = _now()
	if ex_carrier != null:
		_set_cooldown(ex_carrier, nudge_cooldown)
	puck_released.emit()

func drop() -> void:
	var ex_carrier: Skater = carrier
	clear_carrier()
	linear_velocity = Vector3.ZERO
	# A shot fired the same tick as a stoppage could leave a release velocity
	# queued (release() runs before the physics step); clear it so the dropped
	# puck doesn't inherit it and rocket off on the drive's next tick.
	_pending_elevation_vel = Vector3.ZERO
	if ex_carrier != null:
		_set_cooldown(ex_carrier, reattach_cooldown)
	puck_released.emit()

# `hold_height` > 0 stages the puck that far above the ice and holds it there,
# immune to every contact, until drop_held throws it down (the faceoff drop).
func reset(at_xz: Vector2 = Vector2.ZERO, hold_height: float = 0.0) -> void:
	carrier = null
	_pending_reset_height = maxf(hold_height, 0.0)
	_held = hold_height > 0.0
	_cooldown_timers.clear()
	_feet_ready_at.clear()
	linear_velocity = Vector3.ZERO
	# Discard any release velocity queued this frame — a faceoff / whistle reset
	# must not inherit a shot fired on the same tick (would launch the dot puck).
	_pending_elevation_vel = Vector3.ZERO
	_pending_reset = true
	_pending_reset_xz = at_xz
	puck_released.emit()

func drop_held(down_speed: float) -> void:
	if not _held:
		return
	_held = false
	linear_velocity = Vector3(0.0, -down_speed, 0.0)


func is_airborne() -> bool:
	return position.y > ice_height + GameRules.PUCK_AIRBORNE_HEIGHT_M

# Drops a puck that settled on low net geometry (the back/skirt frame) straight
# down to the ice so it becomes playable again — it was only a few cm up but
# never touched the ice, so it read as airborne forever. Host-authoritative; the
# new position replicates through the normal state buffer.
func settle_to_ice() -> void:
	global_position.y = ice_height
	linear_velocity.y = 0.0

# One-shot spark burst at the puck for a stick-lift strip. Delegated to PuckVFX
# (child "VFX"); the burst anchors to the puck, which sits at the dislodge point.
func fire_stick_lift_vfx() -> void:
	if _vfx != null:
		_vfx.fire_stick_lift_burst()

# Ice-chip puff for a board hit; PuckVFX gates on speed and coalesces grinds.
func fire_board_impact_vfx(speed: float) -> void:
	if _vfx != null:
		_vfx.fire_board_impact_burst(speed)

# Spark snap for a shot off the post; PuckVFX skips soft touches.
func fire_post_ping_vfx(speed: float) -> void:
	if _vfx != null:
		_vfx.fire_post_ping_burst(speed)

# Host-only analytic drive for one tick of the LOOSE puck — the one and only
# puck simulation. Position + velocity are written directly on the Node3D.
func _drive_analytic(dt: float) -> void:
	# Faceoff / reset staging.
	if _pending_reset:
		_pending_reset = false
		global_position = Vector3(_pending_reset_xz.x, ice_height + _pending_reset_height,
				_pending_reset_xz.y)
		linear_velocity = Vector3.ZERO
		_pending_reset_xz = Vector2.ZERO
		# Faceoff / whistle staging is a jump, not motion — see stage_at.
		reset_physics_interpolation()
		return
	# Pinned puck (goalie cover / glove hold) and replay playback: the pinning
	# authority (GoalieController re-pins the position every tick; the replay driver
	# scrubs recorded frames) owns the transform — the drive must not integrate
	# gravity or collision against it. Without this gate the drive fights the glove
	# pin every tick, re-detecting the held puck inside the glove box and re-firing
	# puck_touched_goalie every tick. pickup_locked is deliberately NOT a freeze
	# condition — see motion_pinned.
	if motion_pinned or _replay_hold or _held:
		_contact_latch_goalie = false
		_contact_latch_post = false
		_contact_latch_net = false
		_contact_latch_boards = false
		return
	# Deliberate far teleport (drills stash the puck off-rink between reps): leave it parked —
	# the drill owns placement. See CONTAINMENT_TELEPORT_SKIP.
	var here := Vector2(global_position.x, global_position.z)
	if here.distance_to(GameRules.clamp_to_rink_inner(here)) > CONTAINMENT_TELEPORT_SKIP:
		return
	var prev: Vector3 = global_position
	# Authoritative velocity: get_release_velocity() returns the queued shot/nudge vector on a
	# release tick (full XYZ incl. loft vy) and linear_velocity otherwise — so every analytic
	# interaction that writes linear_velocity mid-flight (deflect, poke, strip, sweep, body
	# block) is picked up.
	var incoming: Vector3 = get_release_velocity()
	var incoming_speed: float = incoming.length()
	_pending_elevation_vel = Vector3.ZERO  # consumed

	# Integrate (ice friction + gravity + board caroms + clamps) AND resolve ALL near-net
	# collision — posts, crossbar, net panels, and the goalie — in ONE sub-stepped pass. Near the
	# thin frame the puck advances in < 4 cm sub-steps so a hard shot (0.33 m/tick at 40 m/s)
	# can't tunnel through the pipes/panels, and every contact is resolved in order on the
	# sub-step it happens (the goalie sees each sub-step's real segment, not one straight tick
	# chord — so a post-ricochet-into-a-save reads right). Open ice steps once: its only geometry
	# is the boards, a position clamp that can't tunnel. Two ranges: sub-step within
	# _FRAME_SUBSTEP_RANGE_Z of a goal line (the thin frame); run goalie detection out to the
	# wider _GOALIE_DETECT_RANGE_Z (a goalie challenges further than the frame sits).
	var radius: float = GameRules.PUCK_COLLISION_RADIUS
	var goalie_range: bool = absf(prev.z) > GameRules.GOAL_LINE_Z - PuckAuthorityRules.GOALIE_DETECT_RANGE_Z
	var goalies: Array = _NO_GOALIES
	if goalie_range and not _goalie_provider.is_null():
		goalies = _goalie_provider.call()
		# Only the goalie(s) defending THIS end can contact the tick's sweep: a
		# mismatched-sign goalie sits at or beyond center ice, 20+ m from a puck
		# that is inside the detect range of the opposite goal line, while one
		# tick's segment advances < 0.4 m — so dropping them changes nothing.
		# The filtered list feeds BOTH the packed gather and the scalar
		# nearest() fallback below, so the two paths stay identical.
		if goalies.size() > 1:
			var end_sign: float = signf(prev.z)
			_end_goalies.clear()
			for g: Node3D in goalies:
				if g != null and signf(g.global_position.z) == end_sign:
					_end_goalies.append(g)
			goalies = _end_goalies
	# Gather the goalie collision boxes ONCE per tick for the native fast path: the
	# goalies don't move inside this loop, so re-reading their engine properties per
	# part per sub-step (up to 16x near the net) buys nothing.
	var goalie_box_count: int = 0
	if not goalies.is_empty() and GoalieContactDetector.native_available():
		goalie_box_count = GoalieContactDetector.gather_boxes(
				goalies, _gather_packed, _gather_parts, _gather_goalies,
				_gather_velocities)
	var substeps: int = PuckAuthorityRules.frame_substeps(prev.z, incoming_speed, dt)
	var sub_dt: float = dt / float(substeps)
	var pos: Vector3 = prev
	var vel: Vector3 = incoming
	# Per-tick contact occurrence, latched across ticks so sustained contact
	# (grinding a post, a puck resting against a pad) emits ONCE on entry, not per
	# sub-step per tick. The physics response still applies every sub-step; only the
	# SIGNALS are edge-gated — each emit fans out to sounds / RPCs / stat sync, so a
	# level-triggered re-fire would be up to 120 RPCs/s during held contact.
	var touched_post: bool = false
	var touched_net: bool = false
	var touched_goalie: bool = false
	# Emissions are DEFERRED to after the commit below (and from there to the
	# pre-capture drain): listeners (the save sound reading puck velocity, stat
	# sync) must see this tick's committed post-contact state, not last tick's.
	# Emitting mid-loop reads stale fields.
	var emit_goalie: Goalie = null
	var emit_caught: Goalie = null
	for _sub in substeps:
		var sub_prev: Vector3 = pos
		# Integration + boards + goal frame: the SHARED Phase-3 step (identical on
		# the client's prediction path), so static-geometry motion agrees by
		# construction. Touched flags OR-accumulate; clear per sub-step read.
		if _native_step != null:
			_native_step.clear_touched()
			_native_step.step_frame_substep(pos, vel, sub_dt, radius,
					max_speed, ice_height, max_height)
			pos = _native_step.get_position()
			vel = _native_step.get_velocity()
			if _native_step.get_touched_post():
				touched_post = true
			if _native_step.get_touched_net() and incoming_speed >= 1.0:
				touched_net = true
		else:
			_tick_result.touched_post = false
			_tick_result.touched_net = false
			PuckAuthorityRules.step_frame_substep(pos, vel, sub_dt, radius,
					max_speed, ice_height, max_height, _frame_result, _tick_result)
			pos = _tick_result.position
			vel = _tick_result.velocity
			if _tick_result.touched_post:
				touched_post = true
			if _tick_result.touched_net and incoming_speed >= 1.0:
				touched_net = true
		# Drill obstacles over THIS sub-step's segment, between the fixed geometry
		# and the goalie. Outside step_frame_substep deliberately: that step has a
		# C++ mirror (NativePuckStep) held to it by a parity fuzz test, and the
		# obstacle list is a runtime registration the kernel has no notion of.
		# Resolving here — exactly where the goalie pass already sits — keeps the
		# native and GDScript branches above identical and equally obstacle-aware.
		if not _obstacles.is_empty():
			if PuckObstacleCollision.resolve(sub_prev, pos, vel, radius,
					_obstacles, _obstacle_scratch, _obstacle_result):
				pos = _obstacle_result.position
				vel = _obstacle_result.velocity
		# Goalie: swept-OBB over THIS sub-step's segment → material rebound, or a catch.
		var goalie_hit: bool = false
		if not goalies.is_empty():
			if goalie_box_count > 0:
				goalie_hit = GoalieContactDetector.nearest_packed(
						_gather_packed, goalie_box_count, _gather_parts, _gather_goalies,
						_gather_velocities, sub_prev, pos, radius, _goalie_contact)
			elif not GoalieContactDetector.native_available():
				goalie_hit = GoalieContactDetector.nearest(
						goalies, sub_prev, pos, radius, _goalie_scratch, _goalie_contact)
		if goalie_hit:
			var part: int = _classify_save_part(_goalie_contact.part as Node3D)
			var g3: Node3D = _goalie_contact.goalie as Node3D
			# Facing gates the CATCH — he can only close his hand on what he is
			# looking at. Local -Z is forward for the goalie rig. Every other
			# outcome is a contact and needs no goalie frame beyond the normal.
			var fwd: Vector3 = -g3.global_transform.basis.z if g3 != null else Vector3.ZERO
			GoalieSaveRules.resolve_contact(
					vel, part, _goalie_contact.normal, _save_result, fwd,
					_goalie_contact.part_velocity)
			var g: Goalie = g3 as Goalie
			if part == GoalieSaveRules.SavePart.CHEST and g != null and g.chest_contact.is_valid():
				g.chest_contact.call(vel, _goalie_contact.point, _goalie_contact.normal,
						_goalie_contact.part_velocity, _save_result)
			# Toward the goal line of the end he defends: his own gear never
			# carries a puck that way.
			var to_goal := Vector3(0.0, 0.0, signf(sub_prev.z))
			if not _save_result.caught and not _save_result.trapped \
					and _goalie_contact.part_velocity != Vector3.ZERO:
				GoalieSaveRules.resolve_contact(vel, part, _goalie_contact.normal, _save_still, fwd)
				_save_result.velocity = GoalieSaveRules.keep_out_of_own_net(_save_still.velocity,
						_save_result.velocity, to_goal)
			vel = _save_result.velocity
			# Eject the disc flush off the contacted face. `point` is the sphere
			# CENTRE at toi — already `radius` off the real face via the
			# Minkowski-expanded box — so only the start-inside depenetration
			# `depth` is added. Never add `radius` again — that parks the puck a
			# further radius off the face on every save, a visible pop.
			# He smothered it and put it down. Ejecting flush off the chest
			# instead drops the puck through his own stick and pads on the way to
			# the ice, and the paddle throws it clear of the crease sweep.
			if _save_result.trapped:
				pos = Vector3(_goalie_contact.point.x, ice_height,
						_goalie_contact.point.z)
			else:
				pos = _goalie_contact.point + GoalieSaveRules.eject_out_of_own_net(
						_goalie_contact.normal * _goalie_contact.depth, to_goal)
				# A puck his gear may not push out falls past it, or it hangs where
				# it is, gathering speed.
				if _goalie_contact.depth > 0.0 and vel.y < 0.0 \
						and _goalie_contact.normal.dot(to_goal) > 0.0:
					pos.y = minf(pos.y, sub_prev.y + vel.y * sub_dt)
				# Lying on sloped gear it meets it again every tick before it has
				# moved at all, and the slide is the motion it has left.
				elif _goalie_contact.normal.y > 0.0 and _goalie_contact.point.is_equal_approx(sub_prev):
					pos += vel * sub_dt
			if not _contact_latch_goalie and not touched_goalie:
				emit_goalie = _goalie_contact.goalie as Goalie
			# The catch is gated on its own occurrence, NOT the touch latch — a
			# pad-contact tick followed by a glove catch next tick must still
			# fire the catch (it pins the puck and locks the play through the
			# goalie controller).
			if _save_result.caught and emit_caught == null:
				emit_caught = _goalie_contact.goalie as Goalie
			touched_goalie = true
	# Latched like the other contacts: a rim-around strikes the boards on every
	# tick of the curve, and one carom must read as one thud.
	var into_boards: float = PuckBoardContactRules.into_boards_speed(prev, incoming, dt)
	var touched_boards: bool = into_boards != PuckBoardContactRules.NO_CONTACT

	# 4) Commit. The puck can never sit below the ice — pins the grounded
	# `position.y = ice_height`, and catches a goalie eject / save whose normal drove the
	# disc down into the surface (the "puck in the ice, only the shadow shows" bug).
	if pos.y < ice_height:
		pos.y = ice_height
		if vel.y < 0.0:
			vel.y = 0.0
	# linear_velocity is the authoritative store, so gameplay readers
	# (get_puck_velocity, AI, HUD) and next tick's interactions see it.
	linear_velocity = vel
	global_position = pos

	# Edge-gated by the cross-tick latches and queued against the committed state.
	# Order matters — the goalie touch is queued before the catch, because the
	# controller relies on that sequence to transition the catching goalie first.
	if touched_boards and not _contact_latch_boards:
		board_impact_speed = into_boards
		_queue_contact_event(ContactEvent.BOARDS, null, null, incoming_speed)
	if touched_post and not _contact_latch_post:
		_queue_contact_event(ContactEvent.POST, null, null, incoming_speed)
	if touched_net and not _contact_latch_net:
		_queue_contact_event(ContactEvent.NET, null, null, incoming_speed)
	if emit_goalie != null:
		_queue_contact_event(ContactEvent.GOALIE_TOUCH, emit_goalie, null, incoming_speed)
	if emit_caught != null:
		_queue_contact_event(ContactEvent.GOALIE_CATCH, emit_caught, null, incoming_speed)
	_contact_latch_boards = touched_boards
	_contact_latch_post = touched_post
	_contact_latch_net = touched_net
	_contact_latch_goalie = touched_goalie


# Classify a save surface by its StaticBody3D node name (LeftPad / RightPad /
# Body / Head / Glove / Blocker / Stick under Goalie.tscn). Unknown parts fall
# back to PAD — the middle of the material table, so a part nobody classified
# rebounds plausibly rather than like a paddle or a chest.
func _classify_save_part(part_body: Node3D) -> int:
	match part_body.name:
		"Glove":
			return GoalieSaveRules.SavePart.GLOVE
		"Body":
			return GoalieSaveRules.SavePart.CHEST
		"Head":
			return GoalieSaveRules.SavePart.MASK
		"Blocker":
			return GoalieSaveRules.SavePart.BLOCKER
		"Stick":
			return GoalieSaveRules.SavePart.STICK
	return GoalieSaveRules.SavePart.PAD


func _physics_process(delta: float) -> void:
	if _is_server:
		_host_tick(delta)
	_step_spin(delta)


# A client's controller places the puck at its own priority, so the spin may
# read the previous tick's placement; it only needs one per tick.
func _step_spin(delta: float) -> void:
	if _spin == null:
		return
	var holder: Skater = drawn_carrier()
	var carrier_pos: Vector3 = holder.global_position if holder != null else Vector3.INF
	var pos: Vector3 = global_position
	_spin.step(delta, pos, is_airborne(), pos.y - ice_height, carrier_pos)


func _host_tick(delta: float) -> void:
	var _t0: int = Time.get_ticks_usec()

	# Tick per-skater cooldowns regardless of carrier state. Keys are int
	# instance_ids; resolve back via instance_from_id and drop entries whose
	# skater has been freed (puppet bot teardown, etc.) alongside the
	# naturally-expired ones. The early-out keeps this fully skipped in the
	# no-cooldowns case; the reused _expired_cooldowns scratch avoids a per-tick
	# allocation while cooldowns are active.
	if not _cooldown_timers.is_empty():
		var now: float = _now()
		_expired_cooldowns.clear()
		for id: int in _cooldown_timers:
			var skater: Skater = instance_from_id(id) as Skater
			if not is_instance_valid(skater):
				_expired_cooldowns.append(id)
				continue
			# Expiry timestamps (local_time base), so drop once we pass them —
			# no per-tick decrement, and the sweep no longer depends on `delta`.
			if _cooldown_timers[id] <= now:
				_expired_cooldowns.append(id)
		for id: int in _expired_cooldowns:
			_cooldown_timers.erase(id)

	if carrier != null:
		_pending_elevation_vel = Vector3.ZERO
		global_position = pinned_position()
	else:
		# The analytic sim owns the loose puck on every host.
		_drive_analytic(delta)
	HostCostProbe.record(HostCostProbe.Section.PUCK_PHYS, Time.get_ticks_usec() - _t0)
