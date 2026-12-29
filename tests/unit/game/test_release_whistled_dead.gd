extends GutTest

# A release from carry establishes possession, and with a delayed penalty against
# the shooter's team that is the whistle: play stops inside the release, the puck
# comes off his stick, and nothing is fired.

const _GM := preload("res://Scripts/game/game_manager.gd")
const SHOOTER: int = 10

var gm: Node
var shots: ShotOnGoalTracker
var possession: PossessionTracker


func before_each() -> void:
	var registry := PlayerRegistry.new()
	var team := Team.new()
	team.team_id = 0
	var record := PlayerRecord.new(SHOOTER, 1, false, team)
	record.stats = PlayerStats.new()
	record.skater = autofree(Skater.new())
	registry._players[SHOOTER] = record
	registry.peer_id_by_skater[record.skater] = SHOOTER
	shots = ShotOnGoalTracker.new()
	shots.setup(registry, GameStateMachine.new())
	possession = PossessionTracker.new()
	possession.setup(registry)
	gm = autofree(_GM.new())
	gm.puck = autofree(Puck.new())
	gm.puck.carrier = record.skater
	gm._registry = registry
	gm._shot_tracker = shots
	gm._possession_tracker = possession
	possession.on_pickup(SHOOTER)


func test_a_release_the_whistle_stops_is_no_shot() -> void:
	possession.possession_established.connect(
			func(_peer: int, _team: int) -> void: gm.puck.carrier = null)
	assert_false(gm._start_pending_shot_from_carrier(), "there is nothing to fire")
	assert_false(shots.has_pending_shot(), "and no shot is armed after the whistle")


func test_any_other_release_is_fired() -> void:
	assert_true(gm._start_pending_shot_from_carrier())
	assert_true(shots.has_pending_shot())


func test_both_releases_from_carry_stop_when_there_is_nothing_to_fire() -> void:
	var src: String = FileAccess.get_file_as_string("res://Scripts/game/game_manager.gd")
	assert_eq(src.count("_start_pending_shot_from_carrier()"), 3, "its definition and two callers")
	assert_eq(src.count("if not _start_pending_shot_from_carrier():\n\t\t\treturn\n\t\tpuck.release("), 2)
