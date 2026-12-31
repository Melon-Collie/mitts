extends GutTest

# HighlightSpotter — the saves and checks it announces, and that a man who is
# laid out a moment after the check was called still counts as put there by it.

const SKATER_SCENE: PackedScene = preload("res://Scenes/Skater.tscn")
const _HITTER: int = 1
const _VICTIM: int = 2

var _spotter: HighlightSpotter = null
var _registry: PlayerRegistry = null
var _clock: float = 100.0
var _spotted: Array[Highlight] = []


func before_each() -> void:
	_clock = 100.0
	_spotted.clear()
	_registry = PlayerRegistry.new()
	_add_player(_HITTER, 0)
	_add_player(_VICTIM, 1)
	_spotter = HighlightSpotter.new()
	_spotter.setup(_registry, func() -> float: return _clock,
			func() -> Vector3: return Vector3.ZERO)
	_spotter.spotted.connect(func(h: Highlight, _pos: Vector3) -> void: _spotted.append(h))


func _add_player(peer_id: int, team_id: int) -> void:
	var team := Team.new()
	team.team_id = team_id
	var record := PlayerRecord.new(peer_id, 0, false, team)
	record.skater = SKATER_SCENE.instantiate()
	add_child_autofree(record.skater)
	_registry._players[peer_id] = record


func _victim() -> Skater:
	return _registry.get_record(_VICTIM).skater


func _shot(outcome: ShotEvent.Outcome, xg: float) -> void:
	_spotter.on_shot_resolved(ShotEvent.make(_HITTER, 0, Vector3.ZERO, xg, outcome,
			ShotEvent.ShotType.SHOT, true, 1, 0.0))


func _check(force: float) -> void:
	_spotter.on_check(_HITTER, _VICTIM, force, Vector3.RIGHT)


func _wait(seconds: float) -> void:
	_clock += seconds
	_spotter.tick()


func test_a_good_save_is_the_goalies() -> void:
	_shot(ShotEvent.Outcome.SAVED, 0.4)
	assert_eq(_spotted.size(), 1)
	assert_eq(_spotted[0].type, Highlight.Type.SAVE)
	assert_eq(_spotted[0].team_id, 1, "the other side's shot")
	assert_eq(_spotted[0].on_peer, _HITTER)


func test_a_routine_save_and_a_shot_not_saved_are_nothing() -> void:
	_shot(ShotEvent.Outcome.SAVED, 0.02)
	for outcome: ShotEvent.Outcome in [ShotEvent.Outcome.GOAL, ShotEvent.Outcome.MISSED,
			ShotEvent.Outcome.BLOCKED]:
		_shot(outcome, 0.9)
	assert_eq(_spotted.size(), 0)


func test_a_man_laid_out_is_announced_at_once() -> void:
	_victim().is_knocked_down = true
	_check(4.0)
	assert_eq(_spotted.size(), 1)
	assert_true(_spotted[0].flat)
	assert_eq(_spotted[0].team_id, 0)
	_wait(1.0)
	assert_eq(_spotted.size(), 1, "once")


func test_a_man_laid_out_just_after_was_put_there_by_it() -> void:
	_check(4.0)
	assert_eq(_spotted.size(), 0)
	_victim().is_knocked_down = true
	_wait(0.1)
	assert_eq(_spotted.size(), 1)
	assert_true(_spotted[0].flat)
	assert_eq(_spotted[0].ts, 100.0, "the contact's moment")


func test_a_hard_hit_he_rode_out_is_announced_once_the_wait_is_over() -> void:
	_check(HighlightRules.HIT_MIN_FORCE)
	_wait(HighlightSpotter.FLAT_WAIT_S * 0.5)
	assert_eq(_spotted.size(), 0)
	_wait(HighlightSpotter.FLAT_WAIT_S)
	assert_eq(_spotted.size(), 1)
	assert_false(_spotted[0].flat)
	assert_eq(_spotted[0].ts, 100.0)


func test_a_soft_hit_he_rode_out_is_nothing() -> void:
	_check(4.0)
	_wait(1.0)
	_victim().is_knocked_down = true
	_wait(1.0)
	assert_eq(_spotted.size(), 0)


func test_a_stumble_to_a_knee_is_nothing_on_its_own() -> void:
	_victim().is_knocked_down = true
	_victim().is_stumbling = true
	_check(HitRules.KNOCKDOWN_IMPULSE)
	_wait(1.0)
	assert_eq(_spotted.size(), 0)


func test_a_man_down_in_his_own_dive_was_not_put_there() -> void:
	_victim().is_knocked_down = true
	_victim().is_diving = true
	_check(4.0)
	_wait(1.0)
	assert_eq(_spotted.size(), 0)


func test_a_man_who_leaves_while_watched_is_not_down() -> void:
	_check(HighlightRules.HIT_MIN_FORCE)
	_registry._players.erase(_VICTIM)
	_wait(1.0)
	assert_eq(_spotted.size(), 1)
	assert_false(_spotted[0].flat)
