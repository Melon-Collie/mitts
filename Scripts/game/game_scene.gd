extends Node


# Before the children build themselves: nobody sees or hears a server.
func _enter_tree() -> void:
	if NetworkManager.is_dedicated_server:
		for unwatched: String in ["Hud", "CrowdAudio"]:
			get_node(unwatched).free()


func _ready() -> void:
	# A server has no window, and its frame cap is not the player's
	# (DedicatedServer.set_up).
	if not NetworkManager.is_dedicated_server:
		PlayerPrefs.apply_video()
	if not NetworkManager.is_host:
		add_child(ArrivalScreen.new())
	NetworkManager.on_game_scene_ready()
	if not NetworkManager.is_tutorial_mode and not NetworkManager.is_drill_mode() \
			and not NetworkManager.is_dedicated_server:
		add_child(ArenaOrgan.new())
	if NetworkManager.is_tutorial_mode:
		var id: String = NetworkManager.tutorial_id if not NetworkManager.tutorial_id.is_empty() else TutorialRegistry.MOVEMENT_ID
		var tutorial := preload("res://Scripts/game/tutorial_manager.gd").new(id)
		add_child(tutorial)
		if tutorial.screen() != null:
			_hud().enter_practice(tutorial.screen(), tutorial.restart_step, tutorial.skip_step)
	if not NetworkManager.drill_id.is_empty():
		var manager_path: String = DrillRegistry.get_manager_path(NetworkManager.drill_id)
		if manager_path.is_empty():
			push_error("game_scene: unknown drill id '%s'" % NetworkManager.drill_id)
		else:
			var manager_script: GDScript = load(manager_path)
			var drill: DrillLoop = manager_script.new()
			add_child(drill)
			if drill.screen() != null:
				_hud().enter_practice(drill.screen(), Callable(), drill.skip_action())
	if not NetworkManager.is_host and not NetworkManager.pending_join_slot.is_empty():
		var s: Dictionary = NetworkManager.pending_join_slot
		NetworkManager.pending_join_slot = {}
		NetworkManager.slot_assigned.emit(s.team_slot, s.team_id, s.jersey_color, s.helmet_color, s.pants_color)
		if not NetworkManager.pending_join_players.is_empty():
			var players: Array = NetworkManager.pending_join_players
			NetworkManager.pending_join_players = []
			NetworkManager.existing_players_synced.emit(players)


func _hud() -> HUD:
	return $Hud as HUD
