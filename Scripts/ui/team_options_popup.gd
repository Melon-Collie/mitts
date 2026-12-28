class_name TeamOptionsPopup
extends MenuModal

# What can be changed about one side for this match, in its club's colors: a
# titled section an option, over the button that puts the club's own back.

signal tactics_picked(tactics: AITeamTactics)
signal reset_pressed

const _WIDTH: float = 700.0

var _club: int = 0
var _tactics: TacticsPanel = null
var _reset_btn: Button = null


func _ready() -> void:
	_body.custom_minimum_size.x = _WIDTH
	_title.text = tr(&"TEAM_OPTIONS")
	_tactics = TacticsPanel.new()
	_tactics.picked.connect(tactics_picked.emit)
	_section(&"TEAM_OPTIONS_TACTICS").add_child(_tactics)
	_reset_btn = MenuStyle.popup_button("")
	_reset_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_reset_btn.pressed.connect(_on_reset_pressed)
	_body.add_child(_reset_btn)


func open(background: Control) -> void:
	_show_over(background, null if _reset_btn.disabled and _tactics_locked() \
			else _tactics.first_control())


# `note` says how long a change lasts, or why there can be none.
func show_options(options: TeamOptions, club_name: String, may_edit: bool, note: String) -> void:
	_club = options.club
	_title.text = club_name
	_note.text = note
	_wear_club()
	_tactics.show_tactics(options.tactics, may_edit, _band.stripe_on(MenuStyle.SURFACE_ELEV))
	_reset_btn.text = tr(&"TEAM_OPTIONS_RESET") % TournamentCopy.club_name(options.club)
	_reset_btn.disabled = not (may_edit and options.is_changed)


func _worn_club() -> int:
	return _club


func _tactics_locked() -> bool:
	return (_tactics.first_control() as Button).disabled


# The button is about to go dead under the pad.
func _on_reset_pressed() -> void:
	ControllerNav.grab_focus(_tactics.first_control())
	reset_pressed.emit()


func _section(title_key: StringName) -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override(&"separation", 8)
	var heading: Label = LobbyRosterRow.label(24, MenuStyle.TEXT_DIM,
			MenuStyle.display_font_spaced())
	heading.text = tr(title_key)
	section.add_child(heading)
	_body.add_child(section)
	return section
