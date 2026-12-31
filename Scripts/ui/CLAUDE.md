# UI conventions

Scope: `Scripts/ui/` — menus, HUD, dialogs, cameras, and the device-aware input
surfaces. Gameplay feel lives in `docs/gameplay-design.md`.

## Localization

Every user-facing string goes through `tr()`. Add a `KEY,en,es` row to
`locale/translations.csv`, then `tr("KEY")` at the **display seam**.

`test_ui_uses_the_locale_seam.gd` is the ratchet that holds this. It reads
`Scripts/ui/**` for literals that look like copy; the live-match surfaces are
migrated and pinned at zero, and the menu files still carrying English are
pinned at the count they had so they cannot grow. It also fails when a `tr()`
key has no catalogue row — the label would render as the raw key.

**Count, don't concatenate.** A phrase built by appending a fragment
(`tally += " · returning to lobby"`) or by a key per number (`FACEOFF IN 2`,
`FACEOFF IN 1`) reads only in the language it was written in. One key with a
placeholder — `FACEOFF_IN_N`, `GAME_OVER_VOTE_TALLY_LOBBY` — lets the
translator move the pieces.

**The domain layer must stay engine-free** — return a key from `domain/` (see
`PingRules.message_key_for`, `PositionLabels.badge_key`) and `tr()` it in the
UI or controller. Never call `tr()` inside `domain/`.

A `static` helper cannot call `tr()` at all (it is an instance method) — go
through `TranslationServer.translate()` instead, as `HudChrome.tr_key` does.
The catalogue row is the same either way.

**The tutorial's lessons are rows too.** `tutorial_manager.gd` names a step's key
(`TUT_SKATE`) and reads `_TEXT` and `_HINT` after it; a row ending `_PAD` replaces its
plain one for a pad player. The `{shoot}` in a row is the player's own binding, so
every language keeps the same ones (`test_tutorial_copy.gd`).

Adding a language: new column in the CSV plus a `LocaleManager.SUPPORTED` entry
(non-Latin scripts also need a fallback font). Locale is a `PlayerPrefs.locale`
pref applied via `LocaleManager`; the catalogue compiles from the CSV (re-run
`godot --headless --import`) and is registered in
`project.godot → [internationalization]`.

## Popups and modal dialogs

**All popups must be closeable via `ui_cancel` (Escape).** Add the popup to the
existing `_unhandled_input` block in the relevant script — check `popup.visible`,
hide it, and call `get_viewport().set_input_as_handled()`.

The Tab box score (`Scoreboard`) is the one exception: it is a board held up
during play, not a popup, and closes on Tab (or the pad's Back) only. Escape
still opens the menu while it is up, which draws over it (layer 20 against its
10), so it must not take `ui_cancel` for itself.

**A yes-or-no question is a `ConfirmDialog`**, not a panel of its own. The yes says
what it does ("Exit Game", never "Confirm"), what else it costs goes in the note
under the question, and the pad starts on the no. It and `DisplayRevertDialog`
are laid out by `QuestionCard`.

## Device awareness

Which device drives is pure last-input-wins, tracked by the `InputDeviceTracker`
autoload. **`InputDeviceTracker.is_gamepad_active()` is the single source of
truth** every device-facing surface reads — there is no opt-in flag and no mode
switch, so a mouse player never sees gamepad UI and a pad player never has to
find a setting.

Three surfaces stay linked because they all key off that one flag:

- **Prompt glyphs** (`ControllerGlyphs.prompt`) rebuild on
  `InputDeviceTracker.device_changed`, so persistent hints flip between keyboard
  labels and pad glyphs live. The tutorial's teaching prose does the same and
  re-emits its current step on `device_changed`.
- **Menu focus rings** come from one shared stylebox
  (`InputDeviceTracker.focus_ring()`, handed out by `MenuStyle.apply_focus_ring` /
  `controller_focus_theme`) — teal while the pad drives, zero-width the instant
  the mouse does. This is what lets controls be focusable unconditionally without
  a mouse click showing a ring.
- **Focus grabbing** is gated by `ControllerNav.active()`, which is just
  `is_gamepad_active()`.

The accessibility OFF switch (Options → Controls, "Keyboard/Mouse Only" →
`PlayerPrefs.disable_gamepad`) pins `is_gamepad_active()` false so an unwanted
controller is ignored entirely. Options apply calls
`InputDeviceTracker.notify_gate_changed()` so the flip reaches device-aware UI
without new input.

Device *arbitration* is purely local and presentation-time — no peer needs to
know which device you used. That does not make the pad path netcode-free: what
the device **commits** (e.g. wrister power) is a replicated input field. Treat
"which device" as local and "what the device committed" as wire.

## Composite controls take focus on the inside

`SwatchDropdown` is a wrapper: the outer `Control` is `FOCUS_NONE` and an inner `Button` fills it edge to edge. So the **wrapper's own
`focus_entered` / `mouse_entered` never fire** — the inner button is what the pad
focuses and what the pointer lands on. Connecting to the wrapper compiles, runs,
and silently does nothing.

`SwatchDropdown.focus_target()` returns the control that actually receives both.
Use it wherever a row reacts to being reached (the player screen's camera
framing).

## The HUD is a coordinator over panels

`hud.gd` builds only the chrome nobody else wants (version tag, bug icon,
spectator banner) and owns the overlays and dialogs. Everything else is a panel
under `Scripts/ui/hud/` that owns its widgets **and** its state — `HudScorebug`,
`HudGoalChyron`, `HudPrompts`, `HudGhostBanner`, `HudIcingRace`, `HudPenalties`, `HudPingWheel`, plus `HudStatFeed` and
`HudRematchVotes`, which own no widgets at all. `HudChrome` holds the widget
factories, team colors and period/clock text they share.

- **The HUD never writes a panel's field** — it calls a method. Assigning a
  field is deciding *when* it changes, which is the panel's own lifecycle; once
  the coordinator owns that, the panel's updater is dead code waiting to happen.
  Same rule, same evidence as *What kills a collaborator extraction* in
  `Scripts/controllers/CLAUDE.md`.
- **Upward flow is a signal.** A panel that needs a toast, an overlay or a
  `GameManager` call emits one (`HudScorebug.warning_toast`,
  `HudGoalChyron.matchup_intro_requested`, `HudRematchVotes.resolved`) and the
  HUD listens. Panels never reach for each other or for the overlays.
- **Build order IS z-order.** `build(scale_root)` adds a panel's widgets to
  `_scale_root` at the moment it is called, so the sequence in `_ready` is the
  layering. That is why the scorebug's clock warning and the chyron's goal wash
  are separate `build_*` calls — they belong at different depths.

A panel is a `Node` when it owns widgets or needs a tween, `RefCounted` when it
owns neither. It takes `scale_root` as a parameter rather than holding it.

Where a panel is the whole handler, the session signal connects straight to its
method (`GameManager.clock_updated.connect(_scorebug.update_clock)`). An arity
that stops matching is a runtime error no headless run would otherwise reach,
so `test_hud_panel_wiring.gd` instantiates the HUD and emits every one of them.

## Menu styling

`MenuStyle` owns the shared look. `apply_primary_cta` is the one loud button per
screen — it uppercases the button's current text, so call it **after** setting
`btn.text`, and any later dynamic text must supply an uppercase string itself
(`Button` has no uppercase property).

**A team colour is a fill or an ink, never both.** As a fill (a stripe or
swatch beside white lettering) it is the team's true primary,
`TeamColorRegistry.get_score_stripe_pair`. As ink (text, bars, dots or lines
drawn straight onto the dark panels) it is `get_score_ink_pair`, the primary
lifted until it reads at 4.5:1 (`HudChrome.team_ink` on the HUD). Half the
league's primaries are near-invisible on `BROADCAST_BG`, so a raw primary used
as ink is a bug, and so is a hand-rolled `lightened()`.

## Players and the arena behind a menu

`ArenaBackdrop` is the real `RinkArena` behind a menu; the title card
(`TitleBackdrop`: the player at center ice in their club's kit and star pose) and
the lobby (`LobbyArenaBackdrop`: the pregame skate, seen from over the benches) each add
their camera and figures. `Boot` builds its one only after the threaded load of
`Hockey.tscn`, under the ice card, which then lifts: the first arena in a process
costs about a second and the rest reuse its meshes, so Play gets it for free.

**Build one figure a frame, through `FigurePacer.claim()`.** A `LockerMannequin`
costs tens of milliseconds, so a roster built in one call freezes the screen.
Keep a figure while `PlayerLook.figure_key()` and its club are unchanged; the
lobby refreshes on every ready toggle.

**The lobby's players are the rink's, not display figures.** `LobbyWarmup` puts
a real `Skater` and `Puck` on the ice for each fielded slot, driven by
`WarmupController` through the live tick with no match round it
(`WarmupRules` steers the laps). Each machine skates its own; nothing of it is
on the wire. A player steps on and leaves at his bench, so the roster changing
never pops a body in or out.

**The Escape menus are one panel.** `EdgeMenu` is the right-edge panel, its
lighting, slide and footer; `SideMenu` (free play), `PauseMenu` (a match) and
`ReplayMenu` (the replay viewer) fill it.
The pause menu's top is the `PauseScoreCard`, whose status line says whether the game
has stopped, since opening the menu stops nothing. Its Change Position
(`PositionPopup`) draws the lobby's own `LobbyRosterColumn`s from the match's roster,
stays open on a bot's seat until the whistle that hands it over,
and `LeavePopup` holds the ways out.

**Tutorials and drills share their screen.** `PracticeCard` (top right, on layer 10 so
the pause menu covers it), `PracticeMarks` (a slot a step or attempt), `PracticeCall`
(the word after one) and `PracticeResults` (the end, over what to do next) are filled by
`TutorialHUD` and `DrillHUD`. The card's buttons never take focus: a clicked one would
keep it, and Space, the brake, would press it again. The pad reaches the same actions in
the pause menu, which `game_scene.gd` hands them to (`HUD.enter_practice`, which also
takes the scorebug off).

**The replay viewer wears the match's own HUD.** `ReplayViewerHUD` feeds the live
`HudScorebug` (`show_clubs`, since there are no live teams) and `HudGoalChyron` from
the recording, over the `ReplayTransport`, whose `ReplayTimeline` marks each goal with
the scoring club's crest and each save and hit worth showing again with a small mark.
Its *Highlights* switch plays only those (`ReplayHighlightReel`), and a game's card on
the career screen opens straight into it. Nothing on the transport takes focus: Space, the arrows and
the pad belong to playback. While a play airs to be saved (`ReplayHighlightSaver`), the
chrome is down and Escape cancels it. Leaving goes back to where the replay was opened
(`GameManager.return_to_replays`): the career screen's games, at that game.

**The side menu lights one item at a time.** `SideMenu` (free play's Escape
menu) is a `SideMenuPlayerCard` over `SideMenuRow`s, both `SideMenuItem`s: real
`Button`s that report the pointer and the focus coming and going, while the menu
picks the one that is lit. A lit row fills with the player's club colors. What a
row opens is a `MenuModal` (`PlayPopup`, `PracticePopup`), a heading on a band in
the player's club colors over choices that are `MenuPlate`s in a `MenuPlateList`, or one of the full screens; `_screens` and `_dialogs` list them all,
which is what walls the pad off the rows behind.

**The Open Games screen shows what hosts say about themselves.** `OpenGamesPopup`
lists the `OpenGame`s Steam returns, one `OpenGamePlate` each, and a plate offers only
what the host's listing says there is room for. A new fact on a row is a field on
`OpenGame`, filled in by both writers: `LobbyManager` and `MatchListing`
(`docs/open-games-plan.md`).

**A full screen about the player wears their club.** `PlayerBanner` (number, name,
crest, ×) across the top and `MenuTabs` under it, both told the club to wear: the
career screen shows the saved player, the player screen its unsaved draft.

**Options is a full screen that shows the game behind it.** `OptionsPanel` wears the
club too, under its own name (`PlayerBanner.show_title`). Hosts (the title screen,
the side menu, the pause menu, the replay viewer) add it, call `open()`, hide their
own menu while it is up, and let it close itself: part of its surround is a hole
onto the 3D, so an applied Video or Camera change is seen without leaving. A
setting is an `OptionsRow` built by `OptionsTab`'s `_add_*` helpers from one key:
`KEY` is its name and `KEY_NOTE` what `OptionsInfoPanel` says while the row is lit,
by mouse or pad. Nothing is saved before Apply, and closing drops the rest.

**A tournament is set up in the colors of the club that will play it.**
`TournamentSetupPopup` is a full screen whose banner, `TournamentRoad` and row marks
follow the `ClubTile` picked. It shares `LobbySettingsPanel` (a `PickStrip` or a
switch a row) with the lobby's settings popup, and `ClubGrid` with every club picker.
It stays up behind the question of replacing a cup in progress, so a "no" loses nothing.
`SeasonSetupPopup` is the same screen with the season's length where the road is.

**What can change about a side lives in its Team Options.** `LobbyTeamOptions`
says who may change a side's and how long it lasts, and `TeamOptionsPopup` shows
them in the club's colors, a `_section` an option (`TacticsPanel` is the first). A
new one is a field on `TeamOptions`, which is what goes to the guests and to the
match, and a section there; the lobby's own screen gets nothing.

**The bracket is laid out by hand.** `BracketPanel` places every `BracketLine` from
its column and middle tables and draws the ways between them itself, the two halves
meeting at the `CupEmblem`; `BracketOverlay` is the full screen around it, over the
tournament lobby, which opens whatever its mode's `boards()` lists first.

**A season's lobby is tabs, not an overlay.** `LobbyTournamentMode.frame` lets a mode
put the lobby's rosters inside something of its own; `LobbySeasonMode` returns a
`SeasonHub`, whose last tab they are. Each page (`SeasonHomePage`, `StandingsPanel`,
`SeasonStatsPage`, `SeasonSchedulePage`, the bracket) is built from the
`SeasonState`: the lobby is rebuilt after every game, so no page refreshes itself,
and the only way on is the `LobbyBar`. The one thing a page signals back is a replay
picked on the schedule (`watch_pressed`), which `LobbyManager` leaves for and the
viewer comes back from (`GameManager.return_to_replays`) with the session still
standing. That is offered only while the lobby is offline: leaving an online one
would strand its guests. Every table is `LeagueTableLine`s, which own the column widths.

**The career screen is a shell over three tabs.** `CareerStatsScreen` owns which
tab is up; `CareerTotalsTab`, `CareerGamesTab` and
`TrophyCaseTab` each own their page, refresh when the screen opens and say for
themselves why they are empty. A past game is read once, into a `CareerGame`
(backend row, replay file or both), and drawn from that by a `CareerGameCard`.

**The lobby's UI keeps the middle of the ice clear** (a season's other tabs cover it;
its lineup tab does not). `LobbyManager` owns the
session (seats, votes, readiness) and tells its parts what to draw: a
`LobbyRosterColumn` down each side, on the half its team skates; the `LobbyBar`
along the bottom; `LobbySettingsPopup` and `ClubPickerPopup` on demand. A row is
drawn from one `LobbySeat`, which says who sits there and what the local player
may do with it; the parts signal what was pressed and decide nothing. Anything
else the lobby needs goes in the bar or a `MenuModal`, not over the ice. The one
thing on the ice is the name over the player whose row is pointed at
(`LobbySpotlight`).

**A pad types on `ControllerKeyboard`**, a `MenuModal` any text field opens over
itself on accept: a field for sentences (`BugReportDialog`) asks for the space bar and
punctuation, a name goes without them. An overlay both menus open is added to the HUD
after them, so that Escape reaches it first.

## Seeing a screen

`.claude/hooks/render-ui.sh` renders the menus and HUD offscreen (root
`CLAUDE.md` has the constraints). A new overlay gets a row in
`tools/ui_preview_runner.gd`'s shot list that opens it through the handler its
button calls. The runner dismisses every shot with Escape, so a popup that
ignores `ui_cancel` fails the run.

## Scene files

`.tscn` files and complex `.tres` resources are authored by the user in the Godot
editor, not by Claude — describe the change instead. Deleting a property line
from a node block is the one exception; the root `CLAUDE.md` has what must be
proven first.

## Cameras run on the render clock

**Every player-perspective camera is driven at render rate and opts OUT of
physics interpolation** — `GameCamera`, `ChaseCamera`, `POVCamera`, `FreeCamera`,
`SpectatorCamera`. Their framing is recomputed from scratch each rendered frame,
so it is already continuous; handing it to the interpolator would only lerp it
toward a tick-old pose and add a frame of lag.

That is sound only because the actors are interpolated up to render time
(`physics/common/physics_interpolation`). A camera sliding between ticks past
tick-rate actors sawtooths their screen position by one tick of travel — the rule
in the root `CLAUDE.md`, "render rate is a clock, and clocks must not be mixed".
The F3 overlay measures the tick/frame pattern that causes it directly
(`NetworkDebugOverlay._render_sim_phase`, "Sim / render phase").

Two consequences that look contradictory and are not:

- The camera's framing **target** is the RAW tick pose
  (`skater.global_position`), because it feeds an exponential smoother that
  attenuates a one-tick oscillation to well under a millimetre.
- Anything drawn ONTO an actor — nameplates, arrows parked on the puck,
  ice-shader uniforms — reads `Skater.render_transform()` instead, and must opt
  out of interpolation itself. See the pair rule in
  `Scripts/networking/CLAUDE.md`. `OffScreenPlayerIndicators` is the worked
  example: the puck-hover arrow reads the interpolated pose; the border-clamped
  player arrows do not need to, because a tick is sub-pixel at the screen edge.

`GameCamera.process_priority = -1` exists for the same clock reason:
`LocalInputGatherer` unprojects the aim cursor through this camera's transform in
its own `_process`, so the camera has to move first or a fast pan drifts the aim
point behind the view.

## After the game

`GameOverPopup` is the result (`GameOverBanner`), the stars (a `StarCard` under
each figure) and the actions, over the reel. Hide UI fades all of it, and through
`ui_hidden` the HUD's own panels, leaving a Show UI button that fades out too
until something is touched. Escape shows the UI again before it opens the pause
menu. `PostGameAnalytics` and `HighlightGifPicker` open over it.

## Players shown as themselves

Two seams put players on the screen as figures rather than names:

- `FigureStage` stands `LockerMannequin`s (or the rink's `Keeper`) in a row on a
  transparent stage a graphic lays its lettering under: the opening lineup
  (`MatchupIntroOverlay`) and the three stars (`GameOverPopup`). It draws no live
  actor, since the skaters on the ice are skating in, or airing the reel, while
  it is up.
  Each figure strikes a `FigurePoses` pose, one the player picked for each of the
  two moments; a new pose is an enum entry, a locale row and a `FigureStance`,
  plus a `CosmeticUnlocks` row or `FREE_POSES` entry. Only the narrow ones go in
  `FigurePoses.LINEUP`: a wide or raised stick is cut by that panel or crosses
  the next player. `render-stars.sh poses` draws them all.
- `ScorerCamera` cuts to the live scorer after a goal. `GameCamera` owns it and
  keeps framing underneath, because the aim cursor is read through `GameCamera`
  even while another camera has the screen. It must let go on
  `GameManager.goal_replay_taking_over`: the replay hands the view back to
  whichever camera was current when its wipe covered. While it is on the air
  (`GameManager.is_close_up_on_air`) chrome drawn for the play camera hides.

## Controller focus rings are one shared stylebox

`InputDeviceTracker` (an autoload) owns a single `StyleBoxFlat` handed to every
controller-focusable control via `MenuStyle`, and restyles it **in place** — teal
border while the pad drives, zero border width while the mouse does. So a mouse
player never sees a focus ring even though the controls are focusable, and every
menu's rings flip together with no per-menu wiring. The same `is_gamepad_active()`
flag drives prompts, tutorial copy and gameplay control, which is why rings,
prompts and control never disagree.

A new focusable menu control takes its ring from
`InputDeviceTracker.focus_ring()` through `MenuStyle`. One that builds its own
focus stylebox will be the single control on screen showing a ring to a mouse
player.

## Debug surfaces are exempt from the locale seam

`NetworkDebugOverlay` (F3/F4), `ShapeDebugOverlay` (F6) and `StickDebugOverlay`
(F9/F10) deliberately do not
route their strings through `tr()`, and are built in code with no `.tscn`. They
are developer instrumentation, not user-facing UI — do not "fix" them into the
translation catalogue.
