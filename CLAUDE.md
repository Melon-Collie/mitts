# CLAUDE.md

Context for Claude about the Mitts project — a 3v3/5v5 hockey game in Godot 4.6.2
(GDScript, 3D), online multiplayer, one player per machine with their own camera
and local simulation. Prioritizes feel over realism: deep stickhandling, multiple
shot types, satisfying puck physics. 3v3 (position-free rovers) and 5v5 (the
forward/defense split) are both first-class modes, picked in the lobby.

## Where the detail lives

This file is the always-loaded routing layer: conventions, layout, and workflow.
Deep detail lives next to the code it describes and loads on demand.

| Topic | Document |
|---|---|
| How the game plays — every mechanic, feel, and its reasoning | `docs/gameplay-design.md` |
| Networking invariants (RPCs, reconcile, prediction, lag comp) | `Scripts/networking/CLAUDE.md` |
| Bot AI design rules (evaluators, difficulty axes, determinism) | `Scripts/domain/ai/CLAUDE.md` |
| Everything a bot perceives and decides, where it lives, its test; where a new bot feature plugs in | `Scripts/domain/ai/DECISIONS.md` |
| Bot agent wiring (state graph, reception and chase doctrine) | `Scripts/ai/CLAUDE.md` |
| The goalie's seat, beatable realism, skater controller collaborators | `Scripts/controllers/CLAUDE.md` |
| The goalie (keeper body, gear, poses, brain, saves) | `Scripts/domain/keeper/CLAUDE.md` |
| Player attributes (body dials, gear slots, routing) | `Scripts/domain/state/CLAUDE.md` |
| Launch modes, session lifecycle, claim resolvers, backend | `Scripts/game/CLAUDE.md` |
| UI conventions (locale seam, menu style, popups) | `Scripts/ui/CLAUDE.md` |
| Skater collaborators (rig seam, render clock, why the API is wide) | `Scripts/actors/CLAUDE.md` |
| Arena bowl collaborators (spec seam, tiers, build order) | `Scripts/actors/arena/CLAUDE.md` |
| Test suite conventions | `tests/CLAUDE.md` |
| The dedicated server's image, releasing it, turning it on | `server/README.md` |
| Native C++ kernels (GDExtension build, parity gates) | `native/README.md` |
| Class boundaries, subsystem decisions, invariants | `ARCHITECTURE.md` |
| Feature design records | `docs/*-plan.md` |
| Backlog — perf, extraction candidates, coverage gaps, planned work | GitHub issues |

**Before touching networking code** (RPCs, reconcile, prediction, interpolation,
lag comp, clock sync, spectator swap, body checks), read
`Scripts/networking/CLAUDE.md`. Those rules are non-obvious and cause subtle bugs
if violated.

## Workflow

Complex features may be designed first in Claude.ai chat mode and handed to
Claude Code as a plan document. Treat such a plan as the agreed design — ask
before deviating from it.

**Never push to `main` without the user testing locally first.** Feature branches
(`claude/*`) may be pushed after committing so the user can pull and test.
Merging into `main` is done by the user via a pull request — never `git merge` a
feature branch into `main` directly. For work on `main`, stop at commit and wait
for explicit confirmation before pushing.

**Scene files (`.tscn`) and complex resource files (`.tres`) are CREATED by the
user, not Claude.** The risk is the generated half of the format: node unique
IDs, sub-resource ids and the references between them, editor-enforced property
ordering. Authoring any of that by hand — a new node, a new property line, a
sub-resource, anything in a theme, a shader material or an animation — means
inventing identifiers the editor owns, so describe the change and let the user
make it there.

**Changing a value that is already there is Claude's to do** — a transform, a
size, a number on an existing line. It invents no identifier and reorders
nothing; run the suite afterwards, since the scene is instantiated all over it.
So is giving an existing node the position or scale it lacks: a `transform =`
line goes first in the node block, ahead of its other properties, and names no
identifier.

**Deleting is not that, and is Claude's to do**: a property line, a whole node
block, or a sub-resource nothing references any more. A delete invents no
identifier and reorders nothing. Two obligations come with it. Prove the thing
is inert first — a property line only goes if it already equals the code
default, a node only goes once nothing reads it (check `LEG_BONE_NODE` and its
kin, which name scene paths in code), and a sub-resource only goes once its last
user is gone. Then prove the file still loads: run the suite, since the scene is
instantiated all over it, and render if the rig's shape is what changed. Trivial single-resource `.tres` files
(`PhysicsMaterial`, simple `StandardMaterial3D`) are safe to author directly —
3–5 lines, no cross-references; the UID line is optional.

**You can run the GUT test suite headless, and you can render the arena bowl, the
skater rig, the kits and the menus and HUD offscreen; you cannot play the game.** Use
`.claude/hooks/run-gut.sh` (wraps `godot --headless -s res://addons/gut/gut_cmdln.gd`,
honoring `.gutconfig.json`). Pass `gut_cmdln` flags through, e.g.
`-gdir=res://tests/unit/state`. A bare run is the default tier (`tests/unit/`);
the slow tier and the instruments are separate directories (`tests/CLAUDE.md`).
- **Local:** `GODOT_BIN` (in `.claude/settings.local.json`) points at the Godot
  executable. **Redirect to a file, don't pipe** — the Windows console exe
  throttles badly on an MSYS pipe:
  `bash .claude/hooks/run-gut.sh > "$TMP/gut.log" 2>&1; tail -40 "$TMP/gut.log"`.
- **Web:** the `SessionStart` hook async-installs Godot; run
  `.claude/hooks/wait-for-godot.sh` once before the first test run, then
  `.claude/hooks/run-gut.sh` (piping is fine on Linux).

**To see procedural arena geometry, render it.** `.claude/hooks/render-arena.sh
[shots]` builds an `ArenaStands` under a camera and writes PNGs to `.preview/`
(shot list in `tools/arena_preview.gd`). Godot's `--headless` draws nothing — the
renderer runs under `xvfb-run` on the Compatibility backend and Mesa's software
rasterizer instead, ~40 s a run. Use it on anything whose bug is a proportion or
a placement: a figure at twice its width passes every assertion a display-less
test can make. It covers the stands only, not a live match.
`ARENA_PREVIEW_AABB_AUDIT=1` skips the pretty picture and measures every
MultiMesh's declared `custom_aabb` against the geometry it must contain — the
check for a suspected mis-cull, and one only a real renderer can make (instance
transforms read back empty under `--headless`). `ARENA_PREVIEW_WALL_AUDIT=1`
measures the front row against the glass instead: it looks straight down on
four stretches of the boards through every reaction the crowd has and counts
the pixels of fan on the rink's side of the pane. `ARENA_PREVIEW_RINK=1` draws
the shots with the real boards, glass and goals in place (minutes: it paints
the ice); the `lamp` shots frame the goal lamp on the end glass, and
`ARENA_PREVIEW_PUCK_HIT="x,y,z,impact,t"` holds a puck's ring of the pane it
struck there (the `glass` shots frame x 12.9, z -11); the `crew` shots frame
the ice crew's door, its bay and tunnel, and with `ARENA_PREVIEW_CREW=<seconds>`
the two resurfacers that far into their lap.

**To see how live play LOOKS, render it.** `.claude/hooks/render-look.sh [shots]`
holds skaters in both kits, a keeper and a worn sheet still in the real arena on
Forward+ and the Video defaults, from the play camera (`play`, `close`), the hard
cam and ice level, to `.preview/look/`, printing the ice's and the bowl's
brightness and the GPU time (`tools/look_capture_runner.gd`; under a minute).
`"--try=name:env.x=1;ice.y=2"` shoots the set again with those values, so a sweep
costs one launch. The check for a change to the lights, the grade or the ice.
`MITTS_FACE` and `MITTS_HELMET` (GearModelRegistry `FACE_*`, `HELMET_*`) dress every skater.

Its `scorer` and `scorer_boards` shots are the goal close-up (`ScorerCamera`).

**To see the STAR GRAPHICS, render them.** `.claude/hooks/render-stars.sh [shots]`
draws the opening lineup at 3v3 and 5v5, the three stars (after a win, a `defeat`,
a `cup` and as a `spectator` sees them) and every pose a player can strike (`poses`) with a made-up roster to `.preview/stars/` (`tools/star_moments_runner.gd`; about half a minute, where
`render-ui.sh` plays a match to reach them).

**To see a POSE, render it too.** `.claude/hooks/render-poses.sh [--baseline]`
drives a real `Skater` + `SkaterController` through a list of held poses (the
gait, an arm-IK reach at its ROM rim, both shot wind-ups and follow-throughs,
the block, the check commit) and pixel-diffs the set against a recorded
baseline; pose list and framing in `tools/pose_capture.gd`. Same xvfb/software-GL
constraint as the arena, and the same argument: articulation is the thing a
display-less test cannot assert. `tools/skater_matrix.gd` is its sibling for
proportions and paint across builds — one static pose, five bodies.

**To see the GOALIE, render him.** `.claude/hooks/render-keeper.sh` draws the
keeper (`Scripts/domain/keeper/`) in every taught stance from the
front, side, three-quarter, the shooter's spot on the dot line and behind, with
the mouth as a straight-on shot sees him (seams red), save boxes overlaid, to
`.preview/keeper/` (`tools/keeper_capture.gd`), and diffs each sheet against
a baseline recorded with `--baseline`. No taught stance raises an arm, so
`KEEPER_CAPTURE_STANCES` also takes its reaches (`reach_glove_high`,
`reach_glove_out`, `reach_both_high`: a hand put where a save takes it), which
is where his sleeves' hang shows; `KEEPER_CAPTURE_SHUT=1` shuts his trapper on
a puck, best seen with `KEEPER_CAPTURE_FOCUS=GLOVE`. `.claude/hooks/render-keeper-strip.sh`
draws his moves (the T-push, the shuffle, the C-cuts, the drop, rise and recovery, the sink into the low ready and the drop from it, the butterfly slide and the rotation on his knees, the RVH's ways in and out and the push off the post, a whole sequence of them through `KeeperMotor`, goals given to it with the moves `KeeperRoute` picks, the first brain tracking a puck round the zone, his saves against a shot read as in a match, a puck dribbling in to his feet covered, a pad out through a slide it leads, his knee shuffle's steps, and a rim stopped behind his net) frame by frame (`tools/keeper_strip.gd`).

**To see the BODY's skin, render it.** `.claude/hooks/render-body.sh
[--only=a,b]` runs pose_capture's poses on the skater's skin
(`SkaterConnectedMesh`, `Scripts/actors/CLAUDE.md`), four sides each, one sheet a
pose to `.preview/body/` (`tools/body_preview_runner.gd`); `--pants` draws the
pants alone, and `--audit` skins the body on the CPU per pose and counts the
faces folded inside out, by paint zone — what shows as a hole; `--head` frames
the helmet, `--shoulders` the yoke square on, `--waist` the belt, where a tuck
goes in, `--tuck` the waistband from behind, the side and above, `--skate` the
near skate and `--hands` the top hand (a glove, or a fighter's bare fist);
`--tile=900` draws each view that many
pixels square, which is what a seam needs. `BODY_PREVIEW_RENDERER=forward_plus`
draws it on the renderer the game ships instead (software Vulkan here): the
check for a change to the body's shader.

**To see a FACE, render it.** `.claude/hooks/render-face.sh [sheets]` draws sheets of
heads (`features`: every face shape, eyes, brows, nose and mouth; `marks`,
`presets`, `random`, `hair`, `tones`, `gear`: the visor, cage and fishbowl from
round about; `helmets`: each helmet model the same way, bare and with each of those) to `.preview/face/`
(`tools/face_capture.gd`); `FACE_PREVIEW_BARE=1` takes the helmets off.

**To see HAIR, render it.** `.claude/hooks/render-hair.sh [shots]` draws every
hair style against every facial-hair style, one head each, from the front, side,
back, below and above, to `.preview/hair/` (`tools/hair_capture.gd`).
`HAIR_PREVIEW_BARE=1` takes the helmet off, which is how the scalp is
judged; `HAIR_PREVIEW_HAIRS`, `HAIR_PREVIEW_FACIALS` and `HAIR_PREVIEW_ZOOM` narrow
and enlarge it.

**To see a STROKE, render a strip.** `.claude/hooks/render-strip.sh [scenarios]`
skates scripted inputs (a start, a stride, a reach for a loose puck, a held arc,
keyboard turns, taps, a stop, backward, a dive, a slapshot, a one-timer let go
early, on the beat and late, a wrister flat and lofted) through the real controller and captures a frame every few ticks from
behind (a dangle and a wrister from over the blade instead), beside and ahead,
printing the locomotion mix per frame — which state the legs skated, and when
it came on (`tools/gait_strip_runner.gd`). A held pose cannot show a stroke or
a state firing at the wrong time. `--tile=560` draws each view that many
pixels square, which is what a blade's roll needs; `GAIT_STRIP_WAIST=1` moves
the cameras in on the waist, which is what the jersey's tail needs.

**To see the ARMS round the body, sweep them.** `.claude/hooks/render-arms.sh
[scenarios]` walks the cursor round a carrier (the facing held, so the blade
goes round the body; standing; skating with the puck round each side) and draws
each step from the chest, both sides and overhead to `user://arm_sweep`,
printing per frame each arm's closest approach to the torso
(`SkaterArmRig.torso_clearance`), how the shaft sits in each glove and how the
stick is held (the hands' and shoulder's heights, the shaft's angle, the
elbows), and for the moving scenarios the blade against the cursor tick by
tick — where a turn that catches shows (`tools/arm_sweep_runner.gd`; `--list`
prints the names). The `dangle` scenarios swing the cursor across his front a
frame every 1/30 s, which is where the wrist's roll shows; `--tile=512` draws
each view that many pixels square. `--audit` draws nothing: it puts the cursor
on a grid round him (seven distances, every 15°, standing, skating, round a hard
turn each way, backward, mid-stop and in his stance, with the puck and without) and prints a map of the cells where an arm does what no arm
does — a forearm or the shaft in the jersey, an elbow shut or ahead of its
hand, the top fist up at its shoulder, a wrist past its range
(`ARM_AUDIT_RAW=1` adds every measurement a cell; `ARM_AUDIT_JUMPS=1` a line
for every tick the blade marker jumps across the ice, which a stick swapping
sides of him does).

**To see the PUCK's tilt and spin, render a strip.** `.claude/hooks/render-puck.sh
[scenarios]` drives the real `Puck` through the host's analytic drive (a board
glance, a square hit, a landing, the faceoff drop, a mid-air deflection, a saucer
off a blade, the saucer tipped) and captures a frame every few ticks from a
camera following it, printing `PuckSpinRig`'s spin, tilt and tumble per frame
(`tools/puck_strip_runner.gd`; `--list` prints the names). PNGs go to
`.preview/puck/`; the full set takes seconds.

**To see a SCREEN, render it.** `.claude/hooks/render-ui.sh [shots]` drives the
real menus and HUD (title card, each Options tab, the free-play HUD and every
side-menu overlay, the tutorial HUD, the lobby, a tournament's lobby and bracket, each tab of a season's lobby,
a 3v3 against bots a few seconds in, the view from each penalty box, a smart ping's bubble and markers) and writes PNGs to `.preview/ui/`. Shot list in `tools/ui_preview_runner.gd`;
`--list` prints it. Each run gets a throwaway user data directory, so it shows
first-run defaults and never touches your prefs. The UI comes out faithful but the 3D behind it does not (software
Compatibility renderer), and a match runs at about a frame a second, so the full
set takes several minutes. Name only the shots you need.
The `replay` shots show the replay viewer on a few seconds of match recorded for them;
`UI_PREVIEW_REPLAY=<file.mreplay>` plays that one instead, which the `_airing`
and `_saved` shots of a goal, a save and a hit need (and the native GIF encoder built).
`UI_PREVIEW_LOCALE=es` draws the screens in another language.
`UI_PREVIEW_RENDERER=forward_plus` draws on the renderer the game ships instead
(software Vulkan here, slower still): the check for anything whose read depends
on the 3D behind the UI — the arena's light, the glass, a screen over the reel.

**To see a KIT, lay it flat.** `.claude/hooks/render-kits.sh [teams]` writes
one PNG per team to `.preview/kits/`: home and away, jersey front and back with
sleeves, pants, the helmet, socks, the default glove, and a legend of every color and stripe
keyed by its path in `data/team_colors.json` (`tools/kit_capture.gd`). The
garments are the rink's meshes flattened and painted by the game's own decals and
stripe textures, so it is the check for a kit edit. It loads through
`TeamColorRegistry`, so a `user://team_colors.json` shadows the bundled file
here as it does in the game, and the run says which one won.

**To see what the bots have MEASURED about the goalie, map it.**
`.claude/hooks/render-fields.sh [rev]` draws the four generated fields (shot,
rebound, screen, tip: `Scripts/domain/ai/generated/`) as one page,
`.preview/fields/index.html`, on the rink they were measured on: click a spot for
the shots behind its number, and with a git revision the same fields as they were
there and the change since. Values come through the bots' own readers
(`tools/field_map_export.gd`), and a field older than the goalie says so.

**To see what a Video setting COSTS, measure it.** `.claude/hooks/measure-graphics.sh
[settings]` plays a 5v5 against bots on Forward+, changes one Video setting at a
time from the defaults, and writes a markdown table of GPU time, frame time and
draw calls to `.preview/graphics_cost.md` (`tools/graphics_cost_runner.gd`; table
and caveats in `docs/performance-findings.md` → *What each Video setting costs*).
Run it on a machine with a graphics card for real times; here it runs on software
Vulkan, where draw calls are exact and times only rank the settings. The impact
tiers in Options → Video come from it.

**To see what the MAIN THREAD costs by player count, measure it.**
`.claude/hooks/measure-frame-cost.sh [counts]` plays a match against bots
headless at each skater count (2..10). For each count it reports the process
step per frame and the tick, composed into the main thread at 90 fps, plus
`HostCostProbe`'s per-section tick, in `.preview/frame_cost.md`
(`tools/frame_cost_runner.gd`; results in `docs/performance-findings.md` →
*Main thread by skater count*). `FRAME_COST_RENDER=1` also draws the match and
adds CPU render time and draw calls. No playtest needed, so it is the A/B for
CPU-side performance work: compare runs on the same machine, never a run here
against a number from someone else's machine.

**To see whether the HOST runs with nobody on it, probe it.**
`.claude/hooks/probe-headless-host.sh [--server] [--team-size=3] [--max-fps=30]`
plays a whole bot match headless and prints whether it reached `GAME_OVER`, each
phase with the tick rate held in it, what the main thread spent in live play
(the process step a frame and the tick, apart), the cores and peak memory of the
process and every engine error it logged, with where each script error was
raised (`tools/headless_host_probe_runner.gd`). `--free=Hud,RinkArena/ArenaStands`
frees those nodes before the match plays, which is how to see what one costs. `--server` hosts it as a dedicated
server (`NetworkManager.start_server()`: no seat, no camera, no lobby); without
it the host is a player's machine seated as a spectator. The match runs in real
time, so a run takes as long as the match. It is the check for a change to the
host path (`docs/dedicated-server-plan.md`): one that quietly needs a local
player shows up here as a script error or a phase that never ends.
`.claude/hooks/run-server-match.sh [config.json]` is the launch a container
makes, through `Boot`: it reports the exit code and the server's result line.

**To check the bots for own goals, stage them.** `.claude/hooks/stage-own-goals.sh
[sizes]` plays an all-bot match headless and stages a loose puck behind and
beside a net again and again (every puck spot, the defenseman's approach and
pace, with and without a forechecker, both nets), printing each trial's outcome,
who played the puck, a summary, and the per-tick trace of any own goal
(`tools/own_goal_stage_runner.gd`; logs to `.preview/own_goal_stage/`).
`tools/own_goal_hunt.gd` is its free-play sibling: a match left to run, every
own goal traced.

**To see what a power play is worth, measure it.**
`.claude/hooks/measure-special-teams.sh [seconds]` plays an all-bot 5v5 under
NHL rules twice, headless: one side held a man short all match (its right wing
called for a minor every time it has five on the ice) and even strength. Each
prints goals, shots on goal and xG a minute a side, the puck's share in each
end, and how each of the power play's possessions in the zone ended, with a
line for every one lost: a strip, a release or a loose puck, who had it and
where (`tools/special_teams_runner.gd`; logs to `.preview/special_teams/`).
Goals swing several-fold between two runs of the same code; read the shares,
or run it long.

**To count the rush chances the bots give up, measure them.**
`.claude/hooks/measure-rushes.sh [size] [seconds]` plays an all-bot match
headless and classes every carried blue-line entry by the defenders goal-side
of it (breakaway, odd, even, covered), with the nearest defender's gap and his
share of the carrier's pace, how the rush ended and its xG, a minute of live
play; `RUSH_TRACE=1` adds a line an entry, where each defender was as the puck
was won and at the line, and every skater five times a second before each
breakaway (`tools/rush_hunt_runner.gd`; log to `.preview/rush_hunt/`). One
match is one seed: goals swing widely between runs, so read the entry classes,
or run it long.

**To see what the defence leaves open in its own zone, measure it.**
`.claude/hooks/measure-coverage.sh [matches] [seconds]` plays all-bot 5v5
matches side by side, headless, and adds them up: the share of the time a man is
open in the slot or behind everybody, on the rush in and once the zone is set;
which zone role has nobody while a man is nobody's; where each role stands on
its man; cuts across in front of the net with no stick in reach; and the shots
and goals off each. `COVERAGE_TRACE=1` adds a line for every man left open, with
everybody's place, role and man (`tools/coverage_hunt_runner.gd`; logs to
`.preview/coverage/`). Read a change against the spread between matches, and
run the same number of minutes each side.

**To see how good each club is, rate them.** `.claude/hooks/rate-clubs.sh [size]
[passes] [seconds]` plays every club against every other in all-bot matches,
headless, home and away, each with its own roster, goalie and systems, and
prints each club's goal and xG margin a minute, how often luck alone would
spread them that far, and what the spread is worth in wins
(`tools/club_rate_runner.gd`, `tools/club_rate_report.py`; logs to
`.preview/club_rate/`). Hours for a full run, with the native kernels built; it
carries on from the matches already there, so delete them after a change to the
bots. `tools/box_rate_report.py` reads the same logs for what each lineup slot does
a minute, which is what `SimulatedBox` deals a season's simulated games out by.

**To see how often the goalie is beaten, and by what, measure it.**
`.claude/hooks/measure-goalie.sh [sizes] [seconds]` plays all-bot matches side by
side, headless, and prints his save percentage over every shot he faced, split by
the play that made it (carried, off a pass, one-timer, tip, screen, rebound), the
range and what he was doing, and why each goal beat him; `GOALIE_TIER` and
`BOT_TIER` pick the difficulties (`tools/goalie_hunt_runner.gd`,
`tools/goalie_hunt_report.py`; logs to `.preview/goalie/`). Read it over a hundred
shots or more. Two versions of him compare on the same shots instead with
`GOALIE_CLIPS=<those logs> .claude/hooks/run-gut.sh
-gdir=res://tests/instruments/keeper -gselect=test_live_shots_replay`, which plays
each shot's last seconds to him again, then that shot and five neutral ones.

**To see how many saves and hits a period make a highlight, measure it.**
`.claude/hooks/measure-highlights.sh [sizes] [seconds]` plays all-bot matches side
by side, headless, and prints a period's saves, checks and goals, how many of each
clear `HighlightRules`' bars, and how many are left once a play counts once
(`tools/highlight_hunt_runner.gd`; every one listed in `.preview/highlights/`).

**To see what the bots do with a hopping puck, measure it.**
`.claude/hooks/measure-live-pucks.sh [sizes] [seconds]` plays all-bot matches
side by side, headless, and classes every time a loose puck meets a stick or a
skate by how high it was hopping and what came of it (caught, bobbled, struck,
tipped, off his feet), who had it next and how soon; `LIVE_PUCK_TRACE=1` adds a
line a touch (`tools/live_puck_hunt_runner.gd`; logs to `.preview/live_pucks/`).

**To count the rushes the bots give up off a faceoff, measure them.**
`.claude/hooks/measure-faceoff-rushes.sh [size] [trials]` whistles a draw at
every dot in turn in an all-bot match and classes the entries of the next eight
seconds as `measure-rushes.sh` does, split by whose zone the draw was in;
`FACEOFF_BOXED="3"` sits seats of team 1 in the penalty box, `RUSH_TRACE=1` adds
the lineup and every skater five times a second before each bad one
(`tools/faceoff_rush_runner.gd`). About 20 s a draw, so run several at once from
different dots (`FACEOFF_FIRST_DOT`, `RUSH_OUT`) and compare fifty draws or more.

**The all-bot tools can play any systems against each other.** `TACTICS` (both
sides), `TACTICS_0` and `TACTICS_1` name a team's systems for `measure-rushes.sh`,
`measure-coverage.sh`, `measure-special-teams.sh` and `measure-faceoff-rushes.sh`,
in `data/team_tactics.json`'s words:
`TACTICS="neutral_zone:1-3-1,defensive_zone:man" .claude/hooks/measure-coverage.sh`
(`tools/tactics_env.gd`; each log's `[tactics]` lines say what was played).

**To see what the bots do off a faceoff, stage it.** `.claude/hooks/stage-faceoffs.sh
[size] [draw]` plays an all-bot match headless and whistles a draw at each
end-zone dot in turn, won clean one way (a center takes it off the drop with the
other missing, it is drawn back to a defenseman or to the boards with the
winners standing, or both bots just take it), printing how long each bot stood
after it; `FACEOFF_TRACE=1` adds every bot's slot, agent state, speed and role
target ten times a second (`tools/faceoff_stage_runner.gd`; logs to
`.preview/faceoff_stage/`).

**To play a match over a link, stage a pair.** `.claude/hooks/stage-net.sh`
runs a host and a client as two headless processes joined over ENet on
loopback, through the real join handshake, clock sync and lobby into a match,
with the client's skater driven by a script through its real prediction path
(`tools/net_pair_runner.gd`; logs to `.preview/net_pair/`). Each side prints
where it has the client's skater and how far he went. `stage-net.sh <touch>
<preset>` stages a stick touch instead (the host slides the puck across his
blade: held still, swung across the puck's line, or skating laps), a `poke` on
the host's skater (standing, dangling it, skating it by or passing it off; each claim is
counted against the host's verdict on it), a stick `lift` on him, a puck into the client's kneeling `block` or a body `check` skated through him (the script header
lists them) under a `NetworkSimManager` latency preset, and joins the two
sides' traces into a table a touch: what each side made of it, how much later
the client showed it, how far its puck sat from the host's, its worst snap, and
the client's own telemetry for the run (`tools/net_pair_report.py`);
`stage-net.sh all "0 4 6"` runs the set. `stage-net.sh track <preset>` has the
host's skater skate laps, cuts, stops and a circle and measures how far the
client draws him from where the host has him; `.claude/hooks/sweep-fade.sh`
runs it across values of the forward prediction's intent fade. `stage-net.sh pause
<preset>` has the host pause the match and resume it while the client skates,
and reports the client's clock and its own skater against the host's each side
of it; `stage-net.sh join-pause <preset>` joins the client into a match
already paused; `stage-net.sh break <preset>` calls saves and hits in a short
period and prints the break after it as each side has it, clip by clip;
`stage-net.sh drop-in` joins the client into a match full of bots, where it takes a seat at the next whistle, both sides move to a bot's seat, and it leaves, or as `drop-back` loses its connection and gets its seat back (`tools/drop_in_runner.gd`);
`stage-net.sh party` walks a party round (joining a friend's free play, a custom
lobby, its match, back to free play, a standard game against bots, the party ending) and prints where each side
is at every stop (`tools/party_pair_runner.gd`), and `party-cup` and `party-season`
take the party through a tournament's or a season's game and back to continue it;
`party-handover`, `party-visit` and `party-invite` are three players: a leader who crashes, a party at a
stranger's game on his own machine, and one brought along to a friend's (`tools/party_moves_runner.gd`);
`stage-net.sh server` adds a dedicated server as a third process and takes the party
there and home again, one of them dropping out and getting his seat back
(`tools/server_trip_runner.gd`), `server-open` and `server-remove` have a stranger join a server's open match from its listing, `server-visit` a party of two, and `server-invite` a friend join one that is not open by its invite (`tools/open_server_runner.gd`), `server-cup` and `server-season` play a tournament's or a season's game there from its lobby and
back to it, and `server-ask` has the leader find it as a player
does, with the server's image in Docker and a stand-in for Edgegap (`server/README.md`).
Two processes because
`NetworkManager` is one singleton a process; real time, not `--fixed-fps`,
because the clock sync reads the wall clock. Loopback is not Steam: it carries
the game's netcode, not the relay's behaviour.

A render answers *how it reads*; it does not answer *whether two placements
agree*. When the question is the second one — does the sleeve stay inside the
glove, does the mirrored side land where the near side does — measure it in a
test (`tests/unit/actors/test_glove_hides_the_sleeve.gd` poses the live rig,
skins the sleeve on the CPU and measures it against the glove). Eyeballing a 384 px tile is how a 4 cm
disagreement gets called fine.

Run the suite after touching domain code and report results. **AI perf changes
also run the benchmarks** (`bash .claude/hooks/run-gut.sh -gdir=res://benchmarks`
— report-only host-cost scenarios plus a per-evaluator micro-bench, outside the
default suite): compare before/after, especially per-tick p95/max (host FPS is
set by the worst tick) and the per-call evaluator ranking. For gameplay or
networking changes, describe what to test locally and wait for the user to verify.

**Run gdlint before committing `.gd` changes.** `.claude/hooks/run-lint.sh` runs
gdtoolkit's gdlint (tuned via `.gdlintrc`) — dead code, unused args/vars,
`duplicated-load`, trailing whitespace. A committed `.githooks/pre-commit` gate
blocks any commit with gdlint problems in staged `.gd` files (`--no-verify`
bypasses), and CI runs it on every PR. Keep the tree gdlint-clean.

**gdlint can't see Godot's own analyzer warnings** — shadowing (`name`, `seed`,
`load` and their kin), a static function called on an instance (the `SoundManager`
autoload's static helpers go through `preload`ed script constants), int-as-enum,
narrowing. `.claude/hooks/check-godot-warnings.sh` compiles every script with
those raised to errors (via a temporary `override.cfg`) and lists each by file and
line, ~20 s; the pre-commit gate runs it when Godot is found and CI runs it on
every PR. Silence a deliberate one at its site with `@warning_ignore("<name>")`,
never by lowering a level in `project.godot`.

**Two limits gate file shape** (`test_no_god_class_growth.gd`): 800 lines a
file, 25 public functions a class. Files already past them are named in a list,
without a number, and may grow or shrink freely — the guard is against a *new*
file crossing a limit. That firing is a prompt to split; adding the file to the
list is allowed when the size is right, so say why in the commit. A listed file
that drops under its limit has graduated and leaves the list.

**If you spot a bug or code smell while working on something else, flag it.**
Don't silently fix it (out of scope), don't silently ignore it (it'll rot), don't
tack it onto the current commit (muddies the diff). Surface it in chat with a
one-line description and let the user decide. Latent bugs in adjacent code paths
are especially worth flagging.

**Stale documentation is the exception: fix it on the spot.** When a doc or
comment no longer matches the code, correct it as part of whatever you're doing —
don't flag it as out of scope, don't ask. Keeping documentation truthful is
always in scope.

## Comments and documentation

Comments are expensive — they are read on every visit to the file and they
compete with code for context. Large stretches of this codebase are more English
than code, which is not a sign of care — it is a sign that comments are where
information goes when nobody decided where it belongs.

### The scope test

**A comment's scope must not exceed the code beneath it.** That is the whole
rule, and it is the one that can come out *no*.

If a comment explains something larger than the lines it sits on — how a
subsystem thinks, why two files agree, what the design philosophy is, what the
code used to be — it is in the wrong place no matter how true or how well
written it is. "Is this useful?" is not the test; a misplaced comment is usually
useful, which is exactly why it accumulated. Ask instead: *is this a fact about
the code directly below?*

Passes the test — write these:

- why a non-obvious choice was made **here**
- a physical justification for a constant ("blade traverse over the interpolation
  window, plus IK slack")
- a trap the next reader falls into without it
- an invariant this code relies on but cannot check locally
- units and frames of reference
- a present-tense statement of what the code does and does not model ("league
  default rather than the defender's own stick length")

### Where displaced information goes

Four homes, and one of them is always right:

| What it is | Where it goes |
|---|---|
| How a subsystem thinks, cross-file architecture, a design constitution | the nearest area `CLAUDE.md` |
| "must match X", "mirrors Y", "keep in sync with Z" | a **test** that fails when they diverge |
| Deferred work, a known gap, a fix someone should make | a **GitHub issue** — never `TODO`/`FIXME`/`HACK` |
| What the code used to be, which lever was retired, which bug this fixed | **git** — delete it |

The second row is the one most often skipped, and it is the highest-value one. A
comment saying two things must agree is a test that was never written: it makes
the claim, and then nothing checks it. `test_goalie_scene_mirrors.gd` and
`test_net_geometry_mirrors.gd` are what those comments should have been.

The fourth row deserves saying plainly: **narration of the past is not
documentation.** "This used to use rtt/2", "the old signal only captured
attacker rebound", "removed in favour of render == rewind" — every reader pays
for that forever so that one reader might not repeat one mistake. Git holds it,
and the commit that made the change holds *why*. If the old approach is a trap
someone will genuinely fall back into, one present-tense sentence saying what
must NOT be done is worth keeping ("never re-derive the lead at a call site").
The story of how it was discovered is not.

### Size is a symptom, not a limit

There is no ratio to hit. But when a comment is much longer than the code it
governs — five lines of English over one line of code — that is a reliable
signal the information is bigger than its home, and it is a prompt to run the
scope test rather than a violation on its own. Some one-line constants genuinely
earn a paragraph. Most do not.

Two specific shapes to delete on sight:

- **Restating a name.** `# Reset the timer` over `_timer = 0.0`. GDScript is
  already self-naming; a comment that says the identifier back is pure cost.
- **The same explanation twice in one file.** A file header and its per-field
  comments must not restate each other. Say it once, at the more specific site.

### Prefer making the code say it

Before writing an explanation, check whether the code can carry it instead: a
named constant instead of a literal plus a comment, a named local instead of an
expression plus a comment, an extracted function whose name is the sentence you
were about to write. That version cannot go stale.

### You own the comments on code you change

This is what keeps the file from re-accumulating. When you touch a function, the
comments around your change are yours: if one fails the scope test, move it to
its home now — that is not scope creep, it is the same rule that says stale
documentation gets fixed on the spot. You are not obliged to sweep the rest of
the file.

## Layer Architecture

Three layers; dependencies always flow downward:

- **Domain** (`Scripts/domain/`) — pure GDScript, no engine APIs. Rule classes
  (static methods), the game state machine (RefCounted), enums, game-rule
  constants. Fully unit-testable without Godot.
- **Application** — `GameManager` (autoload orchestrator), controllers,
  `ActorSpawner`, and GameManager's RefCounted collaborators. Use the domain to decide;
  reach into infrastructure to execute.
- **Infrastructure** — actor nodes (Skater, Puck, Goalie), `NetworkManager`, UI.
  The Godot-side glue.

Lower layers never reach up: actors take collaborators via `setup()` (e.g.
`Puck.set_team_resolver(Callable)`); controllers take a `game_state: Node`
exposing `is_host()` / `is_movement_locked()`. Upward communication is by signals
the orchestrator listens to. See `ARCHITECTURE.md` → **Confusing Boundaries** for
class-responsibility detail.

## Autoloads

The list and its initialization order live in `project.godot → [autoload]`. What
that file can't tell you:

- `NetworkManager._ready()` is a no-op — the menu drives initialization.
- `SteamManager` owns every GodotSteam (`Steam` singleton) call and degrades to a
  no-op (`is_available = false`) when Steam isn't running or the GDExtension is
  absent (headless CI), so offline / free play / tutorial and the GUT suite are
  unaffected.
- `SoundManager` exposes `play_ui` / `play_world`.

## Where New Code Goes

| Task | Location |
|------|----------|
| New game rule or geometry constant | `domain/config/game_rules.gd` |
| New pure stateless math or rule | New file in `domain/rules/` + GUT test |
| New domain state type | New file in `domain/state/` + GUT test |
| New per-player stat | `PlayerStats` → wire format → `WorldStateCodec` → `PlayerStats.to_dict()` for Supabase |
| New career stat column | New `supabase/migrations/<timestamp>_*.sql` (column + `career_totals_for()`) → `PlayerStats.to_dict()` → row in `CareerTotalsTab.show_totals`. CI applies it on merge to `main`; never edit an existing migration |
| Submit bug report from UI | Instantiate `BugReportDialog`, `add_child` it, call `.open()` on button press |
| New RPC | `NetworkManager` (define) → emit a signal → `GameManager._wire_network_signals()` (connect) |
| New phase-entry side effect | `PhaseCoordinator` |
| New arena sponsor (boards and in-ice) | Append to `AdBrands.BRANDS` — a row, not an art file; the painters compose the panel. A new in-ice placement is a row in `AdBrands.ICE_SLOTS`, which `test_board_ad_layout.gd` holds against every painted marking |
| New practice drill | Append to `DrillRegistry` (id + `display_name_key` + manager path; add the matching `DRILL_*` row, its `DRILL_*_LINE`, the words under it in the menu, and one row for each of `DrillHUD.COPY_SUFFIXES`, the words on its screen, to `locale/translations.csv`) → manager node in `Scripts/game/` extending `DrillLoop` (which owns the stage machine, result hold, puck staging, the `DrillHUD` and retry/exit; the drill overrides `_begin_attempt` / `_tick_live`). `test_drill_registry.gd` holds every step |
| New controller behavior | Method on `SkaterController`; `GameManager` calls it, never pokes internals directly |
| New reconcile logic | `domain/rules/reconciliation_rules.gd` + GUT test |
| New bot AI evaluator | `domain/ai/action_scoring.gd` (shot, pass, and the shared clocks) or `domain/ai/carry_space.gd` (the carrier's room to operate: evasion, controlled space, deke, brake) + GUT calibration test — build it as a grounded model (see `Scripts/domain/ai/CLAUDE.md`) |
| New carrier action | A search collaborator in `domain/ai/role_behaviors/` beside `AICarrierPassSearch` / `AICarrierCarrySearch`, reading the carrier's `AICarrierField` (shared perception and valuation go there); its candidate in `AIRoleCarrier`'s compete. `test_carrier_collaborator_seams.gd` holds the seam; the full checklist is `Scripts/domain/ai/DECISIONS.md` §8 |
| Port a hot kernel to C++ | `native/src/` + seeded parity fuzz test + micro-bench row; GDScript original stays as the reference (see `native/README.md`) |
| New "body dial X scales Y" rule | `PlayerAttributes` (see `Scripts/domain/state/CLAUDE.md`) |
| New skater cosmetic rig behavior | The rig that owns it under `Scripts/actors/` (`SkaterLegRig` / `SkaterArmRig` / `SkaterStickRig`); it reads `Skater`'s tuning and markers and writes only its own state, and `Skater` delegates rather than reaching in. `test_skater_collaborator_seams.gd` holds the seam (see `Scripts/actors/CLAUDE.md`) |
| New arena bowl geometry | A collaborator under `Scripts/actors/arena/`, constructed from the `ArenaBowlSpec` snapshot and never writing it; `ArenaStands` calls it from `_rebuild`, where the call order IS the child order. `test_arena_collaborator_seams.gd` holds the tiers and the seam (see `Scripts/actors/arena/CLAUDE.md`) |
| New HUD panel | Class in `Scripts/ui/hud/` owning its widgets and its state; `HUD` holds a reference, calls methods and never writes its fields — upward flow is a signal. `test_hud_panel_wiring.gd` holds both (see `Scripts/ui/CLAUDE.md`) |
| New face shape, feature or mark | The enum and its name key in `FaceStyleRegistry` (append: the index is saved and sent) → its row in `SkaterHeadForm._SHAPES` or `SkaterFaceMesh`'s table of that feature → its `FACE_*` row in `locale/translations.csv`. `PlayerHeadRows` lists it by itself. `test_face_style_registry.gd` holds the tables together, `test_skater_face_mesh.gd` keeps it inside the face gear |
| New helmet model | Its `HELMET_*` index and name key in `GearModelRegistry` (append: the index is saved and sent) → its row in each of `SkaterHelmetForm`'s tables → its `GEAR_HELMET_*` row in `locale/translations.csv`. `test_skater_helmet_form.gd` keeps it over the hair and under the face gear |
| New team | Its palette, kits and three-letter `abbr` (the scorebug's lettering, unique in the league) in `data/team_colors.json` → its fruit's drawing in `CrestFruits` (keyed by the team's name, colors listed as the real fruit's — `TeamCrest` snaps them to the team's own) → its systems in `data/team_tactics.json` → its five players and its goalie in `data/bot_identities.json` (`test_bot_identity_registry.gd` holds a full roster a club). `test_team_crest.gd` fails until it has one, and `test_team_color_registry.gd` until its `abbr` is; `tools/crest_gallery.gd` lays every crest out |
| New sound cue | Master the file with `python3 tools/normalize_sfx.py --apply <file>` → `SoundManager.Sound` + `_SOUND_PATHS` (several takes: a `%02d` path numbered from 1 plus its count in `_TAKE_COUNTS`, level-matched to each other) → its level in `_MIX_DB` (the mix; `test_audio_streams.gd` holds the order) and any shortfall the tool reports in `_UNDER_REFERENCE_DB`. Call sites pass only situational gain (speed, power), never the cue's base level |
| New organ riff | A `<cue>_<take>` entry in `tools/synth_organ.py`'s `SCORE`, rendered with `python3 tools/synth_organ.py <name>` into `Sounds/organ/` (import once for its `.import`) → its cue's count in `OrganCueRules.TAKES`. A new moment for the organist is an `OrganCueRules.Cue` plus the `GameManager` signal `ArenaOrgan` answers it from; a new team's goal song is the next `goal_NN`. `test_organ_cue_rules.gd` holds the files and a song a team |
| New crowd reaction or recording | A recording is a file: `Sounds/crowd/<reaction>_NN.wav`, mono, mastered with `tools/normalize_sfx.py --apply`, numbered on from the takes there (`CrowdAudioController` loads every take it finds, up to `CrowdReactionRules.MAX_TAKES`). Every take but the groan is a blend `tools/blend_crowd.sh` builds from the recordings in `Sounds/crowd/sources/` (not imported): each cheer is all five cheer recordings with a different one leading (applause is the cheer's takes at a lower level, `CrowdReactionRules._voiced_as`), each ooh a crowd's shock with a gasp on its front, each boo the booing over the groan, each roar the front of a cheer take with the shock in it; a new recording of either is a source and a layer there. A new reaction is a `CrowdReactionRules.Reaction`, its level in `_FULL_DB`, the rule that picks it by whose building it is, and the `GameManager` signal `CrowdAudioController` hears it from; the fans on screen answer the same rule, so it also needs its pose in `ArenaCrowd.feeling` and `crowd.gdshader` and the signal in `ArenaCrowdReactions` (`Scripts/actors/arena/CLAUDE.md`). `test_crowd_reaction_rules.gd` holds the sides and the mix |
| New Game Puck or title | A row in `GamePucks.ALL` (a combo is a row whose `needs` lists other pucks and tiers) or `Titles.ALL` plus its `PUCK_<ID>` / `PUCK_<ID>_DESC` (a combo has no `_DESC`; `TITLE_<ID>`, reading as its puck does) rows in `locale/translations.csv`; a ladder's counter is a `SteamStats` row, and a title names the puck that unlocks it; a feat puck also needs its branch in `FeatRules.goal_feats` (and its id in `FeatRules.ALL`). A cosmetic reward is a `CosmeticUnlocks.REWARDS` row: one slot, one option, the puck or tier (`goals@50`) that unlocks it. Mirroring to Steam is opt-in per puck (`steam/ACHIEVEMENTS.md`). `test_game_puck_catalogue.gd` holds all of it; design in `docs/game-pucks-plan.md` |
| New user-facing UI string | `KEY,en,es` row in `locale/translations.csv`, then `tr("KEY")` at the display seam; `test_ui_uses_the_locale_seam.gd` ratchets the files that still hold English (see `Scripts/ui/CLAUDE.md`) |

## Code Conventions

**Strong typing everywhere.** Typed arrays (`Array[BufferedPuckState]`), typed
signatures, typed variables. Never omit a type annotation that can be provided.

**Cast or annotate when chaining through superclass APIs.** GDScript can't infer
through methods returning a base class — `Engine.get_main_loop()` returns
`MainLoop`, not `SceneTree`; `find_child()` returns `Node`, not the subclass;
same for `get_node()`, `instance_from_id()`. Add an explicit type or cast so the
analyzer resolves member access on the next line.

**Godot naming.** `snake_case` for variables and functions, `PascalCase` for
classes, `SCREAMING_SNAKE_CASE` for constants.

**Separation of concerns.** Physics bodies (`Puck`, `Skater`) expose a clean API.
Controllers drive them. `GameManager` owns spawning and world state.
`NetworkManager` owns RPCs. Don't reach across these boundaries casually.

**Network API uses typed objects, not raw arrays.** Functions accept
`SkaterNetworkState` / `PuckNetworkState` directly; serialization happens only at
the RPC boundary.

**Get it working, then tune numbers.** Author a tunable as a plain class-level
`var` with its value in code. `@export` is for the handful a `.tscn` genuinely
overrides — of 573 exports on the two controllers and `Skater`, a scene set
exactly zero of them, so the inspector rows were pure cost. They stay `var`
rather than `const` because `apply_attributes` scales them per skater at
runtime. Don't prematurely optimize or bikeshed constants before the mechanic
runs. **Live
editor tuning is not a workflow here** — hot-path code may cache config objects
built from those fields (rebuilt on `apply_attributes`) without preserving per-tick
rebuild semantics. Don't undo config caching to restore live-tuning.

**Grounded models over magic-number curves, in evaluation code especially.** When
code evaluates a situation — bot utility scoring, the goalie's read, any "how
dangerous / open / safe is this?" number — build it from quantities the actor can
physically see, not a curve shaped to feel right. Fix a wrong behavior by fixing
the *model*, not by bolting on a corrective hack. Feel tunables (staging offsets,
loft heights, difficulty knobs) are legitimately hand-picked; the line is
evaluation vs. feel. Full rules: `Scripts/domain/ai/CLAUDE.md`.

**Hot-path discipline — the 90 Hz tick multiplies every cost.** Anything reached
from `_physics_process` or a per-tick `update()` runs 90×/second × actor count
(6 skaters + 2 goalies + puck), and reconcile replay re-runs the per-tick body
once *per replayed input* — so the cost is amplified exactly when the network is
bad. When the host's tick budget overruns, physics dilates and the broadcast
cadence (counted in physics ticks) sags with it, so one host-side regression
degrades the whole lobby. Two failure modes:

1. **Allocation churn** (dominant) — per-tick heap objects: `.new()`,
   Dictionary/Array literals, `.filter()`/`.map()`/lambdas, `x in [literal]`,
   returning a fresh `Dictionary`/`Array`, per-call `String` formatting. Value
   types (`Vector3`, `Basis`, `Transform3D`) do **not** heap-allocate — the enemy
   is the heap object, not the arithmetic.
2. **Unnecessary cosmetic work** — visual-only updates (mesh/arm IK, `look_at`,
   decals) belong in `_process` (render rate), not `_physics_process`, and should
   skip when idle (dirty flag) or off-screen. Gameplay reads the `blade`/
   `Marker3D` anchors, not the cosmetic mesh.

**Render rate is a clock, and clocks must not be mixed inside one frame.** A
rendered frame depicts a single instant, so everything visible in it has to be
sampled at that instant. Moving visual work to `_process` is therefore safe only
when nothing still on the tick shares a spatial relationship with it — and the
camera shares one with every actor, so it can never move alone. Moving *it* to
render rate while actors stayed on the tick is what put a one-tick-of-travel
sawtooth into every skater's screen position above the tick rate (see
`GameCamera._process`). Either everything visible moves together, or the
tick-rate half is interpolated up to render time; `physics/common/
physics_interpolation` now does the latter, which is why actor teleports must
call `reset_physics_interpolation()` (see `SkaterController.teleport_to`). A
uniformly tick-rate scene reads as a lower frame rate, which is fine — a mixed
one reads as jitter, which is not.

**Interpolation makes `global_position` the wrong read for anything drawn onto
an actor.** It is the post-tick pose; the body on screen is between poses. Any
chrome placed at render rate — a nameplate, a marker, an ice-shader uniform —
must read `Skater.render_transform()` (memoized `get_global_transform_
interpolated()`) or it crawls against the body it belongs to, worse the faster
the skater and the higher the refresh rate. A node placed that way must also opt
OUT of interpolation (`PHYSICS_INTERPOLATION_MODE_OFF`), or the engine
interpolates an already-interpolated pose and puts the lag back.

Keep the layer boundary **and** the performance — a Callable/collaborator
boundary is an interface, not a license to allocate per call. *Memoize at the
seam* (`PlayerRegistry` caches `Array[Skater]`; `puck_controller` caches
`team_id_by_skater`). *Build once, fill scratch* — solvers fill a caller-owned
result instead of returning a fresh `Dictionary` (`GoalieController._scratch_state`,
one `GoalieNetworkState` filled for every render of him, is the model). This is about *structure*, not constants, so
it doesn't conflict with "get it working, then tune numbers".

**Don't shy away from complexity when it improves feel.** This project already
has client-side prediction with input replay, buffered interpolation, and puck
trajectory prediction with reconciliation. If a complex system makes the game
feel meaningfully better, it's worth doing — think it through, then implement it
properly.

**All popups and modal dialogs must be closeable via `ui_cancel` (Escape).** Add
the popup to the existing `_unhandled_input` block in the relevant UI script —
check `popup.visible`, hide it, call `get_viewport().set_input_as_handled()`.
The Tab box score is the one exception (`Scripts/ui/CLAUDE.md`).
