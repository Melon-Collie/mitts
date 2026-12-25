extends GutTest

# The tutorial's lessons live in the catalogue, read by keys built from a step's
# name, so a missing row or a mistyped {token} would reach the player as it is.

const _LOCALES: Array[String] = ["en", "es"]
const _SOURCE: String = "res://Scripts/game/tutorial_manager.gd"
const _CATALOGUE: String = "res://locale/translations.csv"
const _VIEW_HEIGHT: float = 1080.0

var _was: String = ""


func before_each() -> void:
	_was = TranslationServer.get_locale()


func after_each() -> void:
	TranslationServer.set_locale(_was)


func _constants() -> Dictionary:
	return (load(_SOURCE) as GDScript).get_script_constant_map()


# The catalogue's columns by key, for the tutorial's rows.
func _rows() -> Dictionary[String, PackedStringArray]:
	var rows: Dictionary[String, PackedStringArray] = {}
	var file: FileAccess = FileAccess.open(_CATALOGUE, FileAccess.READ)
	while not file.eof_reached():
		var row: PackedStringArray = file.get_csv_line()
		if row[0].begins_with("TUT_"):
			rows[row[0]] = row
	return rows


# A step's parts, each with an instruction and a hint: the step itself, and
# whatever it swaps in on the way.
func _beats() -> Array[String]:
	var beats: Array[String] = []
	beats.assign((_constants()["_STEP_KEYS"] as Dictionary).values())
	var swapped := RegEx.create_from_string("_set_live_copy\\(\"(\\w+)\"\\)")
	for found: RegExMatch in swapped.search_all(FileAccess.get_file_as_string(_SOURCE)):
		beats.append(found.get_string(1))
	return beats


func test_every_step_has_a_name_and_every_part_its_copy() -> void:
	var rows: Dictionary[String, PackedStringArray] = _rows()
	for id: String in TutorialRegistry.ALL_IDS:
		for step_id: int in TutorialRegistry.get_step_ids(id):
			assert_true(rows.has((_constants()["_STEP_KEYS"] as Dictionary).get(step_id, "")),
					"step %d of %s" % [step_id, id])
	for beat: String in _beats():
		assert_true(rows.has(beat + "_TEXT"), beat)
		assert_true(rows.has(beat + "_HINT"), beat)


func test_every_other_key_the_tutorial_names_has_a_row() -> void:
	var rows: Dictionary[String, PackedStringArray] = _rows()
	var named := RegEx.create_from_string("(_say\\(|&)\"(TUT_\\w+)\"")
	for found: RegExMatch in named.search_all(FileAccess.get_file_as_string(_SOURCE)):
		assert_true(rows.has(found.get_string(2)), found.get_string(2))


func test_every_language_names_the_same_real_keys() -> void:
	var manager: Node = (load(_SOURCE) as GDScript).new(TutorialRegistry.MOVEMENT_ID)
	var known: Dictionary = manager.call("_keyboard_key_tokens")
	manager.free()
	var token := RegEx.create_from_string("\\{(\\w+)\\}")
	var rows: Dictionary[String, PackedStringArray] = _rows()
	for key: String in rows:
		var named: Array[Dictionary] = []
		for column: int in [1, 2]:
			var tokens: Dictionary[String, bool] = {}
			for found: RegExMatch in token.search_all(rows[key][column]):
				tokens[found.get_string(1)] = true
				assert_true(known.has(found.get_string(1)), "%s in %s" % [found.get_string(1), key])
			named.append(tokens)
		assert_eq(named[0].size(), named[1].size(), key)
		assert_true((named[0] as Dictionary).has_all(named[1].keys()), key)


# With everything the card can hold at once: its hint, a count and a correction.
func test_every_lesson_fits_the_screen() -> void:
	for locale: String in _LOCALES:
		TranslationServer.set_locale(locale)
		var hud := TutorialHUD.new(TutorialRegistry.MOVEMENT_ID)
		add_child_autofree(hud)
		var card: PracticeCard = hud.get("_card") as PracticeCard
		for beat: String in _beats():
			hud.set_step(0, 3)
			hud.set_copy(tr(beat), tr(beat + "_TEXT"), tr(beat + "_HINT"))
			hud.set_objective(tr(&"TUT_SWEEPS") % [1, 3, tr(&"TUT_SWEEP_OUT")])
			hud.set_alert(tr(&"TUT_ALERT_NO_LIFT"))
			hud.show_hint()
			await wait_process_frames(2)
			assert_lt(card.get_global_rect().end.y, _VIEW_HEIGHT, "%s in %s" % [beat, locale])
