class_name HighlightSpotter
extends RefCounted

# Host-only: watches the match's saves and checks and announces the ones that are
# highlights (HighlightRules), for GameManager to record.

signal spotted(highlight: Highlight, pos: Vector3)

# How long a check is watched for its man going down. A client's claim on its own
# check can reach the host before the host's sim has the two bodies meet, and the
# knockdown comes with that contact.
const DOWN_WAIT_S: float = 0.25


class Check:
	var hitter_peer: int
	var victim_peer: int
	var force: float
	var at: float
	var pos: Vector3


var _registry: PlayerRegistry = null
# () -> float, the host's clock.
var _now: Callable = Callable()
# () -> Vector3, the puck.
var _puck_pos: Callable = Callable()
var _watched: Array[Check] = []


func setup(registry: PlayerRegistry, now: Callable, puck_pos: Callable) -> void:
	_registry = registry
	_now = now
	_puck_pos = puck_pos


# ShotOnGoalTracker.shot_resolved, raised as the goalie stops it.
func on_shot_resolved(event: ShotEvent) -> void:
	if event.outcome != ShotEvent.Outcome.SAVED or not HighlightRules.save_counts(event.xg):
		return
	spotted.emit(Highlight.save(_now.call(), 1 - event.team_id, event.shooter_peer, event.xg),
			_puck_pos.call() as Vector3)


# HitTracker.impact_landed.
func on_check(hitter_peer: int, victim_peer: int, force: float, _hit_dir: Vector3) -> void:
	var victim: Skater = _skater_of(victim_peer)
	if victim == null:
		return
	var check := Check.new()
	check.hitter_peer = hitter_peer
	check.victim_peer = victim_peer
	check.force = force
	check.at = _now.call()
	check.pos = victim.global_position
	if not _announce_if_down(check):
		_watched.append(check)


func tick() -> void:
	if _watched.is_empty():
		return
	var now: float = _now.call()
	for i: int in range(_watched.size() - 1, -1, -1):
		var check: Check = _watched[i]
		if _announce_if_down(check):
			_watched.remove_at(i)
		elif now - check.at >= DOWN_WAIT_S:
			_watched.remove_at(i)
			if HighlightRules.hit_counts(check.force, false):
				_announce(check, false)


func _announce_if_down(check: Check) -> bool:
	var victim: Skater = _skater_of(check.victim_peer)
	# A diver is down by his own doing.
	if victim == null or not victim.is_knocked_down or victim.is_diving:
		return false
	_announce(check, true)
	return true


func _announce(check: Check, down: bool) -> void:
	spotted.emit(Highlight.hit(check.at, _registry.resolve_team_id_for_peer(check.hitter_peer),
			check.hitter_peer, check.victim_peer, check.force, down), check.pos)


func _skater_of(peer_id: int) -> Skater:
	var record: PlayerRecord = _registry.get_record(peer_id)
	return record.skater if record != null and is_instance_valid(record.skater) else null
