extends GutTest

# Guards the Options panel after its split into per-tab scripts
# (Scripts/ui/options/*). Two things it protects:
#
# 1. Compile guard — the tab scripts have class_names but are only instanced by
#    OptionsPanel at runtime, so a parse error (bad type, renamed PlayerPrefs
#    field) would otherwise never surface in tests.
# 2. Key-partition invariant — the panel's dirty-compare (_read_controls() !=
#    _original) and its Apply write only work if every tab's read_controls()
#    contributes a disjoint slice whose union exactly equals _snapshot()'s keys.
#    _defaults() is deliberately _snapshot() minus "locale" (the language dropdown
#    Defaults leaves alone). This test pins all of that.

const _TAB_SCRIPTS: Array[String] = [
	"res://Scripts/ui/options/options_tab.gd",
	"res://Scripts/ui/options/gameplay_tab.gd",
	"res://Scripts/ui/options/camera_tab.gd",
	"res://Scripts/ui/options/video_tab.gd",
	"res://Scripts/ui/options/audio_tab.gd",
	"res://Scripts/ui/options/controls_tab.gd",
	"res://Scripts/ui/options/accessibility_tab.gd",
	"res://Scripts/ui/options/options_row.gd",
	"res://Scripts/ui/options/options_info_panel.gd",
	"res://Scripts/ui/on_off_switch.gd",
]


func test_tab_scripts_compile() -> void:
	for path: String in _TAB_SCRIPTS:
		var script: GDScript = load(path)
		assert_not_null(script, "%s failed to compile" % path)


func test_options_panel_compiles() -> void:
	var script: GDScript = load("res://Scripts/ui/options_panel.gd")
	assert_not_null(script, "options_panel.gd failed to compile")


# One panel is built for the whole suite (the assertions are read-only), keeping
# the headless Control/RID churn to a single instance.
var _panel: OptionsPanel = null


func before_all() -> void:
	_panel = OptionsPanel.new()
	add_child(_panel)   # triggers _ready() → builds all tabs


func after_all() -> void:
	_panel.free()
	_panel = null


func test_read_controls_partitions_snapshot_keys() -> void:
	var read_keys: Array = _panel._read_controls().keys()
	var snap_keys: Array = _panel._snapshot().keys()
	read_keys.sort()
	snap_keys.sort()
	assert_eq(read_keys, snap_keys,
		"merged read_controls() keys must exactly equal _snapshot() keys")


func test_defaults_is_snapshot_minus_locale() -> void:
	var snap: Dictionary = _panel._snapshot()
	var defaults: Dictionary = _panel._defaults()
	# Every default key is a real setting.
	for k: String in defaults:
		assert_true(snap.has(k), "_defaults() key '%s' is not in _snapshot()" % k)
	# The only key snapshot carries that defaults omits is "locale".
	var missing: Array = []
	for k: String in snap:
		if not defaults.has(k):
			missing.append(k)
	assert_eq(missing, ["locale"],
		"_defaults() should omit exactly 'locale' relative to _snapshot()")


# The Defaults button restores exactly what a first launch starts with: each
# value in _defaults() is a second copy of a PlayerPrefs field initializer.
# Bindings are the exception — their defaults are the InputMap as the project
# ships it, snapshotted at first load, which a fresh unloaded instance lacks.
func test_defaults_match_a_fresh_prefs() -> void:
	const FROM_INPUT_MAP: Array[String] = ["bindings", "pad_bindings"]
	var fresh: Node = (load("res://Scripts/game/player_prefs.gd") as GDScript).new()
	var defaults: Dictionary = _panel._defaults()
	for k: String in defaults:
		if k in FROM_INPUT_MAP:
			continue
		assert_eq(defaults[k], fresh.get(k),
			"Defaults button sets '%s' to something a first launch doesn't" % k)
	fresh.free()


func test_opens_clean_no_pending_apply() -> void:
	# Freshly opened with no edits, read state matches the snapshot baseline, so
	# Apply is disabled.
	assert_eq(_panel._read_controls(), _panel._original,
		"read state should match baseline on open")
	assert_true(_panel._apply_btn.disabled, "Apply should be disabled on open")


func test_an_unapplied_change_is_dropped_on_close() -> void:
	_panel.open()
	var minimap: OnOffSwitch = (_panel._tabs[1] as OptionsCameraTab)._minimap_check
	minimap.button_pressed = not PlayerPrefs.minimap_enabled
	assert_false(_panel._apply_btn.disabled, "a change can be applied")
	_panel.close()
	_panel.open()
	assert_eq(minimap.button_pressed, PlayerPrefs.minimap_enabled)
	assert_true(_panel._apply_btn.disabled, "reopening starts clean")
	_panel.close()


func test_two_actions_on_one_key_block_apply() -> void:
	_panel.open()
	var controls := _panel._tabs[4] as OptionsControlsTab
	controls._pending_bindings["block"] = controls._pending_bindings["quick_pass"]
	controls.changed.emit()
	assert_true(_panel._apply_btn.disabled)
	assert_eq(_panel._status.text, tr("OPTIONS_BIND_CONFLICT"))
	_panel.close()
