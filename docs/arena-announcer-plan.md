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

> `Blueberry goal.` · `Scored by,` · `number nineteen.` ·
> `Assisted by,` · `number twelve,` · `and,` · `number eighty-eight.`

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

Everyone, by jersey number alone (the user's decision, 2026-12-27). People's
names are free text and cannot be recorded; the bundled bots' could be, but
naming only them would treat bots better than people. Every number from 0 to 99
is recorded, so he can call anyone, a host's own bots included. Two teammates
can wear the same number; the HUD, which shows names, settles which.

If any piece of a line is missing on disk the whole line is skipped; he never
says half a sentence. The game can therefore ship with a partial recording.

## What he says, and when

| Moment | Line | Window it has to fit |
|---|---|---|
| Goal: the call | "Blueberry GOAL!" and no more | The celebration, `GOAL_CELEBRATION_DURATION`, 2.5 s |
| Goal: the announcement | team, scorer, assists | Over live play, once the puck is dropped and the organ is done |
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

**A goal is announced twice** (the user's decision, 2026-12-27). The call goes
out in the celebration, over the horn and the cheer. The details wait until play
is under way again and the organ has finished, because arenas commonly announce
a goal over live play. The home team's song is about 5.3 s and the skate-in and
countdown about 4 s, so the announcement starts a second or two after the drop.

- He waits on both: a live-play phase, and `ArenaOrgan.is_playing()` false.
- A whistle does not cut him off. Another goal does, and an announcement still
  waiting when the next goal goes in is dropped.
- An overtime winner has no restart. Its announcement plays under the winners'
  celebration in place of the final score, which will not fit beside it.
- The goal replay sounds the crowd again at its goal frame; he does not repeat
  the call there.

**The minor's length is never read out.** It is a tenth of the period (24 s in
a four-minute one), so "two minutes for boarding" would contradict the HUD. He
says "a minor penalty, for boarding".

**No calls for icing, offside, hits or saves.** The whistle, the toast and the
crowd have those.

**Home and away.** In the celebration the home team gets the big read and the
visitors the flat one. The announcement opens with the flat read for both, so it
needs no clips of its own. Every team can be either, so each has both.

### When lines collide

One line at a time. The goal call outranks everything and cuts in. After it come
the goal announcement, then a penalty, then the rest; these wait their turn. A
line that has not started within a few seconds of its moment is dropped, because
old news is worse than silence; the goal announcement alone keeps until play
resumes. Pause freezes him
and a match reset stops him, as with the organ.

## Building it

It mirrors the organ, which already has this shape.

| Piece | Where | What |
|---|---|---|
| `AnnouncerRules` | `Scripts/domain/rules/` | Pure: a moment plus facts → the ordered clip ids, with held or final chosen; priority and staleness |
| `ArenaAnnouncer` | `Scripts/game/` | Listens to `GameManager`, asks the rules, plays the clips in order. Added by `game_scene.gd` beside `ArenaOrgan`, so not in tutorials or drills |
| "Announcer" bus | `SoundManager` | High- and low-pass, light distortion, slap delay, reverb |
| Volume slider | `PlayerPrefs`, `audio_tab.gd` | His own, as the organ has |
| Ducking | Crowd bus, if any | A compressor side-chained to the Announcer bus, so no ducking code. Never on Arena, which carries the horn |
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
  line can do without it. With nobody to name there is no announcement: the
  call has already said it.
- `penalty_called` fires when the arm goes up and `penalty_whistled` when play
  stops. He holds the call until the whistle, and there can be more than one.
- `skater_left_box` also fires for a man let out by a goal or the horn. Full
  strength is announced only in live play with the sides even.
- The three stars land half a second apart, too fast to read three. He calls
  only the first unless that reveal is slowed down.
- `normalize_sfx.py` levels each file on its own, which would flatten the big
  read against the flat one. The slicer levels each kind of read to its own
  target.

### Tests

Every clip a line can ask for is in the script's list; every number and
every team has its clips; a line ends on a final reading and has
none before its sentence ends; a missing clip drops the line; the priority
order; and, once recorded, the longest line of each kind against its window.

## Phases

1. **Pilot.** The user records the 10 pilot clips (a phone will do). Claude
   builds the bus and an offline mix of three goals: the call over the horn and
   cheer, then the announcement over live play. **This decides whether the idea works before the other 350-odd clips
   are recorded.**
2. **Goals.** Rules, announcer, slider, slicer, peer ids on the goal, tests;
   session 1. The feature is worth shipping here.
3. **Penalties and strength.** Session 2.
4. **The rest of the night.** Welcome, last minute, overtime, final, first
   star; session 3.
5. **Color.** Sponsor reads and house notices; session 4.

## What the pilot measured

Nine clips cut into a home goal and two announcements, played through the
game's own buses with its horn, cheer, organ and murmur (2026-12-27). Whether it
sounds right is the user's to judge; these are the settings it was made with.

- **The horn never dips for him** (the user's decision): in a real building the
  call is made over the horn. The first mix ducked the whole Arena bus, and it
  read as the horn fading out.
- **The call has to be loud to survive that.** With the horn at full level,
  speech recognition loses it at its first level, half catches it 6 dB up, and
  reads it 6 dB up with the crowd alone (not the horn) ducked: threshold
  -28 dB, ratio 3, attack 20 ms, release 350 ms.
- **The announcement is easy to miss, on purpose** (the user's decision): 8 dB
  under the level it was first mixed at.
- **His own voice, unaltered.** Pitching it down 10% with more echo was tried
  and rejected.
- **Bus, in order:** high-pass 220 Hz, low-pass 5200 Hz, compressor (-20 dB,
  4:1, +6 dB), light distortion (0.08), slap echoes at 95 and 170 ms, reverb
  (room 0.8, dry 0.85, wet 0.22), +11 dB of gain. The big read goes in 9 dB
  hotter than the flat ones.
- **Gaps:** 0.4 s after a sentence, about 0.1 s inside one.
- **Clips do need levelling.** Read in one sitting they still varied by 6 dB.
  The slicer evens out the flat reads, and the big reads to a level of their own.

## Decisions for the user

| Question | Recommendation |
|---|---|
| Straight or funny? | Dead straight in play; the jokes stay in the sponsor reads. "Pomegranate penalty" is funny because he means it. |
| Peer ids on the goal message (protocol bump)? | Yes. |
| Other languages? | English only for now; the HUD carries every fact in both languages. |
| More than one voice? | No. One building, one announcer. |
