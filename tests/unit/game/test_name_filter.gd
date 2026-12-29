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
		var alone: bool = spelled.to_lower() in NameFilter.WHOLE_WORD_ONLY
		if NameFilter.is_clean(spelled) or NameFilter.is_clean(spelled.to_upper()) \
				or NameFilter.is_clean(spelled + "99") \
				or (not alone and NameFilter.is_clean("x" + spelled + "x")):
			passed.append(spelled)
	assert_gt(count, 100)
	assert_eq(passed.size(), 0, "%d listed words pass the filter" % passed.size())


func test_real_names_pass() -> void:
	for real: String in ["Gretzky99", "Smith", "SmithJr", "Cassidy", "Bassett", "Essex", "Titus",
			"Cummings", "Hancock", "Babcock87", "Dickinson", "McManus", "Semenov", "Yamashita",
			"Fagan", "Button", "Maxx", "Grapes", "Spicer"]:
		assert_true(NameFilter.is_clean(real), "%s is a name" % real)


func test_a_short_word_is_refused_where_it_stands_as_a_word() -> void:
	var short: String = NameFilter.WHOLE_WORD_ONLY[0]
	assert_false(NameFilter.is_clean("Big" + short.capitalize()))
	assert_false(NameFilter.is_clean("7" + short + "7"))
	assert_false(NameFilter.is_clean(short.replace("s", "5")), "spelled with digits")


func test_a_real_name_does_not_cover_for_a_listed_word_beside_it() -> void:
	var file := FileAccess.open(NameFilter.WORD_LIST_PATH, FileAccess.READ)
	var passed: int = 0
	while not file.eof_reached():
		var spelled: String = _legal_name_of(file.get_line().strip_edges())
		if not spelled.is_empty() and NameFilter.is_clean("Hancock" + spelled[0].to_upper() + spelled.substr(1)):
			passed += 1
	assert_eq(passed, 0)


func test_every_export_preset_packs_the_lists() -> void:
	# The lists are .txt, which "all_resources" leaves out. Without the words the
	# filter loads nothing and passes every name in a shipped build.
	var presets := ConfigFile.new()
	assert_eq(presets.load("res://export_presets.cfg"), OK)
	var lists: Array[String] = [NameFilter.WORD_LIST_PATH, NameFilter.REAL_NAMES_PATH]
	var checked: int = 0
	for section: String in presets.get_sections():
		if not presets.has_section_key(section, "include_filter"):
			continue
		checked += 1
		for list: String in lists:
			var relative: String = list.trim_prefix("res://")
			var packed: bool = false
			for pattern: String in str(presets.get_value(section, "include_filter")).split(","):
				if relative.match(pattern.strip_edges()):
					packed = true
			assert_true(packed, "%s packs %s" % [presets.get_value(section, "name", section), relative])
	assert_gt(checked, 0)
