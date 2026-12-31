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
| Bots games (`StandardGame`) | A "let others join" switch, with joiners taking a bot's seat on either side. |
| A party | The leader picks a game with a seat for everyone and all of them go. |
| Where a public game runs | A Mitts server, or the host's machine when there is none. |
| The list itself | Stays on Steam lobbies wherever the match runs. |

## Steps

1. **The Open Games screen.** Built, below.
2. **Dropping in for a bot.** Built, below.
3. **Public games on servers**, and Bots games open to others. Built, below.
4. **Joining as a party.** Built, below.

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
| A standard game against bots | A friend who joins takes a seat on the party's side; with "Let others join" on, either (§3). |
| A server's match | The same if it is open (§3). A closed one lets nobody new in and keeps seats all match. |

`stage-net.sh drop-in` plays it over loopback: a client joins a match full of bots,
takes a seat at the whistle and leaves. **Not run over Steam.**

## 3. Public games on servers, as built

A server's match is one of two kinds, by `open` in its `MatchConfig`. Closed is for
the players it names and nobody else, with seats kept all match. Open lets anyone in
once it is under way, and §2 runs on it as it does on a player's machine.

**What is open.** A bots game with "Let others join" on (its default), with joiners on
either side, and a custom game set to Public. A friends-only custom game is played on
the host's machine, and so is a season or a tournament.

**The listing is written by a player.** A server has no Steam. It sends its players the
`OpenGame` it would have published each time that changes (`NetworkManager.send_listing`),
and whichever of them owns the Steam lobby writes it there (`PartyTransport.list`), so
the job passes on with the lobby. Beside it goes the server's address
(`LOBBY_KEY_SERVER`), which tells a reader to connect there and not to the lobby's
owner. A reader takes only an address under `edgegap.net`: anyone can write a lobby's
data. A leader who came alone has no lobby until there is a game to list.

**Two ways in**, both `PartyTrip`'s.

| | |
|---|---|
| From Open Games (`visit`) | Straight to the address, never joining the Steam lobby, so he is not in the party and leaves to his own free play. |
| From a friend's invite | Into the Steam lobby, then to the address. He is in the party and goes home with it. |

**The leader leaving** takes home the players the config names. The match plays on for
anyone else, no longer listed. A named player's seat is kept for a minute and then goes
to a bot; he can come back as anyone can.

**The leader can put a player out** from Change Position, by asking the server, which
does not let him back in.

**With no server to be had**, the same game is played on the leader's machine and
listed from there, the bots game included.

**A custom game's people.** The config names everyone in the lobby with his seat, those
who came to watch, and what the host changed about each side. A lobby with a player who
has no SteamID stays on the host's machine. After the game everyone who was in the
lobby goes back to the leader's free play, not to the lobby.

**What it does not do.** The ping shown is to the leader, which is where the server was
placed. SteamIDs are taken on trust, and a public address makes that matter more: a
stranger could give a player's SteamID and take over his seat.

`stage-net.sh server-open` and `server-remove` run it over loopback with a real server
process: a stranger joins from the listing, and either plays on after the leader has gone
or is put out and refused. A file stands in for the Steam lobby. **Not run over Steam or
Edgegap**: the list, an invite into a game on a server, and the lobby made for a leader
alone.

## 4. Joining as a party, as built

The leader picks a game and everyone goes. Open Games offers a party only the games
with a bot's seat or an empty one for each of them, those first, and never to watch.

| The game | What the party does |
|---|---|
| On a server | Goes to the address together as visitors (`PartyTrip.visit`), keeping its own Steam lobby, and comes home to its own leader. |
| On somebody's machine, a lobby waiting to start included | Everyone moves into that host's Steam lobby. They are in his party from then on and the old one is over. |

**A visiting leader takes his party home by going.** The server answers only to the
leader its config names, so his friends watch their own lobby instead: he marks it when
he goes to the server and clears it when he is home again
(`PartyTrip._follow_leader_home`).

**What it does not do.** The seats are not held while the party connects, so a game that
fills in between leaves somebody watching. A joiner goes to the side with fewer humans,
so friends can land on opposite sides; Change Position moves them if there is an empty
seat.

`stage-net.sh server-visit` runs it over loopback with four processes: a leader at his
own open game on a real server, and two friends who join it and go home. **Not run over
Steam**, and moving a party into a host's Steam lobby has not been run at all.
