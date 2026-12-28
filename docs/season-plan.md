# Season — design record

Status: **built, awaiting a local playtest; not yet run over Steam.**

A season is a schedule and a table in front of a tournament. The player picks a
club and how many games to play, plays them against the other eleven clubs, and
the top eight of the twelve go into the bracket `docs/tournament-plan.md`
describes. Friends sit on the player's side exactly as they do in a tournament,
and every opponent is a team of bots with its own roster and systems.

## Decided in chat

| Question | Answer |
|---|---|
| Name | **Season mode**, not career: nothing about the player progresses. |
| Friends | **As in a tournament**: they join the lobby and take the player's side. |
| Setup | **As in a tournament**, plus the number of games. |
| Ending | **Playoffs.** |

## Chosen while building

| Question | Answer |
|---|---|
| Lengths | **6, 11, 22 or 44 games** (`SeasonRules.LENGTHS`), 11 by default. 11 is every other club once; 22 and 44 are that two and four times, home and away even over each pair. |
| Playoffs | **The top eight, seeded by the table**, one game a round: the tournament's bracket unchanged. |
| Points | **Two for a win, one for a loss in overtime.** Overtime is always on, so no game is tied. Level clubs are split by wins, goal difference, goals for, then the draw. |
| Games nobody plays | **Even.** Each round's other five are simulated as the player's ends. The clubs' bots all have the one skill, so no club is favored; the systems they play do not weigh in. |
| Missing the playoffs | **Ends the season.** The bracket is played out so the season has a champion. |
| Saves | **Its own**, beside the tournament's, so both can be under way. |
| An abandoned game | **Unplayed, not lost**, as in a tournament. |
| The Cup Winner puck | **Either cup earns it.** |

## How it is put together

- `SeasonState` holds the schedule's seed, the clubs, the results and `cup`, a
  `TournamentState` that carries the player's club, the match settings and the
  tactics from the first day. Its field is empty until the last regular-season
  result seeds it.
- `SeasonRules` derives everything else (the schedule by the circle method, the
  records, the table, whose game is next), so the save holds only scores.
- `TournamentCoordinator` runs both: `active` is the cup in either mode, and
  `season` is null in a plain tournament.
- `LobbySeasonMode` extends `LobbyTournamentMode`, and hands back to it once the
  playoffs begin.

## Not in the first version

- **Player stats and leaders over a season.** Each game posts its usual row to
  the career screen; nothing totals a season's.
- **Clubs of different strength**, for the reasons in `docs/tournament-plan.md`.
- **Playoff series**, and a playoff field of another size.
- **Skipping or simulating one of the player's own games.**
