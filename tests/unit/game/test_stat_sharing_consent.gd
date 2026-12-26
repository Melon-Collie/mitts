extends GutTest

# Nothing is shared until the player has said so (PlayerPrefs.share_gameplay_stats
# behind stat_sharing_answered), and the title card asks once.
#
# Instantiated and redirected as test_player_prefs_bindings.gd does, for the
# same reasons.

const PlayerPrefsScript = preload("res://Scripts/game/player_prefs.gd")

const TEST_CONFIG: String = "user://test_stat_sharing_consent.cfg"


class RedirectedPrefs extends PlayerPrefsScript:
	func _get_save_path() -> String:
		return "user://test_stat_sharing_consent.cfg"


var _saved_input_map: Dictionary = {}


func before_each() -> void:
	_saved_input_map.clear()
	for action: String in PlayerPrefsScript.REBINDABLE_ACTIONS:
		if InputMap.has_action(action):
			_saved_input_map[action] = InputMap.action_get_events(action)


func after_each() -> void:
	for action: String in _saved_input_map:
		InputMap.action_erase_events(action)
		for ev: InputEvent in _saved_input_map[action]:
			InputMap.action_add_event(action, ev)
	DirAccess.remove_absolute(TEST_CONFIG)


func _fresh() -> Node:
	return autofree(RedirectedPrefs.new())


func _loaded() -> Node:
	var prefs: Node = _fresh()
	prefs._load()
	return prefs


# A prefs file from before the question existed.
func _write_unasked(shares: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("game", "share_gameplay_stats", shares)
	cfg.save(TEST_CONFIG)


func test_a_first_launch_shares_nothing_and_asks() -> void:
	var prefs: Node = _loaded()
	assert_false(prefs.share_gameplay_stats)
	assert_false(prefs.stat_sharing_answered)


func test_either_answer_is_kept() -> void:
	for shares: bool in [true, false]:
		_fresh().answer_stat_sharing(shares)
		var prefs: Node = _loaded()
		assert_eq(prefs.share_gameplay_stats, shares)
		assert_true(prefs.stat_sharing_answered, "asked again after %s" % shares)


func test_saving_another_setting_first_is_not_an_answer() -> void:
	_fresh().save()
	assert_false(_loaded().stat_sharing_answered)


func test_sharing_left_on_by_default_is_asked_about() -> void:
	_write_unasked(true)
	var prefs: Node = _loaded()
	assert_false(prefs.share_gameplay_stats, "nobody chose that")
	assert_false(prefs.stat_sharing_answered)


func test_sharing_turned_off_before_is_not_asked_about() -> void:
	_write_unasked(false)
	var prefs: Node = _loaded()
	assert_false(prefs.share_gameplay_stats)
	assert_true(prefs.stat_sharing_answered)
