extends GutTest

# The packed face travels where a bare skin tone used to, in saves and replays
# alike, so an old tone has to read as that tone on a stock face.


func test_every_field_survives_the_code() -> void:
	var face := FaceConfig.new()
	face.skin_tone = SkinToneRegistry.TONES.size() - 1
	face.shape = FaceStyleRegistry.SHAPE_NAME_KEYS.size() - 1
	face.eyes = FaceStyleRegistry.EYES_NAME_KEYS.size() - 1
	face.eye_color = FaceStyleRegistry.EYE_COLORS.size() - 1
	face.brows = FaceStyleRegistry.BROWS_NAME_KEYS.size() - 1
	face.nose = FaceStyleRegistry.NOSE_NAME_KEYS.size() - 1
	face.mouth = FaceStyleRegistry.MOUTH_NAME_KEYS.size() - 1
	face.marks = (1 << FaceStyleRegistry.MARK_NAME_KEYS.size()) - 1
	var code: int = face.to_code()
	assert_lt(code, 1 << 53, "JSON carries it whole")
	var back: FaceConfig = FaceConfig.from_code(code)
	for field: StringName in [&"skin_tone", &"shape", &"eyes", &"eye_color", &"brows", &"nose",
			&"mouth", &"marks"]:
		assert_eq(back.get(field), face.get(field), String(field))


func test_a_bare_skin_tone_is_that_tone_on_a_stock_face() -> void:
	for tone: int in SkinToneRegistry.TONES.size():
		var face: FaceConfig = FaceConfig.from_code(tone)
		assert_eq(face.skin_tone, tone)
		assert_eq(face.to_code(), tone, "every other pick is stock")
	assert_eq(FaceConfig.new().to_code(), FaceConfig.DEFAULT_CODE)


func test_a_forged_code_lands_on_a_legal_face() -> void:
	assert_eq(FaceConfig.coerce(-5), FaceConfig.DEFAULT_CODE)
	for code: int in [999, 0x7FFFFFFFFFFFFFFF, (1 << 43) - 1]:
		var once: int = FaceConfig.coerce(code)
		assert_eq(FaceConfig.coerce(once), once)
		assert_true(FaceStyleRegistry.is_valid(FaceConfig.from_code(code).nose,
				FaceStyleRegistry.NOSE_NAME_KEYS))


func test_marks_go_on_and_come_off_alone() -> void:
	var face := FaceConfig.new()
	face.set_mark(FaceStyleRegistry.Mark.FRECKLES, true)
	face.set_mark(FaceStyleRegistry.Mark.EYE_BLACK, true)
	face.set_mark(FaceStyleRegistry.Mark.FRECKLES, false)
	assert_false(face.has_mark(FaceStyleRegistry.Mark.FRECKLES))
	assert_true(face.has_mark(FaceStyleRegistry.Mark.EYE_BLACK))
