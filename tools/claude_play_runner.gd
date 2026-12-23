extends Node

# The work behind tools/claude_play.gd: one skater in an offline match against
# bots, driven through LocalController.input_source by commands read off a
# loopback socket. Between commands the main thread blocks on that socket, and
# SimClock is driven a tick a tick, so the match stands still for as long as
# the player thinks and its clock agrees with its sim however fast it runs.
#
# The wire is one JSON object a line each way. Commands:
#   {"cmd":"start", ...}    seat the player, fill the rest with bots, start
#   {"cmd":"step", "input":{...}, "ticks":n, "until":[...]}
#   {"cmd":"observe"}
#   {"cmd":"quit"}
# Every reply is an observation (_observe), or {"error": "..."}.

const _TIMEOUT_FRAMES: int = 6000
const _IDLE_POLL_MS: int = 2
const _MAX_STEP_TICKS: int = 900
# The wrister tracker reads the cursor's screen travel as world XZ; any scale
# serves a committed-power shot, which never reads its speed.
const _SCREEN_PX_PER_M: float = 40.0
# A cursor nearer the body than this turns him to no purpose.
const _DEFAULT_CURSOR_AHEAD_M: float = 1.5
const _DEFAULT_ARRIVE_M: float = 0.6
const _HIT_RISE: float = 0.05
# What a hockey stop from full speed took off in play (about 9.5 m/s in 0.8 s),
# rounded down: a stop begun on it ends short of the spot, not past it.
const _STOP_DECEL_M_S2: float = 10.0
const _STOPPED_M_S: float = 0.5

enum CursorMode { OFFSET, WORLD, PUCK, NET, OWN_NET, SKATER, SELF }

var _server := TCPServer.new()
var _client: StreamPeerTCP = null
var _rx: String = ""

var _busy: bool = false
var _started: bool = false
var _ticks_left: int = 0
var _ticks_run: int = 0
var _until: Array = []
var _stop_reason: String = ""
var _events: Array[Dictionary] = []

var _me: PlayerRecord = null
var _spec: Dictionary = {}
var _cursor_mode: CursorMode = CursorMode.OFFSET
var _cursor_value := Vector3.ZERO
var _cursor_skater: int = 0
var _first_tick_of_step: bool = false
var _prev_held: Dictionary = {}
var _had_puck: bool = false
var _last_carrier: int = -1
var _last_phase: int = -1
var _arrived: bool = false
var _hit_level: Dictionary[String, float] = {}


func begin(port: int) -> void:
	SimClock.drive()
	process_physics_priority = 1_000_000_000
	process_mode = Node.PROCESS_MODE_ALWAYS
	var err: Error = _server.listen(port, "127.0.0.1")
	if err != OK:
		push_error("[claude-play] could not listen on %d: %s" % [port, error_string(err)])
		get_tree().quit(1)
		return
	print("[claude-play] listening on %d" % port)


func _physics_process(delta: float) -> void:
	SimClock.advance(roundi(delta * 1000000.0))
	if _busy:
		return
	if _started:
		_watch_tick()
	if _ticks_left > 0:
		if _ticks_run == 0 and bool(_spec.get("ping", false)):
			_send_ping()
		_ticks_left -= 1
		_ticks_run += 1
		_check_until()
		if _ticks_left == 0 or _stop_reason != "":
			if _stop_reason == "":
				_stop_reason = "ticks"
			_ticks_left = 0
			_reply(_observe())
	if _ticks_left == 0:
		_serve()


# Blocks until a command sets the sim running again.
func _serve() -> void:
	while _ticks_left == 0 and not _busy:
		var line: String = _read_line()
		if line == "":
			OS.delay_msec(_IDLE_POLL_MS)
			continue
		_handle(line)


func _read_line() -> String:
	if _client != null:
		_client.poll()
		if _client.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_client = null
			_rx = ""
	if _client == null:
		if not _server.is_connection_available():
			return ""
		_client = _server.take_connection()
		_client.set_no_delay(true)
		return ""
	var n: int = _client.get_available_bytes()
	if n > 0:
		_rx += _client.get_utf8_string(n)
	var cut: int = _rx.find("\n")
	if cut == -1:
		return ""
	var line: String = _rx.substr(0, cut).strip_edges()
	_rx = _rx.substr(cut + 1)
	return line


func _reply(payload: Dictionary) -> void:
	if _client == null:
		return
	_client.put_data((JSON.stringify(payload) + "\n").to_utf8_buffer())
	_client.poll()


func _handle(line: String) -> void:
	var parsed: Variant = JSON.parse_string(line)
	if not parsed is Dictionary:
		_reply({"error": "not a JSON object"})
		return
	var msg: Dictionary = parsed
	match str(msg.get("cmd", "")):
		"start":
			if _started:
				_reply({"error": "a match is already running; restart the process for another"})
				return
			_busy = true
			_start(msg)
		"observe":
			_reply(_observe() if _started else {"error": "no match yet"})
		"step":
			if not _started:
				_reply({"error": "no match yet"})
				return
			_begin_step(msg)
		"stage":
			var why: String = _stage(msg) if _started else "no match yet"
			_reply(_observe() if why == "" else {"error": why})
		"quit":
			_reply({"ok": true})
			get_tree().quit()
			_busy = true
		_:
			_reply({"error": "unknown cmd"})


# ── Starting the match ───────────────────────────────────────────────────────

func _start(msg: Dictionary) -> void:
	var tree: SceneTree = get_tree()
	var team_size: int = 5 if int(msg.get("team_size", 3)) == 5 else 3
	var team_id: int = clampi(int(msg.get("team", 0)), 0, 1)
	var slot: int = clampi(int(msg.get("slot", 0)), 0, team_size - 1)
	if bool(msg.get("practice", false)):
		NetworkManager.start_free_play()
		tree.change_scene_to_file(Constants.SCENE_HOCKEY)
		_adopt_local_skater()
		return
	PlayerPrefs.preferred_team_size = team_size
	NetworkManager.start_offline()
	tree.change_scene_to_file(Constants.SCENE_LOBBY)
	if not await _until_true(func() -> bool: return _in_scene(Constants.SCENE_LOBBY)):
		return _fail_start("the lobby never loaded")
	await tree.process_frame
	await tree.process_frame
	var lobby: LobbyManager = _find_lobby(tree.current_scene)
	lobby.call("_on_settings_panel_changed",
			clampi(int(msg.get("periods", 3)), 1, 9),
			maxf(float(msg.get("period_seconds", 180.0)), 10.0),
			bool(msg.get("overtime", false)),
			clampi(int(msg.get("rules", GameRules.RuleSet.ARCADE)), 0, GameRules.RuleSet.NHL),
			team_size,
			clampi(int(msg.get("bot_difficulty", 1)), 0, 2),
			clampi(int(msg.get("goalie_difficulty", 1)), 0, 2),
			bool(msg.get("fighting", false)))
	await tree.process_frame
	var local_id: int = multiplayer.get_unique_id()
	var seat: int = LobbySlotKey.encode(team_id, slot)
	var taken: Dictionary = lobby.get("_lobby_slots")
	if not taken.has(seat) or int(taken[seat].peer_id) != local_id:
		lobby.call("_on_slot_swap_requested", local_id, team_id, slot)
		await tree.process_frame
	lobby.call("_fill_open_slots_with_bots")
	await tree.process_frame
	lobby.call("_on_start_pressed")
	_adopt_local_skater()


func _adopt_local_skater() -> void:
	if not await _until_true(func() -> bool:
			return _in_scene(Constants.SCENE_HOCKEY) and GameManager.get_local_player() != null \
					and GameManager.get_local_player().controller != null \
					and GameManager.puck != null):
		return _fail_start("the match never spawned the local skater")
	_me = GameManager.get_local_player()
	var attack_z: float = _attack_sign(_me.team.team_id)
	_cursor_mode = CursorMode.OFFSET
	_cursor_value = Vector3(0.0, 0.0, attack_z * _DEFAULT_CURSOR_AHEAD_M)
	(_me.controller as LocalController).input_source = _make_input
	_wire_events()
	_last_phase = _state_machine().current_phase
	_started = true
	_busy = false
	var out: Dictionary = _observe()
	out["rink"] = _rink()
	_reply(out)


func _fail_start(why: String) -> void:
	_busy = false
	_reply({"error": why})


func _in_scene(path: String) -> bool:
	var scene: Node = get_tree().current_scene
	return scene != null and scene.scene_file_path == path


func _until_true(condition: Callable) -> bool:
	var waited: int = 0
	while not condition.call():
		await get_tree().process_frame
		waited += 1
		if waited > _TIMEOUT_FRAMES:
			return false
	return true


func _find_lobby(n: Node) -> LobbyManager:
	if n is LobbyManager:
		return n as LobbyManager
	for c: Node in n.get_children():
		var found: LobbyManager = _find_lobby(c)
		if found != null:
			return found
	return null


func _state_machine() -> GameStateMachine:
	return GameManager.get("_state_machine") as GameStateMachine


# The Z a team skates toward: team 0 defends +Z.
static func _attack_sign(team_id: int) -> float:
	return -1.0 if team_id == 0 else 1.0


# ── Stepping ─────────────────────────────────────────────────────────────────

func _begin_step(msg: Dictionary) -> void:
	var input: Variant = msg.get("input", {})
	_spec = input if input is Dictionary else {}
	var err: String = _adopt_cursor(_spec)
	if err != "":
		_reply({"error": err})
		return
	var until: Variant = msg.get("until", ["phase", "possession"])
	_until = until if until is Array else []
	_ticks_left = clampi(int(msg.get("ticks", 1)), 1, _MAX_STEP_TICKS)
	_ticks_run = 0
	_stop_reason = ""
	_arrived = false
	_first_tick_of_step = true
	_had_puck = _me.controller.has_puck
	_last_phase = _state_machine().current_phase
	_last_carrier = GameManager.get_puck_carrier_peer_id()


# A step names the cursor one way or leaves it where the last step put it.
func _adopt_cursor(spec: Dictionary) -> String:
	if spec.has("cursor"):
		_cursor_mode = CursorMode.WORLD
		_cursor_value = _xz(spec["cursor"])
	elif spec.has("cursor_off"):
		_cursor_mode = CursorMode.OFFSET
		_cursor_value = _xz(spec["cursor_off"])
	elif spec.has("cursor_on"):
		var on: Variant = spec["cursor_on"]
		if on is String and on == "puck":
			_cursor_mode = CursorMode.PUCK
		elif on is String and on == "net":
			_cursor_mode = CursorMode.NET
		elif on is String and on == "own_net":
			_cursor_mode = CursorMode.OWN_NET
		elif on is String and on == "me":
			_cursor_mode = CursorMode.SELF
		else:
			var id: int = int(on)
			if not GameManager.get_players().has(id):
				return "cursor_on: no skater %s" % str(on)
			_cursor_mode = CursorMode.SKATER
			_cursor_skater = id
	return ""


# Puts the skaters named in `msg` and the puck where it says, in live play.
# Everyone left out stays where he is; returns why not, or "".
func _stage(msg: Dictionary) -> String:
	if _state_machine().current_phase != GamePhase.Phase.PLAYING:
		return "stage needs live play (phase PLAYING); wait for the drop first"
	var players: Dictionary = GameManager.get_players()
	var skaters: Dictionary = msg.get("skaters", {})
	for key: Variant in skaters:
		if not players.has(int(key)):
			return "stage: no skater %s" % str(key)
	for key: Variant in skaters:
		var rec: PlayerRecord = players[int(key)]
		var put: Dictionary = skaters[key]
		var at: Vector3 = _xz(put.get("pos", [rec.skater.global_position.x,
				rec.skater.global_position.z]))
		var vel: Vector3 = _xz(put.get("vel", [0.0, 0.0]))
		var facing: Vector3 = _xz(put["facing"]) if put.has("facing") else vel
		rec.controller.teleport_to(at, Vector2(facing.x, facing.z).normalized())
		rec.skater.velocity = vel
	if bool(msg.get("reset_goalies", true)):
		for gc: GoalieController in GameManager.goalie_controllers:
			gc.reset_to_crease()
	if not msg.has("puck"):
		return ""
	var puck: Dictionary = msg["puck"]
	var puck_at: Vector3 = _xz(puck.get("pos", [0.0, 0.0]))
	if puck.has("on"):
		if not players.has(int(puck["on"])):
			return "stage: no skater %s for the puck" % str(puck["on"])
		var holder: PlayerRecord = players[int(puck["on"])]
		puck_at = holder.skater.get_blade_contact_global()
	puck_at.y = GameManager.puck.ice_height + float(puck.get("h", 0.0))
	# Through the puck's controller, which restarts its swept contact tests where
	# the puck lands (Puck.stage_at alone leaves the next tick sweeping the jump).
	GameManager.puck_controller.stage_scripted(puck_at)
	if puck.has("vel") and not puck.has("on"):
		var pv: Vector3 = _xz(puck["vel"])
		pv.y = float(puck.get("rise", 0.0))
		GameManager.puck.apply_release_velocity(pv)
	return ""


static func _xz(v: Variant) -> Vector3:
	if v is Array and (v as Array).size() >= 2:
		return Vector3(float(v[0]), 0.0, float(v[1]))
	return Vector3.ZERO


func _cursor_world() -> Vector3:
	var body: Vector3 = _me.skater.global_position
	var attack_z: float = _attack_sign(_me.team.team_id)
	var at: Vector3 = body + _cursor_value
	match _cursor_mode:
		CursorMode.WORLD:
			at = _cursor_value
		CursorMode.PUCK:
			at = GameManager.puck.global_position
		CursorMode.NET:
			at = Vector3(0.0, 0.0, attack_z * GameRules.GOAL_LINE_Z)
		CursorMode.OWN_NET:
			at = Vector3(0.0, 0.0, -attack_z * GameRules.GOAL_LINE_Z)
		CursorMode.SELF:
			at = body
		CursorMode.SKATER:
			var rec: PlayerRecord = GameManager.get_players().get(_cursor_skater)
			if rec != null and rec.skater != null:
				at = rec.skater.global_position
	return Vector3(at.x, 0.0, at.z)


# LocalController.input_source: a new InputState a tick, built from the step's
# held spec. Presses are the tick a hold begins; `pass` and `fight` are presses
# on the step's first tick.
func _make_input() -> InputState:
	var input := InputState.new()
	input.host_timestamp = NetworkManager.estimated_host_time()
	if _ticks_left <= 0:
		input.mouse_world_pos = _cursor_world()
		input.mouse_screen_pos = _screen_of(input.mouse_world_pos)
		return input
	var body: Vector3 = _me.skater.global_position
	var stopping: bool = false
	if _spec.has("move_to"):
		var to: Vector3 = _xz(_spec["move_to"]) - Vector3(body.x, 0.0, body.z)
		var arrive: float = float(_spec.get("arrive", _DEFAULT_ARRIVE_M))
		var speed: float = Vector2(_me.skater.velocity.x, _me.skater.velocity.z).length()
		if to.length() <= arrive:
			_arrived = true
			stopping = bool(_spec.get("stop", false)) and speed > _STOPPED_M_S
		elif bool(_spec.get("stop", false)) \
				and to.length() - arrive <= speed * speed / (2.0 * _STOP_DECEL_M_S2):
			stopping = true
		else:
			input.move_vector = Vector2(to.x, to.z).normalized()
	elif _spec.has("move"):
		var m: Vector3 = _xz(_spec["move"])
		input.move_vector = Vector2(m.x, m.z).limit_length(1.0)
	input.mouse_world_pos = _cursor_world()
	input.mouse_screen_pos = _screen_of(input.mouse_world_pos)
	input.brake = bool(_spec.get("brake", false)) or stopping
	input.stance_held = bool(_spec.get("stance", false))
	input.block_held = bool(_spec.get("block", false))
	input.hit_held = bool(_spec.get("hit", false))
	input.shoot_held = bool(_spec.get("shoot", false))
	input.slap_held = bool(_spec.get("slap", false))
	input.stick_lift_held = bool(_spec.get("lift", false))
	input.stick_check_held = bool(_spec.get("check", false))
	input.elevation_level = clampi(int(_spec.get("loft", 0)), 0, InputState.MAX_ELEVATION_LEVEL)
	input.shoot_pressed = _edge("shoot", input.shoot_held)
	input.slap_pressed = _edge("slap", input.slap_held)
	input.stick_lift_pressed = _edge("lift", input.stick_lift_held)
	input.stick_check_pressed = _edge("check", input.stick_check_held)
	input.quick_pass_pressed = _first_tick_of_step and bool(_spec.get("pass", false))
	input.fight_pressed = _first_tick_of_step and bool(_spec.get("fight", false))
	# The pad's committed wrister: power is the number given, not a cursor
	# speed, and stays committed one tick into the release that reads it.
	input.commit_wrister_power = true
	input.bot_wrister_power_t = InputState.quantize_power_t(float(_spec.get("power", 1.0)))
	_first_tick_of_step = false
	return input


func _edge(key: String, held: bool) -> bool:
	var pressed: bool = held and not bool(_prev_held.get(key, false))
	_prev_held[key] = held
	return pressed


static func _screen_of(world: Vector3) -> Vector2:
	return Vector2(world.x, world.z) * _SCREEN_PX_PER_M


func _check_until() -> void:
	var has_puck: bool = _me.controller.has_puck
	var locked: bool = GameManager.is_movement_locked()
	var phase: int = _state_machine().current_phase
	for cond: Variant in _until:
		var c: String = str(cond)
		if c == "possession" and has_puck != _had_puck:
			_stop_reason = "i_got_the_puck" if has_puck else "i_lost_the_puck"
		elif c == "phase" and phase != _last_phase:
			_stop_reason = "phase:" + _phase_name(phase)
		elif c == "live" and not locked:
			_stop_reason = "live"
		elif c == "playing" and (phase == GamePhase.Phase.PLAYING
				or phase == GamePhase.Phase.FACEOFF):
			_stop_reason = "playing"
		elif c == "carrier" and GameManager.get_puck_carrier_peer_id() != _last_carrier:
			_stop_reason = "carrier_changed"
		elif c == "arrive" and _arrived and not (bool(_spec.get("stop", false))
				and Vector2(_me.skater.velocity.x, _me.skater.velocity.z).length() > _STOPPED_M_S):
			_stop_reason = "arrived"
		elif c.begins_with("drop_in:") and GameManager.is_faceoff_prep() \
				and GameManager.faceoff_time_until_drop() <= float(c.trim_prefix("drop_in:")):
			_stop_reason = "faceoff_drop_near"
		elif c.begins_with("puck_within:"):
			var reach: float = float(c.trim_prefix("puck_within:"))
			var d: Vector3 = GameManager.puck.global_position - _me.skater.global_position
			if Vector2(d.x, d.z).length() <= reach:
				_stop_reason = c
		if _stop_reason != "":
			break
	_had_puck = has_puck
	_last_phase = phase
	_last_carrier = GameManager.get_puck_carrier_peer_id()


# The smart ping reads the cursor of the input this tick applied, so it goes
# once the step's first tick has run.
func _send_ping() -> void:
	var pings: SmartPingCoordinator = GameManager.get("_pings") as SmartPingCoordinator
	if pings == null:
		return
	var res: PingRules.Resolution = pings.call("_resolve_local")
	_event({"ev": "i_pinged", "call": PingRules.Type.keys()[res.type] if res != null else "nothing"})
	GameManager.begin_smart_ping()
	GameManager.end_smart_ping(true)


# ── Events ───────────────────────────────────────────────────────────────────

func _wire_events() -> void:
	GameManager.goal_scored.connect(func(team: Team, scorer: String, a1: String, a2: String) -> void:
		_event({"ev": "goal", "team": team.team_id, "scorer": scorer, "assists": [a1, a2]}))
	GameManager.phase_changed.connect(func(phase: GamePhase.Phase) -> void:
		_event({"ev": "phase", "phase": _phase_name(phase)}))
	GameManager.icing_called.connect(func() -> void: _event({"ev": "icing"}))
	GameManager.offside_called.connect(func() -> void: _event({"ev": "offside"}))
	GameManager.goalie_freeze_called.connect(func() -> void: _event({"ev": "goalie_freeze"}))
	GameManager.puck_frozen_called.connect(func() -> void: _event({"ev": "puck_frozen"}))
	GameManager.puck_out_of_play.connect(func() -> void: _event({"ev": "puck_out_of_play"}))
	GameManager.shots_on_goal_changed.connect(func(s0: int, s1: int) -> void:
		_event({"ev": "shot_on_goal", "shots": [s0, s1]}))
	GameManager.local_player_hit.connect(func(magnitude: float) -> void:
		_hit_event("i_was_hit", magnitude))
	GameManager.local_player_landed_hit.connect(func(magnitude: float) -> void:
		_hit_event("i_landed_a_hit", magnitude))
	GameManager.penalty_called.connect(func(peer_id: int, foul: int) -> void:
		_event({"ev": "penalty", "id": peer_id, "foul": foul}))
	GameManager.fight_challenged.connect(func(a: int, b: int) -> void:
		_event({"ev": "fight_challenge", "from": a, "to": b}))
	var pings: SmartPingCoordinator = GameManager.get("_pings") as SmartPingCoordinator
	if pings != null:
		pings.bot_ordered.connect(func(team_id: int, ping_type: int, pinger: int, _target: int,
				obeyer: int, _pos: Vector3) -> void:
			if pinger == _me.peer_id and obeyer != -1:
				_event({"ev": "bot_obeys_ping", "team": team_id, "bot": obeyer,
						"call": PingRules.Type.keys()[ping_type]}))
	GameManager.game_over.connect(func() -> void: _event({"ev": "game_over"}))
	# The reel after a goal is dead time for a player who cannot watch it.
	GameManager.replay_started.connect(func() -> void: GameManager.request_local_skip_vote())


# The hit signals carry a shake that decays tick by tick: the hit is the tick
# it rises.
func _hit_event(kind: String, magnitude: float) -> void:
	var before: float = _hit_level.get(kind, 0.0)
	_hit_level[kind] = magnitude
	if magnitude > before + _HIT_RISE:
		_event({"ev": kind, "force": snappedf(magnitude, 0.1)})


func _event(row: Dictionary) -> void:
	row["tick"] = Engine.get_physics_frames()
	_events.append(row)


# Possession changes, which no signal carries.
func _watch_tick() -> void:
	if _ticks_left <= 0:
		return
	var carrier: int = GameManager.get_puck_carrier_peer_id()
	if carrier != _last_carrier:
		_event({"ev": "carrier", "from": _last_carrier, "to": carrier})


# ── Observation ──────────────────────────────────────────────────────────────

static func _phase_name(phase: int) -> String:
	return GamePhase.Phase.keys()[phase]


static func _p2(v: Vector3) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.z, 0.01)]


func _observe() -> Dictionary:
	var sm: GameStateMachine = _state_machine()
	var puck: Puck = GameManager.puck
	var pp: Vector3 = puck.global_position
	var carrier: int = GameManager.get_puck_carrier_peer_id()
	var carried_by: Skater = GameManager.get_puck_carrier()
	# A carried puck is pinned to the blade and keeps the velocity it was caught at.
	var pv: Vector3 = carried_by.velocity if carried_by != null else puck.linear_velocity
	var skaters: Array = []
	var ids: Array = GameManager.get_players().keys()
	ids.sort()
	for id: int in ids:
		var rec: PlayerRecord = GameManager.get_players()[id]
		if rec.skater == null or rec.controller == null or rec.team == null:
			continue
		skaters.append(_skater_row(rec, id == carrier))
	var goalies: Array = []
	for gc: GoalieController in GameManager.goalie_controllers:
		goalies.append({"team": gc.team_id, "pos": _p2(gc.goalie.global_position),
				"butterfly": gc.is_butterfly()})
	var out: Dictionary = {
		"tick": Engine.get_physics_frames(),
		"time": snappedf(NetworkManager.local_time(), 0.001),
		"ran": _ticks_run,
		"stopped": _stop_reason,
		"phase": _phase_name(sm.current_phase),
		"locked": GameManager.is_movement_locked(),
		"period": sm.current_period,
		"clock": snappedf(sm.time_remaining, 0.1),
		"score": [sm.scores[0], sm.scores[1]],
		"shots": [sm.team_shots[0], sm.team_shots[1]],
		"me": _me.peer_id,
		"my_team": _me.team.team_id,
		"attack_z": _attack_sign(_me.team.team_id),
		"puck": {"pos": [snappedf(pp.x, 0.01), snappedf(pp.z, 0.01)], "h": snappedf(pp.y, 0.01),
				"vel": [snappedf(pv.x, 0.1), snappedf(pv.z, 0.1)], "carrier": carrier},
		"skaters": skaters,
		"goalies": goalies,
		"events": _events.duplicate(),
	}
	if GameManager.is_faceoff_prep():
		out["drop_in"] = snappedf(GameManager.faceoff_time_until_drop(), 0.01)
	_events.clear()
	return out


# The game has one state for a wrister's wind-up and for the swing at a loose
# puck a skater does not have; the second reads as its own name here.
static func _state_name(state: int, carrying: bool) -> String:
	if state == SkaterStateMachine.State.WRISTER_AIM and not carrying:
		return "SWINGING"
	return SkaterStateMachine.State.keys()[state]


func _skater_row(rec: PlayerRecord, carrying: bool) -> Dictionary:
	var s: Skater = rec.skater
	var facing: Vector2 = s.get_facing()
	var row: Dictionary = {
		"id": rec.peer_id,
		"team": rec.team.team_id,
		"slot": rec.team_slot,
		"pos": _p2(s.global_position),
		"vel": [snappedf(s.velocity.x, 0.1), snappedf(s.velocity.z, 0.1)],
		"facing": [snappedf(facing.x, 0.01), snappedf(facing.y, 0.01)],
		"blade": _p2(s.get_blade_contact_global()),
		"state": _state_name(rec.controller.get_shot_state(), carrying),
	}
	if carrying:
		row["puck"] = true
	if rec.controller.stagger_timer > 0.0:
		row["stagger"] = snappedf(rec.controller.stagger_timer, 0.01)
	return row


func _rink() -> Dictionary:
	return {
		"units": "metres; x across the ice, z along it; team 0 defends +z and attacks -z",
		"half_width": GameRules.INNER_HALF_WIDTH,
		"half_length": GameRules.INNER_HALF_LENGTH,
		"corner_radius": GameRules.INNER_CORNER_RADIUS,
		"goal_line_z": GameRules.GOAL_LINE_Z,
		"blue_line_z": GameRules.BLUE_LINE_Z,
		"net_half_width": GameRules.NET_HALF_WIDTH,
		"net_height": GameRules.NET_HEIGHT,
		"tick_hz": Engine.physics_ticks_per_second,
	}
