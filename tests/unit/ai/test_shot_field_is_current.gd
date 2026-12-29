extends GutTest

# The shot field is a measurement of the goalie, so it goes stale the moment the
# goalie does. Fails until it is regenerated: .claude/hooks/generate-shot-field.sh.

const Fingerprint := preload("res://tests/unit/ai/shot_field_fingerprint.gd")


func test_each_tiers_field_was_measured_against_this_goalie() -> void:
	var now: String = Fingerprint.compute()
	for path: String in AIShotOdds.FIELD_PATHS:
		var data: Dictionary = (load(path) as GDScript).get_script_constant_map()
		assert_eq(data["FINGERPRINT"], now,
				"the goalie (or how he is measured) changed since %s was " % path.get_file()
				+ "generated: run .claude/hooks/generate-shot-field.sh")


# The reader lays every tier out on the Hard table's grid and paces.
func test_every_tier_was_measured_on_the_same_grid() -> void:
	var hard: Dictionary = AIShotFieldData.new().get_script().get_script_constant_map()
	for path: String in AIShotOdds.FIELD_PATHS:
		var data: Dictionary = (load(path) as GDScript).get_script_constant_map()
		for c: String in hard:
			if c not in ["FINGERPRINT", "ROWS", "SET_ROWS"]:
				assert_eq(data.get(c), hard[c], "%s: %s" % [path.get_file(), c])
