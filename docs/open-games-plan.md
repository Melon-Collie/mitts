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
2. **Dropping in for a bot.** The whistle hand-over, the host's setting, and a bot
   taking the seat of a player who has left for good.
3. **Public games on servers**, and Bots games open to others.
4. **Joining as a party.**

A vs-humans queue can use the second step too: a seat a bot holds in a running
game is a place for someone waiting.

## 1. The screen, as built

The host writes one `OpenGame` to its Steam lobby (`SteamManager.publish_game`):
`LobbyManager` on every change to the lobby, `MatchListing` while the match is
played. It says how many seats a joiner could have **now**, and that is what a row
offers (Join, Watch or Full). In a lobby a bot's seat counts, because joining takes
it. In a match it does not until step 2, so a match full of bots can only be
watched.

The reader (`OpenGame.from_text`) drops a listing no host of the same build would
have written, since anyone can write a Steam lobby's data. Games on other versions
are only counted, at the foot of the list.

The ping is Steam's estimate between the two machines from where each is to its
relays (`SteamManager._location`), so nothing connects to a host to measure it.

**Not run over Steam**: the list, the ping and a join need two accounts.
