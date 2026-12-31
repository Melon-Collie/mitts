# Dedicated servers — design plan

Status: **design agreed in chat, 2026-11-13. Built: the server's launch and its
match config (§8), parties: free play, the custom lobby and standard games
against bots (§9), a party's trip to a server and back (§10), and Edgegap (§11). The
rest is not built.** The rows under *Proposed, not confirmed* were put forward in that chat
and not answered; settle them before the phase that needs them.

Mitts is server-authoritative already: one machine simulates, every other
machine predicts, reconciles and sends lag-compensated claims. Today that
machine is a player's. This plan adds servers the developer runs, so that a
match can be played with nobody at zero ping and nobody able to end it by
leaving, and so that a tester playing alone against bots produces netcode data.
Player hosting stays.

**Hosted** in this document means simulated on a Mitts server. **Player-hosted**
means simulated on a player's machine, as every online match is today.

## Decisions already made

| Question | Answer |
|---|---|
| Who runs the servers | **The developer.** No community server binary. |
| Player hosting | **Stays, first class.** It is a choice, not only a fallback. Free play, the tutorial and drills run on the in-process host regardless. |
| The party | **The base social unit.** Members, each with a position, skating together in free play on the leader's machine. The leader queues it into standard games. It has no rules, bots or team split to set. |
| The custom lobby | **A mode the party enters.** Today's lobby screen: seats across both sides, rules, bots. Leaving returns to the party. Two groups of friends who want to play each other merge into one party and pick sides. |
| Standard games | **Fixed rules, the party on one side.** Two queues: **vs AI**, whose one setting is bot difficulty, and **vs humans**, which has none. |
| Standard rules | **`NHL`, three periods**, and the lobby's other defaults (2026-12-29). A custom lobby still opens on the host's last rules. |
| Team size | **3v3 and 5v5 from day one**, in both queues. |
| Where a custom match runs | The host picks: a Mitts server, which is what it starts out as, or his own machine (`docs/open-games-plan.md`, §7). |
| No server free | **Fall back to player-hosted.** |
| Where a vs-AI match runs | **Hosted, while the game is in testing.** The test pool is under ten people and a hosted solo game is a full client session. Where each kind of match runs is a setting the backend holds, so it can move to the leader's machine later without a client update. |
| A server's life | **One process a match.** It boots from a match config, plays the match, posts its results and exits. It never runs a lobby. |
| What is built first | **Parties, then Edgegap** (changed 2026-12-29; it was hosted vs AI for one tester first). |

### Proposed, not confirmed

| Question | Proposal |
|---|---|
| vs humans when no server is free | The queue waits; it does not fall back. A fallback puts one party's leader at zero ping against strangers. |
| Bots in a vs-humans match | At least one human party a side; empty seats filled evenly by bots at one fixed difficulty. Ten humans at once is rare in a closed beta. How long the queue holds out for humans before filling is unset. |
| Mode choice in a queue | One ticket says 3v3, 5v5 or either, so two modes do not halve a small pool. |
| Seats in a queued 5v5 | In 5v5 the seat is the position. Party members hold distinct positions; the matchmaker seats strangers by the preferred position the join handshake carries, and teammates trade with the existing mid-match slot swap. |
| A friend joining a hosted custom match late | Nobody vouches for them: a hosted custom match is open to anyone. |
| Transport to a server | ENet, direct (§3). |

## 1. What "host" means today

`is_host` is read about 200 times in 22 files and carries three meanings. Only
the first is true of a server.

1. **This machine simulates.** Nearly every read in `game_manager.gd` (82) and
   `network_manager.gd` (63) is this gate and nothing more. A server sets
   `is_host = true` and they are all correct as written.
2. **This machine's player is peer 1.** About a dozen sites:
   `GameManager.on_host_started` spawns a local skater for peer 1,
   `NetworkManager.start_offline` and `apply_local_identity` seed peer 1's
   identity from `PlayerPrefs`, the two loops in
   `_push_lobby_assignments_to_clients` skip peer 1, and `LobbyManager` leaves
   peer 1 out of the ready check.
3. **This player runs the lobby.** All of it is in UI scripts (`LobbyManager`
   25 reads, the pause menu, the settings and slot panels, the rematch votes).
   A server runs no UI, and a client of a server already has `is_host` false, so
   its host-only controls are hidden with no change.

So the work is the second meaning, plus whatever the host does for its own
screen that the match depends on (§7).

`on_host_started` already has the shape a server needs: when peer 1's seat is a
spectator it spawns the world, the other players and the bots, and gives the
host no skater. A server is that branch without the camera.

## 2. The server

**It boots from a match config, not a lobby.** `on_host_started` reads the
roster and rules from `NetworkManager.pending_lobby_slots`,
`pending_bot_slots`, `pending_bot_identities` and `pending_game_config`, which
the lobby screen fills today. A server fills them from the config it was started
with. `LobbyManager` holds the lobby's authority inside a UI script, and none of
that has to move.

**The config names players by SteamID**, since nobody is connected when it is
written: which SteamID sits in which seat, which seats are bots, the rules, the
bot and goalie difficulty, the game id. The host's reconnect reservations
already hold a seat by SteamID and restore a joiner into it
(`GameManager._restore_reserved_player`). Seating from the config is expected to
be that path with the reservations made before anyone has joined; it has not
been tried.

**What the host reads from its own player's preferences** has to come from the
config or a server default instead: `bot_difficulty` and `goalie_difficulty`
(config), `share_gameplay_stats` and `replay_recording_enabled` (server
defaults).

**It reports its own telemetry.** `NetworkSessionReporter` posts one row a peer,
keyed on that peer's `steam_id`, as `host` or `client`, and the `match_health`
view joins them because netcode failures are asymmetric. A server has no Steam
identity. It posts a `server` row: the per-peer input starvation, backlog
drains and overdue pops only the simulating machine measures, and its own tick
health. Without it a hosted match has half its record.

**It can post the match's stats itself**, with a key that never ships in a
client. That is what would make career rows trustworthy; it is not needed for
Phase 1.

## 3. Transport and identity

Online play is Steam P2P: a joiner joins a Steam lobby and connects to its
owner's SteamID (`NetworkManager._on_steam_lobby_joined`). A server box runs no
Steam client.

- **ENet, direct to the server's address** (proposed). The relay exists to get
  through home NAT, and a server has a public address. `SteamMultiplayerPeer`
  is a drop-in `MultiplayerPeer`, so the RPC layer does not care which it is
  given.
- **GodotSteam Server and Steam sockets.** Keeps the relay and hides the
  server's address. It is a separate build from the client's GodotSteam, and a
  Godot forum thread reports `create_host` failing silently with it on 4.6, with
  no resolution. It needs a spike before it is chosen.

`request_join` takes the joiner's SteamID as an argument the client sends. Among
friends that is fine. On a public server, where a career row and a seat key on
it, the server must check a Steam auth ticket instead. A closed beta of known
testers can run without it.

**Hosted data measures a different link.** Prediction, reconcile and lag-comp
telemetry carries over to any transport. Link quality does not: a direct path to
a datacenter never shows the Steam relay clumping the interpolation delay was
sized against (`Scripts/networking/CLAUDE.md`). Player-hosted sessions stay the
source for that.

## 4. The client side

**The Steam lobby stops meaning a game session.** Today
`NetworkManager.attach_online` makes the lobby and the host peer together, and
joining the lobby means connecting to its owner. A party is a Steam lobby that
lasts across matches while the connection under it changes: to the leader's
machine for free play, to a server for a match, back again. If the leader
leaves, Steam passes the lobby to another member and free play restarts there.

**The custom lobby is a match-config builder.** At Start it either starts the
match as it does today or sends its config to the allocator and hands everyone
to the server that comes back. A hosted custom match also needs a leader the
server will take a kick, an end-match and the rematch decision from, named by
SteamID in the config.

## 5. Running them

Sized for a closed beta, and deliberately small.

**The server is a container image**: the headless Linux export, the game pack
and the native kernels. It is built in CI beside the release it matches, since
a server and a client of different builds refuse each other at the join
handshake. A match is one container, started for it and gone when it exits.

**Edgegap first.** One API call starts a container near the players and returns
an address and a UDP port; it is billed by the vCPU-minute and costs nothing
idle, which for a pool under ten is less than any box left running. Its free
trial (one deployment at a time, about 1.5 vCPU, an uptime cap of an hour or
more) covers Phase 1. Puck, a physics hockey game from a studio of this size,
runs its official servers this way beside player hosting. Edgegap's API token
cannot ship in a client, so a Supabase function holds it: the client asks the
function for a match, and the function asks Edgegap.

**A rented box is the fallback**, in central North America (Dallas): the input
lead covers a one-way trip of up to 100 ms (`MAX_ONE_WAY_S`), and from the
middle of the continent both coasts sit well inside it. It is the move if
Edgegap's shared hardware puts noise in the tick, if a month's play passes
what a box costs (about 350 vCPU-hours against a $24 box), or if Edgegap goes
the way Hathora did in May 2026. The same image runs there, with a small
allocator in place of Edgegap's API. Player hosting stays under both, so a host
that is full or gone degrades a match to player-hosted and never to nothing.

**The matchmaker is on Supabase** when the vs-humans queue is built: a queue
table and a function that pairs parties and asks for a server.

**What one match needs** (a 5v5 of ten bots, the worst case, measured in §8):
about 0.9 of a core for the main thread at a tick a frame, 0.65 once a server
skips the mesh nobody sees, plus about 0.2 for the bots' worker thread; about
600 MB of memory; and 16 KB/s of upload a human client
(`docs/performance-findings.md`), so 1.3 Mbps for ten humans. The tick is one
thread, so a core taken by a neighbour is dilated physics for every client in
the match.

## 6. Phases

Each step is playable on its own and the next is built on it.

1. **The server.** A launch mode with nobody on it, and booting from a match
   config. **Built, §8.**
2. **Parties.**
   a. Group free play, and the party into a custom lobby and back. **Built, §9.**
   b. Standard games against bots: the leader picks 3v3 or 5v5 and a bot
      difficulty, everyone's position fills the party's side, bots the rest.
      Player-hosted until step 3 gives it a server. **Built, §9.**
3. **Edgegap.**
   a. A server listens and a party joins it: the server waits for the players
      its config names, seats each by SteamID, and exits when the last has left.
      The transport is there (`NetworkManager.attach_host_transport`,
      `start_client_transport`, ENet over loopback in `stage-net.sh`). The party
      keeps its Steam lobby while its connection moves to the server and back.
      **Built, §10.**
   b. The server's telemetry row. **Built, §10.**
   c. The container image, built and pushed by CI. **Built, §11.**
   d. The Supabase function that asks Edgegap for a match. The leader's client
      asks it, and falls back to player-hosted. **Built, §11.**
4. **Identity.** Steam auth tickets; the server posts career rows.
5. **The vs-humans queue.** The matchmaker, queue tickets, seating.
6. **Hosted custom matches.** The lobby's hand-off, the leader role, late
   joiners. **Built**, ahead of 4 and 5 (`docs/open-games-plan.md`, §3).

`ARCHITECTURE.md` → Decisions records "Authoritative host, no dedicated server".
It is rewritten when step 3 lands.

## 7. The host with nobody on it — as measured

`.claude/hooks/probe-headless-host.sh` opens an offline lobby, seats the host as
a spectator, fills every skater seat with a bot and plays the match headless to
`GAME_OVER` (`tools/headless_host_probe_runner.gd`). Taken 2026-11-13 on a
4-core cloud container, editor (debug) binary, **native kernels not built**, so
every hot kernel ran on its GDScript original:

| match | outcome | tick rate in live play | cores used |
|---|---|---|---|
| 3v3, one 10 s period and overtime | game over, 1–0 | 90.0 Hz | not taken |
| 5v5, three 40 s periods and overtime, frame rate uncapped | game over, 0–1 | 83–89 Hz | 1.18 |
| 5v5, three 25 s periods, capped at 30 fps | game over, 0–1 | 87.9–89.2 Hz | 1.05 |

The uncapped 5v5 shared the machine with an analyzer scan for part of its run,
so its tick rates are not clean; the capped run had the machine to itself.

**The match flow needs no skater on the host.** The pre-game intro, faceoffs,
periods and their breaks, a goal's celebration and replay, overtime and the
final horn all ran, with no script error in any run. The bots' worker thread ran
headless too.

**Ten bots on GDScript kernels fill a core.** The capped run reached 24 of its
30 frames a second, and live play slipped 1 to 2 % under the tick rate, which
every client would feel as dilated physics. With the kernels built,
`docs/performance-findings.md` has the ten-skater tick at 4.9 ms on the same
kind of machine, under half a core at 90 Hz. So a server build carries the
native kernels, and a box is sized from a release build with them, not from this
table. All ten skaters as bots is the worst case a match can ask for.

What a server still has to change. These come from reading the host path; the
probe passes over all of them, because its host keeps a viewport and a seat:

1. **Two phases end when a cinematic does.** `GOAL_SCORED` ends on
   `GoalReplayDriver.replay_stopped` and a period break on the intermission
   reel stopping (`PhaseCoordinator._on_goal_replay_stopped`,
   `GameManager._on_intermission_reel_stopped`). Both drivers ran headless,
   cameras and all. A server either keeps them or times those phases itself.
2. **A skip vote counts the host as a voter.** `_total_skip_voters()` is
   `1 + connected peers`, so on a server no replay or break could be skipped.
3. **The probe's host holds a spectator seat** (`_spectator_peers[1]`), one of
   `MAX_SPECTATORS`. A server holds none.
4. **The host builds its camera, its HUD and the arena.** A server needs none
   of it (§8 has what it costs; the HUD is gone, the arena stays).
5. **The host's own preferences set the bots** (§2).

## 8. Phase 1 as built

### 1a: a host with nobody on it

`NetworkManager.start_server()` is a host that seats nobody
(`is_dedicated_server`). It opens no lobby: the caller fills
`pending_game_config` and the bot slots and loads `Hockey.tscn`, which is what
the probe's `--server` does and what Phase 1b's boot will do from a config.

Of §7's five, what it took:

1. **The cinematics stay.** The goal replay and the intermission reel run on a
   server as they do on a host, so those phases end on the same clock a
   client's own cinematic runs on. They mount their cameras with none to hand
   back to, which found a stale read in `GoalReplayDriver` (its cameras followed
   the puck through a field `stop()` had just cleared). Fixed there.
2. **A server casts no skip vote.**
3. **A server holds no seat**, player or spectator.
4. **Measured, and left alone.** The scene still builds its HUD and the arena.
   Freeing them before the match plays (`--free=`) moved nothing: see below.
5. **Not done.** Bot and goalie difficulty still come from the machine's
   preferences; Phase 1b's config carries them.

Probed 2026-11-22 as a server, same machine and caveats as §7: a 5v5 of three
30 s periods and a 3v3 that went to overtime and scored both reached
`GAME_OVER` with no script error, no camera at the opening faceoff and no
local skater. The 5v5 held 88.7 to 90.0 Hz in live play.

### What the HUD and the arena cost a server

The same 5v5 server match (one 40 s period, capped at 30 fps), with nodes freed
before it played, two runs each, 2026-11-22, same machine and caveats as §7:

| freed | process step, ms a frame | tick, ms | peak memory |
|---|---|---|---|
| nothing | 18.00 | 4.98 | 595 MB |
| `Hud` | 17.51 | 4.87 | 590 MB |
| `RinkArena/ArenaStands`, `Jumbotron` | 18.26 | 4.88 | 597 MB |
| all three and `CrowdAudio` | 17.43 | 4.89 | 591 MB |

Runs of one configuration differ by up to 0.4 ms, so the arena costs nothing
that shows and the HUD at most half a millisecond a frame. Memory does not move,
though freeing a node after the scene has loaded cannot show what never loading
it would save. Neither is worth a server-only scene.

Never building them is worth more. A server's scene drops its HUD and its crowd
sounds before they enter the tree (`game_scene.gd`), and no skater, goalie or puck
on it gets effects or a sound controller. The same 5v5 of bots, three runs each way,
2026-12-30: 11.4 ms a frame against 12.6 on the GDScript kernels, runs of one kind
up to 1.8 ms apart, the tick unmoved, and 655 MB at peak against 720. The arena
stays: it costs nothing that shows.

**What the table does show is where a server's frame goes: the skaters' own
per-frame step.** 18 ms a frame for ten bots on the GDScript kernels;
`docs/performance-findings.md` has it at 3.6 ms with the native ones. That is
the cosmetic rig (gait, IK, skin) of bodies nobody is looking at.

**And a server cannot buy it back with a low frame rate.** Godot runs every tick
a frame owes back to back and sends at the frame's end, so at 30 fps three ticks
and their snapshots leave in one clump, which a client's interpolation delay
then has to cover. A server runs about a tick a frame (a cap at the tick rate),
where the process step is paid 90 times a second.

### How much of that step is separable

Most of it already is, by design (`Scripts/actors/CLAUDE.md`, *Cosmetic vs.
gameplay*). A skater's frame has three parts:

- **The mesh pass** (stick, arms, spine, skin, head, off hand) reads the
  gameplay markers and writes only mesh, and a skater off camera skips it.
  `test_off_camera_culling.gd` holds that skipping it moves nothing gameplay
  reads.
- **The on-ice chrome** (ring, name, chevrons) and the effects.
- **The gait.** It runs for a skater nobody sees, because it is not only mesh:
  a held pose's share of the crouch lowers the gameplay frames
  (`SkaterSkatingCoordinator.apply` → `Skater.set_skating_crouch_drop`).

A server pays for all three because `SkaterCameraCull.sees` answers true with no
camera, which is right for a test or a tool and wrong for a machine nobody is
watching. With a camera that sees no skater mounted (`--look-away`), same match
as the table above, two runs: the process step fell from 18.0 to 12.5 ms a
frame, the tick did not move, and the match played out. Freezing the chrome and
the effects on top of that moved nothing.

### On the native kernels

Built in the same container (12 of 12 kernels active) and rerun, 2026-11-22: the
5v5 server match capped at 90 fps, two runs each. Editor (debug) binary still.

| | process step, ms a frame | tick, ms | main thread busy | frame rate held |
|---|---|---|---|---|
| as a server is today | 5.7 | 4.6 | 89% | 85 of 90 |
| every skater off camera | 2.2 | 4.9 | 64% | 89.5 of 90 |

The tick held 90 Hz in all four. The native kernels are the process step's, not
the tick's: the tick costs what it did on GDScript.

The mesh pass is 3.5 ms a frame, a third of a core at a tick a frame, and a
server as it stands cannot hold that frame rate on this machine. Counting as
nobody watching is a few lines over a path that is already tested, and it is
the larger half of the saving.

Of the 2.2 ms left, a 3v3 run the same way (1.5 ms for six skaters) puts about
0.16 ms on each skater and 0.6 ms on the frame. So the gait is at most 1.6 ms a
frame for ten, 0.14 of a core, and that is a ceiling: it is everything a skater
still does each frame, not the gait alone. Skipping it means first moving the
held pose's crouch onto the tick, which is reconcile code.

### 1b: boot from a match config

`MatchConfig` (`Scripts/domain/state/`) is the rules and the seats, read from
JSON: enums by name, a SteamID as a string, any absent key the lobby's default,
any wrong one a problem and never a silent default. `fill_bots` puts a bot in
every seat the config names nobody for.

```json
{"team_size": 5, "rule_set": "arcade", "bot_difficulty": "hard",
 "seats": [{"team": 0, "slot": 0, "steam_id": "76561198012345679"}],
 "fill_bots": true}
```

`DedicatedServer` (`Scripts/game/`) is the process's life: launched with
`-- --server` and a config (`--match-config=<file>`, or the JSON in
`MITTS_MATCH_CONFIG`, which is how a container host hands one over), it starts
the match, prints `[server] result {...}` three seconds after `GAME_OVER` and
exits 0. A config it cannot use exits 2 and a match scene that never comes up
exits 3. The result goes to the log and nowhere else yet: a server has no
backend key until Phase 2.

What a server no longer takes from a player's machine: the bots' and goalies'
difficulty (the config's), the video settings and their frame cap (it runs a
tick a frame), the replay file (none), and the crash reporter (off on any
headless run; its guard read a feature tag `--headless` never sets). It draws
no skater: `SkaterCameraCull.nobody_watching`.

A config that names players is waited on: §10. With `"open": true` anyone else may
join once the match is on, `"late_joiners": false` has them only watch, `watchers`
lists the SteamIDs of those who came to, and `team_options` carries what the host
changed about each side.

Checked 2026-11-22: `run-server-match.sh` launched a 3v3 through `Boot` and it
exited 0 with its result line; a bad config, a missing file and no config each
exited 2 saying which; a config in the environment played. On the native
kernels the 5v5 server probe held 89 of 90 fps with the process step at 2.3 ms
a frame, the main thread 68% busy and the process on 0.85 of a core.

## 9. Parties as built

**A party is free play opened to friends** (`Scripts/game/party_session.gd`).
There is no party object on the wire: the leader's free play is already a full
host, so the first invite attaches the Steam transport to it and a friend joins
as he would join a match under way. What was added is that he is told it is free
play, and that the leader can move everyone at once.

- **On the ice.** Up to ten skate, five a side, and four more watch. The sides
  are kept level and everyone gets his preferred position if it is open
  (`PartySeats`). Nothing whistles and nothing is recorded.
- **Into a lobby.** The leader's Play works as it does alone, for a custom game,
  a season or a tournament, and everyone goes. A custom lobby opens at the
  leader's usual size, or 5v5 when the party would not fit in 3v3. A season or a
  tournament keeps its own size and puts the party on its club's side, and
  whoever does not fit watches; the save is the leader's.
- **And back.** A host who leaves a lobby or a match with others connected takes
  them to free play. Before, that closed it for everyone. A public lobby closes
  to the public on the way.
- **While others are in.** A member's Play is off, because the leader picks. The
  tutorial and the drills are off for everyone, because each would leave the
  others behind. The player screen stays open to everyone: a
  saved change goes to the host, who checks it and tells the rest, and it is
  worn at once. Only a game locks it. The ice wears the leader's clubs, so a
  friend's favorite club is saved and shows when he is on his own.
- **A standard game** (`StandardGame`, what Quick Play starts when there is no
  game to join; `docs/open-games-plan.md` §5) starts straight from free play. The
  leader picks 3v3 or 5v5 and one difficulty for
  every bot, goalies included; the party sits together on the home side and bots
  fill the rest. A size the party does not fit is off, and past five it is sent
  to a custom game. It is a `MatchConfig`, the same thing a server boots from,
  and it leaves the host's lobby preferences alone. The next one starts by itself
  when it is over.
- **It outlives its leader.** When he goes the next one in the lobby leads
  (`docs/open-games-plan.md`, §9).

Checked 2026-12-29 over loopback, two processes (`stage-net.sh party`): a friend
joined, skated, went to the lobby, its match and back, skated again, played a
standard game beside the leader and came back, and led the party when the leader left. Both sides had the same seats at every stop and the same
distance skated within 0.1 m. **Not run over Steam**: the invite, the overlay and
the relay need two accounts.

## 10. A game on a server, as built

This is a match for the players it names and nobody else. What an open one does
differently is in `docs/open-games-plan.md`, §3, and one a friend can be invited
into in its §7.

**The server is a door with a list** (`DedicatedServer`, `ServerAttendance`). It
listens before it loads anything (`--port=`, `MITTS_PORT`, 24600), takes only
the SteamIDs its config seats, and starts the match the way a lobby does once
they are all there. Whoever has not come 20 s after the first arrival is played
without, and his seat is held; with nobody at all it gives up after two minutes.
It never needed the reservations made ahead that §2 expected: those only cover
who is late.

A seat belongs to its player for the whole match, so one who drops can be back at
any time, even before the server has noticed the old connection die. An empty
match waits a minute for that. Rematches are played on the same server, each a
game with its own id and rows. It ends when the last player has gone, when the
end-of-game vote goes home, when that screen has sat for five minutes, or when
the leader leaves (`leader` in the config), which takes everyone home. Then it
asks Edgegap to stop its container, because the restart policy could start an
exited one again, and exits:

| code | |
|---|---|
| 0 | a game was finished |
| 2 | a config it cannot use |
| 3 | the match scene never came up |
| 4 | the port was taken |
| 5 | nobody came |
| 6 | everyone left before a game was finished |

**The party makes a trip** (`PartyTrip`). The leader sends everyone the address
and each connects on his own, keeping the Steam lobby (`reset_keeping_lobby`). An
address is given out before the game behind it has booted, so they knock for a
minute. A connection lost mid-game is retried for 15 s and then the trip turns
home. Home is whoever Steam now says owns the lobby: he listens again once his
rink is up, and the rest knock until he does. A member who leaves by himself
leaves the party, as he does from a match on the leader's machine. A friend who
accepts an invite meanwhile follows them there (`docs/open-games-plan.md`, §9).

**Telemetry.** The server files a `server` row, named for its city and
deployment, and `match_health` reads it where it would read a host's. It also
uploads the shot log, which only the simulating machine has; each player's own
sharing choice still decides his shots. A server run from source uploads nothing.

Checked 2026-12-30 over loopback, three processes (`stage-net.sh server`), with
and without simulated lag: the trip there, a dropped connection back into its
seat, a game finished, a rematch, and home. **Not run over Steam or Edgegap.**

## 11. Edgegap, as built

How to turn it on, off and run it at home: `server/README.md`.

A standard game asks for a server first (`PartySession.start_standard` →
`MatchServers`), through a Supabase function, because the key to Edgegap cannot
ship in a client (`supabase/functions/match`). The function checks what it is
asked for, refuses past `MAX_SERVERS`, and passes the `MatchConfig` on as an
environment variable. The client then asks where the server is until it is up,
for 90 s, with the party still skating and the leader free to cancel. Nobody can
join the party meanwhile, because the server takes only the players it was asked
for with.

**Every way of not getting one is the same**: full, off, unreachable, too slow, a
player without a SteamID, a version with no server. The game starts on the
leader's machine as it did before. A server that comes up for nobody closes
itself after two minutes.

**A client asks for the server of its own version.** *Deploy to Steam* builds both
from one commit, and the version's name on Edgegap is the game's. Two are kept,
which is what the free tier holds, so an older client hosts its own.

**It is placed by the leader's address**, or in Dallas when there is none.

Checked 2026-12-30: the image from its real Dockerfile plays a match of bots and
exits 0, and `stage-net.sh server-ask` runs the chain with the real function and a
stand-in for Edgegap. The release has run for real: the image is on Edgegap with
its version, and the function is deployed and Edgegap takes its key. A server
asked for with nobody to play on it was up in 6 s and closed itself after two
minutes, and a first 5v5 with one player on it was played the same day.

**One vCPU is too little for a 5v5 there.** That first match reached the player at
31 snapshots a second instead of 45, 13% of them more than 64 ms after the last,
on a link of 59 ms that lost nothing. On the 2.3 GHz container of §7 the release
image, joined by one client and held to a share of a core, does this:

| match | held to | cores used | snapshots a second | gaps over 64 ms |
|---|---|---|---|---|
| 5v5 | 0.53 of a core | 0.53 | 34 | 32% |
| 5v5 | 0.8 | 0.77 | 45 | 2% |
| 5v5 | 1.06 | 0.74 | 45 | 0% |
| 3v3 | 0.53 | 0.53 | 45 | 19% |
| 3v3 | 0.8 | 0.65 | 45 | 0% |

Left alone the 5v5 used 0.84 of a core, 1.08 in its worst second. A slow core would
stretch every gap. Most gaps staying normal with long ones between them is a
process paused for spending its share, so one vCPU there does about what half a
core does here.

**On 1.5 a 3v3 is smooth.** A whole game with one player, the same day: over 17
minutes the server held 90.0 ticks a second (85.5 in its worst), its snapshots'
95th percentile gap averaged 21.9 ms, and the client's arrival jitter averaged 7 ms,
against 76 in the 5v5 on one vCPU.

**A whole 5v5 on 1.5 mostly holds** (2026-12-31, 19 minutes, one player). Its ticks
kept up, 90.0 a second and 82.8 in the worst, but twice for about a second each took
10 to 11 ms with everything in it slow at once, against the 11.1 there is, and
snapshots went out in clumps 70 to 105 ms apart.

**A version asks for two**, which needs the paid plan (the free tier stops at 1.5).
At its $0.00115 a vCPU a minute and $0.10 a GB sent, a 20 minute 5v5 is about 5 cents
with one player and 8 with ten, whose traffic is ten times the 37 MB measured for one.

**People for bots costs a server no more.** In a 5v5 on a 4-core container (debug
build, 8 to 12 s of play each) one player and nine bots used 1.28 cores, four players
and six bots 1.11: a bot's thinking goes, off the main thread, and the main thread's
tick stays at 7.7 to 7.8 ms, because a connected player's step costs more than a bot's.

**ENet's throttle is off** (`DedicatedServer.send_everything`). It drops unreliable
packets at the sender after late acknowledgements, and a whistle's reliable messages
are enough of those at once to stop nearly all of them. In that same match the player
had a spike at a faceoff with half his snapshots lost, and no slow tick on the server.
Played through a relay that delays packets by 120 ms for 1.5 s in 8 and loses none, a
server with the throttle on delivered 2 of 47 snapshots in its worst second and lost
4.9% overall; with it off, 1 of 1241.

Of the main thread's 5.2 ms a tick in a 5v5 of bots, 3.5 is the tick and 1.6 the
frame, and about 1 ms of the frame was effects, sounds and HUD nobody sees, which a
server no longer builds (§8).
