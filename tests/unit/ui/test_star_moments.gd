extends GutTest

# The players shown as themselves: the opening lineup's figures, the podium's,
# and the cut to a goal's scorer.

const _HOME: int = 1
const _AWAY: int = 5
const _SKATER: PackedScene = preload("res://Scenes/Skater.tscn")


func _record(slot: int, team_id: int) -> PlayerRecord:
	var team := Team.new()
	team.team_id = team_id
	var record := PlayerRecord.new(team_id * 10 + slot, slot, false, team)
	record.player_name = "P%d%d" % [team_id, slot]
	return record


func _line(size: int, team_id: int) -> Array[PlayerRecord]:
	var out: Array[PlayerRecord] = []
	for slot: int in size:
		out.append(_record(slot, team_id))
	return out


func _final(stars: int) -> GameOverSummary:
	var summary := GameOverSummary.new()
	summary.home_club = _HOME
	summary.away_club = _AWAY
	for i: int in stars:
		var record: PlayerRecord = _record(i, 0)
		summary.star_names.append(record.player_name)
		summary.star_clubs.append(_HOME)
		summary.star_lines.append("")
		summary.star_titles.append("")
		summary.star_looks.append(record.look())
		summary.star_sides.append(0)
		summary.star_goalies.append(false)
	return summary


func _stage_of(root: Node) -> FigureStage:
	return root.find_children("*", "TextureRect", true, false).filter(
			func(n: Node) -> bool: return n is FigureStage)[0] as FigureStage


func _waiting_x(stage: FigureStage) -> Array:
	return (stage.get("_waiting") as Array).map(
			func(spot: Dictionary) -> float: return spot["x_px"])


# ── Lineup ───────────────────────────────────────────────────────────────────

func test_the_line_stands_as_it_does_on_the_ice() -> void:
	var slots: Array = MatchupIntroOverlay._left_to_right(_line(5, 0)).map(
			func(r: PlayerRecord) -> int: return r.team_slot)
	assert_eq(slots, [3, 1, 0, 2, 4], "LD LW C RW RD")
	slots = MatchupIntroOverlay._left_to_right(_line(3, 0)).map(
			func(r: PlayerRecord) -> int: return r.team_slot)
	assert_eq(slots, [1, 0, 2])


func test_every_player_gets_a_figure_over_his_name() -> void:
	var overlay := MatchupIntroOverlay.new()
	add_child_autofree(overlay)
	overlay.present(_line(5, 0), _line(4, 1), _HOME, _AWAY)
	for side: Array in [["_home", 5], ["_away", 4]]:
		var parts: Dictionary = overlay.get(side[0])
		var stage: FigureStage = parts.stage
		assert_eq(stage.figure_count(), side[1])
		var xs: Array = _waiting_x(stage)
		for i: int in xs.size():
			var cell: float = MatchupIntroOverlay._PANEL_WIDTH / xs.size()
			assert_almost_eq(xs[i] as float, cell * (i + 0.5), 0.01)


func test_each_moment_strikes_its_own_pick() -> void:
	var record: PlayerRecord = _record(0, 0)
	record.pose_code = FigurePoses.pack(FigurePoses.Pose.ANTHEM, FigurePoses.Pose.OVERHEAD)
	var overlay := MatchupIntroOverlay.new()
	add_child_autofree(overlay)
	overlay.present([record], [_record(0, 1)], _HOME, _AWAY)
	var home: FigureStage = (overlay.get("_home") as Dictionary).stage
	assert_eq((home.get("_waiting") as Array)[0]["pose"], FigurePoses.Pose.ANTHEM)
	var summary: GameOverSummary = _final(1)
	summary.star_looks[0] = record.look()
	var popup := GameOverPopup.new()
	add_child_autofree(popup)
	popup.present(summary)
	assert_eq((_stage_of(popup).get("_waiting") as Array)[0]["pose"], FigurePoses.Pose.OVERHEAD)


# ── Podium ───────────────────────────────────────────────────────────────────

func test_each_star_stands_over_his_card() -> void:
	for stars: int in [1, 2, 3]:
		var popup := GameOverPopup.new()
		add_child_autofree(popup)
		popup.present(_final(stars))
		await wait_process_frames(2)
		var stage: FigureStage = popup.get("_star_stage")
		var cards: Array[StarCard] = popup.get("_star_cards")
		var xs: Array = (stage.get("_waiting") as Array).map(func(spot: Dictionary) -> float:
			return stage.global_position.x + (spot["x_px"] as float))
		assert_eq(xs.size(), stars)
		for rank: int in stars:
			var center: float = cards[rank].get_global_rect().get_center().x
			assert_true(xs.any(func(x: float) -> bool: return absf(x - center) < 2.0),
					"%d stars: none stands over card %d at %.0f, only %s" % [stars, rank, center, xs])


func test_the_podium_empties_with_the_screen() -> void:
	var popup := GameOverPopup.new()
	add_child_autofree(popup)
	popup.present(_final(3))
	popup.hide_popup()
	assert_eq(_stage_of(popup).figure_count(), 0)


func test_the_result_is_worded_for_the_player() -> void:
	var banner := GameOverBanner.new()
	add_child_autofree(banner)
	var summary: GameOverSummary = _final(1)
	summary.home_score = 4
	summary.away_score = 1
	summary.result_text = "CLUB WINS"
	var headline: Label = banner.get("_headline") as Label
	for personal: GameOverSummary.Personal in [GameOverSummary.Personal.NONE,
			GameOverSummary.Personal.VICTORY, GameOverSummary.Personal.DEFEAT]:
		summary.personal = personal
		banner.show_result(summary)
		var won: bool = personal == GameOverSummary.Personal.VICTORY
		var lost: bool = personal == GameOverSummary.Personal.DEFEAT
		assert_eq((banner.get("_gold_edge") as Control).visible, won)
		assert_eq((banner.get("_shade") as Control).visible, lost)
		if won:
			assert_eq(headline.text, tr(&"GAME_OVER_VICTORY"))
		elif lost:
			assert_eq(headline.text, tr(&"GAME_OVER_DEFEAT"))
		else:
			assert_eq(headline.text, "CLUB WINS")
	summary.away_score = 4
	banner.show_result(summary)
	assert_false((banner.get("_ground") as Control).visible, "nobody's colors for a tie")


func test_hiding_the_ui_leaves_only_the_way_back() -> void:
	var popup := GameOverPopup.new()
	add_child_autofree(popup)
	watch_signals(popup)
	popup.present(_final(3))
	popup.call("_hide_ui")
	assert_signal_emitted_with_parameters(popup, "ui_hidden", [true])
	await wait_seconds(0.5)
	for graphic: Control in popup.call("_graphics"):
		assert_false(graphic.visible)
	assert_true((popup.get("_show_btn") as Button).visible)
	var press := InputEventAction.new()
	press.action = &"ui_cancel"
	press.pressed = true
	get_viewport().push_input(press)
	assert_signal_emitted_with_parameters(popup, "ui_hidden", [false])
	assert_true((popup.get("_banner") as Control).visible)
	assert_false((popup.get("_show_btn") as Button).visible)


func test_a_rematch_from_a_hidden_screen_gives_the_hud_back() -> void:
	var popup := GameOverPopup.new()
	add_child_autofree(popup)
	popup.present(_final(1))
	popup.call("_hide_ui")
	watch_signals(popup)
	popup.hide_popup()
	assert_signal_emitted_with_parameters(popup, "ui_hidden", [false])


func test_a_figure_comes_on_when_its_turn_comes() -> void:
	var stage := FigureStage.new(Vector2(400.0, 300.0), 150.0, 10.0)
	add_child_autofree(stage)
	stage.set_process(false)
	stage.add_figure(PlayerLook.new(), false, TeamColorRegistry.get_colors(_HOME, 0),
			FigurePoses.Pose.READY, 100.0, 1.0)
	stage.add_figure(PlayerLook.new(), true, TeamColorRegistry.get_colors(_HOME, 0),
			FigurePoses.Pose.SALUTE, 300.0, 1.0, 1.0)
	await get_tree().process_frame
	stage._process(0.1)
	assert_eq((stage.get("_figures") as Array).size(), 1)
	stage._process(0.1)
	assert_eq((stage.get("_figures") as Array).size(), 1, "the second is not due")
	# One figure is built a frame.
	await get_tree().process_frame
	stage._process(1.0)
	var figures: Array[Node3D] = stage.get("_figures")
	assert_eq(figures.size(), 2)
	assert_true(figures[1] is Keeper, "a goalie stands in his own gear")
	assert_gt(figures[0].position.x, figures[1].position.x, "left to right as the camera sees them")
	assert_false(stage.is_processing(), "nothing left to bring on")


# ── Goal close-up ────────────────────────────────────────────────────────────

func test_the_close_up_hands_the_view_back() -> void:
	var play := Camera3D.new()
	add_child_autofree(play)
	play.make_current()
	var skater: Skater = _SKATER.instantiate() as Skater
	add_child_autofree(skater)
	var close_up := ScorerCamera.new()
	add_child_autofree(close_up)

	close_up.cut_to(skater, PackedVector2Array())
	assert_true(close_up.current)
	assert_true(GameManager.is_close_up_on_air, "the play camera's chrome stands down")
	close_up.release()
	assert_true(play.current)
	assert_false(GameManager.is_close_up_on_air)

	close_up.cut_to(skater, PackedVector2Array())
	close_up._process(60.0)
	assert_true(play.current, "with no replay to hand over to, it lets go by itself")
	assert_false(GameManager.is_close_up_on_air)


func test_a_view_taken_over_is_not_taken_back() -> void:
	var play := Camera3D.new()
	add_child_autofree(play)
	play.make_current()
	var skater: Skater = _SKATER.instantiate() as Skater
	add_child_autofree(skater)
	var close_up := ScorerCamera.new()
	add_child_autofree(close_up)
	close_up.cut_to(skater, PackedVector2Array())
	var other := Camera3D.new()
	add_child_autofree(other)
	other.make_current()
	close_up._process(0.01)
	assert_false(close_up.is_on_air())
	assert_true(other.current)
