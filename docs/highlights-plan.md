# Highlights: saves and hits in the reels, and a game watched back afterwards

Status: **all five phases built**, *Later* proposed. Five phases, each its own PR and playtest.
How replays work today is in `Scripts/game/CLAUDE.md`; this plan says what
changes.

## What it is for

1. A goal can be saved as a GIF after you have left the game, from the replay
   viewer.
2. The intermission and post-game reels show great saves and big hits as well
   as goals.
3. A recorded game can be watched as its highlights, a short version of the
   match, from the Career screen.

## Decided

- **The GIF save goes in the replay viewer.** A GIF is captured from the drawn
  3D world, so the Career screen, which has none, can only be a way into the
  viewer.
- **The intermission may run longer than 20 s** when there is more to show.
- **The skip stays a unanimous vote.** If the longer break wears thin, each vote
  shortens it (*Later*).

## What exists

| Piece | Today |
|---|---|
| `HighlightStore` | Every highlight's clip, in memory, gone when the match world is |
| `PostGameReplayDriver` | Plays a list of clips on the hard cam; both reels |
| `GoalReplayDriver.replay_clip` | Airs a stored goal as the full cinematic |
| `HighlightClipExporter`, `HighlightGifPicker` | The post-game screen's "Save GIF" |
| `.mreplay` | Every lobby match on disk (20 kept by default), with goals, checks and their force, and puck contacts as events |
| `ReplayViewer`, `FileReplayDriver` | Plays the file with seek, speed and jump-to-goal |

Two limits shape the plan:

- **A recording only opens in a build with its `FORMAT_VERSION`.** An update that
  changes the snapshot layout makes older games unwatchable, so a GIF is how a
  goal is kept for good. This plan adds event kinds only, which old readers skip,
  so it needs no bump and costs nobody their recordings.
- **Reels pose the live skaters.** Whatever plays in a match has to give them
  back.

## Phase 1: save a goal's GIF from the viewer

Works on every recording that opens today.

**For the player.** *Save goal GIF* in the viewer's menu and a button on the
transport bar open the picker the post-game screen uses, listing the game's
goals. Picking one airs it as the goal cinematic, wipe and slow motion included,
and saves it. The viewer then returns to where it was, paused or playing as it
was. Escape cancels.

**Building the clip.** A new `ReplayFileClips` turns the file's frames and events
into the dictionary `replay_clip` takes: the frames of
`GoalReplayDriver.CLIP_DURATION` up to the goal plus `POST_GOAL_TAIL`, the events
in that window, the scoring team and the goal it scored on. The goal's moment is
the first `GOAL_CELEBRATION` frame, not the goal event's stamp, which a client
estimates. The window never reaches back across a recording gap or a faceoff
reset.

**Making the cinematic run in the viewer.** `GoalReplayDriver` assumes a match in
three places:

- It takes a `PlayerRegistry`; the viewer has a dictionary of records. It should
  take the records, as `ReplayPlaybackEngine` already does.
- `stop()` turns replay mode off. The viewer lives in replay mode, so the driver
  must put back what it found.
- `ReplayLiveSimHold.release` clears the puck's hold. The viewer's puck is always
  held, so the viewer's side (`ReplayHighlightSaver`) takes the hold back.

The viewer pauses `FileReplayDriver` and seeks it to the clip first, which
rebuilds the roster as it stood at that goal, then seeks back afterwards.

**Tests.** The clip built from a synthetic file (window, goal moment, a goal soon
after a faceoff, a file ending on the goal); the hold and replay mode restored to
a "held" start; playback position and pause state unchanged after a save and
after a cancel.

## Phase 2: decide what a highlight is

Early, because a game can only be cut to its saves if they were recorded.

**The rule** is `HighlightRules` (`Scripts/domain/rules/`), pure and shared by the
reels and the viewer:

- **A save** ranks by the shot's xG. `ShotEvent.xg` is already priced at release
  against the real goalie's position, so it says how likely that shot was to go
  in. Puck speed does not: a hard shot from the point is routine.
- **A hit** ranks by its force, with one that laid the man out above one that did
  not. A stumble to a knee is not being laid out.
- **A goal** always counts.
- **One play is one highlight.** A save or hit inside a goal's clip is dropped,
  and overlapping ones keep the higher ranked.

The two bars are set by measuring all-bot matches at 3v3 and 5v5, aiming at about
two saves a period and only the odd hit, then by playtest. Measured over nine
periods, before the "one play" rule: a save counts from an xG of 0.14 (2.3 a
period at 3v3, 1.5 at 5v5), a hit from the force of a man at top speed into one
standing still (`HighlightRules.HIT_MIN_FORCE`), or any that laid its man out.
`.claude/hooks/measure-highlights.sh` counts them.

**The record** is a `highlight` replay event carrying its type, who, the team and
the xG or force. The host raises it as the save or hit happens, through
`GameManager._record_replay_audio_event`, which already puts an event in the
host's recorder and file and mirrors it to every peer's. No new RPC. A save whose
rebound goes in is not retracted; the "one play" rule drops it on reading. A hit
is recorded up to 0.25 s late, once it is known whether he was laid out, and carries
how long ago the contact was.

**Tests.** Ranking, both bars, the overlap rules, and the event's round trip
through a file.

## Phase 3: the reels

**Capture.** `HighlightStore` holds goals, saves and hits. On a `highlight` event
each peer waits for the tail, then cuts the clip from its own recorder
(`HighlightCapture`): a save from 3.5 s before to 1.5 s after, a hit from 2.5 s
before to 1 s after (long enough to see him land). A whistle, horn or goal closes the clip early
with what it has. When the store is full, the lowest-ranked save or hit goes
first and goals last.

**Presentation.** Clips play in game order on the reel's hard cam, which is on the man hit for a
hit and on the puck otherwise (`HighlightShot`). The caption
names the goalie and the shooter for a save, the hitter and the man hit for a hit.
The strings go through the locale file.

**Intermission length.** The break lasts as long as its reel, between 20 s and a
cap of 60 s:

- Every goal of the period is in. Saves and hits are added best first while they
  fit under the cap. Goals alone may run past it.
- A reel shorter than the minimum loops, as today.
- The skate-off keeps its budget from the 20 s minimum.

**Every peer needs the same length**, and a late joiner's store is short, so the
host picks the list as the settle beat ends and sends it with the duration in one
reliable RPC, just before the replay-mode one. A client plays the clips it has,
and raises its countdown from that message rather than from the constant. This
changes the wire, so `PROTOCOL_VERSION` goes up;
`Scripts/networking/CLAUDE.md` applies.

**Post-game** loops every stored highlight behind the final score.

**A goalless period** gets a reel only with at least two highlights, and is the
ice crew's otherwise.

**Tests.** The pick under the cap (many goals, none, exact fit), eviction order,
clips cut short by a horn or a goal, a client missing a clip.
`stage-net.sh break <preset>` plays a break over a link and prints each side's.

## Phase 4: watch a recorded game's highlights

**Career.** A game's card gets *Highlights* beside *Watch*, opening the viewer in
highlights mode.

**In the viewer**, highlights mode is a switch on the transport bar, the L key and
a line in the menu, which is the pad's way to it.
`FileReplayDriver` is given the list of clip windows and, at the end of one, seeks
to the next behind the Mitts wipe. The scorebug stays up, so score and clock tell
the story between clips. The jump-to-goal keys step through highlights while it is
on, and turning it off carries on from that moment in the full game. The timeline
marks saves and hits in both modes, smaller than the goals' crests.

**Older recordings** have no `highlight` events. They show their goals and big
hits, which are already in the file, and no saves.

**Tests.** Windows for a whole file, stepping both ways, the end of the last clip,
a roster change between two clips, and an older file.

## Phase 5: GIFs of saves and hits

The picker lists highlights rather than goals, on the post-game screen and in the
viewer. `GoalReplayDriver` needs a version of its cinematic for a play with no
goal: slow motion around the save or the contact, on the hard cam for a hit and
the net cam for a save. Files are named for the type (`goal_`, `save_`, `hit_`).
The slow motion and the net are `HighlightCinematicRules`; a hit's hard cam is on
the man hit and closes in on him, since the puck can be yards away by the contact and
from the hard cam's usual width a check is too small to read in a GIF.

## Later, not in this plan

- **Votes that shorten the break.** Each skip vote cuts the time left in
  proportion to the share of players who have voted. The host's vote tally already
  reaches every client, so nothing new goes on the wire.
- **Penalty announcements.** A referee drawn in a broadcast graphic, as the three
  stars are (`FigureStage`), giving the foul's signal, with a short replay of the
  foul. On a delayed call the foul can leave the 18 s recorder before the whistle,
  so its clip has to be cut when the foul happens; Phase 3's capture does that.
- **Officials on the ice.** Not planned: a cost every frame, and skating that has
  to stay out of the play.
