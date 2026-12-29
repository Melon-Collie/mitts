extends GutTest

# Every setting says what it does: its row is named, and its note is what the
# Options screen's panel explains it with. Every Image and Performance setting in
# Options → Video also says what it costs. A setting added without either is a
# knob the player has to guess about.

const _RATED: Array[StringName] = [&"OPTIONS_SECTION_IMAGE", &"OPTIONS_SECTION_PERFORMANCE"]

var _panel: OptionsPanel = null


func before_all() -> void:
	_panel = OptionsPanel.new()
	add_child(_panel)


func after_all() -> void:
	_panel.free()
	_panel = null


func test_every_setting_is_named_and_explained() -> void:
	for tab: OptionsTab in _panel._tabs:
		assert_gt(tab.rows().size(), 0, "a tab has rows")
		for row: OptionsRow in tab.rows():
			for words: String in [row.title, row.note]:
				assert_false(words.is_empty(), "%s is missing its words" % row.title)
				assert_false(words.contains("OPTIONS_") or words.contains("CONTROLS_"),
						"%s renders a raw key" % words)


func test_every_choice_is_translated() -> void:
	for node: Node in _panel.find_children("*", "OptionButton", true, false):
		var choice := node as OptionButton
		for i: int in choice.item_count:
			assert_false(choice.get_item_text(i).contains("OPTIONS_"),
					"%s renders a raw key" % choice.get_item_text(i))


func test_every_image_and_performance_setting_says_what_it_costs() -> void:
	var headings: Array[String] = []
	for key: StringName in _RATED:
		headings.append(tr(key))
	var in_scope: bool = false
	var rated: int = 0
	for child: Node in _panel._video_tab.get_children():
		if child is MarginContainer:
			var words: String = (child.get_child(0) as Label).text
			in_scope = in_scope or headings.has(words)
		elif in_scope and child is OptionsRow:
			var row := child as OptionsRow
			rated += 1
			assert_ne(row.impact, OptionsRow.Impact.UNRATED, "%s has no rating" % row.title)
	assert_gt(rated, 15, "the Image and Performance sections were found")


func test_reaching_a_row_explains_it() -> void:
	_panel.open()
	_panel._activate_tab(2)
	var row: OptionsRow = _panel._video_tab.rows()[-1]
	row.control.mouse_entered.emit()
	assert_eq(_panel._lit_row, row, "the row under the mouse is the lit one")
	assert_eq(_panel._info._title.text, row.title)
	assert_eq(_panel._info._note.text, row.note)
	_panel.close()
