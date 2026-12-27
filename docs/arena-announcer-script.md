# Arena announcer — recording script

What to record for `docs/arena-announcer-plan.md`: 428 clips over four
sessions, plus a 14-clip pilot to do first. Each session is a usable release on
its own, so stopping after any of them is fine.

| | Clips | Gives you |
|---|---|---|
| Pilot | 14 (re-recorded in session 1) | Proof that it works |
| Session 1 | 292 | Every goal call |
| Session 2 | 56 | Penalties, power plays, penalty shots, fights |
| Session 3 | 56 | Welcome, last minute, overtime, final score, first star |
| Session 4 | 24 | Sponsor reads and house notices |

## The voice

Slow, low and certain. He has done this for thirty years. Not a hype man, not a
commentator. Stretch the vowels a little and leave air after commas; most people
need to go slower than feels natural.

| Mark | Reading |
|---|---|
| **held** | Ends on a comma. The pitch stays up, as if the next words are coming |
| **final** | Ends on a full stop. The pitch falls and he is done |
| **big** | The home goal, called over the horn. Projected, the last word stretched: "GOOOAL!" Under 2 seconds |
| **flat** | The visitors' goal, and the start of every full announcement. Even and correct, not gloomy |

## Recording

- **Dry and close.** A soft room (a closet of clothes beats a tiled office), a
  hand's width from the mic and slightly off to one side. The arena's echo is
  added in the game and room echo cannot be taken out.
- Mono WAV, 48 kHz, 24-bit if possible. No noise reduction, compression or EQ.
- Loudest line peaking around -6 dB. **Never change the gain, the mic or your
  distance within a session**; the big read should come out louder than the
  flat one.
- One file per block below, read in order, with **a full second of silence**
  between clips. The slicer cuts on the silence.
- Fluffed it? Pause and say the clip again. Note which one, and the bad take
  comes out when the cuts are checked.
- Start each file with ten seconds of silence, for the room's noise.
- Do each session in one sitting if you can, with water and breaks. A voice
  sounds different the next day. Do the big reads last; they cost the most.
- Read the clip only, not its id.

## Pilot

Read these 14 in the voice.

| Id | Read | How |
|---|---|---|
| `goal_big_BLU` | Blueberry GOAL! | big |
| `goal_flat_LEM` | Lemon goal. | flat |
| `scored_by` | Scored by, | held |
| `assisted_by` | Assisted by, | held |
| `and` | and, | held |
| `unassisted` | Unassisted. | final |
| `num_19_held` | Number nineteen, | held |
| `num_19_final` | Number nineteen. | final |
| `num_12_held` | Number twelve, | held |
| `num_88_final` | Number eighty-eight. | final |
| `name_foley_held` | Foley, | held |
| `name_foley_final` | Foley. | final |
| `name_carr_held` | Carr, | held |
| `name_carr_final` | Carr. | final |

A goal is spoken twice: a short call in the celebration, then the full
announcement once play has restarted. The pilot clips make:

- **In the celebration:** Blueberry GOAL!
- **Over live play:** Lemon goal. Scored by, number nineteen, Foley. Assisted
  by, number twelve, Carr.
- **Over live play:** Lemon goal. Scored by, number eighty-eight. Unassisted.

## Session 1 — goals (292)

### 1A. Numbers, held (100) — `num_NN_held`

"Number zero," "Number one," … "Number ninety-nine," every number from 0 to 99,
each ending **held**.

### 1B. Numbers, final (100) — `num_NN_final`

The same hundred again, each ending **final**.

Read down the list rather than chanting it: picture a player for each one, or
the pitch starts to follow a tune.

### 1C. Bot names (60) — `name_<name>_held`, `name_<name>_final`

Each name twice in a row: **held**, then **final**. They are your players, so
settle how each is said before you start and stick to it. The suggestions are
guesses from the spelling.

| Name | Suggested | Name | Suggested | Name | Suggested |
|---|---|---|---|---|---|
| Berg | BERG | Kovac | KOH-vach | Renz | RENZ |
| Boyd | BOYD | Krol | KROLL | Res | REZ |
| Brandt | BRANT | Lavoie | lav-WAH | Roux | ROO |
| Carr | CAR | Lind | LIND | Salo | SAH-lo |
| Cobb | COB | Marsh | MARSH | Stam | STAHM |
| Dahl | DOLL | Mauer | MOW-er | Tesar | TESS-ar |
| Duval | doo-VAL | Nagy | NAHJ | Vasko | VASS-ko |
| Ferro | FAIR-oh | Pohl | POLE | Vogel | VOH-gull |
| Foley | FOH-lee | Pruitt | PROO-it | Voss | VOSS |
| Halloran | HAL-er-an | Quill | QUILL | Rask | RASK |

### 1D. Joining words (8)

Two takes of each, not quite alike.

| Id | Read | How |
|---|---|---|
| `scored_by_01`, `_02` | Scored by, | held |
| `assisted_by_01`, `_02` | Assisted by, | held |
| `and_01`, `_02` | and, | held |
| `unassisted_01`, `_02` | Unassisted. | final |

### 1E. Goals, flat (12) — `goal_flat_<TEAM>`

"Pomegranate goal." and so on, **flat**, for each team in this order. The same
order is used for every team block below.

| | | | |
|---|---|---|---|
| POM Pomegranate | BLU Blueberry | PIN Pineapple | LEM Lemon |
| DRG Dragonfruit | LIM Lime | PLM Plum | WAT Watermelon |
| COC Coconut | CHR Cherry | PCH Peach | BLK Blackberry |

### 1F. Goals, big (12) — `goal_big_<TEAM>`

"Pomegranate GOAL!" and so on, **big**. Last, when the voice is warm.

## Session 2 — penalties (56)

| Block | Id | Read | How | Clips |
|---|---|---|---|---|
| 2A | `penalty_<TEAM>` | Blueberry penalty. | final | 12 |
| 2B | `foul_boarding_01`, `_02` | A minor penalty, for boarding. | final | 2 |
| | `foul_interference_01`, `_02` | A minor penalty, for interference. | final | 2 |
| | `foul_roughing_01`, `_02` | A minor penalty, for roughing. | final | 2 |
| 2C | `fight_01` | Both players to the penalty box. For fighting. | final | 1 |
| | `fight_02` | Two to the box. Fighting. | final | 1 |
| 2D | `power_play_<TEAM>` | Lemon, on the power play. | final | 12 |
| 2E | `full_strength_<TEAM>` | Blueberry, at full strength. | final | 12 |
| 2F | `penalty_shot_<TEAM>` | Penalty shot, Blueberry. Taking the shot, | held | 12 |

Assembled: *Blueberry penalty. Number twelve, Carr. A minor penalty, for
boarding. Lemon, on the power play.*

## Session 3 — the rest of the night (56)

| Block | Id | Read | How | Clips |
|---|---|---|---|---|
| 3A | `welcome_<TEAM>` | Ladies and gentlemen… YOUR… Blueberry! | big, under 7 s | 12 |
| 3B | `minute_1` | One minute remaining in the first period. | final | 1 |
| | `minute_2` | One minute remaining in the second period. | final | 1 |
| | `minute_3` | One minute remaining in the third period. | final | 1 |
| | `minute_ot` | One minute remaining in overtime. | final | 1 |
| 3C | `overtime_01` | Sudden death overtime. | final | 1 |
| | `overtime_02` | Overtime. Next goal wins. | final | 1 |
| 3D | `final_score` | Your final score. | final | 1 |
| | `team_<TEAM>` | Blueberry, | held | 12 |
| | `score_00` … `score_20` | Zero. One. Two. … Twenty. | final | 21 |
| 3E | `first_star_01` | Tonight's first star. | final | 1 |
| | `first_star_02` | And your first star of the game. | final | 1 |
| | `name_wall_final` | Wall. | final | 1 |
| | `name_ward_final` | Ward. | final | 1 |

Assembled: *Your final score. Blueberry, four. Lemon, two.*

Wall and Ward are the two goalies, who can be a star but never score.

## Session 4 — sponsors and house notices (24)

Read exactly as seriously as everything else. The sponsors are the ones on the
boards. Rewrite any of these; under ten seconds each is the only rule.

| Id | Read |
|---|---|
| `ad_top_shelf` | Tonight's game is brought to you by Top Shelf Lager. Top Shelf. Where mama keeps it. |
| `ad_slapshot` | Slapshot Auto Group. Big wind-up. Low payments. |
| `ad_glacier` | Glacier Trust Bank. Your money isn't going anywhere fast. |
| `ad_iron_mitts` | Iron Mitts Stick Tape. If you can't stickhandle, it isn't the tape. |
| `ad_northwind` | Northwind Airlines. Now with service to both ends of the ice. |
| `ad_blue_line` | Blue Line Insurance. Don't cross it without us. |
| `ad_cold_snap` | Cold Snap Heating and Air. If you can see your breath, you should have called. |
| `ad_twine_and_tape` | Twine and Tape Pro Shop. New sticks, for the ones you blame. |
| `ad_puckhound` | Puckhound Pizza. Thirty minutes, or it's the third period. |
| `ad_five_hole` | Five Hole Donuts. There's always an opening. |
| `ad_grinder` | Grinder Coffee Roasters. For the fourth line in all of us. |
| `ad_zambowl` | Zambowl Lanes. Fresh sheets, every hour. |
| `ad_crossbar` | Crossbar Hardware. You'll hear the quality. |
| `ad_overtime` | Overtime Energy. Sleep is for the losing team. |
| `house_pucks` | Fans are reminded that pucks may leave the playing surface. Please watch the game. |
| `house_hats` | In the event of a hat trick, please throw only your own hat. |
| `house_glass` | Please do not bang on the glass. The players can hear you, and they have asked. |
| `house_lights` | Would the owner of a green sedan please return to the parking lot. Your lights are on. |
| `house_sedan` | To the owner of the green sedan. Your lights are no longer on. |
| `house_goalie` | Please do not tell the goaltender that it was his fault. He knows. |
| `house_child` | A lost child has been found at guest services. She is enjoying a donut, and is in no hurry. |
| `house_resurfacer` | The ice resurfacer has a top speed of nine miles an hour. Please hold your applause until the turn. |
| `house_fruit` | Outside fruit is not permitted in the building. |
| `house_attendance` | Tonight's attendance is, everyone here. Thank you for coming. |
