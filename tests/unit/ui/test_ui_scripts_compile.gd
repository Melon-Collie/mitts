extends GutTest

# Smoke test: load() the controller/UI scripts so their bodies actually COMPILE.
# GDScript defers full body analysis of a class_name script until it's loaded, so a
# body-level error (an undeclared identifier from a bad edit) hides from the rest of
# the suite unless something instantiates the class. Running under GUT means the
# project's autoloads are present, so an autoload reference is NOT a false failure
# here (unlike a bare `godot -s` load) — only genuine errors make load() return null.

const _SCRIPTS: Array[String] = [
	"res://Scripts/ui/side_menu.gd",
	"res://Scripts/ui/side_menu_row.gd",
	"res://Scripts/ui/side_menu_player_card.gd",
	"res://Scripts/ui/practice_popup.gd",
	"res://Scripts/ui/menu_plate.gd",
	"res://Scripts/ui/menu_plate_list.gd",
	"res://Scripts/ui/menu_modal.gd",
	"res://Scripts/ui/play_tile.gd",
	"res://Scripts/ui/center_ice_art.gd",
	"res://Scripts/ui/question_card.gd",
	"res://Scripts/ui/hud.gd",
	"res://Scripts/ui/boot.gd",
	"res://Scripts/ui/menu_style.gd",
	"res://Scripts/ui/controller_nav.gd",
	"res://Scripts/ui/controller_glyphs.gd",
	"res://Scripts/ui/controller_keyboard.gd",
	"res://Scripts/ui/free_camera.gd",
	"res://Scripts/ui/slot_grid_panel.gd",
	"res://Scripts/ui/options_panel.gd",
	"res://Scripts/ui/options/controls_tab.gd",
	"res://Scripts/ui/lobby_manager.gd",
	"res://Scripts/ui/lobby_bar.gd",
	"res://Scripts/ui/lobby_roster_column.gd",
	"res://Scripts/ui/lobby_settings_popup.gd",
	"res://Scripts/ui/lobby_settings_panel.gd",
	"res://Scripts/ui/pick_strip.gd",
	"res://Scripts/ui/club_tile.gd",
	"res://Scripts/ui/tournament_setup_popup.gd",
	"res://Scripts/ui/tournament_road.gd",
	"res://Scripts/ui/bracket_overlay.gd",
	"res://Scripts/ui/bracket_panel.gd",
	"res://Scripts/ui/bracket_line.gd",
	"res://Scripts/ui/cup_emblem.gd",
	"res://Scripts/ui/lobby_visibility_picker.gd",
	"res://Scripts/ui/club_picker_popup.gd",
	"res://Scripts/ui/arena_backdrop.gd",
	"res://Scripts/ui/lobby_arena_backdrop.gd",
	"res://Scripts/ui/title_backdrop.gd",
	"res://Scripts/ui/locker_mannequin.gd",
	"res://Scripts/ui/swatch_dropdown.gd",
	"res://Scripts/ui/pause_menu.gd",
	"res://Scripts/ui/confirm_dialog.gd",
	"res://Scripts/ui/display_revert_dialog.gd",
	"res://Scripts/ui/loading_screen.gd",
	"res://Scripts/ui/post_game_analytics.gd",
	"res://Scripts/ui/game_over_popup.gd",
	"res://Scripts/ui/career_stats_screen.gd",
	"res://Scripts/ui/career_totals_tab.gd",
	"res://Scripts/ui/career_games_tab.gd",
	"res://Scripts/ui/career_game_card.gd",
	"res://Scripts/ui/career_heat_map.gd",
	"res://Scripts/ui/trophy_case_tab.gd",
	"res://Scripts/ui/tutorial_hud.gd",
	"res://Scripts/ui/drill_hud.gd",
	"res://Scripts/ui/replay_viewer_hud.gd",
	"res://Scripts/ui/player_settings_popup.gd",
	"res://Scripts/ui/player_case.gd",
	"res://Scripts/ui/player_banner.gd",
	"res://Scripts/ui/player_club_row.gd",
	"res://Scripts/ui/menu_tabs.gd",
	"res://Scripts/ui/player_draft.gd",
	"res://Scripts/ui/player_row_kit.gd",
	"res://Scripts/ui/build_stat_panel.gd",
	"res://Scripts/ui/play_popup.gd",
	"res://Scripts/ui/bug_report_dialog.gd",
	"res://Scripts/ui/controller_keyboard.gd",
]


func test_ui_scripts_compile() -> void:
	for path: String in _SCRIPTS:
		assert_not_null(load(path), "%s compiles" % path)
