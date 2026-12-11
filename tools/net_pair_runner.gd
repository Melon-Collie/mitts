extends Node

# The work behind tools/net_pair.gd: a host and a client, each its own process,
# joined over ENet on loopback (NetworkManager.attach_host_transport /
# start_client_transport) and played through a 1v1. The client's skater is
# driven by a script (LocalController.input_source) through the real prediction
# path.
#
# `skate` has him skate ahead, and each side prints where it has him. Every
# other scenario is a staged stick touch: he stands with his stick out, and the
# host slides the puck across his blade again and again while both sides write a
# trace (<out>/<role>.jsonl) of the puck and his blade, each row stamped with
# the host-timeline instant that side shows. tools/net_pair_report.py joins the
# two.

# A staged touch: the puck's pace at launch (m/s); the buttons he holds; `sweep`,
# his cursor swung across the puck's line or along it; `skate`, he skates laps
# and the puck is fed across his line.
const SCENARIOS: Dictionary = {
	"catch": {"speed": 6.0},
	"hard-catch": {"speed": 16.0},
	"tip": {"speed": 16.0, "deflect": true},
	"hot": {"speed": 30.0},
	"dangle-catch": {"speed": 6.0, "sweep": "across"},
	"dangle-hard": {"speed": 16.0, "sweep": "across"},
	"hit": {"speed": 8.0, "shoot": true, "sweep": "along"},
	"hit-still": {"speed": 16.0, "shoot": true},
	"skate-catch": {"speed": 6.0, "skate": true},
	"skate-hard": {"speed": 16.0, "skate": true},
	"skate-tip": {"speed": 16.0, "skate": true, "deflect": true},
}

const _TIMEOUT_FRAMES: int = 20000
const _LOG: String = "[net-pair] %s"
const _LOBBY_GRACE_S: float = 4.0
const _LIVE_FRAMES: int = 30
const _PERIOD_S: float = 3600.0
# The puck starts this long a flight off his blade (within these distances),
# square to his stick: long enough that the client's picture of a puck it first
# sees move has caught up before the touch. It lies still for the rest first.
const _LAUNCH_FLIGHT_S: float = 0.5
const _LAUNCH_MIN_M: float = 4.0
const _LAUNCH_MAX_M: float = 9.0
const _REST_S: float = 1.0
const _TRIAL_S: float = 2.0
const _LINGER_S: float = 1.5
# The swung cursor: this far each side of rest, this many swings a second.
const _SWEEP_M: float = 0.45
const _SWEEP_HZ: float = 1.2
# He skates laps up and down the rink's middle, turning at this far from centre
# (m); the puck is fed across his line at centre from the side. He is still
# gaining speed there, so the feed is kept to this short a flight (within these
# distances): the launch is timed off his speed as it leaves.
const _LAP_TURN_M: float = 10.0
const _FEED_FLIGHT_S: float = 0.35
const _FEED_MIN_M: float = 2.5
const _FEED_MAX_M: float = 7.0
const _LAP_SETTLE_S: float = 4.0
const _REPRESS_EVERY_TICKS: int = 180
const _REPRESS_GAP_TICKS: int = 4
const _TELEMETRY_EVERY_FRAMES: int = 30
const _LAST_PRIORITY: int = 1_000_000


# Samples the trace after everything else in the frame has run.
class Sampler extends Node:
	var sample: Callable = Callable()
	var on_tick: bool = true

	func _init() -> void:
		process_priority = _LAST_PRIORITY
		process_physics_priority = _LAST_PRIORITY

	func _physics_process(_delta: float) -> void:
		if on_tick and sample.is_valid():
			sample.call()

	func _process(_delta: float) -> void:
		if not on_tick and sample.is_valid():
			sample.call()


var _role: String = ""
var _opts: Dictionary = {}
var _trace: FileAccess = null
var _skater: Skater = null
var _trial: int = -1
# The client's input lead and round trip while the link was up: both read zero
# once the host has hung up.
var _lead_ms: float = 0.0
var _rtt_ms: float = 0.0
# The session's telemetry is reset when the host hangs up, so the client keeps
# its last read of it.
var _last_telemetry: Dictionary = {}
var _frames: int = 0


func begin(role: String, port: int, opts: Dictionary) -> void:
	_role = role
	_opts = opts
	NetworkSimManager.apply_preset(clampi(opts.latency as int, 0,
			NetworkSimManager.PRESETS.size() - 1))
	if role == "host":
		await _host(port)
		# The client went live after the host did; hanging up at once frees
		# its skater before it has reported.
		await _play(_LINGER_S)
	else:
		await _client(port)
	if _trace != null:
		_trace.close()
	get_tree().quit()


func _staged() -> bool:
	return SCENARIOS.has(_opts.scenario)


# ── Host ─────────────────────────────────────────────────────────────────────

func _host(port: int) -> void:
	var tree: SceneTree = get_tree()
	PlayerPrefs.preferred_team_size = 3
	NetworkManager.start_offline()
	tree.change_scene_to_file(Constants.SCENE_LOBBY)
	if not await _until(func() -> bool: return _in_scene(Constants.SCENE_LOBBY)):
		return _fail("the lobby never loaded")
	await tree.process_frame
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(port, GameRules.MAX_CONNECTIONS)
	if err != OK:
		return _fail("could not listen on %d: %s" % [port, error_string(err)])
	NetworkManager.attach_host_transport(peer)
	print(_LOG % "listening")
	var joined: Array[int] = []
	NetworkManager.peer_joined.connect(func(id: int) -> void: joined.append(id))
	if not await _until(func() -> bool: return not joined.is_empty()):
		return _fail("no client joined")
	var client_id: int = joined[0]
	# The host cannot see the client's lobby load, and a client still loading
	# when the match starts joins it in progress, seconds behind.
	await tree.create_timer(_LOBBY_GRACE_S).timeout
	var lobby: LobbyManager = _find_lobby(tree.current_scene)
	lobby.set("_period_duration", _PERIOD_S)
	# No whistle: a staged puck that misses him slides wherever it goes.
	lobby.set("_rule_set", GameRules.RuleSet.OFF)
	lobby.call("_on_start_pressed")
	if not await _until(func() -> bool: return GameManager.get_players().has(client_id)):
		return _fail("the host never spawned the client")
	if not await _until_live():
		return _fail("the match never left the opening faceoff")
	print(_LOG % "live")
	_skater = GameManager.get_players()[client_id].skater
	if not _staged():
		var from: Vector3 = _skater.global_position
		await _play(_opts.seconds as float)
		return _report(_skater.global_position.distance_to(from))
	await _stage_touches(client_id)
	print(_LOG % "done")


func _stage_touches(client_id: int) -> void:
	var puck: Puck = GameManager.get_puck()
	var pc: PuckController = GameManager.puck_controller
	var scenario: Dictionary = SCENARIOS[_opts.scenario]
	var speed: float = scenario.speed
	var skating: bool = scenario.get("skate", false)
	# The host's own skater stands at the dot, his blade beside the client's.
	var mine: PlayerRecord = GameManager.get_local_player()
	var aside := Vector3(-10.0, mine.skater.global_position.y,
			signf(mine.skater.global_position.z) * 12.0)
	mine.controller.teleport_to(aside)
	_open_trace()
	_sample_from(func() -> void: _row(NetworkManager.local_time(),
			puck.get_puck_position(), puck.carrier == _skater), true)
	# The client starts its script when it sees the match live.
	await _play(_LAP_SETTLE_S if skating else 1.0)
	for i: int in _opts.trials as int:
		var start: Vector3 = Vector3(clampf(speed * _FEED_FLIGHT_S, _FEED_MIN_M, _FEED_MAX_M), 0.0, 0.0)
		var heading: Vector3 = Vector3.LEFT
		if not skating:
			var blade: Vector3 = _skater.get_blade_contact_global()
			var stick: Vector3 = blade - _skater.global_position
			stick.y = 0.0
			heading = -Vector3(-stick.z, 0.0, stick.x).normalized()
			start = blade - heading * clampf(speed * _LAUNCH_FLIGHT_S, _LAUNCH_MIN_M, _LAUNCH_MAX_M)
		start.y = puck.ice_height
		# A scripted restage drops the carry without the event a match's own
		# drops send, and the client holds its carry until that event.
		if puck.carrier == _skater:
			NetworkManager.notify_puck_dropped_to_carrier(client_id)
		pc.stage_scripted(start)
		_event({"ev": "stage", "t": NetworkManager.local_time()})
		await _play(_REST_S)
		if skating:
			await _until_blade_due(start, speed)
		_trial = i
		puck.apply_release_velocity(heading * speed)
		_event({"ev": "launch", "t": NetworkManager.local_time(), "trial": i,
				"speed": speed, "dx": heading.x, "dz": heading.z})
		await _play(_TRIAL_S)
		_trial = -1
	if puck.carrier == _skater:
		NetworkManager.notify_puck_dropped_to_carrier(client_id)
	_event({"ev": "stage", "t": NetworkManager.local_time()})
	pc.stage_scripted(aside + Vector3(0.0, 0.0, 2.0))
	await _play(0.3)
	_event({"ev": "end", "telemetry": _telemetry()})


# Waits for the tick a puck fed in along the x axis from `start` at `speed`
# would reach his line as his blade crosses that axis.
func _until_blade_due(start: Vector3, speed: float) -> void:
	for _i: int in _TIMEOUT_FRAMES:
		await get_tree().physics_frame
		var blade: Vector3 = _skater.get_blade_contact_global()
		var along: float = _skater.velocity.z
		if absf(along) < 1.0 or signf(blade.z) == signf(along):
			continue
		var crossing: float = -blade.z / along
		var flight: float = _slide_time(start.x - blade.x, speed)
		if crossing <= flight and crossing > flight - 0.1:
			return


# How long a puck launched at `speed` takes to slide `distance` against the
# ice's friction; INF if it stops short.
func _slide_time(distance: float, speed: float) -> float:
	var decel: float = GameRules.PUCK_ICE_DECEL_M_S2
	var under_root: float = speed * speed - 2.0 * decel * distance
	if under_root < 0.0:
		return INF
	return (speed - sqrt(under_root)) / decel


# ── Client ───────────────────────────────────────────────────────────────────

func _client(port: int) -> void:
	var tree: SceneTree = get_tree()
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_client("127.0.0.1", port)
	if err != OK:
		return _fail("could not connect to %d: %s" % [port, error_string(err)])
	NetworkManager.lobby_roster_synced.connect(func(_roster: Array) -> void:
		tree.change_scene_to_file(Constants.SCENE_LOBBY), CONNECT_ONE_SHOT)
	NetworkManager.start_client_transport(peer)
	if not await _until(func() -> bool: return _in_scene(Constants.SCENE_HOCKEY) \
			and GameManager.get_local_player() != null and NetworkManager.is_clock_ready()):
		return _fail("the client never reached the match")
	if not await _until_live():
		return _fail("the match never went live")
	var local: PlayerRecord = GameManager.get_local_player()
	if local == null or not (local.controller is LocalController):
		return _fail("no local controller")
	_skater = local.skater
	var controller: LocalController = local.controller as LocalController
	print(_LOG % "live")
	if not _staged():
		var ahead: Vector3 = -_skater.global_transform.basis.z
		controller.input_source = func() -> InputState:
			var input := InputState.new()
			input.move_vector = Vector2(ahead.x, ahead.z)
			input.mouse_world_pos = _skater.global_position + ahead * 1.2
			return input
		var from: Vector3 = _skater.global_position
		await _play(_opts.seconds as float)
		return _report(_skater.global_position.distance_to(from))
	controller.input_source = _touch_script(SCENARIOS[_opts.scenario])
	var puck: Puck = GameManager.get_puck()
	var pc: PuckController = GameManager.puck_controller
	_open_trace()
	# What this client draws, at the instant it draws its own body and the loose
	# puck for: host-present plus its input lead.
	_sample_from(func() -> void:
		if NetworkManager.get_latest_rtt_ms() > 0.0:
			_rtt_ms = NetworkManager.get_latest_rtt_ms()
			_lead_ms = NetworkManager.get_input_lead_ms()
			_frames += 1
			if _frames % _TELEMETRY_EVERY_FRAMES == 0:
				_last_telemetry = _telemetry()
		_row(NetworkManager.estimated_host_time() + _lead_ms / 1000.0,
				puck.global_position, pc.drawn_carrier() == _skater), false)
	# Until the host hangs up: it runs the trials.
	await _until(func() -> bool:
		return NetworkManager.multiplayer.multiplayer_peer == null \
				or NetworkManager.multiplayer.multiplayer_peer.get_connection_status() \
				!= MultiplayerPeer.CONNECTION_CONNECTED or not _in_scene(Constants.SCENE_HOCKEY))
	_event({"ev": "end", "rtt_ms": _rtt_ms, "lead_ms": _lead_ms, "telemetry": _last_telemetry})


# What his hands and feet do through a staged touch.
func _touch_script(scenario: Dictionary) -> Callable:
	var rest: Vector3 = _skater.get_blade_contact_global()
	var stick: Vector3 = rest - _skater.global_position
	stick.y = 0.0
	stick = stick.normalized()
	var sweep: String = scenario.get("sweep", "")
	# The puck comes in square to his stick.
	var axis: Vector3 = stick if sweep != "along" else Vector3(-stick.z, 0.0, stick.x)
	var skating: bool = scenario.get("skate", false)
	var began_us: int = Time.get_ticks_usec()
	var calls: Array[int] = [0]
	# Which way down the rink he is skating. Arrays, so the script can write them.
	var lap: Array[float] = [1.0]
	return func() -> InputState:
		var input := InputState.new()
		input.stick_lift_held = scenario.get("deflect", false)
		if scenario.get("shoot", false):
			# A wind-up starts on the press, so the button is let go and pressed
			# again every so often rather than held from the first tick.
			calls[0] += 1
			var since_press: int = calls[0] % _REPRESS_EVERY_TICKS - _REPRESS_GAP_TICKS
			input.shoot_held = since_press >= 0
			input.shoot_pressed = since_press == 0
		input.mouse_world_pos = rest
		if not sweep.is_empty():
			var t: float = (Time.get_ticks_usec() - began_us) / 1_000_000.0
			input.mouse_world_pos = rest + axis * _SWEEP_M * sin(TAU * _SWEEP_HZ * t)
		if skating:
			var at: Vector3 = _skater.global_position
			if absf(at.z) > _LAP_TURN_M:
				lap[0] = -signf(at.z)
			var way: Vector3 = Vector3(-at.x * 0.3, 0.0, lap[0]).normalized()
			input.move_vector = Vector2(way.x, way.z)
			input.mouse_world_pos = at + way * 1.2
		return input


# ── Trace ────────────────────────────────────────────────────────────────────

func _open_trace() -> void:
	var dir: String = _opts.out
	if dir.is_empty():
		return
	_trace = FileAccess.open(dir.path_join(_role + ".jsonl"), FileAccess.WRITE)
	_event({"ev": "start", "role": _role, "scenario": _opts.scenario,
			"latency": _opts.latency, "rtt_ms": NetworkManager.get_latest_rtt_ms()})


func _sample_from(sample: Callable, on_tick: bool) -> void:
	var sampler := Sampler.new()
	sampler.sample = sample
	sampler.on_tick = on_tick
	add_child(sampler)


func _row(t: float, puck_pos: Vector3, carried: bool) -> void:
	if _trace == null:
		return
	var blade: Vector3 = _skater.get_blade_contact_global()
	_trace.store_line("{\"t\":%.5f,\"x\":%.4f,\"y\":%.4f,\"z\":%.4f,\"c\":%d,\"bx\":%.4f,\"bz\":%.4f,\"trial\":%d}"
			% [t, puck_pos.x, puck_pos.y, puck_pos.z, 1 if carried else 0,
			blade.x, blade.z, _trial])


func _event(row: Dictionary) -> void:
	if _trace != null:
		_trace.store_line(JSON.stringify(row))


func _telemetry() -> Dictionary:
	return NetworkTelemetry.instance.session.to_dict() \
			if NetworkTelemetry.instance != null else {}


func _report(travelled: float) -> void:
	var p: Vector3 = _skater.global_position
	print(_LOG % JSON.stringify({
		"role": _role, "host_time": NetworkManager.estimated_host_time(),
		"x": p.x, "z": p.z, "vx": _skater.velocity.x, "vz": _skater.velocity.z,
		"rtt_ms": NetworkManager.get_latest_rtt_ms(), "travelled": travelled,
	}))


func _fail(why: String) -> void:
	print(_LOG % JSON.stringify({"role": _role, "error": why}))


# ── Waiting ──────────────────────────────────────────────────────────────────

# Movement unlocked and staying so: before a peer knows the phase it reads
# unlocked for a few frames.
func _until_live() -> bool:
	var unlocked: int = 0
	var waited: int = 0
	while unlocked < _LIVE_FRAMES:
		await get_tree().process_frame
		unlocked = unlocked + 1 if _in_scene(Constants.SCENE_HOCKEY) \
				and not GameManager.is_movement_locked() else 0
		waited += 1
		if waited > _TIMEOUT_FRAMES:
			return false
	return true


func _in_scene(path: String) -> bool:
	var scene: Node = get_tree().current_scene
	return scene != null and scene.scene_file_path == path


func _until(condition: Callable) -> bool:
	var waited: int = 0
	while not condition.call():
		await get_tree().process_frame
		waited += 1
		if waited > _TIMEOUT_FRAMES:
			return false
	return true


func _play(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _find_lobby(n: Node) -> LobbyManager:
	if n is LobbyManager:
		return n as LobbyManager
	for c: Node in n.get_children():
		var found: LobbyManager = _find_lobby(c)
		if found != null:
			return found
	return null
