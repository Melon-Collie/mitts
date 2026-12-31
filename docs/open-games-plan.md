# Open games: finding and joining public matches

A list of public games to play in, for a player pool small enough that a list of
waiting lobbies is nearly always empty. Games under way are most of what it can
offer, so most of this is about getting into one. Agreed 2026-12-30.

## Decisions

| | |
|---|---|
| What is listed | Custom games set to Public, waiting or under way. |
| Seasons and tournaments | Offline or Friends only. |
| Joining a game under way | Open by default, with a host setting to turn it off. A joiner watches until the next whistle and then takes a bot's seat. |
| Bots games (`StandardGame`) | A "let others join" switch, with joiners taking a bot's seat on either side. Comes with hosting on servers, since a server only admits the players it was started with. |
| A party | The leader picks a game with a seat for everyone and all of them go. |
| Where a public game runs | The host's machine until step 3, then a Mitts server, with the player-hosted fallback. |
| The list itself | Stays on Steam lobbies wherever the match runs. |

## Steps

1. **The Open Games screen.** Built, below.
2. **Dropping in for a bot.** Built, below.
3. **Public games on servers**, and Bots games open to others.
4. **Joining as a party.**

A vs-humans queue can use the second step too: a seat a bot holds in a running
game is a place for someone waiting.

## 1. The screen, as built

The host writes one `OpenGame` to its Steam lobby (`SteamManager.publish_game`):
`LobbyManager` on every change to the lobby, `MatchListing` while the match is
played. It says how many seats a joiner could have **now**, and that is what a row
offers (Join, Watch or Full). A bot's seat counts, because joining takes it: at once
in a lobby, at the next whistle in a match.

The reader (`OpenGame.from_text`) drops a listing no host of the same build would
have written, since anyone can write a Steam lobby's data. Games on other versions
are only counted, at the foot of the list.

The ping is Steam's estimate between the two machines from where each is to its
relays (`SteamManager._location`), so nothing connects to a host to measure it.

**Not run over Steam**: the list, the ping and a join need two accounts.

## 2. Dropping in, as built

`DropInSeats` is the host's: who joined the match under way and is waiting, and
which seats players have left for good. `GameManager` runs its hand-over at every
faceoff's set-up, after the penalties are assessed and before anyone is placed, so
the newcomer is cast into the faceoff with everyone else.

| | |
|---|---|
| The joiner | Watches, told he is in at the next whistle. A seat already empty is his at once. |
| Whose seat | The side with fewer humans, then the position he likes to play (`DropInRules`). |
| A bot in the box, or called | Keeps his seat until the penalty is paid. Nobody changes at a penalty shot. |
| Still loading at the whistle | Waits for the next one (`NetworkManager.has_loaded_match`). |
| Where he comes on | From his bench, skating in to the faceoff. |
| Leaving for good | 60 s after a drop, at once for a kick, and at once if the game is over. A bot takes the seat at the next whistle if nobody waiting has. |
| The host's setting | "Late joiners" in a custom game's settings, on by default. Off, newcomers watch; somebody who already played in the match may come back. |
| Moving to spectators | Leaves the seat empty, for him to come back to. |
| Seasons and tournaments | A joiner watches, as before. A bot does fill in for somebody who left. |
| A standard game against bots | A friend who joins takes a seat on the party's side. Step 3 opens the other. |
| A server's match | Nobody new is let in and seats are kept all match, so none of this runs. |

`stage-net.sh drop-in` plays it over loopback: a client joins a match full of bots,
takes a seat at the whistle and leaves. **Not run over Steam.**
