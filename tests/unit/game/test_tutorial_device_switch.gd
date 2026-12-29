extends GutTest

# Picking up the pad, or going back to the mouse, partway through a step: the card
# says the same thing in the new device's words and loses nothing it was showing.

var _manager: Node = null
var _hud: TutorialHUD = null


func before_each() -> void:
	_drive_with(InputDeviceTracker.Device.KBM)
	_hud = TutorialHUD.new(TutorialRegistry.SHOOTING_ID)
	add_child_autofree(_hud)
	# Out of the tree: its _ready wants a match to teach in.
	_manager = (load("res://Scripts/game/tutorial_manager.gd") as GDScript).new(
			TutorialRegistry.SHOOTING_ID)
	autofree(_manager)
	_manager.set("_hud", _hud)
	_manager.set("_step_ids", TutorialRegistry.get_step_ids(TutorialRegistry.SHOOTING_ID))
	_manager.call("_build_key_tokens")


func after_each() -> void:
	_drive_with(InputDeviceTracker.Device.KBM)


func _drive_with(device: int) -> void:
	InputDeviceTracker.call("_set_active", device)


func _pick_up_the_pad() -> void:
	_drive_with(InputDeviceTracker.Device.GAMEPAD)
	_manager.call("_on_device_changed", true)


func _text(label: String) -> String:
	return str((_hud.get(label) as Control).get("text"))


func _show_step(step_id: int, beat: String) -> void:
	_manager.set("_step_index", TutorialRegistry.get_step_ids(TutorialRegistry.SHOOTING_ID).find(step_id))
	_manager.call("_set_live_copy", beat)


func test_the_step_is_said_again_for_the_pad_and_keeps_its_place() -> void:
	_show_step(TutorialRegistry.STEP_SHOOT_WRIST, "TUT_WRIST")
	_hud.set_objective("1 / 3")
	_hud.show_hint()
	var before: String = _text("_instruction")
	_pick_up_the_pad()
	assert_ne(_text("_instruction"), before)
	assert_string_contains(_text("_instruction"), ControllerGlyphs.trigger_label(true))
	assert_eq(_text("_objective"), "1 / 3")
	assert_true((_hud.get("_objective") as Control).visible)
	assert_true((_hud.get("_hint") as Control).visible)
	assert_false(_hud.has_alert())


func test_a_later_part_of_a_step_stays_up() -> void:
	_show_step(TutorialRegistry.STEP_SHOOT_TARGETS, "TUT_TARGETS_HIGH")
	_pick_up_the_pad()
	assert_eq(_text("_instruction"), _manager.call("_say", "TUT_TARGETS_HIGH_TEXT"))


func test_a_correction_names_the_new_button() -> void:
	_show_step(TutorialRegistry.STEP_SHOOT_TARGETS, "TUT_TARGETS_HIGH")
	_manager.call("_warn", "TUT_ALERT_LOFT_LOW")
	var before: String = _text("_alert")
	_pick_up_the_pad()
	assert_true(_hud.has_alert())
	assert_ne(_text("_alert"), before)
	assert_eq(_text("_alert"), _manager.call("_say", "TUT_ALERT_LOFT_LOW"))


func test_the_steps_after_are_taught_on_the_new_device() -> void:
	_show_step(TutorialRegistry.STEP_SHOOT_WRIST, "TUT_WRIST")
	_pick_up_the_pad()
	_show_step(TutorialRegistry.STEP_SHOOT_SLAP, "TUT_SLAP")
	assert_string_contains(_text("_instruction"), ControllerGlyphs.trigger_label(false))


func test_nothing_comes_back_after_the_last_step() -> void:
	_show_step(TutorialRegistry.STEP_SHOOT_FINISH, "TUT_FINISH")
	_hud.show_tutorial_complete()
	_manager.set("_step_index", 99)
	_pick_up_the_pad()
	assert_false((_hud.get("_card") as Control).visible)
