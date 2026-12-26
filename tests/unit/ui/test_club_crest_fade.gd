extends GutTest

# A crest is overlapping shapes, so one faded with alpha shows them through each
# other. Every faded crest stays opaque and mixes into the color it lies on.

const _CLUB: int = 3


func test_a_banners_crest_fades_into_the_banners_fill() -> void:
	var banner := ClubBanner.new(200.0, 6.0, 0.4)
	add_child_autofree(banner)
	banner.set_club(_CLUB)
	_assert_faded(banner.crest, 0.4, (banner.get("_fill") as ColorRect).color)


func test_a_beaten_clubs_crest_fades_into_its_line() -> void:
	var line := BracketLine.new()
	add_child_autofree(line)
	line.call("_wear", _CLUB, true)
	_assert_faded(line.get("_crest") as ClubCrest, 0.45, (line.get("_fill") as ColorRect).color)
	line.call("_wear", _CLUB, false)
	assert_eq((line.get("_crest") as ClubCrest).strength, 1.0, "the winner's is whole")


func _assert_faded(crest: ClubCrest, strength: float, ground: Color) -> void:
	assert_eq(crest.modulate.a, 1.0, "drawn opaque")
	assert_eq(crest.ground, ground)
	var tone: ShaderMaterial = crest.material as ShaderMaterial
	assert_almost_eq(tone.get_shader_parameter(&"strength") as float, strength, 1e-4)
	assert_eq(tone.get_shader_parameter(&"ground"), ground)
