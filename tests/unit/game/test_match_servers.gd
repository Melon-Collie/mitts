extends GutTest

# Which matches a server is asked for, and what counts as its address. The
# asking itself is the backend's (supabase/functions/match/test.ts).

const _A: int = 76561198012345679
const _B: int = 76561198012345680


func after_each() -> void:
	OS.unset_environment(MatchServers.VERSION_ENV)


func _config(ids: Array[int]) -> MatchConfig:
	var c := MatchConfig.new()
	for slot: int in ids.size():
		c.seat_player(0, slot, ids[slot])
	c.leader = ids[0]
	c.fill_with_bots()
	return c


func test_a_build_from_source_has_no_server_unless_told_which() -> void:
	assert_false(MatchServers.can_host(_config([_A])))
	OS.set_environment(MatchServers.VERSION_ENV, "0.1.99")
	assert_true(MatchServers.can_host(_config([_A, _B])))


func test_a_player_without_a_steam_id_keeps_the_game_here() -> void:
	OS.set_environment(MatchServers.VERSION_ENV, "0.1.99")
	assert_false(MatchServers.can_host(_config([_A, 0])))
	assert_false(MatchServers.can_host(_config([0])))


# What the client sends has to be what the server's strict reader takes.
func test_the_server_reads_back_the_match_that_was_asked_for() -> void:
	var asked: MatchConfig = _config([_A, _B])
	var read: MatchConfig = MatchConfig.from_dict(
			JSON.parse_string(JSON.stringify(asked.to_dict())))
	assert_eq(read.problem(), "")
	assert_eq(read.human_seats().size(), 2)
	assert_eq(read.seats.size(), asked.team_size * 2)
	assert_eq(read.leader, _A, "a SteamID survives JSON, which keeps 53 bits of a number")


func test_an_address_is_only_a_ready_servers() -> void:
	assert_eq(MatchServers.address_in({"state": "starting"}), "")
	assert_eq(MatchServers.address_in({}), "")
	assert_eq(MatchServers.address_in({"state": "ready", "host": "a.pr.edgegap.net", "port": 31504.0}),
			"a.pr.edgegap.net:31504")
