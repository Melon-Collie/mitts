extends GutTest

# Leaving the tree frees the rink's render targets (HockeyRink._exit_tree), so
# coming back has to build them again, with what hangs off them.


# Half-size, so the ice albedo paints in a fraction of the full rink's time.
func _make_rink() -> HockeyRink:
	var rink := HockeyRink.new()
	rink.rink_length = 30.0
	rink.rink_width = 13.0
	rink.corner_radius = 4.0
	add_child_autofree(rink)
	return rink


func _crews(rink: HockeyRink) -> int:
	var count: int = 0
	for child: Node in rink.get_children():
		if child is IceResurfacer and not child.is_queued_for_deletion():
			count += 1
	return count


func test_a_reparented_rink_is_whole_again() -> void:
	var rink: HockeyRink = _make_rink()
	assert_eq(_crews(rink), 1, "the control: built with its ice crew")
	var home := Node3D.new()
	add_child_autofree(home)
	rink.reparent(home)
	for param: String in ["scratch_tex", "decal_tex", "ads_tex"]:
		assert_not_null(rink._ice_material.get_shader_parameter(param), "%s is bound" % param)
	assert_not_null(rink._board_ad_material.albedo_texture, "the board ads have their atlas")
	assert_eq(_crews(rink), 1, "one ice crew, not the old one beside it")
	assert_true(GameManager.game_reset.is_connected(rink._on_game_reset))
	assert_eq(GameManager.intermission_idle_started.get_connections().filter(
			func(c: Dictionary) -> bool:
				return (c["callable"] as Callable).get_object() == rink._resurfacer).size(), 1)
