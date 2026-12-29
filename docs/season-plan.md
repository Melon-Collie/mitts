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
| Stats in simulated games | **Only the credit is simulated.** The score stays an even coin; `SimulatedBox` then shares it out among the two clubs' rosters, each lineup slot getting what its bot gets in a match the bots play. |
| Who leads the league | **A form a player, a season.** The bots share one skill, so each is given a scoring touch for the season (`SimulatedBox.FORM_SPREAD`), and somebody stands out. |
| Playoff stats | **A book of their own**, as in the league. |
| What a guest sees | **The same tabs, turned on their own**, drawn from the host's season. Starting the game is the host's; a guest readies up. |
| Replays | **From the schedule**: a game whose replay is on this machine opens it, and the way back is the season's lobby. The saved season's recordings are spared the purge, and do not count toward its limit, until another season replaces it. |
| Saves from before stats | **Their simulated games get numbers** as they load; the games the player played have only their score. |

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
- The lobby of a season is a `SeasonHub`: tabs for its home (the next game, the
  leaders, the last round), the table, the stats, the schedule, the bracket once
  there is one, and the lobby's own rosters. The bar below stays up on every tab,
  and its button starts the next game by name.
- `SeasonState.stats` and `playoff_stats` are `SeasonStatBook`s: a
  `SeasonStatLine` a player, by a key that outlives his name (a bot's club and
  name, a friend's Steam ID, the save's owner). Everything shown is worked out
  from those counts in `SeasonStatRules`; a team's line is the sum of its men's,
  with its shots and goals off its goalie's, who plays every minute.
- A game played gives its lines through `SeasonBox`, a simulated one through
  `SimulatedBox`. Its rates are measured: `rate-clubs.sh`'s logs through
  `tools/box_rate_report.py`.

## Not in the first version

- **Clubs of different strength**, for the reasons in `docs/tournament-plan.md`.
- **Playoff series**, and a playoff field of another size.
- **Skipping or simulating one of the player's own games.**
