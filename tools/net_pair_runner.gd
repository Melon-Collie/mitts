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
	# A flip that lands just short of his blade, so he meets it on the hop: each
	# trial comes down from higher than the last.
	"hop": {"speed": 8.0, "hop": true},
	# The same hop with the blade swinging at it.
	"hit-hop": {"speed": 8.0, "hop": true, "shoot": true},
	# Slid into his feet: a kick to his blade, a shot off him.
	"feet": {"speed": 6.0, "feet": true},
	"feet-hard": {"speed": 20.0, "feet": true},
	"tip": {"speed": 16.0, "deflect": true},
	"hot": {"speed": 30.0},
	"dangle-catch": {"speed": 6.0, "sweep": "across"},
	"dangle-hard": {"speed": 16.0, "sweep": "across"},
	"hit": {"speed": 8.0, "shoot": true, "sweep": "along"},
	"hit-still": {"speed": 16.0, "shoot": true},
	"skate-catch": {"speed": 6.0, "skate": true},
	"skate-hard": {"speed": 16.0, "skate": true},
	"skate-tip": {"speed": 16.0, "skate": true, "deflect": true},
	# He kneels to block and the puck is slid at his body.
	"block": {"speed": 16.0, "block": true},
	# The host's skater holds the puck beside him and he sweeps his blade through it.
	"poke": {"kind": "poke"},
	# The same against a carrier swinging the puck across his front, and one
	# skating it past the client's stick.
	"poke-dangle": {"kind": "poke", "carrier": "dangle"},
	"poke-skate": {"kind": "poke", "carrier": "skate"},
	# The worst case for a strip the client would predict: the carrier passes
	# the puck off as the client's blade closes on it.
	"poke-pass": {"kind": "poke", "carrier": "pass"},
	# He hooks his blade under the standing carrier's shaft, a tap at a time.
	"lift": {"kind": "poke", "lift": true},
	# He skates laps through the host's skater, the hit button down on the way in.
	"check": {"kind": "check", "skate": true},
	# The host's skater skates set patterns while the client stands and both
	# sides trace where they have him.
	"track": {"kind": "track"},
	# The client skates the same patterns while the host's skater stands clear:
	# its own predicted body against the host's copy of it.
	"self": {"kind": "self"},
	# The same, and the host pauses the match part-way and resumes it.
	"pause": {"kind": "self", "pause": true},
	# The host hands him the puck and he shoots it wide of the far net, a
	# wrister or a slapshot.
	"shot": {"kind": "shot"},
	"slap": {"kind": "shot", "slap": true},
	# Standing wound up, he one-times a feed slid through his circle: let go a
	# downswing ahead of it, or as it gets there.
	"onetimer": {"kind": "onetimer", "lead_s": 0.12},
	"onetimer-late": {"kind": "onetimer", "lead_s": 0.0},
}

# Not a staged touch: the host starts the match alone and pauses it, the client
# joins the pause, and the host resumes.
const _JOIN_PAUSE: String = "join-pause"
# Nor this: a short period in which the host calls `trials` saves and hits, and the break
# after it, reel and all, as each side saw it.
const _BREAK: String = "break"
# A match among bots, watched: both sides trace the puck, who has it and every stick
# (tools/net_watch_report.py).
const _WATCH: String = "watch"
const _BREAK_PLAY_EVERY_S: float = 6.0
# Play before the first of them, for the client to be live.
const _BREAK_LEAD_S: float = 6.0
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
# A hopped feed's time in the air, shortest and longest (bounces of about 2 and
# 10 cm), and how long before his blade it lands.
const _HOP_FLIGHT_MIN_S: float = 0.35
const _HOP_FLIGHT_MAX_S: float = 0.8
const _HOP_LANDS_AHEAD_S: float = 0.06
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
# A poke trial waits this long for the strip, and this long before the next grant.
const _POKE_WAIT_S: float = 4.0
# A one-timer's feed: how far off it starts, its pace, and how long it lies there
# first for him to wind up on. Slow enough that the client's picture of a puck it
# first sees move has caught up well before he lets go.
const _ONE_TIMER_FEED_M: float = 9.0
const _ONE_TIMER_FEED_M_S: float = 14.0
const _ONE_TIMER_WIND_UP_S: float = 2.0
const _POKE_REST_S: float = 1.5
# His blade sweeps from this far short of the carried puck to this far past it,
# as shares of the way there from where his stick rests.
const _POKE_SWEEP_FROM: float = -0.3
const _POKE_SWEEP_TO: float = 1.3
const _POKE_SWEEP_HZ: float = 0.7
# His blade trails his cursor, so he reaches this far ahead of a puck skated by (s).
const _POKE_LEAD_S: float = 0.2
# He sweeps only at a carrier this near him (m).
const _POKE_NEAR_M: float = 3.5
# The dangling carrier's cursor: this far each side of rest, this many swings a
# second.
const _DANGLE_M: float = 0.6
const _DANGLE_HZ: float = 1.5
# The passing carrier lets the puck go when the client's blade is this near it
# (m), a distance a trial in turn: a poke lands at POKE_RADIUS_M.
const _PASS_OFF_AT_M: Array[float] = [0.9, 0.75, 0.65, 0.55]
# He aims the pass this far off (m).
const _PASS_OFF_AIM_M: float = 4.0
# The skating carrier's line crosses the client's stick this far out from his
# body (m), inside his reach, and he turns this far along it from there.
const _PASS_OUT_M: float = 1.4
const _PASS_TURN_M: float = 8.0
# The tracked skater's patterns, each skated this long, about a spot this far up
# the rink from centre and within this far of it (m).
const _TRACK_PATTERNS: Array[String] = ["laps", "cuts", "stops", "circle"]
const _TRACK_PATTERN_S: float = 8.0
const _TRACK_CENTRE_Z: float = 13.0
const _TRACK_REACH_M: float = 7.0
# A cut swings this far off his lap's line (rad), a new way this often (s).
const _TRACK_CUT_RAD: float = PI / 4.0
const _TRACK_CUT_EVERY_S: float = 0.5
# Stop and start: this long skating, then this long on the brake.
const _TRACK_GO_S: float = 1.2
const _TRACK_BRAKE_S: float = 0.8
const _TRACK_CIRCLE_M: float = 4.0
# The staged pause: taken this long into the patterns and held this long before
# the host asks to resume.
const _PAUSE_AFTER_S: float = 12.0
const _PAUSE_HOLD_S: float = 4.0
# A shot trial lasts this long; he holds the puck this many ticks, then the
# button this many more.
# A lift's tap: how far down the carrier's shaft from his hand the blade goes
# under it, how many ticks the button is down, and how often.
const _LIFT_ALONG_SHAFT: float = 0.35
const _LIFT_TAP_TICKS: int = 8
const _LIFT_EVERY_TICKS: int = 45
const _LIFT_SETTLE_TICKS: int = 40
const _SHOT_TRIAL_S: float = 4.0
const _SHOT_CARRY_TICKS: int = 60
const _SHOT_HOLD_TICKS: int = 50
# He aims this far outside the post (m): the goalie follows it and nothing scores.
const _SHOT_WIDE_M: float = 0.8
# The hit button goes down this near the man he skates at (m).
const _CHECK_COMMIT_M: float = 3.5
# The host stands its skater back on centre once he is this far past it (m).
const _CHECK_RESET_M: float = 7.0
const _REPRESS_EVERY_TICKS: int = 180
const _REPRESS_GAP_TICKS: int = 4
const _TELEMETRY_EVERY_FRAMES: int = 30
const _CLOCK_EVERY_FRAMES: int = 6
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
# The host's own skater: who he pokes and checks.
var _other: Skater = null
var _far_goalie: Goalie = null
var _trial: int = -1
# The client's input lead and round trip while the link was up: both read zero
# once the host has hung up.
var _lead_ms: float = 0.0
var _rtt_ms: float = 0.0
var _interp_ms: float = 0.0
# The session's telemetry is reset when the host hangs up, so the client keeps
# its last read of it.
var _last_telemetry: Dictionary = {}
var _frames: int = 0
var _clock_frames: int = 0
var _clock_backlog: Array[Dictionary] = []


func begin(role: String, port: int, opts: Dictionary) -> void:
	_role = role
	_opts = opts
	NetworkSimManager.apply_preset(clampi(opts.latency as int, 0,
			NetworkSimManager.PRESETS.size() - 1))
	if role == "host" and opts.scenario == _JOIN_PAUSE:
		await _host_paused_join(port)
		await _play(_LINGER_S)
	elif role == "host":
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

func _host_paused_join(port: int) -> void:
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
	var lobby: LobbyManager = _find_lobby(tree.current_scene)
	lobby.set("_period_duration", _PERIOD_S)
	lobby.set("_rule_set", GameRules.RuleSet.OFF)
	lobby.call("_on_start_pressed")
	if not await _until_live():
		return _fail("the match never left the opening faceoff")
	GameManager.set_match_paused(true)
	var joined: Array[int] = []
	NetworkManager.peer_joined.connect(func(id: int) -> void: joined.append(id))
	print(_LOG % "listening")
	if not await _until(func() -> bool: return not joined.is_empty()):
		return _fail("no client joined")
	var client_id: int = joined[0]
	await _play(_PAUSE_HOLD_S)
	print(_LOG % ("host: paused %s through the join, client is %s, game %s" % [tree.paused,
			"a spectator" if GameManager.is_spectator_peer(client_id) else "a player",
			GameManager.get_game_id()]))
	GameManager.set_match_paused(false)
	await GameManager.match_pause_changed
	if not GameManager.get_players().has(client_id):
		await _play(_opts.seconds as float)
		return
	_skater = GameManager.get_players()[client_id].skater
	var from: Vector3 = _skater.global_position
	await _play(_opts.seconds as float)
	_report(_skater.global_position.distance_to(from))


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
	lobby.set("_period_duration", _BREAK_LEAD_S
			+ _BREAK_PLAY_EVERY_S * (_opts.trials as int) if _opts.scenario == _BREAK else _PERIOD_S)
	# No whistle: a staged puck that misses him slides wherever it goes.
	lobby.set("_rule_set", GameRules.RuleSet.OFF)
	if _opts.scenario == _WATCH:
		lobby.call("_fill_open_slots_with_bots")
	lobby.call("_on_start_pressed")
	if not await _until(func() -> bool: return GameManager.get_players().has(client_id)):
		return _fail("the host never spawned the client")
	if not await _until_live():
		return _fail("the match never left the opening faceoff")
	print(_LOG % "live")
	_skater = GameManager.get_players()[client_id].skater
	if _opts.scenario == _BREAK:
		_call_plays(client_id)
		await _watch_break()
		return
	if _opts.scenario == _WATCH:
		_open_trace()
		_sample_from(_watch_row.bind(true), true)
		_keep_play_going(_opts.seconds as float)
		await _play(_opts.seconds as float)
		_trace.flush()
		print(_LOG % "done")
		return
	if not _staged():
		var from: Vector3 = _skater.global_position
		await _play(_opts.seconds as float)
		return _report(_skater.global_position.distance_to(from))
	_other = GameManager.get_local_player().skater
	match SCENARIOS[_opts.scenario].get("kind", "touch") as String:
		"poke":
			await _stage_pokes(client_id)
		"check":
			await _stage_checks()
		"track":
			await _stage_track()
		"self":
			await _stage_self()
		"shot":
			await _stage_shots()
		"onetimer":
			await _stage_one_timers(client_id)
		_:
			await _stage_touches(client_id)
	_event({"ev": "end", "telemetry": _telemetry()})
	print(_LOG % "done")


func _call_plays(client_id: int) -> void:
	for i: int in _opts.trials as int:
		await _play(_BREAK_PLAY_EVERY_S)
		var now: float = NetworkManager.local_time()
		var play: Highlight = Highlight.save(now, 1, client_id, 0.4) if i % 2 == 0 \
				else Highlight.hit(now, 0, client_id, NetworkManager.local_peer_id(), 7.0, true)
		GameManager.call("_on_highlight_spotted", play, Vector3.ZERO)


# Prints the break as this side has it, on the wall clock both share.
func _watch_break() -> void:
	var over: Array[bool] = [false]
	var say: Callable = func(line: String) -> void:
		print(_LOG % "%s: %.2f %s" % [_role, fmod(Time.get_unix_time_from_system(), 1000.0), line])
	GameManager.intermission_started.connect(func(period: int, window_s: float) -> void:
		say.call("break after period %d, %.1f s" % [period, window_s]))
	GameManager.intermission_idle_started.connect(func(_s: float) -> void: say.call("no reel"))
	GameManager.intermission_clip_started.connect(func(clip: Dictionary) -> void:
		var play: Highlight = clip.highlight
		say.call("clip %s at %.3f, %.2f s, %s on %s" % [Highlight.Type.keys()[play.type], play.ts,
				play.to_ts - play.from_ts, clip.by_name, clip.on_name]))
	GameManager.intermission_ended.connect(func() -> void: say.call("reel over"))
	GameManager.period_intro_started.connect(func(period: int, _s: float) -> void:
		say.call("period %d" % period)
		over[0] = true)
	if not await _until(func() -> bool: return over[0]):
		_fail("the next period never came")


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
	_trace_host()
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
			var at_body: bool = scenario.get("block", false) or scenario.get("feet", false)
			var target: Vector3 = _skater.global_position if at_body else blade
			start = target - heading * clampf(speed * _LAUNCH_FLIGHT_S, _LAUNCH_MIN_M, _LAUNCH_MAX_M)
		var rise: float = 0.0
		if scenario.get("hop", false):
			var flight: float = lerpf(_HOP_FLIGHT_MIN_S, _HOP_FLIGHT_MAX_S,
					float(i) / maxf(float(_opts.trials as int) - 1.0, 1.0))
			rise = GameRules.GRAVITY_M_S2 * flight * 0.5
			start = _skater.get_blade_contact_global() - heading * speed * (flight + _HOP_LANDS_AHEAD_S)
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
		puck.apply_release_velocity(heading * speed + Vector3.UP * rise)
		_event({"ev": "launch", "t": NetworkManager.local_time(), "trial": i,
				"speed": speed, "dx": heading.x, "dz": heading.z})
		await _play(_TRIAL_S)
		_trial = -1
	if puck.carrier == _skater:
		NetworkManager.notify_puck_dropped_to_carrier(client_id)
	_event({"ev": "stage", "t": NetworkManager.local_time()})
	pc.stage_scripted(aside + Vector3(0.0, 0.0, 2.0))
	await _play(0.3)


func _trace_host() -> void:
	var puck: Puck = GameManager.get_puck()
	_open_trace()
	_sample_from(func() -> void: _row(NetworkManager.local_time(),
			puck.get_puck_position(), puck.carrier), true)


# Stands the host's own skater where he is, stick where it rests, or swinging
# across his front.
func _hold_host_skater(dangle: bool = false) -> void:
	var rest: Vector3 = _other.get_blade_contact_global()
	var stick: Vector3 = rest - _other.global_position
	var across: Vector3 = Vector3(-stick.z, 0.0, stick.x).normalized()
	var began_us: int = Time.get_ticks_usec()
	(GameManager.get_local_player().controller as LocalController).input_source = \
			func() -> InputState:
				var input := InputState.new()
				input.mouse_world_pos = rest
				if dangle:
					var t: float = (Time.get_ticks_usec() - began_us) / 1_000_000.0
					input.mouse_world_pos += across * _DANGLE_M * sin(TAU * _DANGLE_HZ * t)
				return input


# Stands the host's own skater where he is; he passes the puck off, away from
# the client's blade, once the client's blade is within `within[0]` of it, and writes -1 there.
func _pass_off_host_skater(within: Array[float]) -> void:
	var rest: Vector3 = _other.get_blade_contact_global()
	var puck: Puck = GameManager.get_puck()
	(GameManager.get_local_player().controller as LocalController).input_source = \
			func() -> InputState:
				var input := InputState.new()
				input.mouse_world_pos = rest
				if within[0] < 0.0 or puck.carrier != _other:
					return input
				var from_him: Vector3 = puck.get_puck_position() - _skater.get_blade_contact_global()
				from_him.y = 0.0
				if from_him.length() < within[0]:
					input.mouse_world_pos = rest + from_him.normalized() * _PASS_OFF_AIM_M
					input.quick_pass_pressed = true
					_event({"ev": "pass", "t": NetworkManager.local_time(), "at": within[0]})
					within[0] = -1.0
				return input


# Skates the host's own skater up and down a line through `through` along
# `along`, his stick ahead of him. Returns the lap's sign, which the script
# flips at each turn.
func _lap_host_skater(through: Vector3, along: Vector3) -> Array[float]:
	var lap: Array[float] = [1.0]
	(GameManager.get_local_player().controller as LocalController).input_source = \
			func() -> InputState:
				var input := InputState.new()
				var from_line: Vector3 = _other.global_position - through
				from_line.y = 0.0
				var down: float = from_line.dot(along)
				if absf(down) > _PASS_TURN_M:
					lap[0] = -signf(down)
				var off: Vector3 = from_line - along * down
				var way: Vector3 = (along * lap[0] - off * 0.6).normalized()
				input.move_vector = Vector2(way.x, way.z)
				input.mouse_world_pos = _other.global_position + way * 1.2
				return input
	return lap


# The host's skater is handed the puck where he stands at the opening dot, his
# blade beside the client's, until the client's sweep strips it; then again.
func _stage_pokes(client_id: int) -> void:
	var puck: Puck = GameManager.get_puck()
	var pc: PuckController = GameManager.puck_controller
	var carrier: String = SCENARIOS[_opts.scenario].get("carrier", "")
	_trace_host()
	if SCENARIOS[_opts.scenario].get("lift", false):
		# A strip of either kind; `lift` tells a lift from a poke that got there first.
		pc.puck_stripped_from.connect(func(_from: int, by: int) -> void:
			_event({"ev": "poke", "t": NetworkManager.local_time(), "client": by == client_id,
					"lift": pc.stick_lift_forced_seconds() > 0.0}))
		NetworkManager.stick_lift_claim_received.connect(func(_peer: int, stamp: float,
				_d: float, _l: float, _c: int, _b: Vector3) -> void:
			_event({"ev": "claim", "t": NetworkManager.local_time(), "stamp": stamp}))
	else:
		pc.puck_poke_checked_by.connect(func(by: int) -> void:
			_event({"ev": "poke", "t": NetworkManager.local_time(), "client": by == client_id}))
	# Each claim as it reaches the host, by the instant the client stamped it with.
	NetworkManager.poke_claim_received.connect(func(_peer: int, stamp: float, _d: float,
			_l: float, _c: int, _b: Vector3, _bp: Vector3) -> void:
		_event({"ev": "claim", "t": NetworkManager.local_time(), "stamp": stamp}))
	if carrier == "skate":
		await _stage_skated_pokes(client_id)
		return
	var pass_within: Array[float] = [-1.0]
	if carrier == "pass":
		_pass_off_host_skater(pass_within)
	else:
		_hold_host_skater(carrier == "dangle")
	await _play(1.0)
	for i: int in _opts.trials as int:
		if puck.carrier == _skater:
			NetworkManager.notify_puck_dropped_to_carrier(client_id)
		pc.stage_scripted(_other.get_blade_contact_global())
		pc.apply_scripted_grant(_other)
		_trial = i
		_event({"ev": "grant", "t": NetworkManager.local_time(), "trial": i})
		if carrier == "pass":
			pass_within[0] = _PASS_OFF_AT_M[i % _PASS_OFF_AT_M.size()]
		var waited: float = 0.0
		while puck.carrier == _other and waited < _POKE_WAIT_S:
			await get_tree().physics_frame
			waited += 1.0 / Engine.physics_ticks_per_second
		await _play(_POKE_REST_S)
		_trial = -1


# The host's skater carries the puck up and down past the client's stick, a
# trial a pass, and is handed it again at each turn if it was taken.
func _stage_skated_pokes(client_id: int) -> void:
	var puck: Puck = GameManager.get_puck()
	var pc: PuckController = GameManager.puck_controller
	var blade: Vector3 = _skater.get_blade_contact_global()
	var stick: Vector3 = blade - _skater.global_position
	stick.y = 0.0
	stick = stick.normalized()
	var lap: Array[float] = _lap_host_skater(_skater.global_position + stick * _PASS_OUT_M,
			Vector3(-stick.z, 0.0, stick.x))
	var heading: float = 0.0
	var passes: int = 0
	for _i: int in _TIMEOUT_FRAMES * 4:
		await get_tree().physics_frame
		if lap[0] == heading:
			continue
		heading = lap[0]
		if passes >= (_opts.trials as int):
			break
		if puck.carrier == _skater:
			NetworkManager.notify_puck_dropped_to_carrier(client_id)
		if puck.carrier != _other:
			pc.stage_scripted(_other.get_blade_contact_global())
			pc.apply_scripted_grant(_other)
		_trial = passes
		_event({"ev": "grant", "t": NetworkManager.local_time(), "trial": passes})
		passes += 1
	_trial = -1


# The host's skater stands on centre, on the client's lap line, and is stood
# back there each time the client has skated through him and on.
func _stage_checks() -> void:
	var mine: PlayerRecord = GameManager.get_local_player()
	var centre := Vector3(0.0, _other.global_position.y, 0.0)
	var puck: Puck = GameManager.get_puck()
	var pc: PuckController = GameManager.puck_controller
	mine.controller.teleport_to(centre)
	_hold_host_skater()
	_trace_host()
	GameManager.body_check_by_team.connect(func(_team: int, force: float) -> void:
		_event({"ev": "check", "t": NetworkManager.local_time(), "force": force}))
	var landed: Array[int] = [0]
	GameManager.body_check_by_team.connect(func(_team: int, _force: float) -> void: landed[0] += 1)
	var was_far: bool = false
	for _i: int in _TIMEOUT_FRAMES * 4:
		await get_tree().physics_frame
		if landed[0] >= (_opts.trials as int):
			break
		var far: bool = absf(_skater.global_position.z) > _CHECK_RESET_M
		if far and not was_far:
			mine.controller.teleport_to(centre)
			# Only a check on the man with the puck is a hit (HitRules).
			if puck.carrier != _other:
				pc.stage_scripted(_other.get_blade_contact_global())
				pc.apply_scripted_grant(_other)
			_event({"ev": "reset", "t": NetworkManager.local_time()})
		was_far = far
	await _play(1.0)


# The host's skater skates each pattern in turn about a spot clear of the
# client, a `pattern` event at each change.
func _stage_track() -> void:
	var mine: PlayerRecord = GameManager.get_local_player()
	var centre := Vector3(0.0, _other.global_position.y, _TRACK_CENTRE_Z)
	mine.controller.teleport_to(centre)
	_trace_host()
	await _play(1.0)
	var pattern: Array[String] = [""]
	var began_us: Array[int] = [0]
	var lap: Array[float] = [1.0]
	(mine.controller as LocalController).input_source = func() -> InputState:
		return _pattern_input(pattern[0], (Time.get_ticks_usec() - began_us[0]) / 1_000_000.0,
				_other.global_position, centre, lap)
	for step: String in _TRACK_PATTERNS:
		pattern[0] = step
		began_us[0] = Time.get_ticks_usec()
		_event({"ev": "pattern", "t": NetworkManager.local_time(), "name": step})
		await _play(_TRACK_PATTERN_S)
	_event({"ev": "pattern", "t": NetworkManager.local_time(), "name": ""})
	pattern[0] = ""
	await _play(0.5)


# One tick of a pattern skated about `centre` by the body at `body`: `lap` is
# which way along x he is going, kept by the caller.
func _pattern_input(pattern: String, t: float, body: Vector3, centre: Vector3,
		lap: Array[float]) -> InputState:
	var input := InputState.new()
	var from_centre: Vector3 = body - centre
	from_centre.y = 0.0
	if absf(from_centre.x) > _TRACK_REACH_M:
		lap[0] = -signf(from_centre.x)
	var way := Vector3(lap[0], 0.0, -from_centre.z * 0.3).normalized()
	match pattern:
		"cuts":
			var side: float = 1.0 if fmod(t, 2.0 * _TRACK_CUT_EVERY_S) < _TRACK_CUT_EVERY_S else -1.0
			way = Vector3(lap[0], 0.0, 0.0).rotated(Vector3.UP, side * _TRACK_CUT_RAD)
		"stops":
			if fmod(t, _TRACK_GO_S + _TRACK_BRAKE_S) > _TRACK_GO_S:
				input.brake = true
				input.mouse_world_pos = body + way * 1.2
				return input
		"circle":
			var out: Vector3 = from_centre.normalized() if from_centre.length() > 0.1 else Vector3.RIGHT
			var round_it := Vector3(-out.z, 0.0, out.x)
			way = (round_it + out * (_TRACK_CIRCLE_M - from_centre.length()) * 0.5).normalized()
		"":
			way = Vector3.ZERO
	input.move_vector = Vector2(way.x, way.z)
	input.mouse_world_pos = body + (way if way != Vector3.ZERO else Vector3.FORWARD) * 1.2
	return input


# The host's skater stands clear while the client skates the patterns itself.
func _stage_self() -> void:
	var mine: PlayerRecord = GameManager.get_local_player()
	mine.controller.teleport_to(Vector3(0.0, _other.global_position.y, _TRACK_CENTRE_Z))
	_hold_host_skater()
	_trace_host()
	var left: float = _TRACK_PATTERN_S * _TRACK_PATTERNS.size() + 3.0
	if SCENARIOS[_opts.scenario].get("pause", false):
		await _play(_PAUSE_AFTER_S)
		GameManager.match_pause_changed.connect(func(paused: bool) -> void:
			_event({"ev": "pause" if paused else "resume", "t": NetworkManager.local_time(),
					"unix": Time.get_unix_time_from_system()}))
		GameManager.set_match_paused(true)
		await _play(_PAUSE_HOLD_S)
		GameManager.set_match_paused(false)
		await GameManager.match_pause_changed
		left -= _PAUSE_AFTER_S
	await _play(left)


# Hands the client's skater the puck on his blade, a trial at a time; he shoots it.
func _stage_shots() -> void:
	var mine: PlayerRecord = GameManager.get_local_player()
	mine.controller.teleport_to(Vector3(0.0, _other.global_position.y, _TRACK_CENTRE_Z))
	_hold_host_skater()
	var pc: PuckController = GameManager.puck_controller
	for record: PlayerRecord in GameManager.get_players().values():
		if record.skater == _skater:
			_trace_releases(record.controller, NetworkManager.local_time)
	_trace_host()
	await _play(1.0)
	for i: int in int(_opts.trials):
		_trial = i
		pc.stage_scripted(_skater.get_blade_contact_global())
		pc.apply_scripted_grant(_skater)
		_event({"ev": "grant", "t": NetworkManager.local_time(), "trial": i})
		await _play(_SHOT_TRIAL_S)
	await _play(0.5)


# Feeds the client's skater a puck across his strike spot, a trial at a time,
# once he has had time to wind up on it lying still.
func _stage_one_timers(client_id: int) -> void:
	var mine: PlayerRecord = GameManager.get_local_player()
	mine.controller.teleport_to(Vector3(0.0, _other.global_position.y, _TRACK_CENTRE_Z))
	_hold_host_skater()
	var pc: PuckController = GameManager.puck_controller
	var puck: Puck = GameManager.get_puck()
	var theirs: SkaterController = GameManager.get_players()[client_id].controller
	theirs.one_timer_release_requested.connect(func(_d: Vector3, power: float) -> void:
		_event({"ev": "swing", "t": NetworkManager.local_time(), "power": power}))
	_trace_host()
	await _play(1.0)
	for i: int in int(_opts.trials):
		_trial = i
		var spot: Vector3 = _skater.get_slapper_zone_global_position()
		pc.stage_scripted(Vector3(spot.x + _ONE_TIMER_FEED_M, puck.ice_height, spot.z + 3.0))
		await _play(_ONE_TIMER_WIND_UP_S)
		spot = _skater.get_slapper_zone_global_position()
		var way: Vector3 = spot - puck.global_position
		way.y = 0.0
		_event({"ev": "feed", "t": NetworkManager.local_time(), "trial": i})
		puck.set_puck_velocity(way.normalized() * _ONE_TIMER_FEED_M_S)
		await _play(_SHOT_TRIAL_S)


# What this side's sim of the shooter let go, and from where: the shot itself, where
# the drawn puck's path also carries the drawing's smoothing.
func _trace_releases(shooter: SkaterController, clock: Callable) -> void:
	shooter.puck_release_requested.connect(func(d: Vector3, power: float, _slap: bool) -> void:
		var from: Vector3 = GameManager.get_puck().release_origin(_skater)
		_event({"ev": "release", "t": clock.call(), "x": d.x, "z": d.z, "power": power,
				"px": from.x, "pz": from.z}))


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
	NetworkManager.join_in_progress.connect(func(config: Dictionary) -> void:
		NetworkManager.pending_game_config = config
		tree.change_scene_to_file(Constants.SCENE_HOCKEY), CONNECT_ONE_SHOT)
	NetworkManager.start_client_transport(peer)
	_sample_from(_clock_sample, false)
	if _opts.scenario == _JOIN_PAUSE:
		if not await _until(func() -> bool: return _in_scene(Constants.SCENE_HOCKEY) \
				and GameManager.is_match_paused()):
			return _fail("the client never froze in the host's pause")
		print(_LOG % ("client: frozen in the pause, clock ready %s" % NetworkManager.is_clock_ready()))
		if not await _until(func() -> bool: return not GameManager.is_match_paused()):
			return _fail("the client was never resumed")
		print(_LOG % "client: resumed")
		if GameManager.get_local_player() == null:
			print(_LOG % "client: a spectator, nothing to skate")
			return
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
	print(_LOG % ("live, client in game %s" % GameManager.get_game_id()))
	if _opts.scenario == _BREAK:
		await _watch_break()
		return
	if _opts.scenario == _WATCH:
		controller.input_source = func() -> InputState:
			var idle := InputState.new()
			idle.mouse_world_pos = _skater.global_position - _skater.global_transform.basis.z * 1.2
			return idle
		_open_trace()
		_sample_from(_watch_row.bind(false), true)
		while NetworkManager.multiplayer.multiplayer_peer != null \
				and NetworkManager.multiplayer.multiplayer_peer.get_connection_status() \
				== MultiplayerPeer.CONNECTION_CONNECTED and _in_scene(Constants.SCENE_HOCKEY):
			await get_tree().process_frame
		_event({"ev": "end", "telemetry": _last_telemetry})
		return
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
	for record: PlayerRecord in GameManager.get_players().values():
		if record.skater != _skater:
			_other = record.skater
	controller.input_source = _touch_script(SCENARIOS[_opts.scenario])
	_trace_releases(controller, _client_stamp)
	controller.one_timer_release_requested.connect(func(_d: Vector3, power: float) -> void:
		_event({"ev": "swing", "t": _client_stamp(), "power": power}))
	var puck: Puck = GameManager.get_puck()
	var pc: PuckController = GameManager.puck_controller
	_open_trace()
	# A check as this client predicts it on its own body, and as the host calls it.
	_skater.body_checked_player.connect(func(_v: Skater, force: float, _d: Vector3) -> void:
		_event({"ev": "check_felt", "t": _client_stamp(), "force": force}))
	NetworkManager.body_check_landed.connect(func(_h: int, _v: int, force: float, _d: Vector3) -> void:
		_event({"ev": "check_heard", "t": _client_stamp(), "force": force}))
	# The check's thud and burst, whichever of the two set them off.
	GameManager.body_check_by_team.connect(func(_team: int, force: float) -> void:
		_event({"ev": "check_cued", "t": _client_stamp(), "force": force}))
	GameManager.match_pause_changed.connect(func(paused: bool) -> void:
		_event({"ev": "paused" if paused else "resumed", "t": _client_stamp(),
				"unix": Time.get_unix_time_from_system()}))
	# What this client draws, at the instant it draws its own body and the loose
	# puck for: host-present plus its input lead.
	_sample_from(func() -> void:
		if NetworkManager.get_latest_rtt_ms() > 0.0:
			_rtt_ms = NetworkManager.get_latest_rtt_ms()
			_lead_ms = NetworkManager.get_input_lead_ms()
			_interp_ms = NetworkManager.get_interpolation_delay() * 1000.0
			_frames += 1
			if _frames % _TELEMETRY_EVERY_FRAMES == 0:
				_last_telemetry = _telemetry()
		_row(_client_stamp(), puck.global_position, pc.drawn_carrier()),
			SCENARIOS[_opts.scenario].get("kind", "") == "track")
	# Until the host hangs up: it runs the trials, for as long as they take.
	while NetworkManager.multiplayer.multiplayer_peer != null \
			and NetworkManager.multiplayer.multiplayer_peer.get_connection_status() \
			== MultiplayerPeer.CONNECTION_CONNECTED and _in_scene(Constants.SCENE_HOCKEY):
		await get_tree().process_frame
	_event({"ev": "end", "rtt_ms": _rtt_ms, "lead_ms": _lead_ms, "interp_ms": _interp_ms,
			"telemetry": _last_telemetry})


# The client's estimate of the host's clock beside the machine's own, which on
# one machine both processes read: the report turns the pair into its error.
# From the connection on, so the sync's warm-up is in it.
func _clock_sample() -> void:
	_clock_frames += 1
	if _clock_frames % _CLOCK_EVERY_FRAMES != 0 or not NetworkManager.is_clock_ready():
		return
	var row: Dictionary = {"ev": "clock", "unix": Time.get_unix_time_from_system(),
			"local": NetworkManager.local_time(),
			"host": NetworkManager.estimated_host_time(),
			"offset_ms": NetworkManager.get_clock_offset_ms(),
			"rtt_ms": NetworkManager.get_latest_rtt_ms(), "rtt_kept_ms": NetworkManager.get_rtt_ms(),
			"lead_ms": NetworkManager.get_input_lead_ms()}
	if _trace == null:
		_clock_backlog.append(row)
	else:
		_event(row)


func _client_stamp() -> float:
	return NetworkManager.estimated_host_time() + _lead_ms / 1000.0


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
	var kind: String = scenario.get("kind", "touch")
	var pc: PuckController = GameManager.puck_controller
	var mine: SkaterController = GameManager.get_local_player().controller
	var loose := SkaterController.PuckView.new()
	var began_us: int = Time.get_ticks_usec()
	# The patterns run on the clock a pause holds, so one resumes where it stopped.
	var began_sim_us: int = SimClock.ticks_usec()
	var calls: Array[int] = [0]
	# Which way down the rink he is skating. Arrays, so the script can write them.
	var lap: Array[float] = [1.0]
	var centre: Vector3 = _skater.global_position
	var shot_at := Vector3(GameRules.NET_HALF_WIDTH + _SHOT_WIDE_M, 0.0,
			-GameRules.GOAL_LINE_Z)
	return func() -> InputState:
		var input := InputState.new()
		input.stick_lift_held = scenario.get("deflect", false)
		input.block_held = scenario.get("block", false)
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
		var lifting: bool = scenario.get("lift", false)
		# A hook is thrown at the carrier the events name: the strip it predicts
		# does not end it. It waits out the handover, so no tap straddles one.
		if lifting and pc.get_client_carrier_skater() != _other:
			calls[0] = -_LIFT_SETTLE_TICKS
		if kind == "poke" and (pc.drawn_carrier() == _other or (lifting and calls[0] > -_LIFT_SETTLE_TICKS)) \
				and _skater.global_position.distance_to(_other.global_position) < _POKE_NEAR_M:
			var t: float = (Time.get_ticks_usec() - began_us) / 1_000_000.0
			var share: float = lerpf(_POKE_SWEEP_FROM, _POKE_SWEEP_TO,
					0.5 + 0.5 * sin(TAU * _POKE_SWEEP_HZ * t))
			# A carrier skating by is in reach too briefly for a sweep: he reaches
			# straight for the puck.
			var target: Vector3 = GameManager.get_puck().global_position
			if scenario.get("carrier", "") == "skate":
				share = 1.0
				target += _other.velocity * _POKE_LEAD_S
			if lifting:
				# Under the middle of his shaft, the button tapped.
				share = 1.0
				target = _other.upper_body_to_global(_other.get_top_hand_position()).lerp(
						_other.get_blade_contact_global(), _LIFT_ALONG_SHAFT)
				calls[0] += 1
				var tap: int = posmod(calls[0], _LIFT_EVERY_TICKS)
				input.stick_check_held = calls[0] >= 0 and tap < _LIFT_TAP_TICKS
				input.stick_check_pressed = calls[0] >= 0 and tap == 0
			input.mouse_world_pos = rest.lerp(target, share)
		if kind == "self":
			var t: float = (SimClock.ticks_usec() - began_sim_us) / 1_000_000.0
			var step: int = int(t / _TRACK_PATTERN_S)
			var pattern: String = _TRACK_PATTERNS[step] if step < _TRACK_PATTERNS.size() else ""
			if step != calls[0] - 1:
				calls[0] = step + 1
				_event({"ev": "pattern", "t": _client_stamp(), "name": pattern})
			return _pattern_input(pattern, fmod(t, _TRACK_PATTERN_S), _skater.global_position,
					centre, lap)
		if kind == "shot":
			calls[0] = calls[0] + 1 if pc.drawn_carrier() == _skater else 0
			input.mouse_world_pos = shot_at
			var held: int = calls[0] - _SHOT_CARRY_TICKS
			var down: bool = held >= 0 and held < _SHOT_HOLD_TICKS
			if scenario.get("slap", false):
				input.slap_held = down
				input.slap_pressed = held == 0
			else:
				input.shoot_held = down
				input.shoot_pressed = held == 0
			return input
		if kind == "onetimer":
			mine.read_puck_view(loose)
			var spot: Vector3 = _skater.get_slapper_zone_global_position()
			var off := Vector2(loose.position.x - spot.x, loose.position.z - spot.z)
			var feed := Vector2(loose.velocity.x, loose.velocity.z)
			var due: bool = absf(feed.length() - _ONE_TIMER_FEED_M_S) < 5.0 and OneTimerSwingRules.time_to_spot(
					Vector2.ZERO, off, feed) <= (scenario["lead_s"] as float)
			# Wound up from the puck lying still until the swing; then not again
			# until the next one is laid out.
			var was_down: bool = calls[0] == 1
			var laid_out: bool = feed.length() < 0.5 and absf(off.x - _ONE_TIMER_FEED_M) < 1.0
			if calls[0] == 0 and laid_out:
				calls[0] = 1
			elif calls[0] == 1 and due:
				calls[0] = 2
			elif calls[0] == 2 and laid_out:
				calls[0] = 0
			input.mouse_world_pos = shot_at
			input.slap_held = calls[0] == 1
			input.slap_pressed = input.slap_held and not was_down
			return input
		if kind == "check" and is_instance_valid(_other):
			input.hit_held = _skater.global_position.distance_to(_other.global_position) \
					< _CHECK_COMMIT_M
		return input


# ── Trace ────────────────────────────────────────────────────────────────────

func _open_trace() -> void:
	var dir: String = _opts.out
	if dir.is_empty():
		return
	_trace = FileAccess.open(dir.path_join(_role + ".jsonl"), FileAccess.WRITE)
	for keeper: GoalieController in GameManager.goalie_controllers:
		if keeper.goalie != null and keeper.goalie.global_position.z < 0.0:
			_far_goalie = keeper.goalie
	_event({"ev": "start", "role": _role, "scenario": _opts.scenario,
			"latency": _opts.latency, "rtt_ms": NetworkManager.get_latest_rtt_ms(),
			"epoch": Time.get_unix_time_from_system() - NetworkManager.local_time()})
	for row: Dictionary in _clock_backlog:
		_event(row)
	_clock_backlog.clear()


func _sample_from(sample: Callable, on_tick: bool) -> void:
	var sampler := Sampler.new()
	sampler.sample = sample
	sampler.on_tick = on_tick
	add_child(sampler)


# `c`: 0 a loose puck, 1 the client's skater carries, 2 someone else does.
# `ox`, `oz`: the host's own skater, as this side has him. `px`, `pz`: the
# client's. `gx`, `gz`: the goalie of the net the shots go at.
func _row(t: float, puck_pos: Vector3, carrier: Skater) -> void:
	if _trace == null:
		return
	var blade: Vector3 = _skater.get_blade_contact_global()
	var other: Vector3 = _other.global_position if is_instance_valid(_other) else Vector3.ZERO
	var body: Vector3 = _skater.global_position
	var keeper: Vector3 = _far_goalie.global_position if is_instance_valid(_far_goalie) else Vector3.ZERO
	_trace.store_line(("{\"t\":%.5f,\"x\":%.4f,\"y\":%.4f,\"z\":%.4f,\"c\":%d,\"bx\":%.4f,"
			+ "\"bz\":%.4f,\"ox\":%.4f,\"oz\":%.4f,\"px\":%.4f,\"pz\":%.4f,"
			+ "\"gx\":%.4f,\"gz\":%.4f,\"trial\":%d}")
			% [t, puck_pos.x, puck_pos.y, puck_pos.z,
			1 if carrier == _skater else (2 if carrier != null else 0),
			blade.x, blade.z, other.x, other.z, body.x, body.z, keeper.x, keeper.z, _trial])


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


# One frame of the match as this side has it: the puck, who it is drawn on, every
# skater's body and blade, and the host instant the frame shows.
func _watch_row(host: bool) -> void:
	if _trace == null or not _in_scene(Constants.SCENE_HOCKEY) or GameManager.get_puck() == null:
		return
	if not host:
		if NetworkManager.get_latest_rtt_ms() <= 0.0:
			return
		_lead_ms = NetworkManager.get_input_lead_ms()
		_frames += 1
		if _frames % 90 == 0:
			_last_telemetry = _telemetry()
	var puck: Puck = GameManager.get_puck()
	var pc: PuckController = GameManager.puck_controller
	var on: Skater = puck.carrier if host else pc.drawn_carrier()
	var skaters: Dictionary = {}
	var on_id: int = 0
	for r: PlayerRecord in GameManager.get_players().values():
		if not is_instance_valid(r.skater):
			continue
		if r.skater == on:
			on_id = r.peer_id
		var blade: Vector3 = r.skater.get_blade_contact_global()
		var body: Vector3 = r.skater.global_position
		skaters[r.peer_id] = [snappedf(body.x, 0.001), snappedf(body.z, 0.001),
				snappedf(blade.x, 0.001), snappedf(blade.z, 0.001)]
	var p: Vector3 = puck.get_puck_position()
	_trace.store_line(JSON.stringify({
			"t": NetworkManager.local_time() if host else _client_stamp(),
			"u": Time.get_unix_time_from_system(), "p": [p.x, p.y, p.z], "c": on_id, "s": skaters,
			"dead": GameManager.is_movement_locked() or puck.pickup_locked, "lead": _lead_ms,
			"interp": 0.0 if host else NetworkManager.get_interpolation_delay() * 1000.0,
			"rtt": 0.0 if host else NetworkManager.get_latest_rtt_ms()}))


# Hands a puck nobody goes after to a bot, a different one each time.
func _keep_play_going(seconds: float) -> void:
	var until: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	var still: int = 0
	var turn: int = 0
	while Time.get_ticks_msec() < until:
		await _play(0.1)
		var puck: Puck = GameManager.get_puck()
		if puck == null or GameManager.is_movement_locked() or puck.carrier != null \
				or puck.linear_velocity.length() > 1.0:
			still = 0
			continue
		still += 1
		if still < 8:
			continue
		still = 0
		var bots: Array[Skater] = []
		for r: PlayerRecord in GameManager.get_players().values():
			if NetworkManager.is_bot_peer(r.peer_id):
				bots.append(r.skater)
		turn += 1
		GameManager.puck_controller.apply_scripted_grant(bots[turn % bots.size()])
