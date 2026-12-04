# Goalie rebuild — findings and a proposed design (October 2026)

Status: **agreed design; Phases 0–1 done, Phases 2–4 under way** (§5a has the
state of each). The user's decisions are in §7. In short:
- a new articulated goalie, with skates, toe bridges and real pads on real legs
  (§3.5);
- he reads only what a goalie can see (§3.1);
- a bot-free scoreboard, because the bots are mid-change (§5, Phase 0);
- the old goalie is deleted once the new one plays (§5).

This document answers three things:

- why the goalie got worse when the puck went regulation;
- why he was not good before, either;
- what a goalie built from scratch should look like, and how to get there
  without a month with no working goalie.

Every number below was measured at `7595182` unless it says otherwise. The
before/after puck figures come from re-running the same instruments on a
checkout of `9364468^`.

---

## 1. Where he stands today

### 1.1 The scoreboard

No single number tracks how good the goalie is. Below are the three that
exist, with the old (r = 6.5 cm) puck against the regulation (r = 3.81 cm)
puck.

| Instrument | Old puck | Regulation puck |
|---|---|---|
| Bot-vs-goalie rushes, 63 per tier (`test_bot_vs_goalie_conversion`), goals | HARD 33.3% · NORMAL 30.2% · EASY 22.2% | HARD **38.1%** · NORMAL 31.7% · EASY 22.2% |
| Dot line (6.1 m), held wind-up, perfect aim (`test_goalie_exhaustive_beatability`) | 13 / 288 | **34 / 300** |
| Dot line, cold release, perfect aim | 16 / 288 (July) | **57 / 300** |
| Shot field, SET cells, aimed-point goal share | 2.1% | **6.1%** |
| Field's own best pick against a SET keeper (truth table) | 2 / 20 | **15 / 20** |

The bot-vs-goalie row measures the bots as much as the goalie, and the bots are
changing under it. The scripted rows are the ones to trust: the perfect-aim
sweeps, and the shot field, whose shooters are staged by
`shot_odds_stager.gd`, not bot brains.

Two things stand out:

- **Save percentage against bot rushes is about .62.** NHL is about .905, and
  the star-of-game baseline assumes .800.
- **The difficulty ladder is upside down.** HARD concedes the most, before and
  after the puck change. The breakaway ladder test is pended (#836) for exactly
  this.

### 1.2 Why the smaller puck hurt: the body is full of seams sized between the two pucks

The contact test (`SweptDiscOBB`) grows every goalie box by the puck radius, so
a seam passes the puck only if it is wider than 2r. That threshold was 13.0 cm
and is now 7.62 cm. Measured on the live colliders, straight-on, goalie on the
goal line:

| Stance | Mouth covered, old puck | Mouth covered, regulation puck |
|---|---|---|
| READY | 64.5% | 57.8% |
| BUTTERFLY | 70.0% | 64.3% |
| HALF_BUTTERFLY | 68.0% | 61.1% |
| RVH | 62.4% | 56.4% |

Specific seams the old puck could not fit through, and the regulation puck can:

- **Standing five-hole at 0.5 m:** about 11.6 cm wide.
- **Half-butterfly:** a band between the down pad's top (0.28 m) and the
  trunk's bottom (≈0.36 m), open **across the whole glove side**.
- **Butterfly, blocker side at 0.70 m:** open between the torso and the stick
  shaft.
- **Butterfly, glove side over the pad:** open band grew from 14 cm to 19 cm.
- **RVH:** the seam at the post pad's toe went from a 3.6 cm lane to a 12 cm
  lane.
- **Butterfly at the post:** the seal margin fell from about 3 cm to **about
  3 mm**, so any squaring error opens the far post along the ice.

No constant names 0.065. The seams are just left as authored, and the old puck
happened to seal them.

**Arms are not colliders.** Only seven boxes stop the puck: two pads, torso,
head, glove, blocker, and the stick (three shapes). The forearm and upper arm,
which fill the space between the blocker and the chest on a real goalie, are
mesh only. That is a permanent hole (READY, blocker side, about 1.1 m), whatever
the puck's size.

### 1.3 Why he was not good before: the brain is gates layered over primitives

The pure rule files are mostly good physics:

- `GoalieBehaviorRules`, `GoaliePushRules`, `GoalieSaveRules`, `GoalieAnatomy`
- `GoalieStickRules`, `GoalieScreenDepth`, `GoalieTipDepth`, `GoaliePassRead`

They are **primitives**. The doctrine — when each one is asked, with what
inputs, and which one wins — lives in `goalie_controller.gd`. That file has
5,075 lines, 145 functions, 311 fields and 206 tuning vars. Of those vars, 73
only relay a value to a collaborator.

What that produces:

- **Nine places in one tick can change his stance.** Tracking, the shot timer,
  the state update, the position update, the poke step, and two signal handlers.
  There are 8 call sites that enter the butterfly and 5 that commit a slide,
  each with its own gating.
- **Several systems fight over the same quantity.**
  - `_current_depth` is a radius in some states and a perpendicular depth in
    others, with 11 writers.
  - `_current_x` has 13 writers.
  - The lateral target is composed by statement order: arc, then peek, then the
    cross-crease override, then the slapper shade.
- **The same event is handled twice.**
  - Two pass detectors: cross-crease and pass read, with precedence patches
    between them.
  - Two shot-entry paths: release and universal.
- **Patches stand in for missing models.** Examples:
  - `_drop_waits_on_a_stick` and the imminence windows exist because a pass
    fires `puck_released` like a shot.
  - `_holding_seal_for_shot` exists because RVH and VH have no shot reaction.
  - The screen-block drop fires when a delay saturates its tuning cap.
  - The beaten-wide verdict has separate onset and persistence clocks, two
    reaches, a pad-turn segment and a debounce, all to make a latched verdict
    terminate.
  - A depth-floor exemption exists so that two owners stop fighting over
    `_current_depth`.
- **Ownership is contested.** Thirteen `GoalieCreaseClear` fields are written
  by the controller, and the slide's velocity and drop progress are written from
  both sides.
- **He reads the shooter's mind.** The shot belief is sampled from the
  shooter's published `predicted_shot_velocity` — the cursor — 0.05 s stale.
  The staleness makes it beatable, but the input is still telepathy.

Each patch is locally argued and pinned by a test. **The global behaviour is the
precedence order of gates that nothing composes.** That is why tuning one thing
moves three others, and why "better" kept measuring as "less beatable in the
wrong way" (Scripts/controllers/CLAUDE.md, *Beatable realism*).

### 1.4 What the poses look like

These are rendered with `tools/goalie_capture.gd`.

- **The relaxed standing pose stands nearly straight.** The stick hangs out to
  the blocker side rather than in front of the five-hole, and the five-hole
  shows daylight up to the crotch.
- **READY is a better crouch, but its five-hole is open by design.** It is
  23–33 cm raw at pad height, and its comment calls it "a deliberate window".
- **The butterfly is a 90° roll of two boxes.** It has no flare, the knees don't
  close, and the torso is upright and tall.
- **Pads have no reach of their own:** no kick save, extension, stack or
  sprawl. A low save is a stance change or a committed slide.
- **The blocker moves the whole stick.** A blocker save lifts the paddle off the
  ice.
- **RVH and VH are frozen:** no hand reaction while sealed.

---

## 2. Design principle: the goalie is a shape, and the shape is the model

Today, three different things each hold their own idea of how much net the
goalie covers:

1. the colliders;
2. the planner's beliefs: `GoalieAnatomy` numbers, pad half-widths, standing
   pad bands;
3. the bots' model: `AIGoalieModel`, plus a shot field generated by brute force
   because the model could not be trusted.

They drift, and the puck change showed it: the colliders lost 6 points of
coverage and the planner did not notice, because nothing it reads measures
coverage.

**Proposal: one body function, three readers.**

```
GoalieBody.pose(stance_params, limb_targets) -> part boxes (OBBs)
        │
        ├── actor colliders                  (what stops the puck)
        ├── coverage(boxes, puck_pos, r)     (what the planner minimises)
        └── AIGoalieModel                    (what the bots shoot at)
```

**Coverage** is the goal mouth as seen from the puck, minus the silhouette of
every part box grown by the puck's radius. Computed analytically, each box
projects to a convex polygon on the goal plane. Seams, the five-hole, the post
margin and puck size all fall out of it. A 7.6 cm puck finds a 9 cm seam because
the seam is *in the number*, not in someone's memory of the number.

That gives the rebuild one currency, the same way the bots have one currency in
expected goals:

> **Expected goals against** = Σ over shot hypotheses *h*:
> P(*h*) × uncovered fraction of the mouth, from *h*'s release point, for the
> pose he can reach by *h*'s release time plus his reaction budget.

---

## 3. The proposed architecture

One tick runs four layers, on two clocks.

| Layer | Rate | Pure? | Replaces |
|---|---|---|---|
| **Perception** (`GoalieView`) | 120 Hz | no; it is the only reader of live nodes | ~100 scattered `puck.*` / skater reads; `GoalieWorldView` grows into it |
| **Threat model** | 120 Hz | yes | threat filter, prime, read belief, pass read, cross-crease detector, screen delay, tip/backdoor reads |
| **Positional planner** | ~30 Hz | yes | depth solver composition, arc target, the slide triggers, beaten-wide, the RVH-or-overlap choice, recovery, "threat pressing", save selection |
| **Motor + reflex executor** | 120 Hz | stateful, scene-free | the upright mover, slides, the drop and rise, limb reaches; the pose solve |

The puck-handling half (cover, sweep, catch, behind-net play) stays a separate
small state machine. It is built on `GoaliePuckPlay`'s pattern, which is
already the healthy collaborator.

### 3.1 Perception: what he can actually see

The view is filled once per tick and is plain data:

- puck position and velocity;
- each skater's position, velocity, facing, blade position, and a coarse
  shot-motion phase (gliding, loading, releasing);
- screens.

**Decided: no cursor read. He reads only what a goalie can see.**

**The rule: if a remote client could not draw it, the goalie cannot read it.**

- **The view may be filled only from the replicated fields that pose a skater
  on screen:**
  - `position`, `velocity`, `facing`;
  - `upper_body_rotation_y` (the coil);
  - `blade_position`, `top_hand_position`, `blade_side`, `blade_up`;
  - `shot_state` (a raised slapper is visible);
  - `torso_lean`;
  - the puck.
- **It may never read:**
  - `predicted_shot_velocity`;
  - the bots' committed aim (`bot_wrister_aim_dir` and kin);
  - `shot_charge` as a number.

  A wind-up's size reads only as far as the pose draws it.
- **A test holds the rule:** the perception class names no field outside the
  list.

**What that leaves him to read:**
- **Wrist and snap shots:**
  - the line the blade can throw along, given where it sits relative to the
    body;
  - which way the blade is sweeping;
  - which way the hips and shoulders open.
- **Slappers:** the wind-up's plane, from the coil and the facing.
- **Everything:** after release, the puck itself, through the read delay.

**What follows:**
- **The aim shade, the cursor prelean and the belief ring buffer have no
  counterpart.** The goalie's pre-release guess is a distribution over the
  lines the blade can throw. It narrows as the coil and sweep commit, and
  collapses onto the puck's real line after release, through the read delay.
- **Deception becomes a body skill:**
  - opening the hips one way and pulling across;
  - changing the blade's angle late.

  This is how it works on real ice. It also applies equally to humans and
  bots, because both are read through the same drawn pose.
- **The old goalie keeps its cursor read** until it is deleted (§5, Phase 4).
  The decision applies to the new goalie only.

### 3.2 Threat model: what might happen, and when

The threat model turns the view into a small set of **shot hypotheses**. Each
one is a release point, an earliest release time, and a weight:

- the carrier, shooting now;
- the carrier after the move he is making: the lateral drive continued, or the
  cutback;
- each receiver the puck can reach, shooting on reception, weighted by whether
  the receiver is loaded for a one-timer;
- a stick at the net front, redirecting.

Read latency applies to **the view the hypotheses are built from**. That keeps
"he can be wrong, deterministically" exactly as now, without the cursor.

### 3.3 Planner: one evaluation instead of thirty gates

Candidates are a handful of target spots (arc angle × depth) × base stance:

- READY;
- butterfly;
- half-butterfly L/R;
- RVH L/R, on the post.

Each candidate is scored by expected goals against (§2), with the pose he can
reach by each hypothesis's release time. Reachability comes from the motor model
(`GoaliePushRules`, the drop and rise clocks, the slide's ballistic reach).
Today's special cases become ordinary consequences of that score:

- **Depth.** Challenging covers more from the carrier's point of view and less
  against the pass hypothesis. The best depth is wherever the two meet.
- **Butterfly versus stand-up.** The butterfly covers low; standing covers high.
- **Beaten wide.** The far-side hypothesis outscores the near one, and the
  only reachable answer is the slide.
- **Staying down.** The rise costs 0.35 s of pose he can't reach.
- **The overlap.** A sharp-angle shooter in front of the goal line is faced
  with the READY stance, squared to the puck and placed so its post-side pad's
  edge covers the post. It is a spot, not a pose: from the shooter, the short
  side then shows no net. Below the line, or tight to it, the RVH outscores it.
- **Screens.** The release point is hidden, so its weight spreads.

**Commitment comes from physics, not timers.** A slide is ballistic once pushed,
the drop takes about 0.2 s, and the rise about 0.35 s. The planner may only
choose what is reachable from the current motor state, so there is no debounce,
no latched verdict, and no onset-versus-persistence split.

A small switching cost is the one honest hysteresis: changing plans costs a
re-set.

### 3.4 Motor and reflex: the save itself

Once a release is read, after the read delay, each limb intercepts the believed
line inside its own reach envelope and speed:

- glove;
- blocker, with the stick **independent of the blocker**;
- each pad (a kick, an extension, a stack);
- the stick blade.

**Save selection is the planner evaluated at the release instant**, with
time-to-impact as the budget. There is one decision and no separate block or
react chain.

### 3.5 The body: a new goalie model, articulated like a real one

Today's goalie has **no legs**:
- The pads are free-floating boxes, placed per stance from hand-authored tables
  (about 15 of them).
- There are no skates, knees, hips or toe bridges.
- The five-hole is whatever gap two boxes happen to leave.

That is why his poses read wrong, and why a gap can sit unnoticed between the
two pucks' widths. **Replace him with an articulated body**, built in code the
way the skater is (`SkaterBodySkeleton`, `LegIK`, `TwoBoneIK`, `BodyZonePaint`,
the skate assembly in `SkaterMeshBuilder`). Same low-poly faceted art style.

**One build: 6'4" (1.93 m) before skates.**
- Segment lengths come from standard stature ratios (thigh, shin, trunk, arm
  and forearm as fractions of height).
- The skate adds its boot sole and holder underneath.
- The pads are sized to that leg the way real pads are fitted: knee centred on
  the knee stack, the boot over the skate, the thigh rise above the knee.
- Pad designs stay plain, the kit's one `goalie_pads` colour, for now.

**Skeleton.** Each joint has the range a goalie actually has:

| Joints | Notes |
|---|---|
| pelvis, waist, spine, neck, head | |
| hip ×2 | flexion, abduction, **internal rotation**: what the butterfly is made of |
| knee ×2 | |
| ankle ×2 | |
| shoulder ×2, elbow ×2, wrist ×2 | |

**Gear**, each piece strapped to the bone that carries it, so its placement is
a consequence of the pose:

| Gear | Bone | What it is |
|---|---|---|
| **Skates** | foot | the skater's skate assembly, goalie-cut: lower boot, cowling, long flat blade |
| **Leg pads** | shin | Thigh rise over the knee, knee stack, landing block on the inside face (what lands on the ice in the butterfly), outer roll, **boot and toe** over the skate |
| **Toe bridges** | pad toe → skate | The strap that makes the pad rotate with the foot. It is why a butterfly flares the pads, and why the toe seals the post along the ice |
| **Knee pads / thigh guards** | thigh | what fills the five-hole from above when the knees close |
| **Pants** | pelvis | |
| **Chest-and-arm unit** | spine, upper arms, forearms | Shoulder floaters, and **arm sleeves that collide** |
| **Trapper** | glove wrist | cuff, T-trap and pocket, oriented by the wrist rather than one fixed pitch |
| **Blocker** | blocker wrist | board and palm |
| **Stick** | blocker hand, with its own wrist | The stick and the blocker are no longer one rigid assembly: a blocker save no longer lifts the paddle off the ice |
| **Mask** | head | cage, backplate, neck dangler |

Sizes come from the NHL equipment rules where they exist:
- pads 11 in wide, height by leg length;
- blocker 8 × 15 in;
- trapper ≤ 45 in perimeter;
- floater and arm limits.

**Collision hangs off the bones, defined in code.** Each gear piece declares
one or a few boxes in its bone's frame, for example:
- pad: thigh rise plus shin-and-boot;
- skate and toe;
- forearm sleeve.

`GoalieContactDetector` reads that list. Nothing queries the goalie's physics
layers today; the detector reads only box extents and transforms, so the scene
needs no collider nodes. `Goalie.tscn` shrinks to a root, and the colliders are
code, versioned with the poses that move them.

**Poses are joint configurations.** The pose set, built from that skeleton:

| Pose | What the joints do |
|---|---|
| **Ready stance** | Feet wider than the shoulders, knees bent and in, pads on their inside edges. **Stick blade centred in front of the five-hole**, about 30 cm ahead of the skates. Gloves forward at pad-top height, trapper open. Chest over the knees, head over the toes. |
| **Butterfly** | Knees down and together, hips internally rotated, shins and skates flared out. The toe bridges turn the pads out with them, and the landing blocks lie on the ice. Torso tall, hands forward and beside the body, stick in the five-hole. The five-hole is closed by **knees and thighs**, not by overlapping boxes. |
| **Butterfly extension** | **New.** One leg pushes out toward the post, pad face down, toe on the ice. This is the low-corner reach the regulation puck is currently scoring through. |
| **Half-butterfly** | Kept. One knee down, the other leg loaded on its skate. |
| **Kick / skate save** | **New.** A standing leg's quick extension; the skate and toe stop low shots. |
| **RVH** | The post pad flat along the goal line, its toe on the post; the off-post pad standing on its skate. The post is sealed by the pad toe and skate where they really seal it, and the hands stay live. The VH is dropped and the overlap is a spot, not a pose (§3.3, §7). |
| **Paddle-down** | Optional: a jam and wraparound stance. |
| **T-push, shuffle, C-cut, recovery** | Real footwork on real skates. The existing `GoalieFootwork` stroke becomes leg motion instead of a pad offset. |

**The network sends pose parameters, not part transforms.** If the pose is a
pure function of a small parameter vector (stance, the joint targets the
planner and reflexes chose, the limb reach targets), then:
- the wire carries the vector;
- every client rebuilds the identical body;
- client colliders equal host colliders by construction.

Today the host and client poses come from separate tables, and they have
already drifted (§6). This needs a protocol bump; see §7.

**A seam property holds the body honest:**
- For every pose, every gap in the straight-on silhouette is either narrower
  than the puck's diameter or on a list of **intended** windows. Examples of
  intended windows: the five-hole opening during a T-push, short-side high in
  RVH.
- The test fails on any unlisted seam. The next change of puck, pad or pose
  then cannot open a hole silently.

**Seeing it.** A `render-goalie.sh` hook beside `render-poses.sh`:
- every pose from front, side and above, against a recorded baseline;
- plus the **coverage view**: the mouth as the puck sees it, uncovered cells
  painted.

Articulation is the thing a headless test cannot assert.

### 3.6 Difficulty: honest axes only

Tiers differ on four things:

- read latency;
- read sharpness (how stale the view the hypotheses come from is);
- motor speeds (edges, push, drop, limb speed);
- the planner's hypothesis set (an easy goalie doesn't consider the backdoor
  pass until it is thrown).

They never differ on body geometry or depth bias.

A property test asserts the ladder order on the scoreboard (§5, Phase 0).

### 3.7 What the rebuild keeps

| Keep | Why |
|---|---|
| `GoalieNetworkState`'s **accessors** (`is_down`, `post_seal_x_sign`, `hands_read`, `pads_read`) | The bots perceive the goalie through them. The bytes behind them change (§3.5); the questions they answer don't. |
| `GoalieSaveRules` (rebounds), `SweptDiscOBB`, `GoalieContactDetector` | The puck side of the save is sound and has a native port. The detector's input changes from scene shapes to a box list. |
| `GoaliePushRules`, the stick lie and flush roll (`GoalieStickRules`), `TwoBoneIK` / `LegIK` | Grounded and well tested. |
| Skater art infrastructure: skate assembly, `BodyZonePaint`, the faceted mesh toolbox | One art set. |
| Screen occlusion geometry, pass reception, tip geometry | They become threat-model inputs rather than gates. |
| `GoaliePuckPlay`'s doctrine and pattern | Already the healthy collaborator. |
| The **beatability doctrine** (Scripts/controllers/CLAUDE.md) | It becomes the acceptance test: deception pays, the cutback beats the commit, a corner picked outside his reach scores. |

---

## 4. Risks

- **Planner cost.** Evaluating expected goals against for ~20 candidates × ~4
  hypotheses × ~16 projected boxes at 30 Hz is ~40k box projections a second
  per goalie. That is fine natively and borderline in GDScript. The plan has a
  native kernel slot (`native/README.md` pattern) and a GDScript reference.
- **Skeleton cost on the tick.** The skater poses its legs at render rate, but
  the goalie's gear **is** gameplay geometry. On the host, the bone chain that
  carries colliders must be solved on the tick. Only the cosmetic remainder
  (straps, the dangler, the jersey hem) may go to render rate.
- **The bots shoot at the old goalie.** `AIGoalieModel` and the generated shot
  field model the current keeper. The field itself is bot-free (its shooters
  are staged), so it stays a valid measurement. But the bots' play is tuned
  against it, and the bots are mid-change too. So:
  - the goalie work does not gate on the bots;
  - switching the default goalie is the one step that needs a field
    regeneration and a word with the bot work (§5, Phase 3).
- **Shot-field churn.** The fingerprint hashes the **full text** of every
  `goalie_*.gd`, so even a comment edit forces a regeneration. That is why the
  stale comments found during this audit are listed in §8 rather than fixed
  today. New files are needed anyway, so name the new goalie's files outside
  the fingerprint's `goalie_*` glob (e.g. `Scripts/goalie/`) until it becomes
  the default. Then the old keeper's field stays current the whole time.
- **Test churn.** About 61 test files reach into the old controller, about 41
  of them into private members. They stay green while the old goalie stands,
  and are retired with him. The new goalie's tests are written against a
  public seam from the start.
- **Feel and look.** Neither can be judged headless. The body phase is reviewed
  from renders, and every later phase ends with a local playtest.

---

## 5. Phases

The new goalie is a **new actor and brain**, written as new files outside the
shot field's `goalie_*` fingerprint glob (e.g. `Scripts/goalie/`). That keeps
the old keeper's field current while the new one is built. No adapter maps the
old brain onto the new body: the two bodies share no parts, and an adapter
would be thrown away.

**There is no long side-by-side.**
- **Offline:** as soon as the new goalie plays (end of Phase 3), he becomes the
  goalie. Tuning continues on him rather than on a comparison.
- **Online:** the old goalie survives only until the new wire lands
  (Phase 4), so online matches never lose their goalie in the gap. Then the old
  goalie is deleted.

Each phase leaves the suite green and the game playable.

**Phase 0: a bot-free scoreboard.**
- One instrument, run in a few minutes, that drives **either** goalie through
  one interface against **scripted** shooters only. It reuses
  `real_goalie_shot_harness` and `human_wraparound_harness` (both scripted, no
  bot brains). It prints:
  - **Dot line, slot and wide-angle spots:** perfect-aim sweeps (held wind-up
    and cold release) × FLAT/LOW/HIGH.
  - **Scripted plays:**
    - a lateral drive and shot;
    - a deke then elevate;
    - a cross-crease one-timer;
    - a breakaway cutback and walkaround;
    - a wraparound;
    - a rebound put-back.
  - **Coverage per pose:** straight-on, and from the dot and the wide angle.
- The old goalie's numbers go in as the baseline snapshot.
- A tier-order property: the only hard assertion.
- **No targets yet.** The scoreboard records where each goalie stands, and
  targets come once the new one is playable and there is something to tune
  toward.

**Phase 1: the new body, posed statically.**
- Skeleton, gear meshes, bone-hung collision boxes, and the pose set (§3.5).
- `render-goalie.sh` with a recorded baseline, plus the coverage view.
- The seam property.
- **Reviewed from renders with you** before any motion is built on it.

**Phase 2: the motor.**
- Real footwork on real skates: stance, shuffle, T-push, C-cuts.
- The butterfly drop and rise.
- Slides, post integrations, and the recovery.
- Limb reaches: glove, blocker, independent stick, pad extension, kick.
- Timings come from the current grounded numbers (0.20 s drop, 0.35 s rise,
  the push and edge profile), so the new body moves no faster than the old one
  until it is meant to.

**Phase 3: the brain.**
- Perception → threat model → planner → reflex (§3.1–3.4).
- Puck handling: cover, sweep, catch, behind-net play. Two things the old
  goalie got wrong in play, which the new one must not:
  - **Slow pucks close in** (a small bounce, a strip, a dribble at the
    crease): the old goalie dropped, popped back up, and let the puck in. A
    slow puck near him is not a shot to react to and recover from; it is a
    puck to stop, cover or clear. He holds the seal until it is dead or gone.
    The shot read keys on a fast release, so a slow loose puck needs its own
    read.
  - **A puck behind his stick:** caught between the back of the paddle and
    his pads, it was redirected through the five-hole, and he did nothing
    about it. A puck trapped on him is his to cover, with the five-hole
    closed while it is there.
- Scored on the Phase 0 scoreboard against the old goalie's baseline.
- **The offline switch:**
  - free play, practice and games against bots use the new goalie;
  - the shot field is regenerated against him;
  - `AIGoalieModel` reads his body and coverage function instead of copied
    constants;
  - the post-game replay shows him moving (done with Phase 4's wire: the
    replay records and plays back his pose).

  The bots then shoot at the keeper they face. Coordinate the timing with the
  bot work; don't gate on it.

**Phase 4: online, and the old goalie goes.**
- The pose-parameter wire state (§3.5), with a protocol and replay-format bump.
  Old replays stop loading; agreed.
- Clients rebuild the pose from the parameters.
- Lag compensation (the release rewind poses the goalie from history).
- Then delete the old goalie:
  - the controller and its collaborators;
  - the pose builder;
  - `Goalie.tscn`'s collider nodes;
  - the 60-odd tests that reach into him.
- `Scripts/controllers/CLAUDE.md`'s goalie half is rewritten to the new
  shape.

**Open: the client predicts the goalie on the render clock.** Today a client
draws the goalie at the interpolated past (`H − d`), the one thing left off the
shared render clock (`Scripts/networking/CLAUDE.md` calls it the largest
remaining coherence gap): a shot is drawn passing where he isn't, then snaps.
The option is to predict him as the loose puck is predicted:
- **Re-seeded, never free-running.** On each snapshot the client takes the
  host's keeper state at its capture instant and steps the same pure keeper
  code (play read, brain, motor, shot read, save) forward to
  `estimated_host_time() + input_lead`. It never runs on its own state between
  snapshots. Client-side goalie AI with soft correction is what caused the
  ghost saves and phantom goals, and stays banned.
- **Why it can be exact.** He acts on the play one read delay ago (Hard
  0.13 s, Easy 0.30 s; primed, after a puck held in his eyes, 0.07 s and
  0.16 s). While the input lead plus the one-way trip is inside that delay,
  everything he reacts to at the render instant is already in snapshots the
  client holds, a shot's release included (the shooter's own from its release
  seed). The predicted keeper is then the host's, save choice and all. The
  input lead carries the one-way trip itself (`ClockSync.input_lead_for_rtt`),
  so the span is twice the one-way plus the ~28 ms margin: inside Hard's cold
  read up to about 50 ms one-way, inside his primed read only below about
  20 ms. Past that he reads the predicted puck and skaters, no worse than the
  skaters are drawn. His eyes, his cover of a loose puck and a release's start
  of his read act on the puck as it is now, not one read ago.
- **What makes it possible is already decided.** He reads only what a remote
  client can draw (§3.1), and the keeper's domain is pure and deterministic.
- **What it changes here.** The wire carries the keeper's sim state at the
  snapshot (the moves under way with their phases, speeds and timers, the
  brain's zone and post, the shot read and the save chosen), not only the
  pose parameters. The play read's history can be rebuilt from the client's
  own snapshot buffer instead of sent. If render equals the host's instant,
  the release rewind of the goalie is no longer needed.
- **Measure before deciding:**
  - the cost of stepping him forward each frame for two goalies, a save
    choice (every candidate posed) included;
  - how often, and how far, a predicted save disagrees with the host's. The
    client's puck stops at a predicted save, so a disagreement snaps the puck.

  Both measured, and what his wire state weighs over the delta channel:
  `docs/goalie-prediction-measurements.md`
  (`tests/instruments/keeper/test_keeper_prediction.gd`).

**After:** tune on the new goalie, offline and online, against the scoreboard
and playtests.
---

## 5a. Progress

| Phase | State |
|---|---|
| 0 — scoreboard | `tests/instruments/ai/test_goalie_scoreboard.gd` runs the keeper through the harness and rows (about 45 s): the old goalie's last baseline stays in `tests/instruments/ai/data/goalie_scoreboard.txt`, EASY 82 / NORMAL 72 / HARD 48 goals of 434 scripted shots, tiers in order; the keeper's in `keeper_scoreboard.txt`, printed beside it, EASY 87 / NORMAL 72 / HARD 57. Tuning is on HARD first, the other tiers after. `sweep.dot_line.sighted` holds the wind-up 0.75 s, long enough to be read: the keeper concedes 4 there on HARD against 10 cold. The harness reads him through the seat's getters (his stance, lateral x and challenge radius), and the scoreboard settles him until his motor is at rest, since the harness's settle reads a turn on the spot as settled. Where he stands against the old goalie: better from the faceoff dot (2/1/0 against 3/7/2) and on the breakaway cutback (5/2/0 against 7/4/4); worse from the dot line on HARD (10 cold against 4: the shot reaches him 0.01 s after his leg read, so his set stance decides it, and it leaves the low corners, the five-hole at knee height and one high corner), on put-backs on EASY (12 against 0) and on the walkaround (4/2/2 against 0). Its shooters are puppets that publish the cursor aim, which he does not read; reading the shooter's body needs a shooter that poses a real skater (blade, coil) |
| 1 — the body | done, reviewed from renders, nothing open: `Scripts/domain/keeper/`, `Scripts/actors/keeper/` (see its CLAUDE.md); poses and model signed off. Straight-on coverage, regulation puck (`tests/unit/keeper/snapshots/keeper_coverage.txt`): ready 58%, butterfly 68% (old: 58%, 64%); from the dot line at B depth 70% / 82%. The seam property holds every hole a flat puck fits through to its stance's intended windows (`test_keeper_seams.gd`; the renders paint the mouth with them); closing the rest (the blocker-side slit, slits under the toes) traded about a point of straight-on coverage, the blocker now overlapping the hip. A right-catcher is the left-catcher reflected (`KeeperSkeleton.mirrored`); the gear draws as one skinned mesh, 8 surfaces where the pieces had 37 (`KeeperBodyRig`); `render-keeper.sh` diffs against a recorded baseline |
| 3 — the brain | under way. On the working branch he already plays every offline match in the old goalie's place, from the first brain and the saves (`KeeperController`; online and in replays he is posed from the wire, Phase 4 below): the old Goalie node is his shell, his gear's save boxes are the puck's contacts, and a glove catch is held and covered. The bots read him through his own code (Phase 4). `KeeperPositioning` is the first brain, from the puck as he reads it and the receivers a pass could reach (`KeeperPlayRead`, below), every drop in front of the goal line left to the reflex layer: beyond the blue line he waits in the middle of the crease on the angle line; in the zone he stands on the line from the puck to the net's centre, square to it, his skates on the top of the crease (the arc and its sides); below the dots past 60° off straight out he stands on the near post's overlap turned to the puck; at or below the goal line he seals the RVH on the post on its side, and behind the net holds the post he has until the puck's own motion will carry it out past the other before he could seal it (`KeeperMotor.time_to_seal`). Each zone holds him a margin past where it took him in. A puck carried round the zone is tracked at the planner's rate, every tick unbroken (`test_keeper_positioning.gd`; the `track` strip). From the coaching sources: angle first (the puck to the net's centre), base depth at the crease top, challenge without a pass threat and depth with one (the depth is built, `pass_depth`; the challenge waits on reading the shooter), the post at sharp angles, the RVH below the line, patience on the feet until the shot. The saves (`KeeperShotRead`, `KeeperSave`, `KeeperSaveMove`; `Scripts/domain/keeper/CLAUDE.md` → *Saves*): the shot read from its release on the old goalie's tiered leg and arm reads; each candidate save (a low half — kick, half butterfly, butterfly, extension — with a hand half — blade, glove, blocker) posed and the flight tested against its own gear, the least committed in time taken, else the soonest (since replaced by the taught chart, below); a low save cutting the move under way; the hand laid over the pose at its tier's speed, aimed where the flight passes in the arm's reach. From the slot at 9 m and 20 m/s, standing set at the top of the crease, every point of the mouth is covered in time: most by where he already stands, the high corners by a hand, the low corners and the ice by the kick. A low shot from 4.5 m at 26 m/s arrives 0.04 s after his legs read it, and he is beaten. The save is now the taught one for every shot on net, not the least committed: below his belly button the butterfly (Hockey Canada's line), the half butterfly wide of a standing pad, the extension past the flat pad's reach, the hands leading it (the blade to a puck along the ice, else the hand on its side; USA Hockey's tracking the puck into the gear); above it the glove or the blocker on its side, the glove trapping a shot at the chest (the body save); the first of those in order whose gear meets the flight and holds it, timing deciding only whether he gets there. A shot at a pad he would have stopped standing still takes him down as it would a modern goalie. Coverage rises through every drop (the butterfly's of the low net 62% standing to 97% landed, nothing opening on the way), and the leading hand covers what the legs have not reached yet: without it a flat shot from the faceoff dot reached Hard mid-drop and went in (0 → 4 of 39); with it, 0. The scoreboard went 84/62/53 → 82/63/49 (sighted shots from the dot line Hard 6 → 2). His eyes follow the puck throughout (`KeeperLook`): the neck turns his face to it, the head nods, at up to a fast head turn's 10 rad/s and within the neck's range, laid over every stance, so a save is seen watched into the gear, and a puck behind him (a shot gone by, one round the net) looked back at over his shoulder, the trunk turning up to 45° past the neck's 75°; the scoreboard is unchanged by either. A puck that hits him he feels: once his save is there he lets it go at once and starts back, where one that goes by him he has to see first (his leg read). A shot into the logo of his chest he catches there when his nearer hand closes on it before the foam's rebound carries it out of the glove's pocket (`KeeperChestTrap`), held and covered like a glove catch; anywhere else on the chest's save part, or harder, it rebounds off the foam, where it had died on him at any pace (scoreboard unchanged). Holding a puck he is frozen where he secured it. A loose puck a push from him, in front or beside the post below the line, that no opponent at full sprint gets a stick on before he is down on it (`KeeperFetch`) he skates to, stops on and covers. Beaten, he is still seen making the save: one he is late for goes on until it is there and is let go his leg read after the shot is over, and a shot in before his legs read it at all (3 m at 18 m/s is in 0.17 s, on him sooner) gets the least committed save that would have covered the flight he saw leave the stick, once they have; until then it had been dropped the moment the puck crossed the line or touched him, so in a replay he stood still. Not yet: the trunk leaning into a reach, rebound control, a read of the shooter before the release. Tracking (`KeeperGlide`): a spot on his feet that moves, or is within a metre, is skated to by velocity, read against the spot's own motion, which the motor carries on between the brain's looks; a gap is stroked for at the speed that closes it in 0.3 s and then glided on (the T-push likewise: pushed up to what carries him the rest of the way in 0.3 s, ridden on the lead skate, then stopped, `KeeperFootwork.push_time`, so a 1 m push peaks at 2.6 m/s and glides 0.25 s where it used to push flat out into the stop), the edges digging only when the glide would carry him past the spot (as late and hard as the edge stop, never harder), so his speed carries between strokes: against a carrier across the slot at 4 m/s he pushes once, glides, stops onto the matched speed and then glides with it unstroked, where minimum-time control pushed and braked every few ticks. A carrier cutting across the slot at 8 m/s keeps him within 0.14 m of the angle line where stepping from spot to spot (push, stop, settle) left him 1.1 m off; his legs stroke only while he gains speed and glide matched. Depth (`KeeperPositioning.depth_for`) answers the puck's motion from his own skating: the top of the crease against a still or slow puck; against one coming at him no further out than C-cuts from a standstill set him on the floor (0.5 m, the back of the blue paint) before it reaches the crease, so an 8 m/s rush starts backing him in about 7 m out and meets him deep; against one swinging across him no further out than his 2 m/s shuffle keeps on its angle. A carried puck of theirs reaches the crease as soon as its carrier could skate there, driving from the speed he has toward it on the skaters' own stride (`AIStrideRamp`): read on the puck's speed alone, a carrier who drove in and stopped 2.5 m out drew him back out to the top of the crease, 0.7 m from the puck, at 2.5 m/s, and the next drive sent him back to the floor at 3.7 m/s; now he holds 1.05 m there. Backed onto the floor for every rush, though, he met a breakaway's shot from 3 m out 0.5 m off his goal line, in the low ready, with a fifth of the net showing either side of him (80% of the mouth covered from there, against 98% from 1.3 m out), and a full wrister from 3 m arrives in 0.09 s, before any read: bots scored on 70% / 45% / 39% of breakaways (Hard / Normal / Easy bots on the Hard keeper, `test_breakaway_conversion`, 56 rushes a tier). So a carrier of theirs he now meets no further back than hides both posts from the puck (`closing_depth`): his outline's width is measured from his own gear in the low ready (`KeeperCoverage.closing_share`, the share of the puck's distance he can leave between them with nothing getting by inside either post, 0.58 from two stick lengths), further out than that covering no more net. A carrier coming backs him in ahead of himself on his C-cuts, off the top of the crease as late as still gets him onto that depth where the carrier comes in tight, still moving, where he goes down with the speed carried onto his pads: against 8.5 m/s he leaves the top with the carrier about 6 m out, is 1.2 m out with him at 3 m, and goes down about 1.2 m out. In tight he drops once on his spot's line at or beyond it, since a carrier comes in faster than he backs in. Breakaways: 50% / 41% / 20% (a lane's seeds mostly agree, so 56 rushes are nearer 14 samples; the prototype at a share of 0.55 measured 38% / 36% / 29%). The scoreboard's scripted shooters move only in the rush rows (Easy / Normal / Hard, of 7): the rush shot 2/2/2 to 0/0/0, the breakaway cutback 1/6/4 to 2/6/6, the walkaround 5/4/0 to 6/0/2; totals 78/70/46 to 78/64/48 of 434. The shot pays less and the deke more. A shot the instant a drag across at 2.5 m stops is saved 0.50 (was 0.62) and 0.75 / 0.92 / 0.96 at 0.1 / 0.2 / 0.35 s after it (was 0.83 / 0.88 / 0.79), settled 1.00 (was 0.88): the deke pays a little more at once and he is back on it sooner. What still beats him on the way in is a low shot through him while he C-cuts back, from 3.5 to 4.7 m (Hard bots 10 of 10 from there). That shot was one hole: the low ready's blade lay to the glove side of the five-hole and left the ice open on the stick side, 0.14 m wide, and the bots' whole remaining breakaway was a flat shot at it (aim and loft the same on nearly every goal, Hard and Normal). The blade now lies across the five-hole with its heel by the blocker-side pad: no stance on his feet is open along the ice, and the blocker sits against his hip where the ready stance holds it; the five-hole above the blade is wider for it (0.28 m from 0.19 m, 0.10 to 0.40 m up), since the paddle no longer crosses it. What shuts that is being down, and counting only the net a shot can reach (it rises 13.6° at the steepest, so the bar is out of reach inside 5 m) the butterfly shows less than the low ready inside about 3.2 m and more beyond (open share at 2 / 3 / 3.5 / 4.5 m: low ready 3.5 / 8.1 / 6.5 / 6.3%, butterfly 0 / 5.7 / 8.4 / 12.7%), which is what in tight (2.8 m) had already been set at. He had only started his drop there. He now leaves his feet as far outside it as the carrier skates while he drops (`down_range`), so the butterfly has landed as the carrier comes in tight: against 9 m/s he goes down with the puck 4.2 m out, a carrier standing just outside tight does not take him down. The speed he was backing in at stays on his pads and slides him back with the carrier (`KeeperMotor._rides_on`), to where he hides both posts from in tight, where it had been dropped the tick he landed. Every loft and lane against a carrier driving in at 8.5 m/s (72 shots a cell, goals): from 3.0 m 11 to 0, 3.6 m 12 to 6, 4.3 m 8 to 7, held 1 m off his line at 3.3 m 18 to 6; what is left is the high corners over his pads. The scoreboard: 78/64/48 to 69/58/42. The deke pays more for it: a shot the instant a drag across at 2.5 m stops is saved 0.33 (was 0.50), 0.29 / 0.54 / 0.83 at 0.1 / 0.2 / 0.35 s (was 0.75 / 0.92 / 0.96), since he is down sooner and 0.35 m further out when the carrier pulls up. The scoreboard's cutback and walkaround rows pull the puck across at one fixed range, and which of the two scores turns on whether that pull lands before or after his drop: swept over five ranges (2.6 to 4.5 m), the two together scored 105 of 210 against the drop begun in tight and 133 of 210 now, one or the other 6 of 7 at every range either way. Down, he was slow across, and three things in how he moved there were wrong rather than slow. Every move on his knees was a whole push (0.24 s of load and drive before he travelled, not to be re-aimed), so against a puck still moving he pushed for where it had been and needed a second push; a spot behind him he could reach only by standing up or by spinning on his knees first (carried wide round, he turned from 17° to 80° over 0.35 s without moving); and the rule that stops him reading a carrier on past himself (one driving at him stops on him) fired for any carrier whose read-on spot was near his depth, so one going by him was never led. Now a spot within his knees' reach (0.4 m) he scoots to at 0.8 m/s, both pads down, followed as it moves and free for a save to cut (`KeeperMotor.Mover.KNEES`, `KeeperRoute.KNEE_REACH_M`; the audit's knee shuffle, §5.4). A slide to a spot off his line turns him as he loads, and past the 45° a load already turned him the load is held while his knees swivel the rest (`KeeperSlide.turn_s`), so a push back toward a post is one move, taken where it leaves him no further off the facing than a slide goes. Down, his spot gives ground with the carrier (`_down_spot`): back where he hides both posts from the puck, never further out than he is, across the puck's line by that slide and straight back by what his knees reach. And a carrier is read on along his way unless that way runs into him (`_passes`), no further than level with the back of the paint. The bait sweep (`test_report_the_bait_sweep`): 133 of 210 to 53, the walkaround 1/0/0 (Easy / Normal / Hard) with the pull from 2.6 to 3.5 m and 0 from further out, the cutback 6/0/0 and 4/6/6. A shot the instant a drag across at 2.5 m stops: 0.50 saved (was 0.33), 0.50 / 0.67 / 1.00 at 0.1 / 0.2 / 0.35 s. A cut in to the far post leaves him 15° off the puck's angle at the worst (was 47°). Reading the carrier on has its price: a forehand sold and tucked back the other way finds him gone with the sell (the mouth covered 0.17 at the worst, was 0.65). The scoreboard: 69/58/42 to 65/51/30; the in-tight sweep is unchanged at 39. Down in tight he no longer stands up for a spot his knees do not reach, nor crawls on a slide that has died to less than a scoot. And he reaches for a puck carried wide of him before it is shot (`KeeperReach`, `KeeperPadOut`): the pad on the puck's side out along the ice, the butterfly extension laid over what his legs are doing, so his pads span 1.12 m where the butterfly's span 0.79 m. The extension opens the ice under its thigh as it shuts the ice toward the post, so it shows a puck 0.9 m wide of him more than the butterfly does and one 1.3 m wide nothing; he takes it only where the low lines counted against both shapes say it shuts more. It is an overlay, not a save move, so it rides a scoot and a slide that pad leads and a save cuts in from it. The count costs about a microsecond with the puck in front and 0.6 to 1.1 ms with it wide, at the planner's rate. The bait sweep: 53 to 29 of 210, the walkaround stopped from every range; a shot 0.1 s after a drag across saved 0.71 (was 0.50). The scoreboard: 65/51/30 to 58/51/30; the in-tight sweep is unchanged at 39. `PROTOCOL_VERSION` 109. A carrier who sold one side and stopped found him slid on past it: chasing the puck across on his feet he dropped with all of that speed on his pads and nothing to stop it but their friction (his pad 0.75 m outside the post), pushed for where the carrier would be had he skated on for the whole push, and turned side-on to slide all the way back to where he hides the posts. Now his edges take off, as he goes down, the speed that does not take him to his spot (`KeeperSaveMove.hold_to`), so asked down where he is he is down there; he reads a carrier on no further than stopping as hard as a skater stops still carries him (`_committed`); and his spot is the nearest of the puck's line, back by what his knees reach, the slide he dropped with carries him, or a push across gives on its diagonal (`_down_spot`, `_gives`). The route no longer has a way up from down to down, which also ends two ways he stood up in tight: a goal set while he slid acted on as he landed, and the post's plant taking a drop under way for standing. Against a carrier across the slot at 5 m/s who brakes at a skater's 9 m/s²: round past the puck 38° to 6°, off square 67° to 27°, pushing 0.99 s to 0.39 s; one walking in with the puck held wide, 19° to 2° and no push at all. The bait sweep: 29 to 28 of 210; the scoreboard unchanged. Charged, he had stopped as he dropped and crawled back at his knees' 0.8 m/s with the carrier skating into him: his spot was held to where he hides the posts from where the carrier has to get to, and his edges took the rest of his backing speed off. Sliding back on the speed he drops with, the posts are now hidden from where the carrier could get to coming on for as long as it slides him, and a carrier whose way runs into him is read on to half a stick short of him (`_short_of_him`) rather than not at all. Against a charge at 5 m/s he slides back 0.6 m on his pads, down at 0.80 m out with a quarter of a metre between them where he had been at 1.03 m with the carrier on him. The bait sweep: 28 to 10 of 210; the scoreboard and the in-tight sweep unchanged. Lifted shots from in tight went in beside him: a shot from 3 m is on him in under 0.1 s, less than his read, so his hands stop only what they already cover, and the butterfly holds them (the glove's top at 1.05 m) above anything a puck from there is lifted to (0.5 m at him), leaving the band over the pads open out to both posts; over the probe his glove made about 1% of the saves. Down against a carrier he now sets them for the height a puck from where it is can be lifted to at him (`KeeperHandsLow`, `KeeperController._set_hands`): the glove turned fingers down beside his thigh, the blocker's board down toward the pad with the stick still on the ice, at his hands' speed, the glove going down with his drop. Against a carrier set 3 m out, straight on and 0.8 m across, lifted shots in: 23 to 6 of 192 (`test_set_in_tight`); against a breakaway's drive the in-tight sweep, 39 to 21 of 576, the scoreboard and the bait sweep unchanged. From 3.5 m the last of the net by each post is still outside his hands, and from a sharp angle the gap over his pads under his body is unchanged. A shot straight off a drag across his body from the slot beat him half the time: he squared to the puck where it was held and was 0.36 s getting to the far side of a pull that takes a blade 0.2 s, already at his feet's limit. Standing toward the carrier's body by an even split of what he could not make up cost more than it bought (a plain shot saved 62% from 88%, the drag's 58% from 50%), because at the depth he plays he has nothing to spare; at a 0.3 share of it (`_hedged`, `HEDGE_SHARE`) a plain shot is saved 83% and the drag's 62%. The scoreboard: 58/51/30 to 58/51/32; the bait sweep 10 to 13. Down, he stood back up as soon as a carrier was half a metre out of tight, and was scored on rising and through the low ready's five-hole: a carrier in to 2.6 m, back out and holding 3.5 to 6.5 m off, 25 goals of 288. He is now kept down until a puck from where the carrier has it can be lifted over his hands (`_clears_his_hands`, about 5 m off): 4 of 288. That also ended most of what was left from 3.5 m and from a sharp angle, which he had been conceding as he rose. His hands now both go down with his drop (the fist from wherever his fall holds the stick), and his trunk leans on over his knees to rest them on his pads, which kneeling tall his arms did not reach: the slot between a pad's top and the hand over it, 10 cm, was the last way in beside him. Lifted and low shots against a carrier set in tight (`test_set_in_tight`): 60 to 24 of 1152, 12 of those through his stance on his feet from 3.8 m. A carrier sprinting across the front of the crease to the far post left him where he dropped: he went down at once on the little speed he had, rode that slide for as long as it pointed at his spot though it would die a metre short, then had to turn 70° on his knees before he could push. A carried slide is now let go as he lands if it will not bring him within his knees' reach (`_rides_on`), and a spot down further off than that he skates to on his feet and drops on (`_stay_down`). A carrier at 9 m/s from the wing to wide of the far post, shooting as he gets there: 20 goals of 24 to 7; five fast carries wide, 33 of 144 to 20; the bait sweep 13 to 11. Skating to that spot changed when he lands against a carrier who skates in beside the net and stops: read on to the goal line, he was loading a push back toward the post as the carrier stopped, and made it though his spot was by then where he knelt, ending side-on half a metre back with the far post open (a carrier set at 1.5 m across, 2 m out: 1 goal of 96 to 13). A push he has not yet made is now called off when his goal comes back within his knees' reach (`KeeperSlide.turn_instead`): he comes round on the loaded skate to face the puck instead (2 of 96). A turn on his knees likewise gives way to a goal he has to push for (`stop_turning`), which no scripted play reaches. Scooting on his knees his legs step (`KeeperKneeShuffle`): the knee on the side he goes lifted and set down a stride on, the other closed up after it, his weight on whichever is down; the scoreboard and the in-tight probe do not move with it. Skating in and out he is held to the C-cuts' 2.2 m/s, the speed this depth was already priced at, where the glide had taken him at the T-push's 3.8 m/s whichever way he went. Once a save is chosen the brain rests, a hand save setting him where he stands. Perception (`KeeperPlayRead`): he reads the play his tier's leg read late (Hard 0.13 s, Easy 0.30 s) and carries it on along the motion he read, the carrier's body when the puck is carried (a stickhandle swings the puck about a body holding its line), so a puck on its line is seen where it is and a deke beats him by exactly his read; a shot's flight reaches the brain no sooner than his legs read it. Against an opposing carrier, every attacker off the puck in front of the goal line, inside the blue line, through a lane no defender's stick reaches, is a receiver, and he stands no further out than the push he has time for, after his read of a quick pass, sets him on its angle (`pass_depth`): a feed across the slot holds him deep, one to the point or the far circle asks nothing. Taken below the goal line from a sharp angle, he drops into the RVH straight from the turned overlap, swung square at his pivot's rate as the knee falls (`KeeperPost.drop_in_s`): sealed about 0.75 s after the puck crosses the line, where turning square and pushing back across first took 1.5 s. The wind-up (`KeeperPlayRead`): an opposing carrier holding the puck on his blade for a shot is seen his read late; watched for 0.40 s it primes the save, both reads starting on the tier's primed delay (Hard 0.07 s; the old goalie's quiet-eye prearm), and while he sees it he is set at depth rather than backing in for the approach. What the body shows of where the shot goes: a wrister's blade is frozen at its address until the release and whips along the line in 0.04 s, so before the release it shows only the face it will push from and the shoulders' wind; a slapper's stance turns the hips square to its line, readable to ±20°. The low ready (`KeeperPoses.low_ready`, `KeeperLowReady`): the ready stance sat into a deep A, skates out about twice as wide, knees in and down, the chest over the pads; it covers 93.5% of the mouth from the dot line at B where the ready stance covers 69.9%. Asked, he sinks into it in 0.15 s once set or while he skates with the play no faster than his shuffle, rising out of it as any other move starts (0.15 s); it had waited for him to stop dead and taken 0.30 s, so a carrier driving in found him standing (the scoreboard went 82/63/49 → 81/70/52: the wide A is slower back across, breakaway cutbacks Hard 2 → 4). A drop or a low save from it goes from the A and is the shorter fall, its time the root of the knees' fall to the ice: Hard's 0.20 s drop is 0.117 s from it. The brain asks for it in front of the net once a shot could reach him before his legs and his drop from the ready stance could answer it: a full wrister (33 m/s) from a carrier of theirs, or from the stick a pass he reads is going to once it gets there, against his leg read (the primed one once he has watched the wind-up) plus the drop, held 0.05 s past the line. That is about 11 m out at Hard. The blocking butterfly is not a shape he takes: from every spot in front of him measured, 2 to 12 m out, the low ready covers more of the mouth (97.5% to 85% at 4.5 m, 94% to 83% at 6 m). Set, he gives up 6 of 39 from the dot line at every tier where he gave up 10 at Hard; a shot the moment he settles is as before, since the sink takes 0.30 s. The save covers his read's band: his read of a flight is good to 1.5° of its direction (a feel value, the order of a fast object's direction discrimination over a read's tenth or two of a second), so where it crosses him is known to a band that widens with the way it still has to come, tried at a third, two thirds and all of its width up, down and to either side; he makes the least committed save that covers it all in time, else the least committed that covers the believed line in time. A low five-hole shot from the high slot he has time for takes him into the half butterfly; from the slot at 22 m/s the drop would land after it and the blade where it is takes it. A save holds only if its rebound (the puck's own contact model off the gear it meets) is caught, smothered, goes away from the net or meets more of him before the mouth; a puck clipping the outside of a pad glances in, and the band alone had a point shot taken by a kick whose pad did just that. Least committed first, the search stops at the first save that covers the band: 5 ms a choice where trying every save took 28. The scoreboard is unchanged by it. A loose puck he can reach, with no shot being read, he covers (`KeeperCover`): one that, slowing on the ice, will still be under his glove when the glove can land there (from his feet once his drop lands, down at once) and goes no faster than 3 m/s by then (a feel value: dying at his feet, not passing through). From his feet he drops into the butterfly, and the glove goes flat onto it, his trunk folding up to 90° over the pads and turning to bring the glove shoulder over it, no further than it takes; that reaches from 0.2 to 0.8 m ahead of his knees and 0.4 m either side. The puck is live until the glove is on it, so a poke away escapes the cover. Secured, it is covered: Arcade and NHL whistle it (`GameRules.whistles_a_cover`; Arcade had played covers out, but a frozen puck is unplayable in any game), and in Off he sweeps it out toward his glove-side corner after a second. That answers the slow puck close in and the puck behind his stick (both covered while he is down on them); the scoreboard has no row for either yet. A carried puck is read where it is, as a loose one is, and his angle line goes through it, never through the carrier's body: averaging a stickhandle over 0.3 s, and playing the middle of the carrier's reach in tight, each left a puck simply held out to one side a shot at 35-40% of the mouth (a carrier holding it 0.9 m across at 2.5 m out scored on 58% of shots, now 8%), and after a drag across he took over a second to square up, now about 0.45 s. A shot during the drag still beats him, which is the deke paying. A carried puck is carried on along its own motion over his read, no further from its carrier than the carrier reaches (1.2 m), and a carrier in tight in front, within two stick lengths of the net, he plays down: dropped once he is on his spot (on the move, his speed carried onto the pads, rather than stopped first), then down pushes onto the puck's line one after another, each going as soon as the last stops, with no wait for the lean against the stop to settle out (a 0.3 m push and the next ready at 0.43 s, was 0.59 s). A bound on how far he leans toward the puck, no further than he could still seal along the ice the far edge of the carrier's reach, was built and measured: it never binds in tight, since a pull across at the blade's 10 m/s beats any read, so he plays the puck. Shots after a drag at 2.5 m out: 0.62 / 0.92 / 0.92 saved at 0 / 0.1 / 0.2 s after the puck stops, was 0.54 / 0.42 / 0.38; a puck held still to the side there and shot is 0.83, was 0.92, the corners above the butterfly's pads given up. A pass he sees loose is read to the first opposing stick its line reaches before it stops (the old goalie's `GoaliePassRead`), held until he sees it caught, and he skates straight to that stick's angle and stops on it: a 10 m/s feed across the slot overshot the angle by 33 cm following the puck and settles on it now; a faster one he cannot reach any sooner (Hard's pass-out one-timers 13 of 42 before, 14 now). The post: standing on it his pad's outside overlaps it (it had been his stick's shaft, held 0.79 m out on the blocker side, which left 0.33 m of ice open inside the post at a sharp angle), turned so the puck is dead ahead of him (a closed form; the iteration it replaced ran away with the puck in tight, sending him off the post). A carrier driving at a post from wide of it is raced there only once at a sharp angle or in tight (a stick's length from the post): on the post he drops into the RVH as the drop-in only just beats the puck, caught off it he slides across, and he holds the seal until the puck turns back out. Racing it from range (onto the post, or backed in on the angle line to make the race) was tried and gave the net away to a feint: driven at the post from 9 m and cut to the slot at 4.5 m, he was 40-55% open from the slot, where on the angle he is 33-38%; the coaching literature makes the same call (the RVH for tight plays and below the goal line, the overlap standing down the wing, dropping in too early the common fault). So a straight drive finds him standing on the post as the puck gets there, the ice inside the post covered by his pad, and sealed about 0.75 s later. The scoreboard moved the other way a little with the overlap (Normal 58 → 62, Hard 50 → 52 of 434): risen out of the RVH he now stands where his pad meets the post rather than where his shaft did, up to 0.33 m further from a pass out into the slot (pass-out one-timers Normal 14 → 17, Hard 14 → 16). Not yet: the slapper's line, the shoulders' wind, screens, rebound control. |
| 4 — online | under way. His pose is on the wire (PROTOCOL_VERSION 89, replay FORMAT_VERSION 20): the goalie block is his 12-byte root and `KeeperPoseCodec`'s 130 bytes, every target his skeleton solves from (positions at a millimetre, angles at π/32767, directions at a hundredth per component), in place of the old goalie's 31 bytes of part offsets. A snapshot for 6 players and 2 goalies grows from 491 to 689 bytes (941 for 10 players), still one unreliable Steam message. Through the wire every piece of his gear lands within 6 mm of the host's over every stance and a run of his moves, and a client's save boxes within 7.3 mm (the root's centimetre included). A client interpolates root and pose between snapshots at the interpolated past, as it did the old goalie (`KeeperPose.blend`, a target whose flag differs between them going with its flag), solves his skeleton and seats his save boxes, so its puck prediction stops where the host's gear is; a replay poses him the same way. Before this a client drew him frozen in his first pose and its puck stopped against those boxes, and a replay slid him about unposed. The release's lag compensation: nothing reads his pose at the release instant (his read takes the flight, his gear meets the puck on later ticks; only xG reads his root there, which the rewind already moves), so a remote shooter's release is instead read from when that shooter saw it leave, the back-date `GameManager` sets (`KeeperShotRead.start`'s `seen_s`). The old goalie is deleted: his controller and its collaborators, the pose builder, his rules and `Goalie.tscn`'s colliders; `GoalieController` is now the seat the keeper plays in. The bots read him from his own code (`AIGoalieModel`: his tier's leg read, push, rise, sharp zone, depth and his gear's pad reach, `test_ai_goalie_model_mirrors.gd`), and the shot field and truth table are measured against him, the field with WRAP cells for the one place he is on the post. Not yet: the client's render clock (the open item below). |
| 2 — the motor | under way. The stance, the T-push, the shuffle, the C-cuts, the butterfly drop and rise, and the butterfly slide. `KeeperFootwork` (the T-push off a planted trail skate, gliding on the lead, straight to its spot on a diagonal up to 45° off his line while he stays square, the push leg turned square to a forward diagonal since one reaching out behind him pitches its pad's face into the ice; the shuffle square at the old goalie's 2.0 m/s, now `GameRules.DEFAULT_GOALIE_SHUFFLE_SPEED_M_S`, in 0.45 m strokes whose trail skate holds its place for 0.14 m of each; C-cuts in depth at the old goalie's 2.2 m/s depth cap, now `DEFAULT_GOALIE_DEPTH_SPEED_M_S`, the skates taking turns to carve a C, heel out: going back the C carves out in front of him, going forward it is driven out to the side, since a skate held behind the stance pitches the rigid pad toe into the ice; each ending in an edge stop onto the spot that shows as much as the speed it stops, then a settle), on `GoaliePushRules`' kinematics, set on the spot within a tick of `time_to_set` (`test_keeper_footwork.gd`). `KeeperDrop`: down in the Hard profile's 0.20 s as a fall, the skates kicking out and off the ice ahead of the knees so the pads' rigid toes clear it, up in the old goalie's 0.35 s, both legs together (`test_keeper_drop.gd`). `KeeperSlide`: from the butterfly the push leg's knee comes up off the ice and in, about 45°, its skate planted out wide on its inside edge (`KeeperPoses.butterfly_push`, the push from the butterfly where the half butterfly is the push from the feet; 0.12 s), drives him off it while the skate holds its place (0.12 s) and the lead pad stays down, then folds back down beside it to seal the ice as the pads slide on their friction (the old 2.6 m/s²), and the lead skate's edge, behind its pad, stops him on the spot (with 30% of his weight on it, 9.95 m/s² with the pads), so a slide is a push and a stop rather than a coast: 1 m in 0.70 s where friction alone takes 1.06. He pushes at the speed asked (the Hard 2.8 m/s by default), softer when the spot is too near to stop a full push in, and `glide_reach` / `time_to` are what the brain reads (`test_keeper_slide.gd`). From his feet (`slide_from_feet`) the lead knee falls to the ice in the drop's 0.20 s while the push skate stays where it stood, so he is in the half butterfly as it lands and pushes straight off it; the push leg comes down from standing as the drop's legs do. A slide goes to a spot (x, z): off his line he turns as he loads until his lead side faces it, and `post_spot` is the spot that lands the lead pad's outer end on a post, so from the far side of the crease a slide to the other post runs 15-33° back toward the goal line with him turned as much, and post to post along the line it is square. `KeeperPost` is the RVH's ways in and out: from his feet on the overlap (his edge on the post) the post knee drops in the drop's 0.20 s, the pad laying itself along the goal line to the post while the off skate slides out wide on its edge and he shifts to where the stance seals, and the rise reverses it in 0.35 s; from the butterfly at the end of a slide the off leg comes up onto its skate as the post pad turns onto the line (0.18 s), and folds back (0.15 s). `overlap_spot` and `seal_spot` are where the brain puts him (`test_keeper_post.gd`). Out of the RVH across the crease he pushes off the post itself (`KeeperSlide.push_off`): the off knee falls to the ice as the lead pad in the fold out's 0.15 s while the post leg's knee comes up over the boot on the post, and the push drives him off it, the butterfly's load saved (post to post in 0.87 s). The VH is cut; the RVH is the only post stance. `KeeperDrop.recover` is the recovery: in the rise's 0.35 s, the leg away from where he is going comes up first onto its skate at its stance place (the slide-from-feet's half butterfly, 0.12 s, its skate lifted 12 cm so the boot's rigid toe clears the ice under the rising knee), then the other leg comes up; he stands where he got up with the push skate loaded, and the push that way is the move that follows. `KeeperMotor` strings the moves together: it owns where he is, his turn and his rest (on his feet, down, on a post), starts each move asked for from where the last came to rest so his place, turn and pose run on unbroken, refuses one asked for from the wrong rest, pivots him on his feet (up to 4 rad/s, about the old goalie's turn, started and stopped on his edges at 40 rad/s², exactly onto its facing), and runs footwork in his turned frame (`test_keeper_motor.gd`). Given where to be instead (`go_to` a spot and facing on his feet or down, `seal` a post), it makes the first move of the fastest way there each time he comes to rest: `KeeperRoute` times every way from the movers' own models, each move's settle included, and picks; the brain reads the same time (`time_to_goal`). It lands within 0.05 s of what the moves take from every rest to every kind of goal (`test_keeper_route.gd`). The shuffle is taken where it is no slower than the T-push (a step under 0.29 m), a slide only within 45° of his line (turned further he would be down with his chest off the shot), and a spot or facing moved under a pivot or footwork is taken on by it without stopping. Eyes, rotation, then the feet: footwork toward a goal turns his trunk to its facing as he goes (up to 30° ahead of his skates, from the waist, so the legs stay on their line), the skates turning under him once he is set; a spot moved on during a stop is pushed for again, and footwork chains into footwork as soon as the push leg is back under him rather than waiting out the settle. Within 3 cm and 2° he is there, so a drifting puck does not move him in steps of millimetres. One push only: Hard's reaches 1.68 m against the crease's longest slides of about 0.9 m, and a weaker tier's softer push (Normal 1.15 m, Easy 0.73 m) falling short of the far post is the trait it stands for, not something to push again for. `render-keeper-strip.sh` draws a move frame by frame. Which move a spot gets is the brain's (Phase 3). Not yet: a retarget the other way mid-move is reached but its legs swap roles in a tick (no blend), a retarget the same way keeps the move under way, and a move goes on along the line it set out on (a spot off it waits until he is set); a move cut short by the next (every move now runs to rest first, settle included, so a goal that changes under a slide or a drop waits for it). Limb reaches are the reflex layer (§3.4), not positioning, and come after the brain |

## 6. Things found along the way (flagged, not fixed)

- **`PuckAuthorityRules.FRAME_SUBSTEP_M = 0.04`** is commented "< a puck
  radius". That is no longer true: the radius is now 0.0381. If the post and
  frame clamp relies on it, the iron can be tunnelled at one sub-step's travel.
  This is a possible bug outside the goalie.

---

## 7. Decisions

| Question | Decision |
|---|---|
| Scope | Brain and body, with a new articulated model (§3.5) |
| Bots as a yardstick | No. The scoreboard is scripted (§5, Phase 0) |
| The read | No cursor. He reads only what a goalie can see (§3.1) |
| Targets | None yet. The scoreboard records, and targets come later |
| Wire | Change it freely. Old replays may stop loading |
| The old goalie | Delete him. Switch offline first, online once the wire lands (§5) |
| Build | One goalie, 6'4" (1.93 m) before skates |
| Pad graphics | Plain for now. Painted designs are later work |
| VH | Dropped: the RVH is the post stance |
| Overlap | Not a pose: the READY stance placed on the post, squared to the shooter (§3.3) |

---

## 8. Stale comments

Corrected alongside this plan, since stale documentation is fixed on the spot:
- the controller header ("tuning exports … for editor access");
- the READY chest height (0.96 → 0.98) in the controller and the pose builder;
- the convergence clock (`read_converge_time`, not `read_lag`);
- the dead `compute_slide_destination` reference;
- the `carrier.gd` enum-duplication claim;
- `goalie.gd`'s butterfly body height;
- the blade height in `goalie_behavior_rules.gd`;
- `goalie_crease_clear.gd`'s orphaned reach-race doc and empty trailing header;
- `ARCHITECTURE.md`'s tracking paragraph;
- the `Scripts/controllers/CLAUDE.md` subsystem map.

The shot field was regenerated for the fingerprint change.

