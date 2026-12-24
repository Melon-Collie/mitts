class_name CareerStatsScreen
extends Control

# The player's career under their club's banner, in three tabs: lifetime totals
# (CareerTotalsTab), past games (CareerGamesTab) and the trophy case
# (TrophyCaseTab). Every tab refreshes on open() and shows its own loading,
# empty and gated states.

enum Tab { TOTALS, GAMES, TROPHIES }

const _SURFACE := Color(0.024, 0.039, 0.071, 0.97)
const _SIDE_PX: int = 56
const _BANNER_PX: float = 132.0
const _CREST_PX: float = 280.0
const _CREST_ALPHA: float = 0.4
const _STRIPE_PX: float = 6.0

var _banner: ClubBanner = null
var _number: Label = null
var _name: Label = null
var _detail: Label = null
# Position, side and title; the career line joins it when the totals arrive.
var _who: String = ""
var _tabs: Array[SideMenuRow] = []
var _pages: Array[Control] = []
var _active: Tab = Tab.TOTALS
var _totals: CareerTotalsTab = null
var _games: CareerGamesTab = null
var _trophies: TrophyCaseTab = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = MenuStyle.ui_theme()
	var surface := ColorRect.new()
	surface.color = _SURFACE
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(surface)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.add_theme_constant_override(&"separation", 0)
	add_child(column)
	column.add_child(_build_banner())
	column.add_child(_build_tab_bar())

	var page := MarginContainer.new()
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override(&"margin_left", _SIDE_PX)
	page.add_theme_constant_override(&"margin_right", _SIDE_PX)
	page.add_theme_constant_override(&"margin_top", 20)
	page.add_theme_constant_override(&"margin_bottom", 24)
	column.add_child(page)
	var reporter := CareerStatsReporter.new()
	_totals = CareerTotalsTab.new(reporter)
	_totals.summarized.connect(_on_summarized)
	_games = CareerGamesTab.new(reporter, self)
	_trophies = TrophyCaseTab.new()
	_pages = [_totals, _games, _trophies]
	for tab: Control in _pages:
		page.add_child(tab)
	_activate(Tab.TOTALS)
	hide()


func open() -> void:
	show()
	var draft: PlayerDraft = PlayerDraft.from_prefs()
	_show_player(draft)
	_totals.refresh()
	_games.refresh()
	_trophies.refresh()
	_tabs[Tab.TROPHIES].set_note(_trophies.tally())
	# Without stat sharing the totals are only a notice; replays are listed anyway.
	_activate(Tab.TOTALS if PlayerPrefs.share_gameplay_stats else Tab.GAMES)
	_focus_page()


# Controller: LB / RB cycle tabs. Only while on screen, so it never touches the
# game's LB during play.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var step: int = ControllerNav.bumper_tab_delta(event)
	if step != 0:
		_activate(posmod(_active + step, _pages.size()) as Tab)
		_focus_page()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		hide()
		get_viewport().set_input_as_handled()


func _activate(tab: Tab) -> void:
	_active = tab
	for i: int in _pages.size():
		_pages[i].visible = i == tab
		_tabs[i].set_lit(i == tab)


# A page with nothing on it to press leaves the pad on its tab.
func _focus_page() -> void:
	ControllerNav.grab_focus(_tabs[_active])
	ControllerNav.focus_first(_pages[_active])


func _show_player(draft: PlayerDraft) -> void:
	_banner.set_club(draft.color_slot)
	for label: Label in [_number, _name, _detail]:
		label.add_theme_color_override(&"font_color", _banner.ink())
	for tab: SideMenuRow in _tabs:
		tab.set_club(draft.color_slot)
	_number.text = str(draft.jersey_number)
	_name.text = draft.player_name.to_upper()
	_who = SideMenuPlayerCard.detail_line(draft)
	_detail.text = _who


func _on_summarized(career: String) -> void:
	_detail.text = _who if career.is_empty() else "%s   |   %s" % [_who, career]


func _build_banner() -> Control:
	_banner = ClubBanner.new(_CREST_PX, _STRIPE_PX, _CREST_ALPHA)
	_banner.custom_minimum_size.y = _BANNER_PX
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = _SIDE_PX
	row.offset_right = -_SIDE_PX
	row.offset_bottom = -_STRIPE_PX
	row.add_theme_constant_override(&"separation", 26)
	_banner.add_child(row)
	_number = LobbyRosterRow.label(96, Color.WHITE, MenuStyle.DISPLAY_FONT)
	row.add_child(_number)
	var lettering: VBoxContainer = LobbyRosterRow.column()
	lettering.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lettering)
	_name = LobbyRosterRow.label(44, Color.WHITE, MenuStyle.display_font_spaced())
	lettering.add_child(_name)
	_detail = LobbyRosterRow.label(15, Color.WHITE, MenuStyle.name_font_spaced())
	_detail.uppercase = true
	lettering.add_child(_detail)

	# On its own dark ground: the crest runs behind it.
	var close_btn: Button = MenuStyle.close_button()
	close_btn.flat = false
	close_btn.custom_minimum_size = Vector2(44, 44)
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ground := StyleBoxFlat.new()
	ground.bg_color = Color(MenuStyle.BROADCAST_BG, 0.85)
	ground.set_corner_radius_all(4)
	close_btn.add_theme_stylebox_override(&"normal", ground)
	close_btn.add_theme_color_override(&"font_color", MenuStyle.TEXT_BODY)
	MenuStyle.apply_focus_ring(close_btn)
	close_btn.pressed.connect(hide)
	SoundManager.wire_button(close_btn)
	row.add_child(close_btn)
	return _banner


func _build_tab_bar() -> Control:
	var strip := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = MenuStyle.BROADCAST_BG
	style.content_margin_left = _SIDE_PX - SideMenuRow.LEFT_PX
	strip.add_theme_stylebox_override(&"panel", style)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override(&"separation", 0)
	strip.add_child(bar)
	for key: StringName in [&"CAREER_TAB_TOTALS", &"CAREER_TAB_GAMES", &"MENU_TROPHY_CASE"]:
		var tab := SideMenuRow.new(tr(key), SideMenuRow.Rank.MAIN)
		tab.custom_minimum_size.x = 340.0
		tab.add_theme_stylebox_override(&"focus", MenuStyle.focus_ring_box())
		tab.pressed.connect(_activate.bind(_tabs.size()))
		_tabs.append(tab)
		bar.add_child(tab)
	return strip
