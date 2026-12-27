# Arena announcer — design plan

Status: **proposed; nothing built.** The lines to record are in
`docs/arena-announcer-script.md`.

The building gets a public address announcer: the voice that says who scored,
who is in the box and that there is a minute left. He is the arena's, like the
organist and the crowd, not a broadcast commentator. He speaks at stoppages,
states facts, and works for the home team.

That choice is what makes one amateur-recorded voice enough. Play-by-play needs
thousands of lines, has to react inside a second and wears out in an evening. A
PA voice is expected to be formulaic, slow, and smeared by a big room.

## How it works

Each sentence is built from recorded pieces:

> `Blueberry GOAL!` · `Scored by,` · `number nineteen,` · `Foley.` ·
> `Assisted by,` · `number twelve,` · `Carr.`

Three things keep the joins from being heard:

1. **Splice only where he would pause.** Every piece is a whole phrase.
   "Number nineteen" is one recording, never "number" + "nineteen" or
   "ninety" + "nine".
2. **Two readings of anything that can sit mid-sentence or end it.** *Held*
   (the pitch stays up: more is coming) and *final* (it falls). Using one
   reading for both is what makes stitched speech sound like a phone menu.
3. **The room.** Clips are recorded dry; the reverb, slap echo and horn-speaker
   tone are effects on the bus, so one continuous tail runs across the joins.

### Who he names

- **Bots by number and name.** The bundled roster is 30 bots with 30 distinct
  surnames, so every one can be recorded.
- **People by number alone.** Names are free text. "Number eighty-eight" works
  for anyone, and every number from 0 to 99 is recorded.
- A custom bot from a host's own `user://bot_identities.json`, or an unrecorded
  one, is called by number like a person.

If any piece of a line is missing on disk the whole line is skipped; he never
says half a sentence. The game can therefore ship with a partial recording.

## What he says, and when

| Moment | Line | Window it has to fit |
|---|---|---|
| Goal | team, scorer, assists | Starts as the goal replay takes over; may run on through the skate-in |
| Penalty (5v5, NHL rules) | team, man, foul, then who is on the power play | The stoppage: 2 s of countdown plus up to about 3.4 s of skate-in; may run on over the draw |
| Penalty shot (3v3) | team, shooter | The set-up |
| Fight | both men to the box | The whistle to the draw |
| Box empties, teams even | team at full strength | Over live play |
| A minute left | period | Over live play; not in periods under two minutes |
| Opening faceoff | welcomes the home team | `PREGAME_INTRO_DURATION`, 8 s |
| Overtime | sudden death | The period intro, 4 s |
| Final | the score | `FINAL_CELEBRATION_S`, 7.2 s |
| End-of-game screen | the first star | As his card lands |
| Intermission | a sponsor read or a house notice | About 18 s |

**Why the goal waits for the replay.** The first 2.5 s belong to the horn and
the cheer, and at the skate-in the home team's organ song plays. The replay
between them has only the crowd's murmur until its own goal frame. Replays vary
in length and can be voted away, so the line keeps playing into the skate-in
with the organ ducked under it. This is a change of feel to judge by ear.

**The minor's length is never read out.** It is a tenth of the period (24 s in
a four-minute one), so "two minutes for boarding" would contradict the HUD. He
says "a minor penalty, for boarding".

**No calls for icing, offside, hits or saves.** The whistle, the toast and the
crowd have those.

**Home and away.** The home goal gets the big read, the visitors' the flat one.
Every team can be either, so each has both.

### When lines collide

One line at a time. Goal outranks penalty, which outranks the rest. A goal cuts
in on a lesser line; anything else waits, and is dropped if it has not started
within a few seconds, because old news is worse than silence. Pause freezes him
and a match reset stops him, as with the organ.

## Building it

It mirrors the organ, which already has this shape.

| Piece | Where | What |
|---|---|---|
| `AnnouncerRules` | `Scripts/domain/rules/` | Pure: a moment plus facts → the ordered clip ids, with held or final chosen; priority and staleness |
| `ArenaAnnouncer` | `Scripts/game/` | Listens to `GameManager`, asks the rules, plays the clips in order. Added by `game_scene.gd` beside `ArenaOrgan`, so not in tutorials or drills |
| "Announcer" bus | `SoundManager` | High- and low-pass, light distortion, slap delay, reverb |
| Volume slider | `PlayerPrefs`, `audio_tab.gd` | His own, as the organ has |
| Ducking | Organ and Crowd buses | A compressor on each, side-chained to the Announcer bus, so no ducking code. To prove in the pilot |
| Clips | `Sounds/announcer/` | Mono ogg, named by clip id |
| Slicer | `tools/slice_announcer.py` | One long recording → named clips |

### On the wire

Every peer runs its own announcer and picks its own takes, as with the organ.
One gap: `goal_scored` and `notify_goal` carry the scorer and assists as
**names**. Two people can share a name, and the announcer needs a number, so
these should carry peer ids as well. That changes an RPC's arguments: a
`PROTOCOL_VERSION` bump and an entry in `docs/protocol-history.md`. Penalties
and fights already send peer ids.

### Traps

- An own goal can have no scorer to credit. "Scored by" is its own clip so the
  line can stop at "Blueberry goal."
- `penalty_called` fires when the arm goes up and `penalty_whistled` when play
  stops. He holds the call until the whistle, and there can be more than one.
- `skater_left_box` also fires for a man let out by a goal or the horn. Full
  strength is announced only in live play with the sides even.
- The three stars land half a second apart, too fast to read three. He calls
  only the first unless that reveal is slowed down.
- `normalize_sfx.py` levels each file on its own, which would flatten the big
  read against the flat one. The slicer sets one gain for a whole session.

### Tests

Every clip a line can ask for is in the script's list; every bundled bot
surname and every team has its clips; a line ends on a final reading and has
none before its sentence ends; a missing clip drops the line; the priority
order; and, once recorded, the longest line of each kind against its window.

## Phases

1. **Pilot.** The user records the 14 pilot clips (a phone will do). Claude
   builds the bus and an offline mix of three goal lines, with and without the
   crowd and organ. **This decides whether the idea works before 400 clips are
   recorded.**
2. **Goals.** Rules, announcer, slider, slicer, peer ids on the goal, tests;
   session 1. The feature is worth shipping here.
3. **Penalties and strength.** Session 2.
4. **The rest of the night.** Welcome, last minute, overtime, final, first
   star; session 3.
5. **Color.** Sponsor reads and house notices; session 4.

## Decisions for the user

| Question | Recommendation |
|---|---|
| Straight or funny? | Dead straight in play; the jokes stay in the sponsor reads. "Pomegranate penalty" is funny because he means it. |
| Goal line over the replay, or at the skate-in? | Over the replay. |
| Peer ids on the goal message (protocol bump)? | Yes. |
| Other languages? | English only for now; the HUD carries every fact in both languages. |
| More than one voice? | No. One building, one announcer. |
