class_name ReplayViewerHUD
extends CanvasLayer

# Programmatic HUD for the offline replay viewer. Built in code (same pattern
# as the in-game HUD) so the viewer scene file stays minimal — ReplayViewer
# instantiates this and calls setup(driver, header).
#
# Layout:
#   - Top-center: compact scoreboard (HOME score / period · clock / score AWAY)
#   - Bottom: step back / play-pause / step forward + seek bar with goal-jump
#     tick marks + current / total time + speed dropdown, over a row of key hints
#   - Top-right: × back-to-menu button (also bound to Escape)

const _DARK_BG: Color    = Color(0.07, 0.07, 0.09, 0.92)
const _WHITE: Color      = Color(1.00, 1.00, 1.00, 1.00)
const _DIM: Color        = Color(0.62, 0.62, 0.68, 1.00)
const _PERIOD_TICK: Color = Color(0.00, 0.00, 0.00, 0.90)  # period ends — black

const _SPEEDS: Array[float] = [0.25, 0.5, 1.0, 2.0, 4.0]
# Parallel labels — GDScript's % operator doesn't support %g, and %f stamps
# ugly trailing zeros (1.000×).
const _SPEED_LABELS: Array[String] = ["0.25×", "0.5×", "1×", "2×", "4×"]
const _DEFAULT_SPEED_IDX: int = 2  # 1×
# Seconds of recorded time a step button or an arrow key moves, and with Shift.
# Under the scorebug, clear of it.
const _PENALTY_BOX_TOP: float = 72.0
# The band along the seek bar's foot that a served minor shades.
const _PENALTY_SPAN_HEIGHT: float = 4.0
const _STEP_S: float = 1.0
const _LONG_STEP_S: float = 5.0

var _driver: FileReplayDriver = null
var _director: CameraDirector = null
var _header: Dictionary = {}
var _home_color: Color = Color(0.4, 0.4, 0.4)
var _away_color: Color = Color(0.4, 0.4, 0.4)
# The primaries lifted to read as text and bars on the dark panels.
var _home_ink: Color = _WHITE
var _away_ink: Color = _WHITE

var _score_label_home: Label = null
var _score_label_away: Label = null
var _period_label: Label = null
var _clock_label: Label = null
var _play_pause_btn: Button = null
var _seek_slider: HSlider = null
var _seek_bar_root: Control = null
var _time_label: Label = null
var _speed_btn: OptionButton = null
var _camera_label: Label = null
var _seeking_user: bool = false
var _pause_menu_container: Control = null
var _pause_options_container: Control = null
# The viewer chrome (transport bar, back button, seek slider) — all real
# focusable controls, so it's walled off while the pause menu is up.
var _chrome_root: Control = null
var _pause_menu_vbox: VBoxContainer = null
var _pause_options_panel: OptionsPanel = null
# Full Tab scoreboard overlay — reuses the live game's Scoreboard, fed
# replay-derived data through provider Callables supplied by ReplayViewer.
var _scoreboard: Scoreboard = null
var _home_color_slot: int = TeamColorRegistry.DEFAULT_HOME_SLOT
var _away_color_slot: int = TeamColorRegistry.DEFAULT_AWAY_SLOT
var _num_periods: int = 3
var _players_provider: Callable = Callable()
var _period_scores_provider: Callable = Callable()
# The viewer's ledger as of the playback clock; it refills this same object.
var _penalty_ledger: PenaltyLedger = null
var _penalty_team_size: int = GameRules.DEFAULT_TEAM_SIZE
var _peer_name: Callable = Callable()
# ReplayPenaltyTrack.spans: the stretches a minor was served through.
var _penalty_spans: Array[Dictionary] = []
var _penalty_box: VBoxContainer = null
var _penalty_strength_label: Label = null
var _penalty_lines_label: Label = null
var _penalty_text: String = ""
# Remember whether playback was paused before the user opened the pause menu
# so closing the menu doesn't auto-resume if they had already paused.
var _was_paused_before_menu: bool = false


func setup(driver: FileReplayDriver, header: Dictionary, director: CameraDirector = null,
		home_color_slot: int = TeamColorRegistry.DEFAULT_HOME_SLOT,
		away_color_slot: int = TeamColorRegistry.DEFAULT_AWAY_SLOT,
		num_periods: int = 3,
		players_provider: Callable = Callable(),
		period_scores_provider: Callable = Callable()) -> void:
	_driver = driver
	_director = director
	_header = header
	_home_color_slot = home_color_slot
	_away_color_slot = away_color_slot
	_num_periods = num_periods
	_players_provider = players_provider
	_period_scores_provider = period_scores_provider
	# Resolve scorebug colors from the slots ReplayViewer already parsed (it
	# accepts the int-or-float JSON quirk). The previous local re-parse used an
	# `is int` check that JSON's float-decoded slot indices always failed,
	# silently falling back to the default palette — that was the scorebug
	# color bug.
	_home_color = TeamColorRegistry.get_colors(_home_color_slot, 0).primary
	_away_color = TeamColorRegistry.get_colors(_away_color_slot, 1).primary
	var inks: Dictionary = TeamColorRegistry.get_score_ink_pair(
			_home_color_slot, _away_color_slot, _DARK_BG)
	_home_ink = inks.home
	_away_ink = inks.away
	_build_ui()
	_driver.game_state_changed.connect(_on_game_state_changed)
	_driver.playback_ended.connect(_on_playback_ended)
	_driver.paused_changed.connect(func(_paused: bool) -> void: _update_play_pause_text())
	_update_play_pause_text()


# ── Build ────────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_chrome_root = root

	_build_scoreboard(root)
	_build_penalty_box(root)
	_build_back_button(root)
	_build_camera_label(root)
	_build_bottom_bar(root)
	_build_pause_menu()
	_build_stats_overlay()


func _build_scoreboard(root: Control) -> void:
	var bar_style := StyleBoxFlat.new()
	bar_style.bg_color = _DARK_BG
	bar_style.set_corner_radius_all(3)
	bar_style.set_content_margin(SIDE_LEFT, 12)
	bar_style.set_content_margin(SIDE_RIGHT, 12)
	bar_style.set_content_margin(SIDE_TOP, 6)
	bar_style.set_content_margin(SIDE_BOTTOM, 6)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", bar_style)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.offset_top = 12
	root.add_child(panel)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 14)
	panel.add_child(hbox)

	hbox.add_child(_team_badge("HOME", _home_color))
	_score_label_home = _label("0", 22, _WHITE)
	_score_label_home.custom_minimum_size = Vector2(28, 0)
	_score_label_home.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hbox.add_child(_score_label_home)

	var middle := VBoxContainer.new()
	middle.alignment = BoxContainer.ALIGNMENT_CENTER
	middle.add_theme_constant_override("separation", 0)
	hbox.add_child(middle)
	_period_label = _label("1ST", 11, _DIM)
	_period_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	middle.add_child(_period_label)
	_clock_label = _label("0:00", 18, _WHITE)
	_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock_label.custom_minimum_size = Vector2(64, 0)
	middle.add_child(_clock_label)

	_score_label_away = _label("0", 22, _WHITE)
	_score_label_away.custom_minimum_size = Vector2(28, 0)
	_score_label_away.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hbox.add_child(_score_label_away)
	hbox.add_child(_team_badge("AWAY", _away_color))


# Who is serving what, under the scorebug. `peer_name` is peer id -> display
# name; `spans` shade the seek bar.
func show_penalties(ledger: PenaltyLedger, team_size: int, peer_name: Callable,
		spans: Array[Dictionary]) -> void:
	_penalty_ledger = ledger
	_penalty_team_size = team_size
	_peer_name = peer_name
	_penalty_spans = spans


func _build_penalty_box(root: Control) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = _DARK_BG
	style.set_corner_radius_all(3)
	style.set_content_margin_all(8)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.offset_top = _PENALTY_BOX_TOP
	root.add_child(panel)
	_penalty_box = VBoxContainer.new()
	_penalty_box.add_theme_constant_override("separation", 2)
	panel.add_child(_penalty_box)
	_penalty_strength_label = _label("", 15, _WHITE)
	_penalty_strength_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_penalty_box.add_child(_penalty_strength_label)
	_penalty_lines_label = _label("", 12, _DIM)
	_penalty_lines_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_penalty_box.add_child(_penalty_lines_label)
	panel.visible = false


# One line a man: his name, the foul, and his clock or where the call stands.
func _refresh_penalties() -> void:
	var panel: Control = _penalty_box.get_parent() as Control
	if _penalty_ledger == null or _penalty_ledger.is_empty():
		panel.visible = false
		return
	var home: int = _penalty_ledger.strength(0, _penalty_team_size)
	var away: int = _penalty_ledger.strength(1, _penalty_team_size)
	var lines: PackedStringArray = []
	for entry: PenaltyLedger.Entry in _penalty_ledger.entries:
		var standing: String
		match entry.state:
			PenaltyLedger.State.SERVING:
				standing = HudChrome.format_clock(entry.remaining)
			PenaltyLedger.State.PENDING:
				standing = tr(&"PENALTY_DELAYED_TITLE")
			PenaltyLedger.State.SHOT:
				standing = tr(&"PENALTY_SHOT_TITLE")
			_:
				standing = tr(&"PENALTY_BOX_TITLE")
		lines.append(tr(&"REPLAY_PENALTY_LINE") % [_peer_name.call(entry.peer_id),
				tr(PenaltyRules.name_key(entry.foul)), standing])
	var text: String = "%d|%d|%s" % [home, away, "\n".join(lines)]
	panel.visible = true
	if text == _penalty_text:
		return
	_penalty_text = text
	_penalty_strength_label.text = tr(&"PENALTY_STRENGTH") % [maxi(home, away), mini(home, away)]
	_penalty_strength_label.add_theme_color_override("font_color", MenuStyle.GOLD
			if home == away else (_home_ink if home > away else _away_ink))
	_penalty_lines_label.text = "\n".join(lines)


# Full Tab scoreboard. Reuses the live Scoreboard (its own CanvasLayer sits
# above this HUD) in externally-controlled mode: this HUD owns Tab/Escape and
# the board reads replay data through the injected providers.
func _build_stats_overlay() -> void:
	_scoreboard = Scoreboard.new()
	_scoreboard.configure(_home_color_slot, _away_color_slot, _num_periods,
		_players_provider, _period_scores_provider)
	add_child(_scoreboard)


func _build_camera_label(root: Control) -> void:
	if _director == null:
		return
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = _DARK_BG
	style.set_corner_radius_all(3)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	panel.anchor_left = 0.0
	panel.anchor_right = 0.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	panel.offset_left = 12
	panel.offset_top = 12
	root.add_child(panel)
	_camera_label = _label("CAMERA: BROADCAST  ·  [C] cycle  ·  [↑↓] player  ·  RMB drag look", 11, _DIM)
	panel.add_child(_camera_label)


func _build_back_button(root: Control) -> void:
	var btn := Button.new()
	btn.text = "×"
	btn.add_theme_font_size_override("font_size", 22)
	# FOCUS_NONE: the × opens the pause menu on click; without this it keeps
	# focus and Space would re-toggle the menu instead of pausing playback.
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(40, 40)
	btn.anchor_left = 1.0
	btn.anchor_right = 1.0
	btn.anchor_top = 0.0
	btn.anchor_bottom = 0.0
	btn.offset_left = -52
	btn.offset_top = 12
	btn.offset_right = -12
	btn.offset_bottom = 52
	btn.pressed.connect(_toggle_pause_menu)
	root.add_child(btn)


# Centered modal that escape opens. Two buttons — Options (inlines the same
# OptionsPanel the in-game pause menu uses) and Return to Free Play. Avoids
# the in-game PauseMenu directly because that's wired to live-game state
# (slot grid, registry-aware buttons) which doesn't exist in the viewer.
func _build_pause_menu() -> void:
	_pause_menu_container = Control.new()
	_pause_menu_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_menu_container.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_menu_container.visible = false
	# Mouse_filter STOP on the backdrop blocks clicks from reaching the HUD
	# controls underneath while the menu is open.
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.0, 0.0, 0.0, 0.55)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_menu_container.add_child(backdrop)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_pause_menu_container.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)
	_pause_menu_vbox = vbox

	var title := Label.new()
	title.text = "Paused"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", MenuStyle.TEXT_TITLE)
	vbox.add_child(title)

	var resume_btn := MenuStyle.popup_button("Resume")
	resume_btn.pressed.connect(_close_pause_menu)
	vbox.add_child(resume_btn)

	var options_btn := MenuStyle.popup_button("Options")
	options_btn.pressed.connect(_open_pause_options)
	vbox.add_child(options_btn)

	var exit_btn := MenuStyle.popup_button("Return to Free Play")
	exit_btn.pressed.connect(_exit_to_free_play)
	vbox.add_child(exit_btn)

	add_child(_pause_menu_container)
	_build_pause_options_overlay()


# OptionsPanel lives on its own layer above the pause menu so the user can
# scrub video / audio / control settings without the pause menu visually
# overlapping. Mirror PauseMenu's layout (layer 21 above the menu's 20).
func _build_pause_options_overlay() -> void:
	_pause_options_container = Control.new()
	_pause_options_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_options_container.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_options_container.visible = false

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.0, 0.0, 0.0, 0.55)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_options_container.add_child(backdrop)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH

	var options := OptionsPanel.new()
	options.close_requested.connect(_close_pause_options)
	panel.add_child(options)
	_pause_options_panel = options
	_pause_options_container.add_child(panel)

	var canvas_layer := CanvasLayer.new()
	canvas_layer.layer = 21
	canvas_layer.add_child(_pause_options_container)
	add_child(canvas_layer)


func _build_bottom_bar(root: Control) -> void:
	var bar_style := StyleBoxFlat.new()
	bar_style.bg_color = _DARK_BG
	bar_style.set_corner_radius_all(3)
	bar_style.set_content_margin_all(10)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", bar_style)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_bottom = -16
	panel.custom_minimum_size = Vector2(720, 0)
	root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	# Row 1: play/pause + seek slider + time + speed
	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 12)
	vbox.add_child(controls)

	controls.add_child(_step_button("−1s", -_STEP_S))

	_play_pause_btn = Button.new()
	_play_pause_btn.text = "▶"
	_play_pause_btn.custom_minimum_size = Vector2(48, 36)
	_play_pause_btn.add_theme_font_size_override("font_size", 18)
	# FOCUS_NONE so the transport controls never retain keyboard focus: a focused
	# Button/OptionButton treats Space/Enter as "activate," which stole the Space
	# pause key (e.g. after picking a non-1× speed the dropdown kept focus and
	# Space re-opened it instead of pausing). Mouse clicks still fire `pressed`.
	_play_pause_btn.focus_mode = Control.FOCUS_NONE
	_play_pause_btn.pressed.connect(_on_play_pause_pressed)
	controls.add_child(_play_pause_btn)
	controls.add_child(_step_button("+1s", _STEP_S))

	_seek_bar_root = Control.new()
	_seek_bar_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seek_bar_root.custom_minimum_size = Vector2(0, 36)
	controls.add_child(_seek_bar_root)

	_seek_slider = HSlider.new()
	_seek_slider.min_value = 0.0
	_seek_slider.max_value = 1.0
	_seek_slider.step = 0.0001
	_seek_slider.value = 0.0
	# FOCUS_NONE: a focused slider consumes the arrow keys (bound to the step)
	# and can swallow Space — see the play/pause note. Dragging still works.
	_seek_slider.focus_mode = Control.FOCUS_NONE
	_seek_slider.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_seek_bar_root.add_child(_seek_slider)
	_seek_slider.value_changed.connect(_on_seek_changed)
	_seek_slider.drag_started.connect(func() -> void: _seeking_user = true)
	# drag_ended flushes the rebuild that seek_drag deferred — a single
	# queue_free + respawn cycle at the final drag position instead of one
	# per slider step.
	_seek_slider.drag_ended.connect(func(_changed: bool) -> void:
		_seeking_user = false
		_driver.commit_drag())

	_time_label = _label("0:00 / 0:00", 12, _DIM)
	_time_label.custom_minimum_size = Vector2(96, 0)
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	controls.add_child(_time_label)

	_speed_btn = OptionButton.new()
	for i: int in _SPEEDS.size():
		_speed_btn.add_item(_SPEED_LABELS[i], i)
	_speed_btn.select(_DEFAULT_SPEED_IDX)
	_speed_btn.custom_minimum_size = Vector2(72, 36)
	# FOCUS_NONE so picking a speed doesn't leave the dropdown holding keyboard
	# focus — that was the "Space opens the time-scale menu instead of pausing"
	# bug. Clicking still opens the popup and selects normally.
	_speed_btn.focus_mode = Control.FOCUS_NONE
	_speed_btn.item_selected.connect(_on_speed_changed)
	controls.add_child(_speed_btn)

	# Event tick markers drawn under the seek bar (goals + period ends).
	_seek_bar_root.draw.connect(_draw_event_ticks)

	var hints: Label = _label(tr("REPLAY_TRANSPORT_HINTS"), 11, _DIM)
	hints.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hints)


func _step_button(text: String, seconds: float) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(48, 36)
	btn.add_theme_font_size_override("font_size", 13)
	# FOCUS_NONE for the play/pause button's reason: Space stays the pause key.
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(func() -> void: _driver.step_seconds(seconds))
	return btn


# ── Signal handlers ──────────────────────────────────────────────────────────

func _on_play_pause_pressed() -> void:
	_driver.toggle_pause()
	_update_play_pause_text()


func _on_seek_changed(value: float) -> void:
	if not _seeking_user:
		return  # programmatic update from _process
	var target_ts: float = _driver.get_start_ts() + value * _driver.get_duration()
	# seek_drag walks the clock and refreshes the visible frame without
	# emitting roster_rebuild_requested. The drag_ended handler calls
	# _driver.commit_drag() once the user releases the slider.
	_driver.seek_drag(target_ts)


func _on_speed_changed(idx: int) -> void:
	_driver.playback_speed = _SPEEDS[clampi(idx, 0, _SPEEDS.size() - 1)]


func _on_game_state_changed(game_state: Dictionary) -> void:
	_score_label_home.text = str(int(game_state.get("score0", 0)))
	_score_label_away.text = str(int(game_state.get("score1", 0)))
	_period_label.text = _format_period(int(game_state.get("period", 1)))
	_clock_label.text = _format_clock(float(game_state.get("time_remaining", 0.0)))


func _on_playback_ended() -> void:
	_update_play_pause_text()


func _process(_delta: float) -> void:
	if _driver == null:
		return
	if not _seeking_user:
		_seek_slider.set_value_no_signal(_driver.get_progress())
	_time_label.text = "%s / %s" % [
		_format_seconds(_driver.get_virtual_clock() - _driver.get_start_ts()),
		_format_seconds(_driver.get_duration()),
	]
	_seek_bar_root.queue_redraw()
	_refresh_penalties()
	if _camera_label != null and _director != null:
		_camera_label.text = "CAMERA: %s  ·  [C] cycle  ·  [↑↓] player  ·  RMB drag look" % _director.get_mode_label()


# Tick marks along the slider: the scoring team's primary color for goals,
# black for period ends. Driven by the slider's draw signal so they always sit
# at the correct screen-space x.
func _draw_event_ticks() -> void:
	if _driver == null or _seek_bar_root == null:
		return
	var dur: float = _driver.get_duration()
	if dur <= 0.0:
		return
	var rect: Rect2 = _seek_bar_root.get_rect()
	# Align ticks to the slider's grabber travel, not the full bar width: the
	# HSlider insets value 0→1 by half the grabber on each end, so ticks drawn
	# across the raw rect drift left of the playhead early and right of it late —
	# that was the "markers off, both before and after" symptom.
	var grab_w: float = 0.0
	if _seek_slider != null:
		var grabber: Texture2D = _seek_slider.get_theme_icon("grabber", "HSlider")
		if grabber != null:
			grab_w = float(grabber.get_width())
	var usable: float = maxf(rect.size.x - grab_w, 1.0)
	var start_ts: float = _driver.get_start_ts()
	for span: Dictionary in _penalty_spans:
		var from_x: float = grab_w * 0.5 + clampf((span.from - start_ts) / dur, 0.0, 1.0) * usable
		var to_x: float = grab_w * 0.5 + clampf((span.to - start_ts) / dur, 0.0, 1.0) * usable
		var ink: Color = MenuStyle.GOLD if span.team == -1 \
				else (_home_ink if span.team == 0 else _away_ink)
		_seek_bar_root.draw_rect(Rect2(from_x, rect.size.y - _PENALTY_SPAN_HEIGHT,
				maxf(to_x - from_x, 1.0), _PENALTY_SPAN_HEIGHT), ink)
	for event: Dictionary in _driver.get_events():
		if not event.data.has("kind"):
			continue
		var color: Color
		# Period ends draw a touch thicker than goals so the black boundary reads
		# as the heavier divider it is.
		var width: float = 2.0
		match String(event.data.kind):
			"goal":
				# Scoring team's primary color: home = team 0, away = team 1.
				color = _away_color if int(event.data.get("scoring_team_id", 0)) == 1 else _home_color
			"period_end":
				color = _PERIOD_TICK
				width = 3.5
			_:
				continue
		var progress: float = (event.host_ts - start_ts) / dur
		var x: float = grab_w * 0.5 + clampf(progress, 0.0, 1.0) * usable
		_seek_bar_root.draw_line(Vector2(x, 4), Vector2(x, rect.size.y - 4), color, width)


func _update_play_pause_text() -> void:
	if _play_pause_btn == null or _driver == null:
		return
	_play_pause_btn.text = "▶" if _driver.is_paused() else "⏸"


# ── Input ────────────────────────────────────────────────────────────────────

# Escape lives in _shortcut_input so it fires before any focused Control's
# _gui_input can swallow it (clicking the speed dropdown or seek slider sets
# focus on those, and some Godot Control internals consume Escape to release
# focus). _shortcut_input is the canonical home for global shortcuts that
# must work regardless of focus.
func _shortcut_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		# Escape closes the stats scoreboard first if it's open, before the
		# pause-menu cascade (CLAUDE.md: every overlay closes via ui_cancel).
		if _scoreboard != null and _scoreboard.visible:
			_scoreboard.hide_board()
			get_viewport().set_input_as_handled()
			return
		_toggle_pause_menu()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed:
		return
	# Pause menu blocks playback shortcuts so the user doesn't accidentally
	# scrub or change speed while picking a menu option. Escape (handled in
	# _shortcut_input) is the only key that still flows through.
	if _pause_menu_container != null and _pause_menu_container.visible:
		return
	var key: InputEventKey = event as InputEventKey
	# The arrows repeat while held, which scrubs; everything else skips OS
	# auto-repeat so one tap is one frame-step or speed change.
	if key.echo and key.keycode != KEY_LEFT and key.keycode != KEY_RIGHT:
		return
	var step_s: float = _LONG_STEP_S if key.shift_pressed else _STEP_S
	match key.keycode:
		KEY_TAB:
			# Toggle the full stats scoreboard. Works while playing or paused;
			# Escape (in _shortcut_input) closes it ahead of the pause menu.
			if _scoreboard != null:
				_scoreboard.toggle_board()
			get_viewport().set_input_as_handled()
		KEY_SPACE:
			_on_play_pause_pressed()
			get_viewport().set_input_as_handled()
		KEY_BRACKETLEFT:
			_step_speed(-1)
			get_viewport().set_input_as_handled()
		KEY_BRACKETRIGHT:
			_step_speed(1)
			get_viewport().set_input_as_handled()
		KEY_LEFT:
			_driver.step_seconds(-step_s)
			get_viewport().set_input_as_handled()
		KEY_RIGHT:
			_driver.step_seconds(step_s)
			get_viewport().set_input_as_handled()
		KEY_COMMA:
			if _driver.is_paused():
				_driver.step_frame(-1)
				get_viewport().set_input_as_handled()
		KEY_PERIOD:
			if _driver.is_paused():
				_driver.step_frame(1)
				get_viewport().set_input_as_handled()


func _step_speed(direction: int) -> void:
	var idx: int = clampi(_speed_btn.selected + direction, 0, _SPEEDS.size() - 1)
	if idx == _speed_btn.selected:
		return
	_speed_btn.select(idx)
	_on_speed_changed(idx)


func _exit_to_free_play() -> void:
	GameManager.return_to_free_play()


# Escape and the × button funnel through here. Cascades: options open → close
# options; menu open → close menu (resume); nothing open → open menu (pause).
func _toggle_pause_menu() -> void:
	if _pause_options_container != null and _pause_options_container.visible:
		_close_pause_options()
		return
	if _pause_menu_container != null and _pause_menu_container.visible:
		_close_pause_menu()
		return
	_open_pause_menu()


func _open_pause_menu() -> void:
	if _pause_menu_container == null:
		return
	_was_paused_before_menu = _driver.is_paused() if _driver != null else true
	if _driver != null and not _was_paused_before_menu:
		_driver.pause()
		_update_play_pause_text()
	_pause_menu_container.visible = true
	# Controller: land on Resume and wall the transport chrome off, so the D-pad
	# can't step out of the menu and onto the seek slider behind it.
	ControllerNav.open_modal(_chrome_root, _pause_menu_vbox)


func _close_pause_menu() -> void:
	if _pause_menu_container == null:
		return
	_pause_menu_container.visible = false
	ControllerNav.close_modal(_chrome_root)
	# Only auto-resume if the user wasn't paused before opening the menu.
	# Otherwise they'd have to re-pause on every escape press.
	if _driver != null and not _was_paused_before_menu:
		_driver.play()
		_update_play_pause_text()


func _open_pause_options() -> void:
	if _pause_options_container != null:
		_pause_options_container.visible = true
		ControllerNav.set_subtree_focusable(_pause_menu_container, false)
		if _pause_options_panel != null:
			_pause_options_panel.focus_active_tab()


func _close_pause_options() -> void:
	if _pause_options_container != null:
		_pause_options_container.visible = false
		ControllerNav.set_subtree_focusable(_pause_menu_container, true)
		ControllerNav.focus_first(_pause_menu_vbox)


# ── Helpers ──────────────────────────────────────────────────────────────────

func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _team_badge(text: String, bg: Color) -> PanelContainer:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(3)
	style.set_content_margin(SIDE_LEFT, 6)
	style.set_content_margin(SIDE_RIGHT, 6)
	style.set_content_margin(SIDE_TOP, 3)
	style.set_content_margin(SIDE_BOTTOM, 3)
	var badge := PanelContainer.new()
	badge.add_theme_stylebox_override("panel", style)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var lum: float = 0.299 * bg.r + 0.587 * bg.g + 0.114 * bg.b
	var fg: Color = Color(0.06, 0.06, 0.06) if lum > 0.4 else _WHITE
	badge.add_child(_label(text, 11, fg))
	return badge


func _format_period(p: int) -> String:
	match p:
		1: return "1ST"
		2: return "2ND"
		3: return "3RD"
		_: return "P%d" % p


func _format_clock(t: float) -> String:
	var secs: int = int(ceil(t))
	return "%d:%02d" % [secs / 60, secs % 60]


func _format_seconds(s: float) -> String:
	var secs: int = int(s)
	return "%d:%02d" % [secs / 60, secs % 60]
