class_name CareerSample

# A made-up career for the preview runner: totals, goals on the map, past games
# of each kind and a part-filled trophy case.

const _TOTALS: Dictionary = {
	"games_played": 184, "toi_seconds": 88210, "wins": 103, "losses": 74, "points": 412,
	"goals": 187, "assists": 225, "points_per_60": 16.81, "goals_per_60": 7.63,
	"assists_per_60": 9.18, "shots_on_goal": 902, "shot_attempts": 1410, "fenwick": 1187,
	"xg_for": 171.44, "goals_above_expected": 15.56, "xgf_pct": 53.2, "pdo": 1012,
	"plus_minus": 41, "takeaways": 388, "giveaways": 301, "faceoff_pct": 54.1,
	"faceoff_wins": 330, "faceoff_losses": 280, "hits": 512, "hits_taken": 447,
	"shots_blocked": 120, "pp_pct": 24.3, "pk_pct": 81.0, "pp_goals": 38, "pp_points": 91,
	"sh_goals": 6, "pim_seconds": 9240,
}
const _COUNTERS: Dictionary = {
	"goals": 187, "assists": 225, "hits": 512, "takeaways": 388, "shots_blocked": 120,
	"faceoff_wins": 330, "wins": 103, "games_played": 184,
}
const _PUCKS: Array[String] = ["power_play_goal", "hat_trick", "one_timer", "overtime_hero", "snipe"]


static func fill(screen: CareerStatsScreen) -> void:
	var totals: CareerTotalsTab = screen.get("_totals") as CareerTotalsTab
	totals.show_totals(_TOTALS)
	totals.show_goals(_goals())
	(screen.get("_games") as CareerGamesTab).show_games(_past_games())
	var ledger := TrophyLedger.new()
	for id: String in _PUCKS:
		ledger.earn(id, 1766000000)
	var trophies: TrophyCaseTab = screen.get("_trophies") as TrophyCaseTab
	trophies.show_trophies(_COUNTERS, ledger)
	((screen.get("_tabs") as Array)[CareerStatsScreen.Tab.TROPHIES] as SideMenuRow) \
			.set_note(trophies.tally())


static func _goals() -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var rows: Array = []
	for i: int in 170:
		rows.append({"bucket_x": roundi(rng.randfn(0.0, 4.0)),
				"bucket_z": roundi(clampf(rng.randfn(-22.0, 3.0), -26.0, -8.0)),
				"goals": rng.randi_range(1, 3), "team_size": 5})
	return rows


static func _past_games() -> Array[CareerGame]:
	return [
		CareerGame.from_backend({"game_id": "a", "ended_at": "2026-07-18T21:42:00+00:00",
				"team_size": 5, "outcome": "win", "shot_count": 61,
				"period_scores": [[1, 0, 2, 1], [0, 2, 1, 0]]}, _meta(0, 4)),
		CareerGame.from_replay("user://replays/b.mreplay", _meta(7, 2)),
		CareerGame.from_backend({"game_id": "c", "ended_at": "2026-07-16T19:05:00+00:00",
				"team_size": 3, "outcome": "loss", "home_score": 2, "away_score": 5,
				"players": [{"player_name": "Melon", "team_id": 0},
				{"player_name": "Bouchard", "team_id": 1}]}, {}),
		CareerGame.from_replay("user://replays/d.mreplay", _meta(11, 3)),
	]


static func _meta(home: int, away: int) -> Dictionary:
	var roster: Array = []
	var names: Array[String] = ["Melon", "Rook", "Gunner", "Kowalski", "Tremblay",
			"Bouchard", "Lindqvist", "Okafor", "Sato", "Petrov"]
	for i: int in names.size():
		@warning_ignore("integer_division")
		roster.append({"peer_id": i + 1, "player_name": names[i], "team_id": i / 5,
				"is_local": i == 0})
	return {"ok": true,
		"header": {"roster": roster, "home_color_slot": home, "away_color_slot": away},
		"footer": {"ended_at": 1784320000.0, "final_score_home": 3, "final_score_away": 3,
			"period_scores": [[1, 1, 1], [0, 2, 1]], "team_size": 5, "shot_events": [[]],
			"players": [{"peer_id": 1, "goals": 2, "assists": 1, "shots_on_goal": 5}]}}
