extends GutTest

# The players on the title card and in the lobby: built one a frame, rebuilt only
# when they change, and in frame whatever their build and pose.

const _VIEW := Vector2(1920.0, 1080.0)


func _look(player_name: String, height: int = PlayerAttributes.HEIGHT_MEDIUM) -> PlayerLook:
	var look := PlayerLook.new()
	look.player_name = player_name
	look.jersey_number = 9
	look.attributes = PlayerAttributes.new(height,
			PlayerAttributes.weight_for_frame_t(height, 0.5),
			PlayerAttributes.GEAR_BALANCED, PlayerAttributes.GEAR_BALANCED,
			PlayerAttributes.GEAR_BALANCED, PlayerAttributes.GEAR_BALANCED)
	return look


func test_one_figure_a_frame() -> void:
	await get_tree().process_frame
	FigurePacer.claim()
	assert_false(FigurePacer.claim(), "a second figure waits for the next frame")
	await get_tree().process_frame
	assert_true(FigurePacer.claim())


func test_a_bench_keeps_the_figures_of_whoever_stays() -> void:
	var backdrop := LobbyArenaBackdrop.new()
	add_child_autofree(backdrop)
	backdrop.set_team_color_slots(0, 1)
	backdrop.set_benches([[_look("Ada"), _look("Bo")], [_look("Ada")]])
	for _i: int in 6:
		await get_tree().process_frame
	var home: Dictionary = backdrop._figures[0]
	assert_eq(home.size(), 2)
	assert_eq(backdrop._figures[1].size(), 1)
	var bo: LockerMannequin = home.values()[1]
	backdrop.set_benches([[_look("Bo"), _look("Cy")], []])
	assert_eq(home.values(), [bo], "Ada has left and Bo is the same figure")
	assert_eq(backdrop._figures[1].size(), 0)
	for _i: int in 4:
		await get_tree().process_frame
	assert_eq(home.size(), 2, "Cy has sat down")
	assert_lt(bo.position.distance_to(backdrop._seat(0, 0, 2)), 0.001, "Bo slid along")


func test_a_portrait_is_redrawn_only_for_a_new_look() -> void:
	var portrait := PlayerPortrait.new(Vector2(96.0, 96.0), 1.0)
	add_child_autofree(portrait)
	portrait.show_player(_look("Ada"), 0, 0)
	for _i: int in 4:
		await get_tree().process_frame
	var figure: Node3D = portrait._stage._figures[0]
	portrait.show_player(_look("Ada"), 0, 0)
	assert_eq(portrait._stage._figures, [figure] as Array[Node3D])
	portrait.show_player(_look("Ada"), 1, 0)
	assert_eq(portrait._stage._figures.size(), 0, "a new club is a new figure")
	portrait.show_player(null, 1, 0)
	assert_false(portrait.visible)
	assert_eq(portrait._stage.figure_count(), 0)


func test_only_fielded_cards_make_room_for_a_portrait() -> void:
	var grid := SlotGridPanel.new()
	add_child_autofree(grid)
	var looks: Dictionary[int, PlayerLook] = {LobbySlotKey.encode(1, 2): _look("Ada")}
	grid.show_players(looks, 0, 1)
	assert_true((grid._portraits[1][2] as PlayerPortrait).visible)
	assert_gt((grid._main_rows[1][2] as Control).offset_left, 0.0)
	assert_null(grid._portraits[0][0])
	assert_eq((grid._main_rows[0][0] as Control).offset_left, 0.0)
	grid.show_players({} as Dictionary[int, PlayerLook], 0, 1)
	assert_false((grid._portraits[1][2] as PlayerPortrait).visible)
	assert_eq((grid._main_rows[1][2] as Control).offset_left, 0.0)


func test_the_title_frames_every_build_in_every_pose() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(_VIEW)
	add_child_autofree(view)
	var backdrop := TitleBackdrop.new()
	view.add_child(backdrop)
	backdrop.set_process(false)
	var draft := PlayerDraft.new()
	for height: int in [PlayerAttributes.HEIGHT_MIN, PlayerAttributes.HEIGHT_MAX]:
		for hand: bool in [true, false]:
			for pose: int in FigurePoses.count():
				draft.set_height(height)
				draft.is_left_handed = hand
				draft.star_pose = pose
				backdrop.show_player(draft)
				for sway: float in [0.25, 0.75]:
					backdrop._sway_s = sway * TitleBackdrop._SWAY_PERIOD_S
					backdrop._move_camera(0.0)
					var what: String = "%s, %d in, lefty %s" % [FigurePoses.NAME_KEYS[pose], height, hand]
					for focus: int in [LockerMannequin.Focus.HELMET, LockerMannequin.Focus.BLADE]:
						var at: Vector2 = backdrop._camera.unproject_position(
								backdrop._figure.to_global(backdrop._figure.focus_anchor(focus)))
						assert_between(at.x, _VIEW.x * Boot._MENU_WIDTH, _VIEW.x, what)
						assert_between(at.y, 0.0, _VIEW.y, what)
