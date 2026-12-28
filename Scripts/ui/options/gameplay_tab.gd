class_name OptionsGameplayTab
extends OptionsTab

# Gameplay tab — general/gameplay toggles, plus the "Customization" section
# (editable copies of the team colors and bot roster) and the data-sharing
# "Privacy" section.

const _DIFFICULTY_KEYS: Array[String] = [
	"OPTIONS_DIFFICULTY_EASY", "OPTIONS_DIFFICULTY_NORMAL", "OPTIONS_DIFFICULTY_HARD",
]

var _locale_btn: OptionButton = null
var _attack_up_check: OnOffSwitch = null
var _self_beacon_mode_btn: OptionButton = null
var _carrier_ring_check: OnOffSwitch = null
var _possession_pulse_check: OnOffSwitch = null
var _loose_halo_check: OnOffSwitch = null
var _teammate_pings_check: OnOffSwitch = null
var _defensive_guide_check: OnOffSwitch = null
var _freeplay_goalie_btn: OptionButton = null
var _share_stats_check: OnOffSwitch = null
var _colors_file: CustomDataFile = null
var _bots_file: CustomDataFile = null

func _build_content() -> void:
	_section(&"OPTIONS_SECTION_GENERAL")
	# Each language is named in itself. Freshly built UI picks a change up on its
	# next open (LocaleManager / PlayerPrefs.apply_locale).
	_locale_btn = _choice()
	_locale_btn.add_item(tr(&"OPTIONS_LANGUAGE_SYSTEM"))
	for entry: Dictionary in LocaleManager.SUPPORTED:
		_locale_btn.add_item(entry["native_name"])
	_locale_btn.selected = _locale_index(PlayerPrefs.locale)
	_add_row(&"OPTIONS_LANGUAGE", _locale_btn)

	_section(&"OPTIONS_SECTION_ON_ICE")
	_attack_up_check = _add_toggle(&"OPTIONS_ATTACK_UP", PlayerPrefs.attack_up)
	_self_beacon_mode_btn = _add_choice(&"OPTIONS_SELF_MARKER", PlayerPrefs.BEACON_MODE_KEYS,
			PlayerPrefs.self_beacon_mode)
	_carrier_ring_check = _add_toggle(&"OPTIONS_CARRIER_RING", PlayerPrefs.carrier_ring_cue_enabled)
	_possession_pulse_check = _add_toggle(&"OPTIONS_POSSESSION_PULSE",
			PlayerPrefs.possession_pulse_enabled)
	_loose_halo_check = _add_toggle(&"OPTIONS_LOOSE_PUCK_HALO", PlayerPrefs.loose_puck_halo_enabled)
	_teammate_pings_check = _add_toggle(&"OPTIONS_TEAMMATE_PINGS", PlayerPrefs.teammate_pings_enabled)
	_defensive_guide_check = _add_toggle(&"OPTIONS_DEFENSIVE_GUIDE", PlayerPrefs.defensive_guide_enabled)
	# Applies live to the running free-play goalies on Apply (no match reload).
	_freeplay_goalie_btn = _add_choice(&"OPTIONS_FREEPLAY_GOALIE", _DIFFICULTY_KEYS,
			PlayerPrefs.freeplay_goalie_difficulty)

	_section(&"OPTIONS_SECTION_CUSTOMIZATION")
	_colors_file = CustomDataFile.new(TeamColorRegistry.RES_JSON_PATH,
			TeamColorRegistry.USER_JSON_PATH, TeamColorRegistry.accepts,
			TeamColorRegistry.loaded_path, &"teams", "TEAM_COLORS_FILE_OUTDATED")
	_add_file(&"OPTIONS_TEAM_COLORS_FILE", _colors_file)
	_bots_file = CustomDataFile.new(BotIdentityRegistry.RES_JSON_PATH,
			BotIdentityRegistry.USER_JSON_PATH, BotIdentityRegistry.accepts,
			BotIdentityRegistry.loaded_path)
	_add_file(&"OPTIONS_BOTS_FILE", _bots_file)

	_section(&"OPTIONS_SECTION_PRIVACY")
	_share_stats_check = _add_toggle(&"OPTIONS_SHARE_STATS", PlayerPrefs.share_gameplay_stats)

# The file's buttons, with which one is in use beneath them.
func _add_file(key: StringName, file: CustomDataFile) -> void:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.mouse_filter = Control.MOUSE_FILTER_PASS
	column.add_child(file.build_buttons(self))
	column.add_child(file.build_status())
	_add_row(key, column)

func _locale_index(code: String) -> int:
	return 0 if code == "" else LocaleManager.index_of(code) + 1

# Stored-code form of the language dropdown: "" for "System default" (index 0),
# else the shipped locale's code.
func _selected_locale() -> String:
	if _locale_btn.selected <= 0:
		return ""
	return LocaleManager.SUPPORTED[_locale_btn.selected - 1]["code"]

func read_controls() -> Dictionary:
	return {
		"attack_up": _attack_up_check.button_pressed,
		"self_beacon_mode": _self_beacon_mode_btn.selected,
		"carrier_ring_cue_enabled": _carrier_ring_check.button_pressed,
		"possession_pulse_enabled": _possession_pulse_check.button_pressed,
		"loose_puck_halo_enabled": _loose_halo_check.button_pressed,
		"teammate_pings_enabled": _teammate_pings_check.button_pressed,
		"defensive_guide_enabled": _defensive_guide_check.button_pressed,
		"freeplay_goalie_difficulty": _freeplay_goalie_btn.selected,
		"locale": _selected_locale(),
		"share_gameplay_stats": _share_stats_check.button_pressed,
	}

# `locale` is absent from OptionsPanel._defaults(), so Defaults leaves the language
# the player reads the game in alone.
func apply_values(v: Dictionary) -> void:
	_attack_up_check.set_pressed_no_signal(v.attack_up)
	_self_beacon_mode_btn.selected = v.self_beacon_mode
	_carrier_ring_check.set_pressed_no_signal(v.carrier_ring_cue_enabled)
	_possession_pulse_check.set_pressed_no_signal(v.possession_pulse_enabled)
	_loose_halo_check.set_pressed_no_signal(v.loose_puck_halo_enabled)
	_teammate_pings_check.set_pressed_no_signal(v.teammate_pings_enabled)
	_defensive_guide_check.set_pressed_no_signal(v.defensive_guide_enabled)
	_freeplay_goalie_btn.selected = v.freeplay_goalie_difficulty
	_share_stats_check.set_pressed_no_signal(v.share_gameplay_stats)
	if v.has("locale"):
		_locale_btn.selected = _locale_index(v.locale)
