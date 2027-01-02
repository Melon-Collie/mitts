# Game layer — launch, session, and backend

Scope: `Scripts/game/` — boot paths, session lifecycle, and the Supabase
reporters. Networking invariants live in `Scripts/networking/CLAUDE.md`.

## Launch modes

All start paths go through `Boot.tscn` (title card): `boot.gd` threaded-loads `Hockey.tscn`, then drops the player into free play via `NetworkManager.start_free_play()` (a boot where the player has never touched the tutorial course routes into its first part via `start_tutorial()` instead — finishing or exiting any part counts as touched, so the course is seen once but never nagged; it's catalogued in `TutorialRegistry`, lives on in the **Tutorial** menu (drills are a separate **Drills** menu, catalogued in `DrillRegistry`), and `PlayerPrefs.TUTORIAL_COURSE_VERSION` wipes saved completion when the course is restructured so everyone passes the gate again). From there the HUD's `SideMenu` drives session changes through one **Play** popup — Quick Play joins an open game that fits or starts one (`QuickPlaySearch`, `PartySession.start_standard`), Custom Game runs `start_offline()` and enters the unified lobby (instant, no Steam needed), and the Open Games screen joins via `start_client_lobby(lobby_id)`. `NetworkManager._ready()` does nothing. **Hosting is a lobby-phase state, not a menu path**: the lobby's host-only visibility selector (Offline / Friends / Public, the last for custom games only) attaches the Steam transport via `NetworkManager.attach_online(public)` — safe because it only runs with zero peers, and the offline session already runs the full host simulation (the `is_offline_mode` gates only stop broadcast/ping/upload) — and `detach_online()` returns to Offline (locked out while human peers are connected; the host kicks via the slot grid first). Friends ↔ Public is a live `SteamManager.set_lobby_visibility` (`Steam.setLobbyType`) flip. What a public game says of itself there is an `OpenGame`, written by `LobbyManager` and then `MatchListing` (`docs/open-games-plan.md`). A match's online-ness is fixed at puck drop. **Backend career uploads are NOT gated on it** — every real match (offline vs bots included) posts a `career_stats` row, gated only on `_achievements_active()` (not free play / tutorial / drills), `PlayerPrefs.share_gameplay_stats` (off until the player says yes to the title card's question, `Boot._ask_about_sharing`; it gates the network-quality and crash rows too), and a signed-in Steam identity; the session type rides along as data (`is_online`, plus `human_players` — the peak human headcount, a count rather than a "ranked" flag since Mitts has no ranked mode) so a human-only filter stays possible later without having discarded offline play. Network-quality rows (`network_sessions`) remain online-only — an offline match has no link to measure. Online transport is **Steam P2P via `SteamMultiplayerPeer`** (GodotSteam GDExtension), a drop-in `MultiplayerPeer`, so all RPCs/prediction/reconcile/lag-comp are transport-agnostic and unchanged. Unlike ENet's instant `create_server`/`create_client`, Steam lobby create/join are **async**: `attach_online()` waits for `SteamManager.lobby_created` then emits `host_lobby_ready` (the visibility selector shows a busy state until it lands); `start_client_lobby()` waits for `lobby_joined`, reads the lobby owner's Steam ID, then the normal `connected_to_server` handshake runs unchanged. `Hockey.tscn`'s root node runs `game_scene.gd`, whose `_ready()` calls `NetworkManager.on_game_scene_ready()`, which emits `host_ready` on hosts; `GameManager` listens and calls `on_host_started`. Client world spawn is triggered by the `client_connected` signal from `_on_connected_to_server()`.

**A dedicated server is a host with nobody on it** (`docs/dedicated-server-plan.md`). Launched with `-- --server` and a `MatchConfig` (`--match-config=<file.json>`, or JSON in `MITTS_MATCH_CONFIG`), `Boot` adds a `DedicatedServer` in place of the title card. It starts the config's match (`DedicatedServer.start_match`: `NetworkManager.start_server()`, the bot seats, the difficulties, the game start, then `Hockey.tscn`, with no lobby), prints a `[server] result` line three seconds after `GAME_OVER` and quits: 0 for a match played, 2 for a config it could not use, 3 for a match scene that never came up. The machine simulates and seats no skater, takes no spectator seat, mounts no camera, casts no vote, writes no replay file and applies no video settings; it draws no skater and builds no effects (`SkaterCameraCull.nobody_watching`), plays no sound, drops its scene's HUD before it is built (`game_scene.gd`), and runs about a tick a frame. Every `is_host` gate that means "this machine simulates" is already right on a server. What is not right is host code that assumes its own player exists: peer 1 is then the server and never a player, `get_local_player()` is null and there is no camera to hand a cinematic back to. `.claude/hooks/probe-headless-host.sh --server` plays a whole bot match that way and is the check for a change to the host path; `.claude/hooks/run-server-match.sh` is the launch itself, through `Boot`, and reports the exit code. A match whose config says `open` also takes anyone who comes once it is on, and is listed by its players, since a server has no Steam (`docs/open-games-plan.md` §3; `stage-net.sh server-open`).

**A party is free play with its Steam lobby open to friends** (`PartySession`, `GameManager.party`; `docs/dedicated-server-plan.md` §4 and §9). The first invite runs `attach_online(false)` inside the leader's running free play, a friend comes in through the ordinary mid-match join (`notify_join_in_progress` says it is free play), and the transport then outlives scenes. Only the leader moves it: `take_to_lobby` sends everyone to the custom lobby, or to a tournament's or season's, and `bring_back` returns them to free play from a lobby or a match. So a host leaving with others connected takes them along (`GameManager.leave_for_free_play`, the one way out of a lobby or match), and only `return_to_free_play` ends the session. `SideMenu` starts a lobby through `_enter_lobby`; never `reset()` there with a party open, or the friends are dropped. Anyone in it may change his player (`PlayerDraft.commit`, then `NetworkManager.share_local_look`); a build is locked only once a game starts, and the host answers a change that arrives too late with the player it is simulating. `start_standard` begins a game against bots straight out of free play (`StandardGame`: NHL rules, the party on the home side), with no lobby before it or after it (`NetworkManager.is_standard_game`). A match no lobby set up, that one or a server's, reads its difficulties from `NetworkManager.match_config`, never from `PlayerPrefs`. `.claude/hooks/stage-net.sh party` walks two processes through all of it.

**The party is the Steam lobby's members, and the connection is only where they are playing** (`PartyTrip`, `docs/open-games-plan.md` §4 and §9). Every change of whose machine this one is connected to goes through the trip, from any scene: never join a lobby or connect to a host from a menu. A game that is not the party's own is *visited* (`go(address, true)`), on a server or a stranger's machine alike, so `NetworkManager.is_host` and peer 1 say nothing about who leads the party while `trip.is_away()`; ask `transport.is_leader()`, afresh each time, because Steam passes the lobby on when its leader goes. Peer 1 is a server only while `trip.is_at_a_server()`. On the other side of it, a host's peers are not all his party: `PartySession.is_visitor`. `transport` is the only thing that touches the Steam lobby, and the loopback harness swaps in `tools/file_lobby.gd` for it.

NetworkManager → GameManager communication is signal-based: every RPC / ENet callback emits a typed signal, and GameManager wires all connections once in `_ready()` via `_wire_network_signals()`. The only downward data flows are `NetworkManager.set_world_state_provider(Callable)` and `set_keeper_wire_provider(Callable)`, which appends the goalies' sim states to an outgoing snapshot.

## The period break is a skate-off, not a cut

`END_OF_PERIOD` glides every skater from where play stopped to their bench door
(`PhaseCoordinator.on_period_break_entered`, hiding them through the door on
arrival) under the wide period-break camera hold; the next prep runs the bench
intro back onto the ice with the period card. The worst trip — far corner to
bench, ≈44 m at `FACEOFF_SKATE_IN_SPEED` — takes ≈4.9 s and fits well inside the
20 s break, which is what lets the break length stay a constant instead of a
measured window.

A break with no goals to reel is the ice crew's (`IceResurfacer`, built and
wired by `HockeyRink`): two resurfacers out of the tunnel behind the -Z end
boards, round the whole sheet on `ResurfacerRoute` and back in, at several
times a real machine's speed because the window is 18 s. They drive through
the creases, so `GameManager` stops drawing the nets, the goalies and the puck for it
(`_set_ice_cleared_for_crew`) until the next faceoff's prep. Local and
cosmetic on every peer.

## The pause is a tree pause on every machine

`MatchPause` (owned by `GameManager`: `can_pause_match`, `set_match_paused`,
`match_pause_changed`, `match_resume_countdown`) sets `SceneTree.paused` and
holds `SimClock`. Only the host takes one, in any phase but `GAME_OVER`; every
edge goes to the clients as a notice and each runs the same pause on its own
machine (the clock rules: `Scripts/networking/CLAUDE.md`). A client's
`set_match_paused` does nothing either way. A rematch, a session reset or a
scene exit lifts it; a peer connecting does not. The host sends a joiner the
pause behind the roster (`_send_pause_to_joiner`), and the joiner holds the
notice until its world is spawned (`_pending_remote_pause`, applied at the end
of `on_slot_assigned`), so it comes up frozen and resumes with everyone else.
The reconnect reservation's timer stops with the tree.

- **A resume with anyone else in the match is counted down**
  (`RESUME_COUNTDOWN_S`): the `RESUMING` state is still the pause. A host alone
  resumes at once.
- **Gameplay time off the wall clock reads `SimClock`**, never `Time` directly.
  `NetworkManager.local_time()` is built on it, so the time base (state
  buffers, cooldowns, claim ages) stands still through a pause. A raw
  `Time.get_ticks_*` read in gameplay code sees the pause as elapsed time.
  Telemetry and cosmetic clocks stay on `Time`.
- **What must answer through a pause opts out** with `PROCESS_MODE_ALWAYS`: the
  `PauseMenu`, `HudPauseCard` (the HUD's Escape handler is frozen, so the card
  opens the menu), the bug dialog and its request, the UI sound pool,
  `InputDeviceTracker`, `SteamManager` and `NetworkSimManager`. Everything
  else, the HUD and `NetworkManager._process` included, is frozen. RPC handlers
  are not nodes and still run.
- **The button is in `PauseMenu`**, so free play (which opens the `SideMenu`)
  has none. The host's Resume row lifts the pause too; closing the menu any other
  way does not.

## Distribution

Playtester builds ship via GitHub Releases (`latest` tag). `deploy.yml` computes `VERSION=0.1.<git rev-list --count HEAD>`, rewrites the placeholder `"dev"` in `Scripts/game/build_info.gd` to that string before export, and publishes with the version as the release name (plus an immutable `v0.1.N` prerelease per build for rollback). Steam (SteamPipe) handles distribution and auto-updates for the closed beta (`steam/` holds the upload scripts), so there is no in-game update notifier, patcher, or downloader.

**Supabase backend:** `Scripts/game/supabase_config.gd` holds the project URL and publishable (anon) key — safe to commit, RLS restricts it to INSERT/SELECT (there is deliberately no UPDATE grant — the key ships in every client). `CareerStatsReporter` (`Scripts/game/career_stats_reporter.gd`) POSTs one row to `career_stats` at game-over and GETs from the `career_totals` view for the career screen. `BugReporter` (`Scripts/game/bug_reporter.gd`) POSTs to `bug_reports` with a telemetry snapshot. `NetworkSessionReporter` (`Scripts/game/network_session_reporter.gd`) POSTs one connection-quality row per online game to `network_sessions` at game-over — the playtesting telemetry pipeline (see `ARCHITECTURE.md` → **Playtesting telemetry**; schema + analysis views in `supabase/migrations/*_network_sessions.sql`). All use fire-and-forget `HTTPRequest` nodes added to the scene tree root and fail silently. The secret key must never be committed — use only the publishable key in `SupabaseConfig`. **Table/view/RPC schemas are version-controlled as migrations in `supabase/migrations/`**, applied to the hosted project by `.github/workflows/supabase.yml` on merge to `main` — a schema change ships with the code that needs it rather than being pasted into the SQL editor. Migrations are idempotent DDL and CI pins that (it replays them onto a populated DB); every view needs `with (security_invoker = true)` or it bypasses RLS. `supabase/README.md` is the full workflow, including the one repo secret the pipeline stays inert without. All backend rows key on `steam_id` — there is no per-player `uuid` (`game_id` is still a UUID, minted by `PlayerPrefs.generate_uuid`).

## A tournament is a session over ordinary matches

`GameManager.tournament` (`TournamentCoordinator`) holds the bracket a session
is playing (`active`, null outside one) and its save, a section of the
preferences file. Nothing in a match knows a tournament exists: the lobby's
`LobbyTournamentMode` writes the bracket's two clubs and its latched settings
into the game-start config, and the host hands the final score back at
`GAME_OVER`. Design and what is not built yet: `docs/tournament-plan.md`.

- **A season is the same session with a table in front.** `season` is set beside
  `active`, which is then the season's own cup: it has the club, the settings and
  the tactics from the first game, and an empty field until the table fills it.
  Read `season` before treating `active` as a bracket. The two modes have a save
  each. Design: `docs/season-plan.md`.
- **A season's result comes with its stats.** `GameManager` reads them off the
  registry at `GAME_OVER` (`SeasonBox`) and `record_result` takes both at once, so
  a game is never in the table and missing from the stats. A `SeasonStatLine`'s
  key is saved: change how one is made and a save's players split in two.
- **A season remembers each of the player's games by its session game id**, handed
  over with the result. It is the replay's filename on every machine that recorded
  the game, so a guest's copy finds the guest's own file. The id may be a host's:
  turn it into a path only through `ReplayFileIndex.playable`. The same ids spare the
  saved season's replays from the purge (`kept_game_ids`).
- **`active` ends with the session.** `NetworkManager.reset()` emits
  `session_reset`, and that ends it, so any match played while `active` is set
  was started from a tournament's lobby. Start a tournament AFTER the reset
  (`SideMenu._enter_offline_lobby`, then `begin_new` / `resume`, or a season's pair), never before.
- **One start, one result.** `record_result` takes a score only for a game the
  lobby began with `begin_match()`. A game that never reaches `GAME_OVER` stays
  unplayed and is played again.
- **Home is side 0.** The better seed takes it (a season's schedule says, before
  the playoffs), so the player's club changes
  sides between games; the lobby re-seats the humans and carries the club's bot
  teammates across (`roster_side` is the side they currently hold).
- **The host owns it; a client mirrors it.** `sync_tournament` carries the
  whole bracket or season to a joiner (ahead of the lobby roster, so the client's lobby
  opens knowing) and to everyone on each change. A client's copy is never
  stored and never recorded into.
- **On a server its leader owns it** (`docs/open-games-plan.md` §8). He hands the
  save over as he connects, the server plays and records into that copy and never
  stores it (`play_for_leader`), and his machine stores what is synced back. Ask
  `is_ours()` for whose save it is, not `is_host`.
- **Humans sit only on the player's side**, in the lobby and mid-match
  (`TournamentCoordinator.may_seat`). After re-seating, the host sends clients
  the whole roster and bot table rather than the individual moves: a client
  still loading the lobby scene only keeps what `NetworkManager` holds.

## Recording a match to disk

`ReplayFileRecorder` streams the match to `user://replays/<game_id>.mreplay` on
every peer (host, client, spectator) for any session with a game id and
`PlayerPrefs.replay_recording_enabled`. It owns the writer's lifecycle, the
frame throttle and the recording policy; `GameManager` keeps only the file's
CONTENT — the header roster, the footer box score and shot log, and the event
payloads, all built from state it owns — and hands them over at open/close.

The two policy halves are static and pure (`phase_admits`, `admits_frame`), so
what a recording contains is testable without a match: a throttle that drops a
keyframe loses the faceoff snap, and a phase rule that admits every
movement-locked tick fills the file with duplicate static frames. Recording is
one-way I/O and adjudicates nothing, which is why it can live outside the
orchestrator that sits next to it.

## Highlights

A save or a hit worth showing again is a `highlight` event in every peer's
recorder and file. `HighlightSpotter` (host) picks them off the shot and hit
trackers by `HighlightRules`, and they travel by `_record_replay_audio_event` like
any other event.

- **The event says a play cleared its bar, not that it will be shown.** A save
  whose rebound goes in stays recorded. Whoever builds a list of highlights makes
  the goals ones too and passes the lot through `HighlightRules.one_a_play`.
- **A hit counts for laying its man out flat, or for being as hard as checks come**
  (`HighlightRules.HIT_MIN_FORCE`). A stumble to a knee is a down window too
  (`Skater.is_stumbling`), and an ordinary check causes one, so it does not count.
- **`HighlightShot` aims the hard cam wherever a highlight airs** (both reels, the
  GIF cinematic, the file viewer's highlights): on the man hit for the whole of a
  hit, closing in on him, and on the puck otherwise.
- **Time it by `Highlight.ts`, not the event's stamp**: a hit is recorded after
  the wait to see whether its man was laid out.
- **A goal's stretch starts where its play did** (`GoalReplayRules.clip_start_ts`),
  so set `from_ts` from the play's events before asking for one a play.
- **In a match, every peer keeps its own clips** (`HighlightStore`): goals from
  the live cinematic, saves and hits from `HighlightCapture`, which waits for the
  tail and stops at a whistle, a horn or a goal. A late joiner's store is short,
  so the host names the plays of a break's reel and a client shows those it has
  (`ARCHITECTURE.md` → *Intermission*). The post-game reel is each peer's own.
- **From a file, `ReplayHighlightTrack` finds them**, over the whole recording: a
  stretch stops at the cuts either side of its play, and a goal runs through its
  celebration. A file with no `highlight` event falls back on its checks, held to
  the same bar.

## Replays are posed on the render clock

The replay drivers sample a clip at render time and pose the actors in
`_process`. Two things follow. For the live actors `ReplayLiveSimHold` and each
driver's loop hold them; the file viewer parks its own actors as it spawns them
(`ReplayViewer._draw_as_posed`, skater physics off, the puck on replay hold).

- **The posed actors stop interpolating** for the replay. An interpolated node
  is drawn between its pose at the last tick and the one just set, so a pose
  written at render rate is drawn a fraction of a frame late, and the fraction
  changes from frame to frame with where the frame falls between ticks.
- **A held frame is posed every frame too.** `Skater._physics_process` keeps
  integrating the replayed velocity whatever drives the skater, so a frame the
  driver stops writing (an outro hold, the gap between reel clips) slides.

## The file viewer's world runs on the playback clock

A paused frame is one instant, and a frame at quarter speed moves at quarter
speed, for everything drawn and not only the poses the file gives:

- **The figures** run their render-rate time (cloth, stick flex, the rigs'
  eases) at `RenderClock.rate`, which `ReplayViewer._process` writes: the
  playback speed, 0 while paused, 1 again as the viewer leaves.
- **The bowl** runs its sway, reactions, flashbulbs and ribbon at
  `ArenaCrowdReactions.set_clock_rate`, written the same way. The crowd shader reads a
  clock the stands write, never the engine's `TIME`, which nothing can hold.
- **The glass's rattle** after a body meets the boards is stepped on
  `RenderClock` too (`BoardCheckVFX`), and a seek stills it.
- **Particles and the puck's spin** are held by `ReplayEffectClock` and the
  puck's own tick (`ReplayViewer._hold_effects`).

The crowd reacts as the playback crosses a goal, a check, a body into the
boards, a period's or the game's end or a fight's start and end, through the
handlers the live signals call. Each is an event in the file, the phase edges
among them (`ReplayCrowdTrack.phase_kinds`) and where a check drove its victim
into the boards (`board_contact`), because a seek lands past the frame a
reaction could have been read off. A seek drops every reaction and plays the
ones still running at the new clock up to it (`ReplayCrowdTrack`,
`ArenaCrowdReactions.advance`), so a frame a second past a goal has the bowl on
its feet. Every one of those fields is optional: a file without fight events
turns the bowl to a fight by its frames' phase, and a check without a recorded
contact is read off the posed victim as playback crosses it, so a seek into the
middle of that one shows no fans at the glass.

## A replayed carry is the host's puck and this peer's blade

A carried puck is drawn where the recording had it off its carrier's body
(`ReplayPlaybackEngine._place_carried_puck`): beside the face that pushed it,
trailing a quick blade. Never on the blade's own middle, which is a blade the
push model has already moved to one side of the puck. The blade's dressing
(which face, the hop over the puck, the cup, the scoop and the lift) is eased
state the physics tick steps in a match; a replay steps it as it poses, by the
clip's time (`Skater.step_posed_state`), and the tick leaves it alone on those
frames, so a slow motion slows it and a pause holds it.
`test_replay_holds_a_pinned_puck.gd`.

## A highlight saved as a GIF

`HighlightClipExporter` airs a stored highlight again on `GoalReplayDriver` and
captures it. A goal re-derives the cinematic it had. A save or a hit airs its whole
stretch with the slow motion of `HighlightCinematicRules`, which comes back out: a
save cuts to the net cam behind its goalie, a hit stays on the hard cam (`HighlightShot`).

## A highlight saved from the file viewer

`ReplayHighlightSaver` airs a recorded highlight as its cinematic on the viewer's own
actors, so `HighlightClipExporter` can capture it, and puts the playback back.
`ReplayFileClips` cuts the clip out of the file in the shape `HighlightStore`
keeps; a goal's moment is the first `GOAL_CELEBRATION` frame, because a client
stamps the goal event off its estimate of the host's clock.

- **The viewer's world was already held, and stays held.** `GoalReplayDriver.stop`
  puts replay mode back as it found it; `ReplayLiveSimHold.release` always lets go
  of the puck, for a match's drive, so the saver takes it back.
- **The playback seeks to the clip's start at full cover**, before the cinematic
  takes the actors: that is what stands up the roster of that moment.
- **The playback is paused while the play airs, and the world is not.** Clock,
  sound and effects follow `ReplayHighlightSaver.is_posing` over the pause.

## Only the highlights, in the file viewer

`FileReplayDriver.play_only` is the whole of it: the same playback, whose clock
stops at the end of one stretch and asks for the next (`stretch_awaited`).
`ReplayHighlightReel` answers with the wipe and, at full cover,
`go_to_next_stretch`, an ordinary seek, so rosters, sounds and cameras follow as
for any other. Anything that moves the clock meanwhile calls the wipe's seek off.
A clock put between two stretches goes on to the next when playing, and holds
still while paused or dragged.

## A client's rink is covered until its game starts

A joiner's rink is up seconds before anyone tells it what is in it: first no
camera, then its own skater alone at the dot, then everyone moved to their benches
for the intro. `ArrivalScreen` (`Scripts/ui/arrival_screen.gd`) covers that, and
clears on whichever comes first of the game's first faceoff, live play, a pause or
three seconds.

## The goal cinematic takes the world over at full cover

The incoming wipe sweeps over live play, never a frozen frame:
`GoalReplayDriver` starts the stinger on entering GOAL_SCORED but parks the
sim, enters replay mode and cuts to its cameras only once the band covers the
screen (`_take_over`). Until then the host keeps simulating and broadcasting,
which is what lets the GOAL_SCORED phase byte reach clients, and a client
starts its own cinematic off that byte (`GameManager._on_remote_phase_changed`)
— a one-way trip behind the host, over its own still-moving world. The host's
`notify_replay_mode(true)` arrives at its full cover and is then a no-op; it
starts the client's cinematic only when every packet carrying the byte was
lost. `stop()` mirrors the stop to clients even from under the incoming wipe,
since a client may already be running one.

**The goal's time comes from the host, in `notify_goal`.** The slow motion, the
net cam and the clip's end are timed off `ReplayRecorder.goal_ts`, on the host's
clock, which is the clock a client's recording is stamped in. Unmarked, the clip's
last frame stands in for the goal, and on a client that is the celebration seconds
later. Only the host adds a snapshot of the goal itself; a client cannot build one.

## Bot AI decides on a worker thread

`AICoordinator` runs `TeamBrain.tick` → `build_view` → `decide()` on a persistent
worker while the main thread finishes the physics tick, and never blocks on it: a
frame either harvests a finished batch or reuses last frame's decision, so bots
coast on retained intent rather than stalling the tick.

Two structural rules replace locks. Every host-raised brain mutation — pings,
carrier-flip re-ticks, tutorial spawn and despawn — is queued and applied *by the
main thread* in the idle window before the next kick. And the two brain fields
main reads every frame (the ping-elected chaser, and the possession / coverage
flag) are published into plain mirrors at kick time. Who is queued out of a
brain is also kept as of the request (`is_excluded`), for a main-thread reader
that cannot wait for the drain: the ping's election of the bot that obeys.

The domain's static memos and scratch belong to the worker. A main-thread
caller brings its own: the xG stat reads the shot field through its own
`AIShotOdds.Query`, and the chase election walks its own path rather than
`race_trajectory`'s memo. Source tests in `test_shot_odds.gd` and
`test_loose_puck_chase.gd` hold both.

The one blocking call is `await_idle`, on the despawn path only: an
`AIController` the worker holds must outlive the batch. The threaded path is not
exercised by the headless suite, which bypasses the coordinator — so a change
here is a playtest-verified change.

## Settings storage

`PlayerPrefs` mirrors `user://preferences.cfg` into Steam Cloud (`_push_to_cloud`
/ `_sync_from_cloud`). Steam's own client sync resolves the remote copy into its
local cache before launch, so `cloud_read` returns already-reconciled bytes and
the game only bridges that namespace to its `user://` file; a genuine conflict is
newer-write-wins. The cloud file name mirrors the local basename, so
`--config-suffix` dev instances stay separate in Cloud too. Dynamic Cloud Sync
(`cloud_files_changed`) re-runs the reconcile on a Deck suspend → resume.

The reconcile runs deferred, after every autoload's `_ready`, so on a machine
with no local file anything that copied a pref out at init holds the defaults
until it lands. An adopt emits `PlayerPrefs.cloud_prefs_adopted`; a copy that
outlives init (NetworkManager's `local_*` identity) re-reads on it.

## Lag-compensated claim resolvers

`PickupClaimResolver`, `PokeClaimResolver`, `StickLiftClaimResolver`,
`StickTieClaimResolver` and `HitClaimResolver` are host-only resolvers for
client-initiated claims. Each
documents its own geometry and reject list in its header; this is the contract
they all share. **A new claim resolver must follow all of it.**

The parts that are identical on every resolver are single seams, not a list to
re-implement — `test_claim_resolver_contract.gd` fails a resolver that goes
around one:

- **`LagCompRewind.claim_is_fresh(host_ts)`** is the absolute age fence, sourced
  from `ShotReleaseRules.MAX_CLAIM_AGE_S`. Don't hold a local copy of the number.
- **`ClaimantView`** is the claimant's own body and blade at the instant they
  reached: `resolve()` catches the body up to the self-view instant, then
  `reach_clamp` / `continuity_clamp` (or `clamp_blade` for both) bound the
  client-sent point against it. All three steps, in that order, or the claim
  quietly misses — see the class header for why the failure is silent.

The rest is judgement the seams can't make for you:

- **Bound the client's self-reported `interp_delay_ms` against the measured link
  before any rewind or forward-predict reads it**
  (`LagCompRewind.plausible_interp_delay_ms`). It is an anti-cheat bound, not a
  sanity check — an unbounded delay lets a modified client pick its own rewind
  depth. Only a resolver that *reads* the delay needs it: pickup rewinds
  self-view and puck-view and consults it nowhere, so it takes the parameter as
  `_interp_delay_ms` and skips the bound.
- **Rewind the two sides to different instants.** The claimant's own body goes to
  `LagCompRewind.self_view_time(host_ts)`; anything they were *watching* goes to
  `remote_view_time(host_ts, interp_delay)`, and the stick of that someone (or the
  puck on it) to `stick_view_time`, set on his body as drawn
  (`drawn_position`). Never reach into raw timestamps —
  go through `LagCompRewind`.
- **A claim resolves on the input stream's timeline, not on packet arrival.**
  The host holds a client's input until its stamp comes due, so at claim arrival
  the newest capture sits at `host_ts + one_way` while `self_view_time` asks for
  `host_ts + lead` — and whenever the lead exceeds the one-way trip (by design on
  any healthy link, and the *cleaner* the link the wider the gap)
  `StateBufferManager.get_state_at` answers that future query with the newest
  sample and no signal at all (`_find_bracket`'s `ts >= newest` branch).
  `GameManager` therefore routes every claim signal through
  `DeferredClaimQueue`, which parks a claim until the buffer covers its
  self-view instant. **Every reject condition is consequently evaluated at
  RELEASE, not arrival** — write resolvers accordingly, and don't cache anything
  at the signal boundary. The queue is dropped on rematch reset; a claim parked
  across a faceoff is otherwise caught by the resolvers' own `pickup_locked` /
  ghost / carrier-changed gates, and a stick tie by `StickTieTracker` refusing
  to link while play is stopped (the queue drains after the tracker's tick). With the queue in front, `ClaimantView`'s
  catch-up normally returns `Vector3.ZERO`; it stays the backstop for the queue's
  `MAX_HOLD_S` clamp and for any future path reaching a resolver undeferred.
- **Never bound the blade by `rtt/2`.** The blade is client-authoritative aim, so
  `ClaimantView`'s two clamps are what bound it: reach against the
  server-authoritative body, then continuity against the host's own
  independently-reconstructed blade.
- **Apply idempotently.** A concurrent host-side detection may already have
  resolved the same event, so re-check the carrier on the apply path or the
  effect lands twice.
- **Reject early and completely**: puck locked, no carrier, carrier changed since
  the claim, claim not fresh, skater missing or ghosted, or the claim targets
  self or a teammate.

There is no contest window on poke / stick-lift / stick-tie / hit —
first valid claim wins, and `DeferredClaimQueue` releases simultaneous claims in
order of their self-view instant (the loser sees `carrier == null` or a tie
already held, and skips). Contested *pickups* are the exception and resolve
through `PuckCollisionRules.contested_pickup_velocity` instead.

Full rewind and prediction rules: `Scripts/networking/CLAUDE.md`.
