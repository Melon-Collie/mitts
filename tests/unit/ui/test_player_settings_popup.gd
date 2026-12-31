extends GutTest

# The player screen builds its regions and rows in code, so nothing but running
# it proves the rows are wired to the catalogues and the draft, and that a pick
# reaches the figure and the stat panel. Apply writes PlayerPrefs to disk, so it
# is left alone here; what is pinned is everything up to it. The case's own
# geometry and camera are test_player_case.gd's.

const R := PlayerSettingsPopup.Region
const F := LockerMannequin.Focus

var _popup: PlayerSettingsPopup = null
var _saved_gear: int = 0
var _saved_build: Array[int] = []


func before_each() -> void:
	_saved_gear = PlayerPrefs.gear_style_code
	_saved_build = [PlayerPrefs.attr_height, PlayerPrefs.attr_weight, PlayerPrefs.attr_profile,
			PlayerPrefs.attr_curve, PlayerPrefs.attr_flex, PlayerPrefs.attr_length]
	PlayerPrefs.gear_style_code = GearStyleConfig.new(GearModelRegistry.SKATE_RETRO,
			GearModelRegistry.GLOVE_CONTRAST, GearStyleConfig.LACE_DEFAULT_INDEX,
			StickModelRegistry.count() - 1, GearModelRegistry.FACE_VISOR).to_code()
	PlayerPrefs.set_player_attributes(PlayerAttributes.neutral())
	_popup = PlayerSettingsPopup.new()
	add_child_autofree(_popup)
	_popup.open()


func after_each() -> void:
	PlayerPrefs.gear_style_code = _saved_gear
	PlayerPrefs.set_player_attributes(PlayerAttributes.new(_saved_build[0], _saved_build[1],
			_saved_build[2], _saved_build[3], _saved_build[4], _saved_build[5]))


func _btn(field: String) -> OptionButton:
	return _popup.get(field) as OptionButton


func _paint() -> StickPaintRows:
	return _popup.get("_stick_paint") as StickPaintRows


func _head_btn(field: String) -> OptionButton:
	return _head().get(field) as OptionButton


func _head_btns(field: String) -> Array:
	return _head().get(field) as Array


func _head() -> PlayerHeadRows:
	return _popup.get("_head_rows") as PlayerHeadRows


func _buttons(field: String) -> Array:
	return _popup.get(field) as Array


func _draft() -> PlayerDraft:
	return _popup.get("_draft") as PlayerDraft


func _club_row() -> PlayerClubRow:
	return _popup.get("_club_row") as PlayerClubRow


func _case() -> PlayerCase:
	return _popup.get("_case") as PlayerCase


func _gear_row(field: StringName) -> Object:
	for r: Object in _popup.get("_gear_rows") as Array:
		if r.get("field") == field:
			return r
	return null


func _press(buttons: Array, index: int) -> void:
	(buttons[index] as Button).pressed.emit()


func _picked(buttons: Array) -> int:
	for i: int in buttons.size():
		if (buttons[i] as Button).button_pressed:
			return i
	return -1


func test_every_row_lists_its_catalogue_with_the_saved_picks() -> void:
	assert_eq(_btn("_skate_btn").item_count, GearModelRegistry.skate_count())
	assert_eq(_btn("_glove_btn").item_count, GearModelRegistry.glove_count())
	assert_eq(_paint().pattern_button().item_count, StickModelRegistry.listed().size())
	assert_eq(_btn("_tuck_btn").item_count, GearModelRegistry.tuck_count())
	assert_eq(_head_btn("_facial_btn").item_count, HairStyleRegistry.facial_count())
	assert_eq(_head_btns("_face_gear_btns").size(), GearModelRegistry.face_count())
	assert_eq(_head_btns("_helmet_btns").size(), GearModelRegistry.helmet_count())
	assert_eq(_head_btn("_hair_btn").item_count, HairStyleRegistry.pickable_hair().size())
	assert_eq(_head_btn("_hair_btn").get_item_index(HairStyleRegistry.HAIR_LONG), -1,
			"a retired style is not offered")
	assert_eq(_head_btns("_hair_color_buttons").size(), HairStyleRegistry.color_count())
	assert_eq(_head_btns("_skin_buttons").size(), SkinToneRegistry.TONES.size())
	assert_eq(_btn("_skate_btn").selected, GearModelRegistry.SKATE_RETRO)
	assert_eq(_btn("_glove_btn").selected, GearModelRegistry.GLOVE_CONTRAST)
	assert_eq(_paint().pattern_button().selected,
			StickModelRegistry.listed().find(StickModelRegistry.count() - 1))
	assert_eq(_picked(_head_btns("_face_gear_btns")), GearModelRegistry.FACE_VISOR)


# A reward is listed once its Game Puck is earned and never before; headless
# there is no Steam, so nothing is earned and the list is the free spans.
func test_the_coverage_list_offers_only_what_the_player_may_wear() -> void:
	var btn: OptionButton = (_popup.get("_coverage") as TapeCoverageList).button()
	var earned: Array[String] = PlayerPrefs.earned_rewards()
	var open: Array[int] = CosmeticUnlocks.available(CosmeticUnlocks.TAPE_SPAN, earned)
	assert_eq(btn.item_count, open.size())
	for i: int in btn.item_count:
		assert_has(open, btn.get_item_id(i))


func test_a_pose_row_shows_its_pose_until_another_row_is_reached() -> void:
	var rows: PlayerPoseRows = _popup.get("_pose_rows")
	var btns: Array[OptionButton] = rows.get("_btns")
	var figure: LockerMannequin = _case().get("_mannequin") as LockerMannequin
	assert_eq(figure.pose, FigurePoses.Pose.READY)
	var star: OptionButton = btns[PlayerPoseRows.Moment.STAR]
	star.item_selected.emit(star.get_item_index(FigurePoses.Pose.FIST_PUMP))
	assert_eq(_draft().star_pose, FigurePoses.Pose.FIST_PUMP)
	assert_eq(_draft().lineup_pose, PlayerDraft.from_prefs().lineup_pose, "the lineup keeps its own")
	assert_eq(figure.pose, FigurePoses.Pose.FIST_PUMP)
	btns[PlayerPoseRows.Moment.LINEUP].mouse_entered.emit()
	assert_eq(figure.pose, _draft().lineup_pose)
	btns[PlayerPoseRows.Moment.STAR].mouse_entered.emit()
	_case().frame(F.HELMET)
	assert_eq(figure.pose, FigurePoses.Pose.READY)


# The model items are rebuilt when the team changes — their TEAM zones resolve
# against the kit — so re-opening and re-picking must re-list, not append.
func test_reopening_and_a_team_change_do_not_stack_items() -> void:
	_popup.call("_cancel")
	_popup.open()
	_club_row().picker().picked.emit(1)
	assert_eq(_btn("_skate_btn").item_count, GearModelRegistry.skate_count())
	assert_eq(_btn("_glove_btn").item_count, GearModelRegistry.glove_count())
	assert_eq(_btn("_skate_btn").selected, GearModelRegistry.SKATE_RETRO)


func test_a_model_pick_lands_in_the_draft_and_on_the_figure() -> void:
	var mannequin: LockerMannequin = _case().get("_mannequin") as LockerMannequin
	var paint: BodyZonePaint = (mannequin.get("_kit") as FigureKit).get("_paint") as BodyZonePaint
	var boot: int = SkaterMeshBuilder.LegSurface.FOOT_L_SHELL
	var before: Color = paint.zone(boot).albedo_color
	_btn("_skate_btn").item_selected.emit(GearModelRegistry.SKATE_WHITEOUT)
	assert_eq(_draft().gear().skate_model, GearModelRegistry.SKATE_WHITEOUT)
	assert_ne(paint.zone(boot).albedo_color, before, "the figure re-dresses")


# A pattern pick starts from that pattern's own colours and shows only the
# zones it paints; a zone pick paints that zone and keeps the others.
func test_a_stick_pattern_shows_its_zones_and_a_zone_pick_paints_it() -> void:
	var btn: OptionButton = _paint().pattern_button()
	btn.item_selected.emit(StickModelRegistry.listed().find(StickModelRegistry.PATTERN_SPLIT))
	assert_eq(_draft().gear().stick_model, StickModelRegistry.PATTERN_SPLIT)
	assert_false(_draft().tape().paint_custom, "a fresh pattern wears its defaults")
	for zone: int in StickModelRegistry.ZONE_COUNT:
		var row: Control = _paint().zone_dropdown(zone).get_parent().get_parent() as Control
		assert_eq(row.visible, StickModelRegistry.has_zone(StickModelRegistry.PATTERN_SPLIT, zone),
				"zone %d row" % zone)
	_paint().zone_dropdown(StickModelRegistry.Zone.BAND1).selected.emit(
			TapeColorRegistry.BLACK_INDEX)
	var expected: Array[int] = StickModelRegistry.default_zones(StickModelRegistry.PATTERN_SPLIT)
	expected[StickModelRegistry.Zone.BAND1] = TapeColorRegistry.BLACK_INDEX
	assert_true(_draft().tape().paint_custom)
	assert_eq(_draft().tape().paint, expected)
	btn.item_selected.emit(StickModelRegistry.listed().find(StickModelRegistry.PATTERN_WOOD))
	assert_false(_draft().tape().paint_custom, "a new pattern drops the old paint")
	assert_false((_paint().zone_dropdown(StickModelRegistry.Zone.SHAFT).get_parent().get_parent()
			as Control).visible, "wood's shaft is not paint")


# The hair picker skips retired styles, so its rows are not style indices.
func _pick_hair(style: int) -> void:
	var btn: OptionButton = _head_btn("_hair_btn")
	btn.item_selected.emit(btn.get_item_index(style))


# The hair lives in the packed gear code beside the equipment; a pick must land
# in the pending code without disturbing the equipment fields.
func test_a_hair_pick_lands_in_the_draft_and_nowhere_else() -> void:
	_pick_hair(HairStyleRegistry.HAIR_MULLET)
	_head_btn("_facial_btn").item_selected.emit(HairStyleRegistry.FACIAL_GOATEE)
	_press(_head_btns("_hair_color_buttons"), 5)
	var gear: GearStyleConfig = _draft().gear()
	assert_eq(gear.hair_style, HairStyleRegistry.HAIR_MULLET)
	assert_eq(gear.facial_hair, HairStyleRegistry.FACIAL_GOATEE)
	assert_eq(gear.hair_color, 5)
	assert_eq(gear.skate_model, GearModelRegistry.SKATE_RETRO, "the equipment is untouched")
	assert_eq(gear.helmet_face, GearModelRegistry.FACE_VISOR)
	assert_eq(_picked(_head_btns("_hair_color_buttons")), 5, "one swatch is ringed")
	assert_eq(_head_btn("_hair_btn").get_selected_id(), HairStyleRegistry.HAIR_MULLET)
	assert_false((_popup.get("_apply_btn") as Button).disabled, "Apply wakes up")


func test_a_face_pick_changes_its_own_field_alone() -> void:
	var lists: Dictionary = _head().get("_lists")
	(lists[&"nose"] as OptionButton).item_selected.emit(FaceStyleRegistry.Nose.HOOKED)
	_press(_head_btns("_mark_buttons"), FaceStyleRegistry.Mark.SCAR_CHEEK)
	_press(_head_btns("_mark_buttons"), FaceStyleRegistry.Mark.FRECKLES)
	_press(_head_btns("_mark_buttons"), FaceStyleRegistry.Mark.FRECKLES)
	_press(_head_btns("_skin_buttons"), 0)
	var face: FaceConfig = _draft().face()
	assert_eq(face.nose, FaceStyleRegistry.Nose.HOOKED)
	assert_eq(face.marks, 1 << FaceStyleRegistry.Mark.SCAR_CHEEK, "marks stack, and come off")
	assert_eq(face.skin_tone, SkinToneRegistry.DISPLAY_ORDER[0], "swatches run light to deep")
	assert_eq(face.shape, PlayerDraft.from_prefs().face().shape)


func test_a_preset_shows_as_picked_until_the_face_leaves_it() -> void:
	var btn: OptionButton = _head_btn("_preset_btn")
	btn.item_selected.emit(3)
	assert_eq(FacePresets.matching(_draft().face(), _draft().gear()), 2)
	assert_eq(btn.selected, 3)
	assert_eq(_draft().gear().skate_model, GearModelRegistry.SKATE_RETRO, "the skates stay")
	_press(_head_btns("_mark_buttons"), FaceStyleRegistry.Mark.SCAR_CHIN)
	assert_eq(btn.selected, 0)


func test_randomize_rolls_a_legal_look() -> void:
	var before: int = _draft().face_code
	(_head().get("_random_btn") as Button).pressed.emit()
	assert_ne(_draft().face_code, before)
	assert_eq(FaceConfig.coerce(_draft().face_code), _draft().face_code)
	assert_eq(_draft().gear().helmet_face, GearModelRegistry.FACE_VISOR, "the helmet stays")


func test_cancel_drops_the_edits() -> void:
	_pick_hair(HairStyleRegistry.HAIR_BALD)
	_press((_gear_row(&"curve").get("buttons") as Array), 2)
	_popup.call("_cancel")
	_popup.open()
	assert_eq(_draft().gear().hair_style, HairStyleRegistry.HAIR_SHORT)
	assert_eq(_head_btn("_hair_btn").get_selected_id(), HairStyleRegistry.HAIR_SHORT)
	assert_eq(_draft().curve, PlayerAttributes.GEAR_BALANCED)
	assert_true((_popup.get("_apply_btn") as Button).disabled, "nothing pending")


func test_a_gear_pick_sets_the_dial_and_says_what_it_does() -> void:
	var profile: Object = _gear_row(&"profile")
	_press(profile.get("buttons") as Array, 2)
	assert_eq(_draft().profile, 2, "Power")
	assert_eq(_picked(profile.get("buttons") as Array), 2)
	assert_eq((profile.get("hint") as Label).text, tr(&"HINT_PROFILE_POWER"))


# A height move keeps the frame: a lean build stays lean as it grows.
func test_a_height_move_keeps_the_frame() -> void:
	var h: int = PlayerAttributes.HEIGHT_MEDIUM
	(_popup.get("_weight_slider") as HSlider).value_changed.emit(PlayerAttributes.weight_min(h))
	var frame: float = PlayerAttributes.frame_t_for(h, _draft().weight)
	(_popup.get("_height_slider") as HSlider).value_changed.emit(PlayerAttributes.HEIGHT_MAX)
	assert_eq(_draft().height, PlayerAttributes.HEIGHT_MAX)
	assert_eq(_draft().weight, PlayerAttributes.weight_for_frame_t(PlayerAttributes.HEIGHT_MAX, frame))
	var slider: HSlider = _popup.get("_weight_slider") as HSlider
	assert_eq(slider.min_value, float(PlayerAttributes.weight_min(PlayerAttributes.HEIGHT_MAX)),
			"the weight slider takes the new height's band")
	assert_eq(int(slider.value), _draft().weight)


# The flex buttons carry the stiffness number fitted to the weight.
func test_the_flex_buttons_follow_the_weight() -> void:
	var buttons: Array = _gear_row(&"flex").get("buttons") as Array
	var h: int = PlayerAttributes.HEIGHT_MEDIUM
	(_popup.get("_weight_slider") as HSlider).value_changed.emit(PlayerAttributes.weight_max(h))
	for i: int in buttons.size():
		assert_true((buttons[i] as Button).text.ends_with(
				str(PlayerAttributes.flex_number_for(_draft().weight, i))),
				"flex %d reads its fitted number" % i)


func test_the_stat_panel_reads_the_draft() -> void:
	var values: Array = (_popup.get("_stats") as BuildStatPanel).get("_values") as Array
	var top: Label = values[BuildReadout.Stat.TOP_SPEED] as Label
	assert_eq(top.text, "—", "neutral reads no change")
	_press(_gear_row(&"profile").get("buttons") as Array, 2)
	assert_true(top.text.begins_with("+"), "power skates read faster")


# Each region shows its own page, frames its own piece, and lights the stats its
# dials can move.
func test_a_region_shows_its_page_frames_its_piece_and_lights_its_stats() -> void:
	var pages: Array = _buttons("_pages")
	var rows: Array = (_popup.get("_stats") as BuildStatPanel).get("_rows") as Array
	_popup.call("_show_region", R.SKATES)
	for i: int in pages.size():
		assert_eq((pages[i] as Control).visible, i == R.SKATES, "page %d" % i)
	assert_eq(_case().get("_focus"), F.SKATES)
	var lit: Array[int] = BuildReadout.moved_by([BuildReadout.Dial.PROFILE])
	for s: int in BuildReadout.STAT_COUNT:
		var a: float = (rows[s] as Control).modulate.a
		if lit.has(s):
			assert_eq(a, 1.0, "%s is lit" % BuildReadout.NAME_KEYS[s])
		else:
			assert_lt(a, 1.0, "%s dims" % BuildReadout.NAME_KEYS[s])
	_popup.call("_show_region", R.HEAD)
	for s: int in BuildReadout.STAT_COUNT:
		assert_eq((rows[s] as Control).modulate.a, 1.0, "nothing to single out on the head")


func test_a_region_with_a_gameplay_row_stars_its_tab() -> void:
	var stars: Array = _buttons("_tab_stars")
	assert_true((stars[R.YOU] as Label).visible, "shoots")
	assert_true((stars[R.BODY] as Label).visible, "height and weight")
	assert_false((stars[R.HEAD] as Label).visible, "nothing on the head plays")
	assert_true((stars[R.STICK] as Label).visible)
	assert_true((stars[R.SKATES] as Label).visible)


# Landing on a row aims the case at the piece that row dresses — by focus (the
# pad) and by hover (the mouse), which lands on the CONTROL, not the row.
func test_a_row_aims_the_case_at_its_own_piece() -> void:
	var rows: Dictionary = {
		_btn("_skate_btn"): F.SKATES,
		_btn("_glove_btn"): F.GLOVES,
		_head_btns("_face_gear_btns")[0]: F.HELMET,
		(_gear_row(&"length").get("buttons") as Array)[0]: F.STICK,
		(_gear_row(&"flex").get("buttons") as Array)[0]: F.STICK,
		_paint().pattern_button(): F.STICK,
		_paint().zone_dropdown(StickModelRegistry.Zone.WORDMARK).focus_target(): F.STICK,
		_paint().zone_dropdown(StickModelRegistry.Zone.BLADE).focus_target(): F.BLADE,
		(_gear_row(&"curve").get("buttons") as Array)[0]: F.BLADE,
		(_popup.get("_coverage") as TapeCoverageList).button(): F.BLADE,
		_btn("_style_btn"): F.GRIP,
		(_popup.get("_height_slider") as Control): F.FULL,
	}
	for control: Control in rows:
		_case().frame(F.SKATES if rows[control] != F.SKATES else F.HELMET)
		control.focus_entered.emit()
		assert_eq(_case().get("_focus"), rows[control], "%s aims on focus" % control)
		_case().frame(F.SKATES if rows[control] != F.SKATES else F.HELMET)
		control.mouse_entered.emit()
		assert_eq(_case().get("_focus"), rows[control], "%s aims on hover" % control)


# SwatchDropdown is a FOCUS_NONE wrapper whose inner button takes the focus, so
# watching the wrapper would connect a signal that never fires.
func test_the_swatch_rows_reframe_the_case_too() -> void:
	var rows: Dictionary = {
		"_blade_color_dd": F.BLADE,
		"_knob_color_dd": F.GRIP,
		"_lace_dd": F.SKATES,
		"_toe_color_dd": F.BLADE,
	}
	for field: String in rows:
		var dd: SwatchDropdown = _popup.get(field) as SwatchDropdown
		assert_eq(dd.focus_mode, Control.FOCUS_NONE,
				"%s is still a wrapper — if this changed, so did the wiring" % field)
		_case().frame(F.FULL)
		dd.focus_target().focus_entered.emit()
		assert_eq(_case().get("_focus"), rows[field], "%s aims the case" % field)
		_case().frame(F.FULL)
		dd.focus_target().mouse_entered.emit()
		assert_eq(_case().get("_focus"), rows[field], "%s aims it on hover too" % field)


# A control the focus search skips is a pick a controller player cannot make.
func test_every_row_control_is_pad_reachable() -> void:
	var controls: Array[Control] = [_btn("_skate_btn"), _btn("_glove_btn"),
		_paint().pattern_button(), (_popup.get("_coverage") as TapeCoverageList).button(),
		_btn("_style_btn"), _btn("_tuck_btn"), _club_row().button(),
		_head_btn("_hair_btn"), _head_btn("_facial_btn"), _popup.get("_height_slider") as Control,
		_popup.get("_weight_slider") as Control, _popup.get("_name_field") as Control,
		_popup.get("_number_field") as Control]
	for field: String in ["_blade_color_dd", "_knob_color_dd", "_lace_dd", "_toe_color_dd"]:
		controls.append((_popup.get(field) as SwatchDropdown).focus_target())
	for field: String in ["_shoots_btns", "_position_btns", "_tab_btns"]:
		for b: Control in _buttons(field):
			controls.append(b)
	for field: String in ["_helmet_btns", "_face_gear_btns", "_hair_color_buttons", "_skin_buttons",
			"_eye_color_buttons", "_mark_buttons"]:
		for b: Control in _head_btns(field):
			controls.append(b)
	for list: OptionButton in (_head().get("_lists") as Dictionary).values():
		controls.append(list)
	controls.append_array([_head_btn("_preset_btn"), _head().get("_random_btn") as Control])
	for r: Object in _popup.get("_gear_rows") as Array:
		for b: Control in r.get("buttons") as Array:
			controls.append(b)
	for c: Control in controls:
		assert_ne(c.focus_mode, Control.FOCUS_NONE, "%s can be focused" % c)


# The banner is the draft's, so a change reads there before it is applied.
func test_the_banner_follows_the_draft() -> void:
	var banner: PlayerBanner = _popup.get("_banner") as PlayerBanner
	_popup.call("_on_name_text_changed", "Rocket")
	_popup.call("_on_number_text_changed", "9")
	assert_eq((banner.get("_name") as Label).text, "ROCKET")
	assert_eq((banner.get("_number") as Label).text, "9")
	var club: int = (_draft().color_slot + 1) % TeamColorRegistry.get_all_slots().size()
	_club_row().button().pressed.emit()
	assert_true(_club_row().picker().visible)
	((_club_row().picker().get("_grid")) as ClubGrid).button(club).pressed.emit()
	assert_false(_club_row().picker().visible, "a pick closes the picker")
	assert_eq(_draft().color_slot, club)
	assert_eq(banner.ink(), TeamColorRegistry.get_ui_colors(club, 0)["text"])


func test_escape_closes_the_club_picker_and_then_the_screen() -> void:
	_club_row().button().pressed.emit()
	var escape := InputEventAction.new()
	escape.action = &"ui_cancel"
	escape.pressed = true
	get_viewport().push_input(escape)
	assert_false(_club_row().picker().visible)
	assert_true(_popup.visible, "the edits are still up")
	get_viewport().push_input(escape)
	assert_false(_popup.visible)


func test_position_buttons_run_in_rink_order() -> void:
	_press(_buttons("_position_btns"), 0)
	assert_eq(_draft().position, PlayerRules.POSITION_NAMES.find("LW"),
			"the leftmost button is the left wing")
	_press(_buttons("_position_btns"), 1)
	assert_eq(_draft().position, PlayerRules.POSITION_NAMES.find("C"))
