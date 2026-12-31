# Open games: finding and joining public matches

A list of public games to play in, for a player pool small enough that a list of
waiting lobbies is nearly always empty. Games under way are most of what it can
offer, so most of this is about getting into one. Agreed 2026-12-30.

## Decisions

| | |
|---|---|
| What is listed | Quick Play games, and custom games set to Public, waiting or under way. |
| Seasons and tournaments | Offline or Friends only. |
| Joining a game under way | Open by default, with a host setting to turn it off. A joiner watches until the next whistle and then takes a bot's seat. |
| Quick Play (2026-12-31) | Puts the party in an open game that fits it, or starts one that anyone can join. It replaced Play Bots. |
| Custom games (2026-12-31) | On a server or the host's machine, open or closed. Quick Play can match into an open one. |
| Seasons and tournaments (2026-12-31) | On a server or the host's machine, for the party only. A server by default with friends along, the player's own machine alone. |
| Bots (2026-12-31) | Hold every empty seat of an open game, always. Anyone may move to any bot's seat, on either side, at a whistle. |
| A party | The leader picks a game with a seat for everyone and all of them go. It stays a party of its own there (2026-12-31). |
| A leader who goes (2026-12-31) | The next one in the lobby leads, and everyone regroups in that player's free play. |
| An invite accepted (2026-12-31) | Asked about if there is something to leave. A leader brings everyone or goes alone. |
| Where a public game runs | A Mitts server, or the host's machine when there is none. |
| The list itself | Stays on Steam lobbies wherever the match runs. |

## Steps

1. **The Open Games screen.** Built, below.
2. **Dropping in for a bot.** Built, below.
3. **Public games on servers.** Built, below.
4. **Joining as a party.** Built, below.
5. **Quick Play.** Built, below.
6. **Taking a bot's seat** in Change Position. Built, below.
7. **Where a custom game is played**, and open or closed, as two settings. Built, below.
8. **Seasons and tournaments on a server.** Built, below.
9. **Parties that stay together.** Built, below.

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
| A Quick Play game | Either side. With no Steam to find it on, a friend who joins takes a seat on the party's side. |
| Friends who join together | Share a side while either has room for all of them (`DropInRules.side_for_party`), and one of them waits a whistle for a bot there to leave the box. |
| A server's match | The same if it is open (§3). A closed one lets nobody new in and keeps seats all match. |

`stage-net.sh drop-in` plays it over loopback: a client joins a match full of bots,
takes a seat at the whistle and leaves. **Not run over Steam.**

## 3. Public games on servers, as built

A server's match is one of two kinds, by `open` in its `MatchConfig`. Closed is for
the players it names and nobody else, with seats kept all match. Open lets anyone in
once it is under way, and §2 runs on it as it does on a player's machine.

**What is open.** A Quick Play game and a custom game set to Public. A friends-only custom
game on a server is closed, but lets in a friend with its invite (§7), and so is a
season's or a tournament's (§8).

**The listing is written by a player.** A server has no Steam. It sends its players the
`OpenGame` it would have published each time that changes (`NetworkManager.send_listing`),
and whichever of them owns the Steam lobby writes it there (`PartyTransport.list`), so
the job passes on with the lobby. Beside it goes the server's address
(`LOBBY_KEY_SERVER`), which tells a reader to connect there and not to the lobby's
owner. A reader takes only an address under `edgegap.net`, or a player's SteamID (§4):
anyone can write a lobby's data. A leader who came alone has no lobby until there is a game to list.

**Two ways in**, both `PartyTrip`'s.

| | |
|---|---|
| From Open Games (`go`, as a visit) | Straight to the address, never joining the Steam lobby, so he is not in the party and leaves to his own free play. |
| From a friend's invite | Into the Steam lobby, then to the address. He is in the party and goes home with it. |

**The leader leaving** takes home the players the config names. The match plays on for
anyone else, and one of them lists it from then on (`DedicatedServer._may_list`): under
his party's lobby, or one made for it if he came alone. A named player's seat is kept for a minute and then goes
to a bot; he can come back as anyone can.

**The leader can put a player out** from Change Position, by asking the server, which
does not let him back in.

**With no server to be had**, the same game is played on the leader's machine and
listed from there, a Quick Play game included.

**A custom game's people.** The config names everyone in the lobby with his seat, those
who came to watch, and what the host changed about each side. A lobby with a player who
has no SteamID stays on the host's machine. After the game everyone who was in the
lobby goes back to the leader's free play, not to the lobby.

**What it does not do.** The ping shown is to the leader, which is where the server was
placed. SteamIDs are taken on trust, and a public address makes that matter more: a
stranger could give a player's SteamID and take over his seat.

`stage-net.sh server-open` and `server-remove` run it over loopback with a real server
process: a stranger joins from the listing, and either plays on after the leader has gone
or is put out and refused. Files stand in for the Steam lobbies. **Not run over Steam or
Edgegap**: the list, an invite into a game on a server, and the lobby made for a leader
alone.

## 4. Joining as a party, as built

The leader picks a game and everyone goes. Open Games offers a party only the games
with a bot's seat or an empty one for each of them, those first, and never to watch.

It goes as visitors (`PartyTrip.go`, `visits`), straight to the game's address and never
into its host's Steam lobby, keeping its own. The address (`OpenGame.game_address`) is a
server's `host:port`, or `steam:<SteamID64>` for a player's machine: Steam connects two
players by SteamID, in the same lobby or not. A game's host puts his SteamID on his lobby
(`LOBBY_KEY_HOST`), since Steam names a lobby's owner only to its members. A lobby
waiting to start is visited the same way, and so is the server it then goes to.

**A visiting leader takes his party home by going.** The host answers only to his own
party, so the visitors watch their own lobby instead: its leader marks it on arriving
and clears it when he is home again (`PartyTrip._follow_leader`).

**A host who goes back to free play** takes his own party there and sends the visitors to
theirs (`PartySession.bring_back`). He tells them apart by the lobby each joined from
(`PartySession.is_visitor`). One who ends the game some other way, or crashes, leaves
them to find their own way home, as a server that goes does.

**What it does not do.** The seats are not held while the party connects, so a game that
fills in between leaves somebody watching.

`stage-net.sh server-visit` runs it over loopback with four processes: a leader at his
own open game on a real server, and two friends who join it and go home. `party-visit` is
the same at a game on a player's machine. **Not run over Steam.**

## 5. Quick Play, as built

`QuickPlayPopup` asks for 3v3, 5v5 or either, and how good the bots should be. The
leader's machine asks Steam for the list (`QuickPlaySearch`), picks a game
(`QuickPlayRules`), and takes the party there as Open Games does (§4). With nothing to
join it starts one (`PartySession.start_standard`), on a server if there is one.

| | |
|---|---|
| What fits | The size asked for, NHL rules, 120 ms or less, a side with room for the whole party, and a period still to come unless the next game starts by itself. |
| Among those | The most people, then the nearest. |
| Bot difficulty | Only for a game it starts. Choosing between games by it would split a small pool further. |
| A lobby still waiting | Never: it may not start. |
| A game that is over | Only one whose next game starts by itself. |
| A server that refused the party, or was not there | Skipped until the game is restarted. |

**A Quick Play game goes on** (`goes_on`, in the `MatchConfig` and told to every player).
The end-of-game screen counts 25 s down and the next game starts, with no vote. Leaving
is Return to Free Play, which takes the party home when its leader does it. Bots fill
what is left empty.

**A server is not kept up for nobody.** Such a match has no end of its own, so between
games the server asks whether any player has skated in the last five minutes
(`DedicatedServer._play_on`) and sends everyone home if not.

**What it does not do.** Two parties who ask in the same few seconds each find nothing
and each start a game, because a game is on the list only once it is being played. If the
picked game is lost on the way there, the party is back in free play and has to ask again.

`stage-net.sh server-open` plays a game past its creator's leaving and into the next one,
and `server-visit` seats a party of two. **Not run over Steam**: the search itself, which
needs the real list.

## 6. Taking a bot's seat, as built

Change Position offers a bot's seat on either side next to the empty ones. An empty one
is taken at once, a bot's at the next whistle, with the joiners' (`DropInSeats.ask_for`):
the bot goes, the player moves, and a bot fills the seat he left unless a joiner is there
to have it. Picking it again before the whistle takes it back. The screen stays open and
says whose place is coming.

- Whoever asks first gets it, and the other stays where he is.
- He waits while the bot is in the penalty box, or while he is in it himself.
- Somebody watching who picks a bot's seat gets that one, not the one he would be given.
- A tournament or a season allows the club's own side only.

It is every match's, not only an open one's. `stage-net.sh drop-in` moves a host and a
client.

## 7. Custom games, as built

Two choices beside each other in the lobby's bar, both the host's:

| Who can join (`LobbyVisibilityPicker`) | On a server | On my computer |
|---|---|---|
| Offline | Not offered: it is the player's own | Nobody else |
| Friends | Those in the lobby, and friends they invite | The same |
| Public | Anyone, from Open Games or Quick Play | The same |

Where it is played (`LobbyHostPicker`) is remembered and starts out as a server. With no
server to be had the game is played on the host's computer, whatever was picked.

**A public lobby is always full.** A bot takes every empty seat as it empties, and the
host cannot take one out, so whoever drops in later has a seat to take. A friends-only
lobby's empty seats are the host's to leave empty.

**A friend's invite into a closed game on a server.** The server knows its players by
SteamID and a friend asked along later is not one of them, so the match carries an
`invite_code`, made new for each game. The leader leaves it and the server's address on
the party's Steam lobby (`PartyTransport.let_friends_in`), the friend's machine reads both
on accepting and shows the server the code (`MatchConfig.lets_in`). He then drops in as in
any match (§2), late joiners off included, and goes home with the party. Only a match
under way takes him.

**Quick Play joins one that is public** on the terms it joins any game (§5). A custom game
does not go on by itself, so one in its last period is passed over, and one with late
joiners off has no seat to offer.

**What it does not do.** After a game on a server everyone goes back to the leader's free
play and not to the lobby, where a game on the host's computer returns. The code is only
as private as the lobby: Steam does not list a friends-only one, but its documentation
does not say that somebody who has the lobby's id is kept from reading its data.

`stage-net.sh server-invite` runs the invite over loopback with a real server process,
with files for the Steam lobbies. **Not run over Steam.**

## 8. Seasons and tournaments on a server, as built

The season's or tournament's lobby has the same "On a server / On my computer" choice as
a custom one, without Public. It remembers one answer for playing with friends, which
starts out as a server, and one for playing alone, which starts out as his own computer.
Offline, or with no server to be had, it is played on his computer.

**The save stays the leader's.** A season is too big for a match config, and a server
goes away, so the server only borrows it:

| | |
|---|---|
| The config says `cup` | The server waits for its leader to bring the save, and sends everyone home if he does not within 30 s of the rest. |
| The leader connects | He sends it (`NetworkManager.hand_over_tournament`). The server takes it from him alone, and once: if he drops and comes back, its copy may be ahead of his. |
| The game is played | As a host plays it (`TournamentCoordinator.play_for_leader`), with everyone kept to the club's side and the result recorded with its stats. The server never stores it. |
| Each change | Goes to everyone as a host's does (`sync_tournament`). The leader's machine stores it, if it is the one in his save. |

**Afterwards the party is in its lobby**, at the next game, and not in free play. The
leader's machine opens the lobby from his save and the others find it there
(`PartyTrip._open_cup_lobby`). It is also where a trip that never reached its server ends.
Return to Free Play still goes to free play, and a game left that way stays unplayed.

**A friend invited during the game** gets in as in a custom one (§7), and watches: his
seat is a lobby's to give.

**What it does not do.** A result is lost if the leader has gone for good before it
reaches him, and the game is played again.

`stage-net.sh server-season` and `server-cup` play one from the lobby's Start to the next
game's lobby over loopback, with the real backend function and a real server process.
`server-season-leave` has the leader leave in the middle of it.
**Not run over Steam or Edgegap.**

## 9. Parties that stay together, as built

A party is the people in one Steam lobby, wherever they play and whoever leads it.

**Friends can always follow.** Whoever leads a party at somebody else's game keeps the
game's address on the party's lobby, a player alone included, whose lobby is made for it
(`PartyTrip.let_friends_in`). A friend who joins the lobby goes on to the game and takes a
seat as anyone does (§2). Inviting is in the party's own screen, the custom lobby's bar
and the pause menu (`PartySession.invite`). It is off in a match being played offline.

**When the leader goes**, by choice or in a crash, Steam passes the lobby on. Anyone who
loses the connection to his leader looks for whoever leads now (`PartyTrip.take_loss`):

| | |
|---|---|
| The leader is still there | It was only this connection. He is back in the seat being kept for him, without being asked. |
| Somebody else leads now | They host their free play and the rest join it. Both are told. |
| Steam has not noticed yet | They keep trying the old leader for up to a minute, looking again each second. |
| He was put out | He is on his own, and out of the party. |

At a game on a server nothing stops, and the next one leads from there: the lobby, the
listing and the way home are his. The match or lobby the old leader was hosting is over.

**An invite accepted** (`PartyInvites`, `PartyInviteRules`, `InviteDialog`):

| The player is | |
|---|---|
| Alone in free play or practice | Taken straight in. |
| Alone in a lobby or a match | Asked whether to leave it. |
| In somebody's party | Asked whether to leave the party. |
| Leading a party | Asked whether to bring everyone, go alone, or stay. Going alone leaves the party to the next one. |

To bring everyone, the leader writes the friend's lobby on his own (`LOBBY_KEY_SENT_ON`)
and goes; each member reads it there, wherever the party is, and follows.

**What it does not do.** A friend's lobby with no room for the whole party takes as many as
fit, and the rest are left in free play. The question does not say who is asking.

`stage-net.sh party-handover`, `party-visit` and `party-invite` run it over loopback with
three processes, and files for the Steam lobbies. **Not run over Steam**: the invites
themselves, how soon Steam passes on a crashed player's lobby, and a connection between
two players who share no lobby, which its documentation allows.
