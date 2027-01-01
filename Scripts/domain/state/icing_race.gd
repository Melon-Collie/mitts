class_name IcingRace
extends RefCounted

# Host-side hybrid icing (NHL Rule 81): who last touched the puck and where,
# whether it crossed the far goal line from behind the red line, whether a
# defender could have played it before it did (81.5), and the race for it: called
# when the first skater reaches the end-zone dots, for the side that would touch
# the puck first. The puck stays live while the race runs.
# GameStateMachine owns one, gates it on rule set and phase, and turns an ICING
# call into the pending faceoff; it calls end_race(call) once it has read it.

# Last touch: the carrier's blade, a deflection, a strip, a goalie save. -1 is
# an unknown toucher, which cannot ice.
var last_touch_team_id: int = -1
var last_touch_z: float = 0.0
var last_touch_x: float = 0.0
# The offending team while a crossed puck's race runs; -1 when none is.
var pending_team_id: int = -1
# X of the offending release — the icing faceoff is on that side.
var pending_release_x: float = 0.0
# How the last race ended — NONE when a stoppage or reset ended it uncalled.
var last_call: InfractionRules.IcingCall = InfractionRules.IcingCall.NONE
# Counts races opened, so a watcher sees one that opened and ended in one tick.
var races_opened: int = 0
var _pending_time: float = 0.0
# Since the last touch.
var _loose_s: float = 0.0
# A defender could have played the loose puck before it crossed.
var _playable: bool = false
# Until the puck's path is next walked; a touch or a crossing walks it at once.
var _read_in_s: float = 0.0
# Soonest man of the icing team and of the defence to the puck (_read_race).
var _icing_meet_s: float = INF
var _defending_meet_s: float = INF


func reset() -> void:
	last_touch_team_id = -1
	end_race()


func end_race(icing_call: InfractionRules.IcingCall = InfractionRules.IcingCall.NONE) -> void:
	if pending_team_id != -1:
		last_call = icing_call
	pending_team_id = -1
	_pending_time = 0.0


func tick(delta: float) -> void:
	_loose_s += delta
	_read_in_s -= delta
	if pending_team_id != -1:
		_pending_time += delta


# A touch during the race decides it: the defending team's is icing, the icing
# team's or either goalie's waves it off. Outside a race it becomes the release
# point the next crossing is judged from.
func note_touch(team_id: int, puck_z: float, puck_x: float, by_goalie: bool) -> InfractionRules.IcingCall:
	last_touch_team_id = team_id
	last_touch_z = puck_z
	last_touch_x = puck_x
	_loose_s = 0.0
	_read_in_s = 0.0
	_playable = false
	if pending_team_id == -1:
		return InfractionRules.IcingCall.NONE
	if not by_goalie and team_id != -1 and team_id != pending_team_id:
		return InfractionRules.IcingCall.ICING
	return InfractionRules.IcingCall.WAVED_OFF


# Per loose-puck tick. Opens the race when the puck crosses, then judges it.
# `positions` / `velocities` are the skaters who can play the puck, keyed by peer
# id; `players` maps peer id to its slot ({team_id}).
func update(puck_pos: Vector3, puck_vel: Vector3, positions: Dictionary,
		velocities: Dictionary, players: Dictionary) -> InfractionRules.IcingCall:
	if pending_team_id == -1:
		var offender: int = InfractionRules.check_icing(last_touch_team_id, last_touch_z, puck_pos.z)
		if offender == -1:
			_watch_for_a_play(puck_pos, puck_vel, positions, velocities, players)
			return InfractionRules.IcingCall.NONE
		pending_team_id = offender
		pending_release_x = last_touch_x
		last_call = InfractionRules.IcingCall.NONE
		races_opened += 1
		_pending_time = 0.0
		_read_in_s = 0.0
		last_touch_team_id = -1
		if _playable:
			return InfractionRules.IcingCall.WAVED_OFF
	var decided: bool = _pending_time >= GameRules.ICING_RACE_MAX_S
	var racing: bool = false
	for peer_id: int in positions:
		if not players.has(peer_id):
			continue
		var z: float = positions[peer_id].z
		decided = decided or InfractionRules.at_icing_dots(z, pending_team_id)
		if players[peer_id].team_id == pending_team_id:
			var vz: float = velocities[peer_id].z if velocities.has(peer_id) else 0.0
			racing = racing or InfractionRules.is_racing_icing(z, vz, pending_team_id)
	if not decided and (racing or _read_in_s > 0.0):
		return InfractionRules.IcingCall.NONE
	_read_race(AILoosePuckChase.walk_race(puck_pos, puck_vel), puck_pos, puck_vel,
			positions, velocities, players, pending_team_id)
	var verdict: InfractionRules.IcingCall = InfractionRules.judge_icing_race(
			_icing_meet_s, _defending_meet_s)
	# Nobody racing ends it early only as an icing: a puck coming to one of theirs
	# is waited on.
	if not decided and verdict == InfractionRules.IcingCall.WAVED_OFF:
		return InfractionRules.IcingCall.NONE
	return verdict


# Whether a defender could play the iced puck on its way to the line, read every
# ICING_READ_INTERVAL_S of its flight.
func _watch_for_a_play(puck_pos: Vector3, puck_vel: Vector3, positions: Dictionary,
		velocities: Dictionary, players: Dictionary) -> void:
	if _playable or _read_in_s > 0.0 or last_touch_team_id == -1:
		return
	var attack_dir: float = -1.0 if last_touch_team_id == 0 else 1.0
	if puck_vel.z * attack_dir <= 0.0 \
			or not InfractionRules.behind_red_line(last_touch_z, attack_dir):
		return
	_read_in_s = GameRules.ICING_READ_INTERVAL_S
	var path: Array[Vector3] = AILoosePuckChase.walk_race(puck_pos, puck_vel)
	var crossed_s: float = AIIcingRead.crossing_s(path, AIRimPass.STEP_DT, attack_dir, puck_pos)
	if not is_finite(crossed_s):
		return
	_read_race(path, puck_pos, puck_vel, positions, velocities, players, last_touch_team_id)
	_playable = _loose_s + _defending_meet_s >= GameRules.ICING_PLAY_NOTICE_S \
			and _defending_meet_s + GameRules.ICING_PLAY_CLEAR_MARGIN_S <= crossed_s


func _read_race(path: Array[Vector3], puck_pos: Vector3, puck_vel: Vector3,
		positions: Dictionary, velocities: Dictionary, players: Dictionary,
		offender_team_id: int) -> void:
	_icing_meet_s = INF
	_defending_meet_s = INF
	for peer_id: int in positions:
		if not players.has(peer_id):
			continue
		var meet_s: float = AILoosePuckChase.first_touch_time(path, puck_pos, puck_vel,
				positions[peer_id], velocities.get(peer_id, Vector3.ZERO))
		if players[peer_id].team_id == offender_team_id:
			_icing_meet_s = minf(_icing_meet_s, meet_s)
		else:
			_defending_meet_s = minf(_defending_meet_s, meet_s)
