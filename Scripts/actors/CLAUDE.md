# Skater collaborators

`Skater` (`skater.gd`) is the Node3D in the scene. It owns the tuning vars the
controller scales per player, the **markers** — `Blade`, `Shoulder`, `TopHand`,
`BottomShoulder`, `BottomHand` — which are gameplay geometry every claim
resolver clamps against, the replicated runtime state, and the physics tick.
Everything else is a RefCounted collaborator it constructs in `_ready` and
delegates to.

(The arena bowl has its own directory and its own rules:
`Scripts/actors/arena/CLAUDE.md`.)

| holder | class | what it owns |
|---|---|---|
| `_legs` | `SkaterLegRig` | the leg bones, the gait written onto them, the ankles' give-back against it, where that puts the blades against the ice (the contact seat), and the ice VFX's two reads (skate mark position, edge load) |
| `_arms` | `SkaterArmRig` | the upper bones: torso, the jersey's tail and its flaps (`SkaterHemFlaps`), pelvis, helmet, both arms by IK (their poses in `SkaterArmPoses`), the trunk texture, the head pieces (the head, hair, beard and face gear, on one bone attachment) |
| `_spine` | `SkaterSpineRig` | the four bones that join them (hips, waist, spine, neck) and the balance lean |
| `_stick` | `SkaterStickRig` | the shaft pose, the knob, and the cosmetic flex/whip |
| `_draw` | `SkaterDrawTracker` | the faceoff swipe crest, host-only |
| `_uniform` | `SkaterUniformCoordinator` | the paint |
| `_hud` | `SkaterHUDCoordinator` | the world HUD (ring, plate, chevrons, beacon) |
| `_appearance` | `SkaterAppearanceCoordinator` | per-attribute visual scaling |
| `_shadow` | `SkaterShadows` | the Player Shadows setting: whether the body's meshes and the stick cast, and a ghost never does |
| `_paint` | `BodyZonePaint` | the body's one material: a zone per leg and upper surface, painted from `StandardMaterial3D` records through `Skater`'s surface seams |
| `_anim_lod` | `SkaterAnimationLod` | how often the mesh is re-posed, by camera distance and the Animation Detail setting |
| `_connected` | `SkaterConnectedRig` | the body's one mesh (`SkaterBodyMesh`: the skin and the rigid parts) and the skin's deform bones (below); bare fists in it while `Skater.gloves_off()` |
| `_dropped_gear` | `SkaterDroppedGear` | the stick and gloves a fighter drops: copied from where they are drawn as the gloves come off, fallen and lying on the ice, gone when they go back on; mesh only, on every machine |

## The body's skin

`SkaterConnectedMesh` builds the torso, sleeves, pants and socks as ONE
connected skin with blended weights; the head, gloves and skate blades are rigid
parts on their bones (`SkaterRigidParts`), and the neck bends between the
head and the collar (below). Each skate's upper is one closed
shell (`SkateUpperMesh`, `test_skate_upper.gd`) whose cuff rides the SKATE bone
and whose foot rides the FOOT bone, blended across the ankle through a bind of
its own on the foot, so the ankle's give-back flexes the boot rather than
parting it. Every part is a zone of the body's
one paint (`BodyZonePaint`), dressed by `SkaterKitPaint`, which the display
figures share, and the whole body is ONE surface (`SkaterBodyMesh`): a draw a
pass, which matters because eight shadowed spots each redraw every skater in
them every frame. `.claude/hooks/render-body.sh` draws it.

- **Its ambient occlusion is baked** (`BodyAmbientOcclusion`, as each body mesh
  is assembled): short rays from every vertex in the bind pose, into the vertex
  colour's alpha, which the shader multiplies into the albedo. Only what holds
  in every pose is taken: under the hem, the crotch, under the pants' legs, the
  fingers' grooves. The arms and the rest of the body never shade each other,
  and the face and the runners are left open so they read.
  `test_body_ambient_occlusion.gd`.

- **Its density is spent where it bends.** The jersey has twice the torso
  stations' sides (`SkaterMeshBuilder.TORSO_SIDES`) all the way down, and `SkaterHemFlaps` drapes its tail in as many
  columns (`TAIL_COLUMNS`), on column bones of its own past the deform bones
  (`SkaterBodySkeleton.column_bone`); sleeves and legs have twelve
  sides, with extra rings through the shoulder, elbow, hips and knee.
  Triangles are nearly free here (the figure is ~3.3k against ~1.2 M a frame);
  bones and tail columns are what cost per frame (the cloth is linear in its
  columns: ~20 µs a skater natively at 20). The pants and legs are
  `SkaterConnectedPants`.
- **A quad is one facet.** The body is lit flat, and a quad is lit by ONE
  normal across both its triangles (`ConnectedSkinBuilder.quad`, read by
  `body_zones.gdshaderinc`), so its split never shows however the weights pull
  it out of plane. Lit a triangle at a time, every quad that is not planar
  (the armhole, the yoke, the tail over the pants, any band across a bent
  joint) shows its diagonal, and the skin reads as triangles there and as
  facets on the limbs. A bent quad is split along the diagonal that stands
  proud, so the two sleeves are each other's mirror
  (`test_skin_quads_are_facets.gd`). Its halves are wound together, by the
  quad's facing: wound each by its own, a half that lies folded over the other at
  the bind faces in, and is a hole at the front of the armpit once the arm lifts
  (`test_raised_arm_has_no_holes.gd`). The helmet's shell takes the same
  (`ConnectedSkinBuilder.facet_pairs`); the other rigid parts are lit a
  triangle at a time.
- **It is authored in a bind pose**, the body skeleton with HIPS/WAIST/SPINE at
  identity, the legs straight and the arms hung out and forward, about 35° off
  straight down (`bind_arm`). Each bind's inverse rest is its bone's global pose there
  (`bind_rests`), so it rides the rigs' bones untouched; the torso's rings are
  built round `SkaterMeshBuilder`'s rest stations (`torso_ring`), and its tail
  hangs from the belt on `SkaterHemFlaps`' column bones. Under a tuck the
  pants' padded top stands out as a wall where the jersey goes in
  (`SkaterConnectedPants._top_shift`), at the pants' own height (risen, it
  hides the back number), with kidney pads behind, and the cloth crosses the
  lip going in (`SkaterJerseyHem.LIP_OVER_*`). A jersey tucked all round has
  slack: it blouses out and droops over the lip, and its print runs down the
  blouse by the cloth's own length, so the number is not squeezed into the
  height the blouse lost. A half tuck is a back corner pushed in behind the
  hip, pulled taut, with no blouse: the front hangs loose. Beside the corner
  the hem is lifted toward it in a diagonal (`tail_ring`) that reaches past
  the spine and round to the front of the thigh (short reaches stand it up as
  a notch), each lifted ring lying where the loose tail hangs at that height
  (drawn in to the tucked girth, a lifted hem is pushed out of the pants into
  a fin), and part of the length it loses folded out of sight
  (`_TAIL_FOLD_SHARE`), so its stripes follow the hem up without all crushing
  into the corner. The flaps hold those columns to that drape as far.
- **The arms get deform bones of their own** (`SkaterConnectedRig`, after the
  TAIL bone on the skeleton): the arm bones roll from world up, and a blended
  elbow needs both halves turning about one hinge. Per side the upper arm, the
  elbow's middle and the forearm share the ELBOW bone's hinge.
- **The cloth has fewer faces than cells** (`SkaterBodyPlanes`). The grid is
  what the bends, the hem and the tucks need; its points are laid so runs of
  cells share a plane: eight faces round the body, turning at the chest, waist,
  belt and hem, and six round a sleeve or a sock. A tucked jersey eases from
  those faces to the waistband's round (`SkaterJerseyHem.tuck_ring`), and an
  elbow's pad takes the corner off the back of the sleeve.
  The upper arm's faces are rolled off its hinge (`faced_out`) so that one is
  square to the outside, under the number and in line with the cap;
  `cap_over_number` pairs the seam to it, since the least-twist pairing puts the
  cap's peak on a corner.
- **The armhole is a jersey's seam**, near upright from the shoulders' flat
  top down to under the arm, so the torso carries the shoulder's top out level
  from the neck and the sleeve leaves it at the side. One ring lies between
  the seam and the upper arm's first ring. Under the arm it is on the line
  between them and only spreads the turn over two bands. Over the arm it is
  the shoulder's cap: stood out level from the seam's top to the arm's outside
  and riding the girdle, so the top stays square over an arm that hangs, as
  over a pad, rather than sloping from the seam straight down the arm
  (`test_connected_body.gd`). The cap is laid off the seam, in the chest's
  terms. Laid round the arm instead (a ring square to it at the joint) it
  leans forward with the arm and is narrower fore and aft than the seam, and
  the band between them folds in when the arm swings forward.
- **The shoulder splits the arm's turn off the chest into swing and twist.** The
  girdle (the armhole's top and the shoulder's cap) takes a share of the swing
  that rises as the arm lifts, as the collarbone and shoulder blade do (the
  scapulohumeral rhythm), the shoulder's middle two thirds, the upper arm all
  of it and half the twist, the elbow the rest. Blending the chest straight
  into the arm collapses the pad into a fin past ~90°; putting the whole twist
  on one ring pinches the sleeve shut. The girdle's share goes on rising all
  the way to straight up: stopping short, it leaves the last of the turn to the
  sleeve's first rings, whose front folds inside out beside the neck
  (`test_raised_arm_has_no_holes.gd`).
- **The sleeve is cloth hung between the armhole and the elbow, not a tube on
  the arm** (`SleeveHang`, which hangs the keeper's sleeves too). Round from
  over the arm to under it, each column of it is laid toward the straight line
  from the seam to the elbow and hung from the chest: wholly at the seam, less
  by the way down to the elbow. A raised arm then draws the underside out
  from the flank, and the armhole's bottom stays on the chest
  (`test_raised_sleeve_hangs_straight.gd`, and `test_keeper_jersey.gd` for
  his). The skater's goes over to the arm early on the way down
  (`SkaterBodyPlanes.SLEEVE_CLING`): handed over evenly it is a taut sheet from
  low on the ribs to the elbow, and the upper arm reads as swollen. Three things
  that came out of getting there:
  - Riding the shoulder's bones, the armhole's bottom and the sleeve's first
    rings swing up with the arm as a ball and the arm steps out of it, since
    all of the turn left over falls between the last ring on the shoulder and
    the first on the arm.
  - The underside is laid straight because the tube's own underside is buried
    in the chest at the bind: anything hung from the chest starts out folded
    there, and unfolds inside out.
  - The armhole's top turns with the girdle and its bottom does not, so the
    loop shears. That hand-off is spread the whole way round it; taken between
    two neighbouring columns it twists the faces between them inside out. The
    chest under the armhole rides the chest alone for the same reason.
- **The underarm is lit as a raised arm draws it** (`SleeveHang.light_underarms`).
  A quad is lit by its bind facing turned by its bones, and the cloth under the
  arm lies in toward the ribs there, so the part on the chest would go on facing
  into him: a glare under a raised arm. It is turned out and down after the
  occlusion is baked, which reads the same facings.
- **Each sleeve is painted whole** (`SleeveDecal`): the kit's `sleeve`
  (`SleevePaint`, one base and stripes from the shoulder to the cuff, each
  straight round the arm or peaked, with an optional fill below it,
  `StripeOutline`; the jersey's stripes take the same, in `JerseyDecal`) drawn
  down a texture with the number on the outside near its top, U round the arm
  and V down its whole length, one paint zone per arm (`sleeve_surface`). The
  shoulder's cap is the sleeve's, so a kit's yoke is cut off at the armhole's
  seam (square) unless its `yoke_shape` is round, which the registry carries
  over the cap as a sleeve stripe laid first (`SleevePaint.yoke_cap`). The
  goalie's jersey is a skin of the same build (`KeeperJerseyMesh`, its own
  CLAUDE.md), painted by the same two decals.
- **The knees** blend through a middle bone at half the shin's turn
  (`Deform.KNEE_*`), so the back of the knee does not collapse.
- **The neck stands in the collar.** It is built with the head, in the
  helmet's frame, but only its top rides the helmet: from the collar's lip
  down it rides its foot (`Deform.NECK_FOOT`, `SkaterRigidParts.neck_foot_share`),
  the helmet's rest frame as the torso carries it. A head carried off the
  trunk's line (a trunk folded under a level head puts it 3 cm back) then
  bends the neck over the collar; rigid to the helmet, its column swings out
  through the back of the collar and hides it. The foot turns about its own
  axis as far as the head is turned, or the column is wrung between them.
  The head only ever TIPS off the trunk, and about the collar: the share of
  the trunk texture it holds back (`SkaterArmRig.repose_bone`), the lean the
  neck takes back (`SkaterSpineRig`, about `Skater.collar()`) and the nod.
  Never turn the head about the hips by less than the torso: the difference
  times the trunk's height slides it off the collar (6 cm in a skating fold)
  and the neck is drawn out long and slanted to follow.
  `test_neck_stands_in_the_collar.gd`.
- **The gloves are a right and a left.** The back of the hand is padded and
  the fingers are four chunky rolls with grooves between them, each bent over
  round the shaft toward the palm as a closed fist's are, so the flat palm side
  reads as one; the thumb wraps round the shaft on the palm's side
  (`SkaterMeshBuilder.shared_glove_fist`), and which side that
  is in the glove's frame depends on the hand, so the body mesh is one per tuck,
  per pair and per skate tongue (`SkaterBodyMesh.shared_mesh`): a left shot's
  top hand is his right. `SkaterConnectedRig.pose` changes the pair when the top arm changes
  side, so a figure's shot picks its gloves with no call of its own.
  `test_glove_thumb_wraps_the_palm.gd`.
- **A tucked skate tongue is drawn by the sock.** The flap stays in the boot and
  the sock's lower rings stand out over the cuff's front
  (`SkaterConnectedPants`, `sock_over`); `BODY_PREVIEW_TONGUE=2
  render-body.sh --skate` shows it. `test_skate_upper.gd`.
- **The display figures wear the same body.** `FigureKit` (the player screen's
  case, the lobby's bench) builds the body skeleton, the skin, the rigid parts,
  the kit paint and the jersey's cloth; `LockerMannequin` poses the skeleton's
  bones itself (the arms through `SkaterArmPoses`) and hands the skin its deform
  bones (`SkaterConnectedRig.pose`). Its cloth hangs under gravity alone — there
  is no skater to accelerate — and is carried round with the case's turn.

## The head is a piece, not part of the body

The body every skater shares carries only a neck and a plain core ball. The head a
player sees is his own mesh (`SkaterFaceMesh`), built from his `FaceConfig` and
hung on the HELMET bone with his hair, beard and face gear. `SkaterHeadPieces`
says which mesh and material each piece is, for the rink and the locker alike.

- **`SkaterHeadForm` is the surface everything is laid on.** One facet grid a face
  shape. Features, marks and beards ask it where the skin is and stand off it, so
  a new shape is a row in `_SHAPES` and the rest follows. Scalp hair is laid on
  the envelope of the shapes, so one build fits every head.
- **Every colour is baked into the head's vertices**: one draw a head, whatever is
  on it. So a pick is a new mesh (cached by its code), never a repaint.
- **The face lives under the gear.** The visor, cage and fishbowl (`SkaterFaceGear`) stand about a
  centimetre off it, let down over the chin, and bolt to the outside of the
  helmet at the brow. A deeper feature has
  to pass `test_skater_face_mesh.gd` and `test_skater_hair_mesh.gd`, which try
  every shape.
- **Two helmets, one inside the other.** The plain shell
  (`SkaterMeshBuilder.helmet_shell_triangles`) is never drawn on a skater: it is what the head and
  every hair style are fitted inside. The one worn is a `SkaterHelmetForm` model,
  a zone of the body laid over it, so a new model needs no hair refitted, only to
  cover the plain shell and stay inside the face gear
  (`test_skater_helmet_form.gd`).
- **The helmet comes off in the locker** (`bare_headed`): the body drops its shell,
  the head its strap, and the hair stands at its loose height.

`.claude/hooks/render-face.sh` draws it.

## The puck's tilt and spin are drawn, never simulated

The analytic puck is a flat disc. `PuckSpinRig` gives the drawn one its spin,
its wobble after a hit and its tumble in the air, reading only the position
the puck is drawn at and who this peer draws carrying it
(`PuckController.drawn_carrier`, through `Puck.set_carrier_view`). It writes
the mesh's local transform and the smear on the face print (`PuckPrint`, the
Mitts skater over a bar, blurred across the angle the disc turns in a 60 fps
frame) on the tick and nothing else, so it needs no wire
bytes and no reconcile, and the `Puck` node itself never rotates (`PuckShadow`
relies on that). `test_puck_spin_rig.gd` holds the model, and holds that
nothing but `Puck` names the rig; `.claude/hooks/render-puck.sh` shows it.

## The seam

Traffic runs **one way**. A collaborator holds `_skater` and READS the node's
tuning vars, markers and replicated state; it writes only its own fields and the
NODES it was handed (bone poses, mesh transforms — that is what a rig does).
`Skater` calls methods on a collaborator and never writes one of its fields.

That single rule is the whole contract, and it is not a style preference:
whoever writes a field has re-derived *when* it changes, which is the other
side's lifecycle, and from that moment the other side's own updater is dead code
waiting to happen. The correlation was measured across the old goalie's
collaborators — contested fields 0/2/2/12 predicted dead methods 0/0/0/17. See
`Scripts/controllers/CLAUDE.md`.

Two more, held by the same test
(`tests/unit/actors/test_skater_collaborator_seams.gd`):

- **Rigs never name each other.** They are siblings; a const read across a
  GDScript `class_name` cycle fails at *parse* time and takes every file in the
  cycle down. What two rigs share lives outside both: the look-at helper the
  stick knob and the arm parts compose alike is `SkaterArmPoses.up_for_look_at`.
- **Build order in `_ready` is load-bearing.** The rigs stand first: the uniform
  pass installs the shaft's flex ShaderMaterial and the appearance pass sizes
  bones through the rigs' seams, so both need a rig that exists.

## Why Skater still has a wide public API

The rigs took the *state* and the *code*, not the call sites: `set_leg_swing`,
`upper_surface_material`, `begin_draw_tracking` and the rest stay on `Skater` as
one-line delegates, because the controllers, the gait, the uniform pass and the
ice VFX all address a skater and should not have to know which rig answers.
That is the same shape `_hud` and `_uniform` already had. So the line count
moved a long way and the public API did not — the entanglement the split was
measured against is shared *fields*, and there are now none.

## One skeleton, one chain

The whole figure is one `Skeleton3D` (`SkaterBodySkeleton.new_body_skeleton`),
built by `Skater` and handed to each rig, which poses only its own bones. It
sits under `MeshRoot` as a sibling of `UpperBody` and `LowerBody`, so skeleton
space is the space those two gameplay frames are placed in, and the arm IK
reads the gameplay hands straight into it, through the frames as drawn (see
*Cosmetic vs. gameplay* below).

```
HIPS     on LowerBody (which carries the lean's shift): its yaw and pitch, and
         the full balance lean; both legs root here
  WAIST  half the trunk's twist — the pelvis (shorts) rides it
    SPINE  the fold about the hips, then the rest of the twist, then the
           reach lean, less the lean the trunk hands back; the torso
      NECK   takes back part of the trunk's lean; the helmet
    TAIL   the torso's placement hung from the waist: the share of the
           jersey's tail the hips carry
deform   the skin's sleeves (roots) and knees (on the LEG bones), the
         neck's foot and the jersey's front (roots), posed off the bones
         above (SkaterConnectedRig)
tail     roots, one pair per tail column: the jersey's tail below the belt,
         draped by SkaterHemFlaps (with the jersey's carry above, SkaterJerseyHem)
arms     roots, solved from the spine's shoulders to the gameplay hands
```

Two things that order buys, and that the old sibling rigs (an upper skeleton
under `UpperBody`, a leg skeleton under `LowerBody`) could not:

- **The fold comes before the twist.** `UpperBody` is yawed and then pitched
  (Godot's YXZ), so its forward lean tips sideways whenever the shoulders turn
  toward the stick. The spine folds about the hips' axis first and twists on
  top of the fold. Measured skating at 9 m/s with the cursor swept across the
  body, reach lean held out: the head drifted ±0.18 m across the line of travel
  off the pelvis before, ±0.02 m after. The reach lean tips it toward the hand
  on top of that, by design.
- **The twist has a joint limit** (`SkaterSpineRig.TWIST_LIMIT`, 55°). The
  shoulders always point where gameplay put them, so the arms reach their
  hands; past the limit the hips come round instead. A hockey stop's hips are
  committed (`Skater.hip_commit`), so through one the limit opens to
  `STOP_TWIST_LIMIT` and they stay put.

The order has a price: a trunk both folded and twisted — a skating fold and a
backhand reach — carries its shoulders off `UpperBody`'s markers, 5 cm at full
twist. The arms are drawn from the trunk's, so the top hand is solved from
there too (`SkaterIKCoordinator.arm_shoulder`, through
`SkaterSpineRig.shoulder_in_frame`, which `test_top_hand_reaches_its_rim.gd`
holds against the rig). Solved from the marker, the hand reached past the arm
drawn to it. That copy reads tick state only — the hips are taken square to the
facing, because their yaw carries the render-rate gait and the blade is
gameplay.

**The body leans toward its acceleration** (`BalanceRules`): atan(|a|/g),
eased softly into a 20° cap, through a critically damped spring solved
exactly. One model is the turn's bank, the start's forward drive and the
stop's sit back; the gait authors none of them. It pivots at the ICE under the
skater: the blades are where the body touches the ice, so they stay put and the
body goes over them. That carries
the shoulders up to ~0.45 m into a turn, and the hands go with them, so the lean
is gameplay — `SkaterController` steps it in the tick, it is replicated, and it
TRANSLATES both gameplay frames (`Skater._update_lean_shift`) without tilting
them; the chain then seats the hips on the shifted `LowerBody` and tips them by
the full lean. (Pivoting at the hips instead keeps the torso still and swings
the skates 0.4 m round it, which reads as the legs sliding.) The trunk keeps
only `trunk_lean_share` of it (legs carry the edge, shoulders stay near the
stick), and keeps it `trunk_lean_lag_s` late (`Skater.trunk_tilt`, a
first-order delay off the lean and its replicated rate): the hips go over
first and the chest follows, and on a reversal the chest crosses upright about
0.1 s after the hips. The boards hold it: a lean toward them stops where the
shoulders meet the glass (`BalanceRules.wall_held_tilt`), and a body that goes
down at them is held off by the figure lying on the ice, not its standing disc
(`Skater.board_clearance_radius`); `test_bodies_stay_inside_the_boards.gd`. Both the gameplay frame's shift and the spine read that
one tilt, so the visible shoulders stay on the frame the hands hang from. The
neck takes back `head_level_share` of the trunk's lean, about the collar. The spring is what
tells a steering correction from a turn, and gives the lean its weight: a held
arc arrives in ~1 s, side-to-side steering shows as a few degrees. A braked stop
is the exception (`balance_stop_omega`): its lean is thrown, not fallen into,
so the spring runs quicker while the brake is held (short of a shuffle), and
the weight is back over the edges inside the stop and upright again soon
after it, rather than arriving once he has stopped.
`test_lean_pivots_at_the_skates.gd`, `test_balance_rules.gd`.

The pants ride the waist, so the twist between them and the chest shows
somewhere. Half of it goes on the waist and half on the spine. The jersey's
tail takes the rest as cloth would: it hangs
over the pants and blends from the chest onto the hips — wholly at the front,
where the thighs push it, and only `CARRY_BACK` of it at the back, which rides
up with the chest over the seat — so a fold or a twist bends the sweater
rather than driving its hem through the pants. The blend runs from the chest's
last ring, under the armholes, down to the belt: no higher, or the armhole's
rings leave the chest the sleeves hang from, and no shorter, or the fold's
whole pull lands in one band, which thickens a kit's stripe there
(`test_jersey_handover.gd`). The front, the inside of the fold, is held by a
bone of its own (`Deform.FRONT`): TAIL while the trunk is up, pitched toward
the chest as it folds over (`SkaterJerseyHem.front_follow`, the pitch only,
never the twist). The fold pivots at the hip joints, well behind the front, so
a front the hips hold sweeps down with the chest past the cloth below it and
turns inside out in the crease; hung from the chest it drapes over the thighs.
The tail's flaps anchor their front columns on the same bone
(`HemFlaps.front_share`), which is why `Skater` poses it before the flaps step
(`SkaterConnectedRig.pose_front`): read at identity, it throws their anchors
off and the drape flies. A tuck (the gear style's
`jersey_tuck`) is which shared skin the skater wears
(`SkaterConnectedMesh.shared_mesh`): the tucked tail is pulled inside the
waistband, and the flaps hold it there. A tuck changes where the cloth lies
and nothing about what carries it: the jersey above the belt keeps the loose
weights, so its print bends as a loose jersey's does, and the pants' top rides
the jersey's own blend at the belt instead of the pelvis
(`SkaterConnectedPants._rim_follow`), easing onto the pelvis by the hip
joints. The fold pivots at the hip joints, well under the waistband, so
pelvis-borne pants there are swung through by the chest-borne back at a deep
fold (the centre's address); and a jersey held to the waistband instead
stretches with every fold, across the number.
`test_tuck_holds_through_the_address.gd` holds the waistband and
`test_jersey_tuck.gd` that the print's carry is the loose jersey's.
`tests/unit/actors/test_body_chain.gd` holds the chain,
`test_pelvis_fills_the_seat.gd` the seat and `test_jersey_tuck.gd` the tucks'
shape.

**The tail below the belt is cloth** (`SkaterHemFlaps`): a ring of
two-segment flaps, one per tail column, hung from the belt ring where the
weights above put it, swung by gravity less the skater's own acceleration,
held to its drape and its neighbours, and pushed out of the thighs and pants
(`SkaterHemColliders`, from the leg bones' live poses and the pants' collider
stations, `SkaterConnectedPants`). A rigid tail cannot do this: a thigh lifted
in a stride or a crouch pokes straight through one. Four things keep it one
surface over a crouch, each of which showed as faces turned over or lit from
behind without it. A thigh pushes the cloth sideways off itself as much as
up, so each bend is held to its drape round the ring as each hem is to its
bend, or the whole ring turns round the belt. The bend folds no further than
square, or the hem tucks up under the upper half and never swings back down.
Neither half rises past level with the belt: the ring is widest there and
narrower again above, so its spacing holds a tail thrown up over the trunk (a
hit, a press, a fall) as it holds one hanging, harder a frame than the
fabric's spring pulls the higher the frame rate, and it stays up.
And each column's bone is rolled to lie across its neighbours: the body is
lit by the facing its bones carry, and a bone that only points down its own
segment keeps facing where it did at rest. The pants' lathe is closed by a
dome at each end (`SkaterHemColliders.CAP_HEIGHT_M`): open, a point is pushed
out by its whole depth just inside an end and not at all past it, and a tail
lying across the waistband snaps back and forth. It steps every frame and
writes its 40 bones when drawn;
it runs in C++ where the extension is built (`NativeHemFlaps`), and
`test_native_hem_flaps_parity.gd` holds the two together. The solver itself is
`HemFlaps`, shared with the keeper's jersey tail (`KeeperJerseyTail`); each
figure brings its own drape, its own bones and its own colliders
(`HemColliders`: `SkaterHemColliders`, `KeeperTailColliders`), and the port
takes the same three.
`test_hem_flaps.gd` holds the drape and `tests/slow/actors/test_hem_stays_out_of_the_legs.gd` the
tail against the legs across a skated run.
`tests/instruments/actors/test_hem_cloth.gd` skins the tail on the CPU through
every scenario the jerk harness skates and reports the faces turned over, lit
off their facing, clipped and popping, per tuck: the measure for a change to
the cloth. It does not model the ice, so a figure lying on it still reads badly.

## The blades stand on the ice

Most of the gait still poses joints rather than feet, and its crouch pays for
the stance alone; the splay, the stagger and the lean all move the blades too.
So the body is placed from where the blades are (`SkaterLegRig.seat_on_ice`,
called by the spine as it places the hips). The authored states (stride,
crossover, carve, stop, skid) are the exception: they are authored as where
their skates go, on the ice (`Scripts/controllers/CLAUDE.md`), and only need the
seat to stand them up.

- **Both feet, then the body.** The lower runner is the support. The other's
  knee is re-solved (the thigh counter-pitched as `GaitPose.seed_legs` does,
  so the foot keeps its fore-aft place) to bring its runner down to the
  support's; where it cannot reach — a braced front leg already straight — the
  support folds to meet it, the skater sitting deeper on the back leg — only
  where folding starts by raising the support's runner. From a straight knee
  the fold first tips the rigid blade down, so the nearest crossing is a fold
  out of all proportion to the gap; the gap stays instead
  (`test_blades_stand_on_the_ice.gd`, the stop from the side). Then the
  hips translate to put the support on the ice; a translation moves both feet,
  so that step is exact.
- **The plant is for two-footed stances.** The gait publishes how much each
  foot is held (`GaitPose.plant_share`): fully while the stroke is idle (rest,
  glide, the faceoff set) and through the dug-edge states (stop, tight turn),
  none while the stroke is driving — a stride's push and recovery are where the
  stroke puts the feet, and holding them down there fights its geometry. The
  block unplants its kneeling leg; the knockdown unplants both and fades the
  seat itself (`plant`), and while the sprawl owns the legs the seat does not
  re-pose them.
- **The ankle gives back two ways** (`SkaterLegRig.set_ankle_flatten`): the
  whole chain's rotation, which squares the boot (the held poses), or the
  blade laid flat on the ice along the leg's heading (its yaw), left on
  whatever edge the leg rolled it to (the authored states, so a push drives its
  whole inside edge rather than rocking onto its heel, and a stop's blades sit
  square across the travel). The second levels against the ice, not
  the hips, so the gait passes the hips' tilt with it.
- **Height is not monotone in the knee.** The ankle is otherwise rigid, so a
  blade tilts with its shin and its lowest point is a tip; near
  straight, unbending rocks the boot and lifts that tip. The solve walks out
  from the gait's own knee in its role's direction (the reaching leg extends,
  the support folds) to the NEAREST crossing, interpolating the closest point
  when there is none — never a sampled or far root, which hops between frames.
- **It runs in C++ where the extension is built** (`NativeLegChain`): the
  plant's walk, the chain it evaluates and the ankle pose. Change
  `_plant_feet`, `_solve_knee`, `_refine`, `_extremum`, `_chain` or
  `_foot_pose` and the port changes with it, or
  `test_native_leg_chain_parity.gd` fails; the rig mirrors its rest geometry
  and the gait's pose into the kernel on every write that changes them.
- **The correction eases.** The right answer itself jumps when the support
  hands from one foot to the other, so the knee change moves at most
  `_PLANT_RATE_RAD_S`, from the render delta the gait passes with the plant.
- **The seat's writes are a function of its inputs**, so they do not bump the
  legs' `pose_version`, which the spine keys its cache on.

`test_blades_stand_on_the_ice.gd` drives every locomotion state through the
render pass, measures the runner mesh against the ice and bounds every leg
pivot's per-tick step; `test_faceoff_prep_pose.gd` holds the centre's address
on both blades; `test_gait_stroke_profile.gd` catches a plant that bleeds into
the stride; `test_leg_ik_mirrors_the_rig.gd` holds the gait's model of the leg
and the boot against these bones.

## Cosmetic vs. gameplay, and the render clock

Everything in the four rigs is cosmetic and derived. Nothing gameplay reads
comes out of them, and that is what makes them safe to move: the blade contact
point is the `Blade` marker's, and the rigs only read it.

Thirteen rules the rigs sit inside, all easy to break from in here:

- **The top hand is drawn from `Skater.drawn_top_hand()`**, not the `TopHand`
  marker: the marker, which is where the hands hold the stick
  (`Scripts/controllers/CLAUDE.md`, *Where the hands hold the stick*), plus a
  small render-only offset (the stride's pump, the shaft's clearance), so the
  arm, the stick and the blade's dressing pivot about a blade that has not
  moved. The rebuild gate compares the drawn hand, or the offset would never
  redraw.
- **The rig reads the markers and the frames where the engine draws them**
  (`drawn_top_hand`, `Skater.drawn_blade`, `drawn_upper_body`,
  `drawn_lower_body`): between where the latest tick found them and where they
  are now, at this frame's interpolation fraction (the snapshot is taken on
  `SceneTree.physics_frame`). The blade mesh hangs from the interpolated `Blade`
  marker, so the shaft, the knob and the arms are posed from the same instant,
  and those three nodes are opted out of physics interpolation. An interpolated
  node written at render rate is drawn from the pose the previous FRAME wrote,
  so below 120 fps, where a frame runs two ticks, it lags a tick behind the
  marker it should meet. The skeleton is the frames' sibling, so the spine and
  the arms are built in the frames as drawn too; built in the tick's, a glove
  sat off its shaft by a tick of the trunk's turn. Tick-side reads (the IK's
  reach, claims) stay on the markers and frames themselves.
  `tests/slow/actors/test_stick_draws_at_one_instant.gd` holds it on the real
  main loop.
- **Anything drawn onto the skater at render rate reads
  `Skater.render_transform()`**, not `global_position` — the post-tick pose is up
  to a tick of travel from the body on screen. A node placed that way must also
  opt OUT of physics interpolation, or the engine interpolates an
  already-interpolated pose. `SkaterLegRig.mark_position` is the worked example:
  the body half is read interpolated, the bone-pose half as-is.
- **The crouch is the body's, not the frame's.** The visible body sits
  `Skater.body_drop_below_frame()` under `LowerBody`, applied at the HIPS bone,
  so the skating crouch and its bob never move the frame the hands hang from;
  only a held pose's share lowers the frame itself. Then the hips are seated on
  the blades (below).
- **Nothing in the skeleton is written back into `UpperBody` or `LowerBody`.**
  The blade and shoulder markers hang under `UpperBody`, so writing it at render
  rate would move gameplay geometry. The chain reads both frames and writes
  bones, which are pure mesh.
- **Off camera, only mesh is skipped.** A skater the camera cannot see
  (`Skater.on_camera`, `SkaterCameraCull`'s sphere against the frustum; every
  skater on a dedicated server, `SkaterCameraCull.nobody_watching`) skips the leg, trunk and
  sprawl writes, the head, the off hand and the spine/arm/stick rebuild — about
  two thirds of his render pass — and rebuilds on the first frame he is drawn.
  The blade mesh is the one piece of mesh hung from a gameplay marker, so a
  skipped frame holds it where it was last drawn (`Skater._hold_blade_mesh`), or
  the tick carries it off the waiting shaft.
  A frame his animation LOD thins (`SkaterAnimationLod`, far from the camera at
  a lower Animation Detail) is off camera in exactly this sense, so it inherits
  the same guarantee; the plant's ease is then charged the whole span since the
  last pass (`SkaterAnimationLod.span`), not one frame.
  The gait itself still computes, because a held pose's crouch moves the
  gameplay frame: whether the host can see a blocker must not move his hands.
  `test_off_camera_culling.gd` holds that, and `ClipFrameCapture` turns culling
  off while its own camera records.
- **The elbow steers round the torso.** Each elbow turns off its pole about
  the shoulder→hand line just far enough to keep the arm out of the jersey
  (`SkaterArmPoses.steer_turn`, measured by `SkaterMeshBuilder.torso_clearance`),
  and that turn is eased per arm (`SkaterArmRig.steer_omega`) so the elbow's
  speed stays continuous where it engages and where it reaches its stop. The
  ease is state, so the rebuild gate keeps redrawing while it settles
  (`SkaterArmRig.take_steering`). `test_elbow_steers_round_the_torso.gd` holds
  the steer, `test_body_stays_smooth.gd` the jerk. The pole itself swings out
  to the arm's side as the hand rises past its shoulder
  (`SkaterArmRig._raised_pole`): a raised arm's elbow points out, and on the
  hanging arm's pole a fist rising in front of the chest passes the line
  straight away from it, where the elbow turns half round in a few frames.
  It swings back as the arm folds shut for the pole's other end: a fist drawn
  up into its armpit hangs along the hanging pole.
- **The top fist rolls round the shaft.** A glove holds the stick like a sword
  (`SkaterArmPoses.glove_basis`), the wrist deviating in the plane of the
  forearm and the shaft; for the top hand, a shaft running down and away from a
  forearm across the body leaves the thumb turned half round from where a
  forearm can put it (`neutral_thumb`, away from the elbow's point) and the
  palm facing forward. The wrist's flexion rolls the top fist round the shaft
  (`grip_roll`, up to `Skater.wrist_flex_max_deg`) until the forearm's twist is
  back inside `forearm_twist_max_deg`, always the way that turns its knuckles
  forward (`knuckles_forward`): chosen per pose, the way that untwists sooner
  changes sides half round, and the fist turned over the shaft mid-sweep. The
  roll is eased like the elbow's turn, and the back of the glove shows to the
  front. The bottom hand does not roll: the plane grip already holds the shaft
  from underneath, palm up, as a bottom hand does, which that twist measure
  reads as out of range. `test_glove_grips_the_shaft.gd`.
- **The wrists roll the whole stick, and the top fist turns with it.** Every
  face dressing is an axial twist of the blade about the hosel line
  (`Skater._apply_blade_tilt`), and the stick is one piece: the shaft's faces
  (`Skater.shaft_roll_up`) and the top fist (past its eased roll) turn by the
  same angle (`Skater.stick_roll`), while the bottom hand lets the shaft turn
  in its fingers. A stroke cups the face it pushes with over the puck
  (`_BLADE_STROKE_CUP_DEG`, by the side the blade is drawn on, on a spring), so
  a dangle rolls the top wrist over and back with every stroke. The cup stays
  out of a slapshot's swing anchor and is laid back on as it fades, so the
  blade comes through contact square. Through a wrister's or a pass's finish
  the wrists roll on over (`_BLADE_FINISH_ROLL_DEG`, `set_finish_roll`): the
  face that pushed the shot turns down and the toe comes round to the target,
  on the envelope the gait already derives for the finish's legs on every
  peer (`GaitShotLayer.wrist_roll`), so it turns over as the stick goes out
  and squares as it comes down. The carry seat eases on and off with
  the carry (`_seat_blend`): its slide grows with the roll, and snapped, a
  pickup stepped the blade. `test_carry_hold.gd`, `test_slapper_stance.gd`.
- **The arms have a C++ port** (`NativeArmRig`, which writes the arm bones
  itself and eases its own elbow turn and fist roll), held to `_update_arm` and
  the part poses (`SkaterArmPoses`) by `test_native_arm_rig_parity.gd`, landed
  and eased frame by frame; see `native/README.md`. The torso's section reaches
  it from `SkaterMeshBuilder` (`TORSO_PROFILE`), never as a copy.
- **Through a slapshot the stick is one rigid piece** (`Skater._swing_rigid`):
  the dressed blade is solved from the shaft's bearing, which whips round as
  the blade crosses over the hands, so through the swing the blade and the
  shaft's roll (`Skater.shaft_roll_up`) are instead the swing's starting ones
  turned by the shortest arc from the starting hosel line, in UpperBody's frame.
  Anchored, not carried frame to frame — a carry drifts by the solid angle its
  loop encloses. `test_slapper_stance.gd` measures the roll.
- **The shoulders lead a turn, as texture.** Through a crossover, a carve or a
  tight turn the chest opens toward the inside and the inside shoulder drops
  (`turn_lead_yaw_deg`, `turn_lead_roll_deg`, by the turning states' signed
  weight), laid on the trunk texture, which carries a yaw beside its pitch
  and roll. The arms root on the textured shoulders and the hands stay where
  gameplay put them, so nothing a claim reads moves. The head looks into the
  turn by the same weight (`head_turn_look_deg`, `HeadLookRules.turn_look`),
  laid on what it tracks (the puck, or the net for a carrier) inside the same
  limit, and not at all going backward.
- **The pelvis must not take the fold.** It hangs from the waist, not the
  spine: folding with the torso is what opens the seat in the first place, and
  hanging it off a leg pivot would swing the whole seat with that leg.
  `tests/unit/actors/test_pelvis_fills_the_seat.gd` holds that it does not take
  the fold.
