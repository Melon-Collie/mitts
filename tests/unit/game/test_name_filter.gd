extends GutTest

# NameFilter and the word list it reads, which has to survive an export.


func _legal_name_of(word: String) -> String:
	var kept: String = ""
	for i: int in range(word.length()):
		if NameFilter.is_alphanumeric(word[i]):
			kept += word[i]
	return kept


func test_every_listed_word_is_refused_as_a_name_could_spell_it() -> void:
	# A name is letters and digits only, so a listed phrase reaches the filter
	# with its spaces gone; an entry with digits of its own reaches it as typed.
	var file := FileAccess.open(NameFilter.WORD_LIST_PATH, FileAccess.READ)
	assert_not_null(file, "the word list is in the project")
	if file == null:
		return
	var passed: Array[String] = []
	var count: int = 0
	while not file.eof_reached():
		var spelled: String = _legal_name_of(file.get_line().strip_edges())
		if spelled.is_empty():
			continue
		count += 1
		if NameFilter.is_clean(spelled) or NameFilter.is_clean(spelled.to_upper()) \
				or NameFilter.is_clean("x" + spelled + "x"):
			passed.append(spelled)
	assert_gt(count, 100)
	assert_eq(passed.size(), 0, "%d listed words pass the filter" % passed.size())


func test_an_ordinary_name_passes() -> void:
	assert_true(NameFilter.is_clean("Gretzky99"))


func test_every_export_preset_packs_the_word_list() -> void:
	# The list is a .txt, which "all_resources" leaves out. Left out, the filter
	# loads nothing and passes every name in a shipped build.
	var presets := ConfigFile.new()
	assert_eq(presets.load("res://export_presets.cfg"), OK)
	var relative: String = NameFilter.WORD_LIST_PATH.trim_prefix("res://")
	var checked: int = 0
	for section: String in presets.get_sections():
		if not presets.has_section_key(section, "include_filter"):
			continue
		checked += 1
		var packed: bool = false
		for pattern: String in str(presets.get_value(section, "include_filter")).split(","):
			if relative.match(pattern.strip_edges()):
				packed = true
		assert_true(packed, "%s packs %s" % [presets.get_value(section, "name", section), relative])
	assert_gt(checked, 0)
