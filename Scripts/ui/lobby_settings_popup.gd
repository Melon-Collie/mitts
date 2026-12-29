class_name LobbySettingsPopup
extends MenuModal

# The lobby's match settings, opened from its bottom bar. Everyone may open it;
# `settings` is built read-only for whoever may not change them, and `note` says
# why.

const _WIDTH: float = 640.0


func _init(settings: LobbySettingsPanel, note: String) -> void:
	super()
	settings.custom_minimum_size.x = _WIDTH
	_body.add_child(settings)
	_note.text = note


func _ready() -> void:
	_title.text = tr(&"LOBBY_SETTINGS")


func open(background: Control) -> void:
	_show_over(background)
