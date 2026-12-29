extends GutTest

# The title card's player: built when no other figure is, and in frame whatever
# their build and pose.

const _VIEW := Vector2(1920.0, 1080.0)


func test_one_figure_a_frame() -> void:
	await get_tree().process_frame
	FigurePacer.claim()
	assert_false(FigurePacer.claim(), "a second figure waits for the next frame")
	await get_tree().process_frame
	assert_true(FigurePacer.claim())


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
