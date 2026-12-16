extends Node

# The work behind tools/hit_stage.gd: in an offline match of one human slot
# against one bot, the bot carries the puck up the ice on a script and the
# local skater, driven through LocalController.input_source, throws a timed
# check into him from a set side at a set pace, then goes for the puck. Each
# trial prints what the hit did, where the puck came loose against both men,
# and who had it next and when.

const _LOG: String = "[hit-stage] %s"
const _PERIOD_SEC: float = 1200.0
const _START_TIMEOUT_FRAMES: int = 6000
# Seconds from the staging to the contact, both men already at pace.
const _MEET_S: float = 0.9
# The press leads the contact by this much of the drive (CheckDriveRules.DRIVE_S).
const _PRESS_LEAD_S: float = 0.12
const _TRIAL_S: float = 4.0
const _MISS_S: float = 2.5
# Where the carrier starts, and the way he skates: up the long axis, clear of
# both nets and the boards.
const _CARRIER_FROM := Vector3(0.0, 0.0, -5.0)
const _CARRIER_WAY := Vector3(0.0, 0.0, 1.0)
const _CARRIER_SPEEDS: Array[float] = [0.0, 5.0]
const _HITTER_SPEEDS: Array[float] = [5.0, 8.0]
# The hitter's travel against the carrier's: 180 is head on, 0 from behind,
# +-90 square from a side.
const _ANGLES_DEG: Array[float] = [180.0, 135.0, -135.0, 90.0, -90.0, 0.0]
const _SAMPLE_S: Array[float] = [0.25, 0.5, 1.0]

var _hitter: Skater = null
var _hitter_ctl: LocalController = null
var _victim: Skater = null
var _victim_ctl: AIController = null
var _puck: Puck = null
var _tick_s: float = 1.0 / 90.0

# Per trial.
var _landed: bool = false
var _stripped: bool = false
var _press: bool = false
var _strip_speed: float = 0.0
var _strip_by: String = ""
var _events: Array[String] = []
var _ticks: int = 0
var _strip_tick: int = -1
var _land_tick: int = -1


func begin(only: String, victim_fights: bool) -> void:
	await _start_match()
	_tick_s = 1.0 / float(Engine.physics_ticks_per_second)
	var mine: PlayerRecord = GameManager.get_local_player()
	_hitter = mine.skater
	_hitter_ctl = mine.controller as LocalController
	for rec: PlayerRecord in GameManager.get_players().values():
		if rec != mine and rec.skater != null:
			_victim = rec.skater
			_victim_ctl = rec.controller as AIController
	_puck = GameManager.get_puck()
	_victim_ctl.set_scripted_mode(true)
	_hitter.body_checked_player.connect(func(v: Skater, _f: float, _d: Vector3) -> void:
		if v == _victim and not _landed:
			_landed = true
			_land_tick = _ticks)
	_puck.puck_stripped.connect(func(_ex: Skater, by: Skater) -> void:
		if _stripped:
			return
		_stripped = true
		_strip_tick = _ticks
		_strip_speed = _flat(_puck.linear_velocity).length()
		_strip_by = _who(by)
		_events.append("%d strip by %s at %.2f m/s" % [_ticks, _strip_by, _strip_speed]))
	_puck.puck_body_blocked.connect(func(s: Skater) -> void:
		_events.append("%d body %s -> %.2f m/s" % [_ticks, _who(s),
				_flat(_puck.linear_velocity).length()]))
	_puck.puck_touched_loose.connect(func(s: Skater) -> void:
		_events.append("%d stick %s -> %.2f m/s" % [_ticks, _who(s),
				_flat(_puck.linear_velocity).length()]))
	get_tree().physics_frame.connect(func() -> void: _ticks += 1)
	_hitter_ctl.input_source = _hitter_input
	var rows: Array[Dictionary] = []
	for vc: float in _CARRIER_SPEEDS:
		for vh: float in _HITTER_SPEEDS:
			for angle: float in _ANGLES_DEG:
				var label: String = "carrier %.0f m/s, hitter %.0f m/s, from %.0f deg" % [
						vc, vh, angle]
				if only != "" and not label.contains(only):
					continue
				var row: Dictionary = await _trial(vc, vh, angle, victim_fights)
				row["label"] = label
				rows.append(row)
				print(_LOG % ("%s -> %s" % [label, JSON.stringify(row)]))
	_summary(rows)
	get_tree().quit()


func _start_match() -> void:
	var tree: SceneTree = get_tree()
	PlayerPrefs.preferred_team_size = 3
	NetworkManager.start_offline()
	tree.change_scene_to_file(Constants.SCENE_LOBBY)
	while tree.current_scene == null or tree.current_scene.scene_file_path != Constants.SCENE_LOBBY:
		await tree.process_frame
	await tree.process_frame
	var lobby: LobbyManager = _find_lobby(tree.current_scene)
	lobby.set("_period_duration", _PERIOD_SEC)
	lobby.set("_rule_set", GameRules.RuleSet.OFF)
	var taken: Dictionary = lobby.get("_lobby_slots")
	var my_team: int = 0
	for key: int in taken:
		my_team = LobbySlotKey.team_id(key)
	NetworkManager.send_bot_slot(LobbySlotKey.encode(1 - my_team, 0), true)
	await tree.process_frame
	lobby.call("_on_start_pressed")
	var waited: int = 0
	while tree.current_scene == null \
			or tree.current_scene.scene_file_path != Constants.SCENE_HOCKEY \
			or GameManager.is_movement_locked():
		await tree.process_frame
		waited += 1
		if waited > _START_TIMEOUT_FRAMES:
			push_error("[hit-stage] the match never left the opening faceoff")
			break


func _find_lobby(n: Node) -> LobbyManager:
	if n is LobbyManager:
		return n as LobbyManager
	for c: Node in n.get_children():
		var found: LobbyManager = _find_lobby(c)
		if found != null:
			return found
	return null


# The hitter's stick: at his man until the hit lands, then at the puck.
func _hitter_input() -> InputState:
	var input := InputState.new()
	var here: Vector3 = _hitter.global_position
	var apart: float = _flat(_victim.global_position - here).length()
	var closing_now: float = maxf(_flat(_hitter.velocity - _victim.velocity).length(), 1.0)
	var goal: Vector3 = _victim.global_position + _flat(_victim.velocity) * (apart / closing_now)
	if _landed:
		goal = _puck.global_position + _puck.linear_velocity * 0.15
	var way := Vector3(goal.x - here.x, 0.0, goal.z - here.z)
	if way.length() > 0.05:
		way = way.normalized()
		input.move_vector = Vector2(way.x, way.z)
	input.mouse_world_pos = Vector3(goal.x, 0.0, goal.z)
	if not _landed:
		# The stick held off to the side the puck is not on: a blade out in front
		# pokes the puck away before the bodies meet.
		var across := Vector3(-way.z, 0.0, way.x)
		if across.dot(_puck.global_position - here) > 0.0:
			across = -across
		input.mouse_world_pos = here + across * 1.0 + way * 0.3
	input.hit_held = _press and not _landed
	return input


func _trial(vc: float, vh: float, angle_deg: float, victim_fights: bool) -> Dictionary:
	await _wait_for_live_play()
	var y: float = _hitter.global_position.y
	var carrier_at := Vector3(_CARRIER_FROM.x, y, _CARRIER_FROM.z)
	var meet: Vector3 = carrier_at + _CARRIER_WAY * vc * _MEET_S
	var travel: Vector3 = _CARRIER_WAY.rotated(Vector3.UP, deg_to_rad(angle_deg))
	var hitter_at: Vector3 = meet - travel * vh * _MEET_S
	_landed = false
	_stripped = false
	_press = false
	_events.clear()
	_ticks = 0
	_strip_speed = 0.0
	_strip_tick = -1
	_land_tick = -1
	_victim_ctl.teleport_to(carrier_at, Vector2(_CARRIER_WAY.x, _CARRIER_WAY.z))
	_hitter_ctl.teleport_to(hitter_at, Vector2(travel.x, travel.z))
	_victim.velocity = _CARRIER_WAY * vc
	_hitter.velocity = travel * vh
	var pc: PuckController = GameManager.puck_controller
	pc.stage_scripted(_victim.get_blade_contact_global())
	pc.apply_scripted_grant(_victim)
	if vc > 0.0:
		_victim_ctl.script_move_to(carrier_at + _CARRIER_WAY * 40.0)
	else:
		_victim_ctl.script_hold()
	_victim_ctl.script_aim_at(carrier_at + _CARRIER_WAY * 40.0)

	var row: Dictionary = {"hit": false, "stripped": false}
	var ticks: int = 0
	while not _landed:
		await get_tree().physics_frame
		ticks += 1
		var gap: float = _flat(_victim.global_position - _hitter.global_position).length() \
				- _hitter.collision_radius() - _victim.collision_radius()
		var closing: float = maxf((_hitter.velocity - _victim.velocity).length(), 0.5)
		if gap < closing * _PRESS_LEAD_S:
			_press = true
		if ticks * _tick_s > _MISS_S:
			return row
	row["hit"] = true
	row["stripped"] = _stripped
	if not _stripped:
		return row
	if _strip_tick < _land_tick - 1:
		row["stripped"] = false
		row["poked_first"] = true
		return row

	# The instant the puck came loose.
	var h0: Vector3 = _hitter.global_position
	var p0: Vector3 = _puck.global_position
	var to_puck: Vector3 = _flat(p0 - h0)
	var hv: Vector3 = _flat(_hitter.velocity)
	row["puck_from_hitter_m"] = snappedf(to_puck.length(), 0.01)
	row["puck_from_victim_m"] = snappedf(_flat(p0 - _victim.global_position).length(), 0.01)
	row["strip_speed"] = snappedf(_strip_speed, 0.01)
	row["strip_by"] = _strip_by
	row["hitter_speed"] = snappedf(hv.length(), 0.01)
	row["hitter_closing_on_puck"] = snappedf(
			(hv - _flat(_puck.linear_velocity)).dot(to_puck.normalized()), 0.01)
	row["victim_in_the_way"] = _between(h0, p0, _victim.global_position,
			_victim.collision_radius())

	row["hitter_stagger_s"] = snappedf(_hitter_ctl.stagger_timer, 0.01)
	row["victim_stagger_s"] = snappedf(_victim_ctl.stagger_timer, 0.01)
	var facing: Vector2 = _hitter.get_facing()
	row["hitter_square_deg"] = snappedf(rad_to_deg(absf(facing.angle_to(
			Vector2(_victim.global_position.x - h0.x, _victim.global_position.z - h0.z)))), 1.0)
	var stick_down_s: float = -1.0
	var down: String = "up"
	var first: String = "nobody"
	var first_s: float = -1.0
	var hitter_s: float = -1.0
	var closest: float = to_puck.length()
	var samples: Dictionary = {}
	var t: int = 0
	while t * _tick_s < _TRIAL_S:
		await get_tree().physics_frame
		t += 1
		var now: float = t * _tick_s
		if _victim.is_knocked_down and not _victim.is_stumbling:
			down = "flat"
		elif _victim.is_stumbling and down == "up":
			down = "stumble"
		if stick_down_s < 0.0 and not _hitter.blade_up and not _hitter.hit_committed:
			stick_down_s = now
		if victim_fights:
			_victim_ctl.script_move_to(_puck.global_position)
			_victim_ctl.script_aim_at(_puck.global_position)
		var d: float = _flat(_puck.global_position - _hitter.global_position).length()
		closest = minf(closest, d)
		if OS.has_environment("HIT_STAGE_TRACE") and t % 5 == 0:
			print(_LOG % ("  t %.2f body %.2f blade %.2f puck_v %.2f hitter_v %.2f committed %s cooldown %s victim_cd %s victim %.2f | up %s state %d phase %d blade_y %.2f puck_y %.2f stagger %.2f" % [
					now, d,
					_flat(_puck.global_position - _hitter.get_blade_contact_global()).length(),
					_flat(_puck.linear_velocity).length(), _flat(_hitter.velocity).length(),
					_hitter.hit_committed, _puck.is_on_cooldown(_hitter),
					_puck.is_on_cooldown(_victim),
					_flat(_puck.global_position - _victim.global_position).length(),
					_hitter.blade_up, _hitter.current_shot_state, _hitter.stick_check_phase,
					_hitter.get_blade_contact_global().y, _puck.global_position.y,
					_hitter_ctl.stagger_timer]))
		for s: float in _SAMPLE_S:
			if not samples.has(s) and now >= s:
				samples[s] = snappedf(d, 0.01)
		var carrier: Skater = _puck.carrier
		if carrier != null and first == "nobody":
			first = "hitter" if carrier == _hitter else "victim"
			first_s = now
		if carrier == _hitter:
			hitter_s = now
			break
	row["victim"] = down
	row["hitter_stick_down_s"] = snappedf(stick_down_s, 0.01)
	row["dist_at"] = samples
	row["closest_m"] = snappedf(closest, 0.01)
	row["first"] = first
	row["first_s"] = snappedf(first_s, 0.01)
	row["hitter_has_it_s"] = snappedf(hitter_s, 0.01)
	row["events"] = _events.duplicate()
	return row


func _wait_for_live_play() -> void:
	var settled: int = 0
	while settled < 30:
		await get_tree().physics_frame
		var live: bool = not GameManager.is_movement_locked() and not _puck.pickup_locked \
				and not _victim.is_knocked_down and not _hitter.is_knocked_down
		settled = settled + 1 if live else 0


func _summary(rows: Array[Dictionary]) -> void:
	var stripped: int = 0
	var got: int = 0
	var lost: int = 0
	var times: Array[float] = []
	for r: Dictionary in rows:
		if not r.stripped:
			continue
		stripped += 1
		if r.first == "hitter":
			got += 1
			times.append(r.hitter_has_it_s as float)
		elif r.first == "victim":
			lost += 1
	times.sort()
	print(_LOG % ("SUMMARY %s" % JSON.stringify({
		"trials": rows.size(), "stripped": stripped, "hitter_first": got,
		"victim_first": lost, "nobody": stripped - got - lost,
		"hitter_median_s": times[times.size() / 2] if not times.is_empty() else -1.0,
		"hitter_worst_s": times[-1] if not times.is_empty() else -1.0})))


func _who(s: Skater) -> String:
	if s == _hitter:
		return "hitter"
	return "victim" if s == _victim else "nobody"


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


# Whether a body of `radius` at `body` stands on the straight line from `a` to `b`.
static func _between(a: Vector3, b: Vector3, body: Vector3, radius: float) -> bool:
	var ab: Vector3 = _flat(b - a)
	var len2: float = ab.length_squared()
	if len2 < 1e-6:
		return false
	var u: float = clampf(_flat(body - a).dot(ab) / len2, 0.0, 1.0)
	return _flat(body - (a + ab * u)).length() < radius
