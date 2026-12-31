extends GutTest

# Each feature's enum, its names and its geometry are separate tables read by one
# index.


func test_names_line_up_with_the_options_and_are_translated() -> void:
	var tables: Array[Array] = [
		[FaceStyleRegistry.Shape.size(), FaceStyleRegistry.SHAPE_NAME_KEYS, SkaterHeadForm._SHAPES],
		[FaceStyleRegistry.Eyes.size(), FaceStyleRegistry.EYES_NAME_KEYS,
				SkaterFaceMesh._EYE_SHAPES],
		[FaceStyleRegistry.Brows.size(), FaceStyleRegistry.BROWS_NAME_KEYS,
				SkaterFaceMesh._BROW_LINES],
		[FaceStyleRegistry.Nose.size(), FaceStyleRegistry.NOSE_NAME_KEYS, SkaterFaceMesh._NOSES],
		[FaceStyleRegistry.Mouth.size(), FaceStyleRegistry.MOUTH_NAME_KEYS, SkaterFaceMesh._MOUTHS],
		[FaceStyleRegistry.Mark.size(), FaceStyleRegistry.MARK_NAME_KEYS,
				FaceStyleRegistry.MARK_NAME_KEYS],
		[FaceStyleRegistry.EYE_COLORS.size(), FaceStyleRegistry.EYE_COLOR_NAME_KEYS,
				FaceStyleRegistry.EYE_COLORS],
		[HairStyleRegistry.color_count(), HairStyleRegistry.COLOR_NAME_KEYS,
				HairStyleRegistry.COLORS],
		[HairStyleRegistry.hair_count(), HairStyleRegistry.HAIR_NAME_KEYS,
				HairStyleRegistry.HAIR_NAME_KEYS],
		[HairStyleRegistry.facial_count(), HairStyleRegistry.FACIAL_NAME_KEYS,
				HairStyleRegistry.FACIAL_NAME_KEYS],
	]
	for table: Array in tables:
		var names: Array = table[1]
		assert_eq(names.size(), int(table[0]), "%s" % names[0])
		assert_eq((table[2] as Array).size(), int(table[0]), "%s" % names[0])
		for key: StringName in names:
			assert_ne(tr(key), String(key), "%s has a row in translations.csv" % key)


func test_the_skin_swatches_show_every_tone_once() -> void:
	var order: Array[int] = SkinToneRegistry.DISPLAY_ORDER.duplicate()
	order.sort()
	assert_eq(order, Array(range(SkinToneRegistry.TONES.size()), TYPE_INT, &"", null))


func test_a_preset_is_a_legal_look_and_keeps_what_is_the_players_own() -> void:
	for i: int in FacePresets.ALL.size():
		var face := FaceConfig.new()
		face.skin_tone = 5
		face.eye_color = 3
		var gear := GearStyleConfig.new()
		gear.hair_color = 6
		FacePresets.apply(i, face, gear)
		assert_eq(face.coerced().to_code(), face.to_code(), "preset %d is legal" % i)
		assert_eq(GearStyleConfig.from_code(gear.to_code()).to_code(), gear.to_code())
		assert_eq(FacePresets.matching(face, gear), i, "and no two are the same")
		assert_eq([face.skin_tone, face.eye_color, gear.hair_color], [5, 3, 6])
		assert_ne(tr(FacePresets.ALL[i].name), String(FacePresets.ALL[i].name))
