extends GutTest

# The bands a club's colors are worn on: a menu's carries the kit's sleeve and
# keeps its lettering off the stripes.


func _longest_draft() -> PlayerDraft:
	var draft := PlayerDraft.new()
	draft.player_name = "W".repeat(NameFilter.MAX_LENGTH)
	draft.jersey_number = 88
	draft.title_id = Titles.ALL[0].id
	return draft


func _width_of(label: Label) -> float:
	return label.get_theme_font(&"font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT,
			-1, label.get_theme_font_size(&"font_size")).x


func test_the_side_menu_card_keeps_its_lettering_off_the_stripes() -> void:
	var card := SideMenuPlayerCard.new()
	card.size = Vector2(440.0, 188.0)
	add_child_autofree(card)
	card.show_player(_longest_draft())
	await wait_process_frames(2)
	card.show_player(_longest_draft())
	var sleeve: SleeveStripes = (card.get("_banner") as SleeveBanner).sleeve
	for field: String in ["_name", "_detail", "_title"]:
		var label: Label = card.get(field) as Label
		assert_true(label.visible, field)
		assert_lte(label.global_position.x + _width_of(label), sleeve.global_position.x + 1.0,
				"%s runs onto the stripes" % field)


# The last stripe of every kit ends left of the button, whose ground is see-through.
func test_the_close_button_sits_on_the_cuff() -> void:
	var banner := PlayerBanner.new()
	banner.size = Vector2(1920.0, 132.0)
	add_child_autofree(banner)
	await wait_process_frames(2)
	var buttons: Array[Node] = banner.find_children("*", "Button", true, false)
	var button: Button = buttons[0] as Button
	var sleeve: SleeveStripes = banner.sleeve
	for club: int in TeamColorRegistry.get_all_slots():
		for stripe: Dictionary in TeamColorRegistry.get_preset(club).home.sleeve.stripes:
			var end: float = stripe.pos + stripe.width * 0.5
			if end >= 1.0:
				continue
			var top_right: Vector2 = sleeve.call("_at", end, 0.0)
			assert_lt(sleeve.position.x + top_right.x, button.global_position.x,
					"%s's stripe under the button" % TeamColorRegistry.get_preset_name(club))


# Menus letter small text in the club's ink on its primary.
func test_a_dark_ink_reads_on_its_primary() -> void:
	for club: int in TeamColorRegistry.get_all_slots():
		var preset: Dictionary = TeamColorRegistry.get_preset(club)
		var ink: Color = TeamColorRegistry.get_ui_colors(club, 0)["text"]
		assert_gt(TeamColorRegistry.contrast_ratio(ink, preset.primary), 3.0, preset.name)


func test_the_case_shows_the_players_number() -> void:
	var case := PlayerCase.new()
	add_child_autofree(case)
	case.set_club(3)
	case.set_jersey_info("Bouchard", 12)
	assert_eq((case.get("_number") as Label).text, "12")
