extends GutTest

# What a shipped build must leave out.

const DEV_ONLY: Array[String] = ["tests/", "tools/", "benchmarks/", "addons/gut/"]


func test_no_export_preset_packs_the_dev_folders() -> void:
	var presets := ConfigFile.new()
	assert_eq(presets.load("res://export_presets.cfg"), OK)
	var checked: int = 0
	for section: String in presets.get_sections():
		if not presets.has_section_key(section, "exclude_filter"):
			continue
		checked += 1
		var patterns: PackedStringArray = str(
				presets.get_value(section, "exclude_filter")).split(",")
		for folder: String in DEV_ONLY:
			var left_out: bool = false
			for pattern: String in patterns:
				if (folder + "any.gd").match(pattern.strip_edges()):
					left_out = true
			assert_true(left_out, "%s leaves out %s" % [
					presets.get_value(section, "name", section), folder])
	assert_gt(checked, 0)
