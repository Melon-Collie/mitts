class_name CrowdAudioController
extends Node

# Drives crowd audio: a looping ambient murmur that rides the danger on the ice,
# plus cheer one-shots on goals and period/game-end buzzers. Both stream types
# route through the dedicated "Arena" audio bus (created by SoundManager, shared
# with the horn/buzzer/whistle one-shots) so a single PlayerPrefs slider controls
# overall arena atmosphere independently of gameplay SFX.
#
# SoundManager stays one-shot-only — the looping ambient player and the small
# cheer pool both live here, mirroring how SkaterSoundController owns its own
# skate-loop AudioStreamPlayer3D.

@export var ambient_stream_path: String = "res://Sounds/crowd_ambient.wav"
@export var cheer_stream_path: String = "res://Sounds/crowd_cheer.wav"
@export var ambient_volume_db: float = -26.2
@export var cheer_volume_db: float = -2.5
@export var duck_volume_db: float = -14.2
@export var duck_recover_time: float = 4.0
# Stoppage "settle": a brief murmur swell above ambient when the whistle blows,
# easing back to baseline — so a whistle doesn't drop into dead air. Smaller and
# gentler than a goal cheer (no separate one-shot; just rides the ambient bed).
@export var settle_swell_db: float = 6.0
@export var settle_rise_time: float = 0.2
@export var settle_recover_time: float = 2.5

# ── Live energy ──────────────────────────────────────────────────────────────
# The bed tracks how good a chance the puck is sitting on rather than sitting
# flat between events (CrowdEnergyRules): a rush swells it, a cycle keeps it
# warm, a clear lets it settle. Peak swell sits above the whistle's, so the
# loudest thing in the building is still a live scoring chance.
var energy_swell_db: float = 8.0

var _energy: float = 0.0
var _pressure: float = 0.0
# -1 until GameManager announces one — no phase means no live play to read.
var _phase: int = -1
# While a goal replay plays, the bed rides the replayed puck: the puck node is
# posed by the replay, and the carrier comes from the recorded frame.
var _replaying: bool = false
var _replay_carrier_team: int = -1
var _replay_after_goal: bool = false

const _CHEER_POOL_SIZE: int = 3
const _ARENA_BUS: StringName = &"Arena"
# The goal's cheer and horn fade under the replay's incoming wipe: the replay
# re-runs the play before the goal, and the crowd sounds the way it did then.
const _REPLAY_FADE_S: float = 0.4
# A punch this hard (FightPunchRules.intensity) swells the crowd.
const _PUNCH_SWELL_MIN: float = 0.5

var _ambient_player: AudioStreamPlayer = null
var _cheer_pool: Array[AudioStreamPlayer] = []
var _cheer_stream: AudioStream = null
var _tween: Tween = null


func _ready() -> void:
	_ambient_player = AudioStreamPlayer.new()
	_ambient_player.bus = _ARENA_BUS
	_ambient_player.volume_db = ambient_volume_db
	add_child(_ambient_player)

	if ResourceLoader.exists(ambient_stream_path):
		_ambient_player.stream = load(ambient_stream_path)
		_ambient_player.play()

	if ResourceLoader.exists(cheer_stream_path):
		_cheer_stream = load(cheer_stream_path)
	for i: int in _CHEER_POOL_SIZE:
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.bus = _ARENA_BUS
		add_child(p)
		_cheer_pool.append(p)

	var gm: Node = get_node_or_null("/root/GameManager")
	if gm != null:
		if gm.has_signal("goal_scored"):
			gm.goal_scored.connect(_on_goal_scored)
		if gm.has_signal("phase_changed"):
			gm.phase_changed.connect(_on_phase_changed)
		if gm.has_signal("replay_started"):
			gm.replay_started.connect(_on_goal_replay_started)
		if gm.has_signal("goal_replay_frame_changed"):
			gm.goal_replay_frame_changed.connect(_on_goal_replay_frame)
		if gm.has_signal("replay_stopped"):
			gm.replay_stopped.connect(_on_goal_replay_stopped)
		# The gloves dropping is the loudest the crowd gets short of a goal; a
		# punch that lands hard swells it again.
		if gm.has_signal("fight_called"):
			gm.connect("fight_called", func(_a: int, _b: int) -> void: _cheer())
		if gm.has_signal("punch_landed"):
			gm.connect("punch_landed", func(_v: int, intensity: float) -> void:
				if intensity >= _PUNCH_SWELL_MIN:
					settle())
		# Whistle stoppages — a small crowd murmur so the dead-play beat has life.
		for sig: String in ["icing_called", "offside_called", "puck_out_of_play"]:
			if gm.has_signal(sig):
				gm.connect(sig, settle)


func _on_goal_scored(_scoring_team: Variant, _scorer: String, _a1: String, _a2: String) -> void:
	_cheer()


func _on_phase_changed(new_phase: int) -> void:
	_phase = new_phase
	if new_phase == GamePhase.Phase.END_OF_PERIOD or new_phase == GamePhase.Phase.GAME_OVER:
		_cheer()


func _on_goal_replay_started() -> void:
	_replay_after_goal = false
	for p: AudioStreamPlayer in _cheer_pool:
		if p.playing:
			var fade: Tween = create_tween()
			fade.tween_property(p, "volume_db", -60.0, _REPLAY_FADE_S)
			fade.tween_callback(p.stop)
	SoundManager.fade_out_crowd(_REPLAY_FADE_S)
	# The goal duck would otherwise own the bed for its whole recovery.
	if _tween != null and _tween.is_valid():
		_tween.kill()


# The replay's goal frame cheers again, as the goal did live: the start of the
# replay faded the live cheer out.
func _on_goal_replay_frame(game_state: Dictionary, carrier_team: int) -> void:
	_replaying = true
	_replay_carrier_team = carrier_team
	var after_goal: bool = PhaseRules.is_after_goal(
			int(game_state.get("phase", GamePhase.Phase.PLAYING)))
	if after_goal and not _replay_after_goal:
		_cheer()
	_replay_after_goal = after_goal


func _on_goal_replay_stopped() -> void:
	_replaying = false


# Cosmetic, and sharing no spatial relationship with anything drawn, so it runs
# at render rate rather than on the tick.
func _process(delta: float) -> void:
	_advance_energy(delta)


func _advance_energy(delta: float) -> void:
	if _ambient_player == null or _ambient_player.stream == null:
		return
	var live: bool = false
	var sustained: bool = false
	var chance: float = 0.0
	if _phase == GamePhase.Phase.PLAYING or _replaying:
		var puck: Puck = GameManager.get_puck()
		if is_instance_valid(puck):
			live = true
			var carrier_team: int = _replay_carrier_team
			if not _replaying:
				var carrier: Skater = GameManager.get_puck_carrier()
				carrier_team = carrier.get_team_id() if carrier != null else -1
			var pos: Vector3 = puck.global_position
			sustained = CrowdEnergyRules.is_sustaining_pressure(pos.z, carrier_team)
			chance = CrowdEnergyRules.chance(pos.x, pos.z, carrier_team)
	_pressure = CrowdEnergyRules.advance_pressure(_pressure, sustained, delta)
	# A dead puck targets silence outright rather than the decaying pressure:
	# whatever the shift had built, the whistle ended it, and the settle swell
	# is what covers the beat after.
	var target: float = CrowdEnergyRules.target_energy(chance, _pressure) if live else 0.0
	_energy = CrowdEnergyRules.advance_energy(_energy, target, delta)
	# A goal duck or a whistle swell owns the bed while it runs: those are the
	# crowd reacting to something that just happened, which outranks the ambient
	# read of a live play. Both tweens land back on ambient_volume_db, and the
	# energy has decayed through the dead phase by then, so the handover is
	# silent.
	if _tween != null and _tween.is_valid():
		return
	_ambient_player.volume_db = ambient_volume_db + _energy * energy_swell_db


# Public trigger for a crowd cheer + ambient duck. The replay viewer calls this
# off recorded goal events, since the live GameManager.goal_scored signal that
# normally drives _on_goal_scored doesn't fire during offline playback.
func cheer() -> void:
	_cheer()


func set_cheer_paused(paused: bool) -> void:
	for p: AudioStreamPlayer in _cheer_pool:
		p.stream_paused = paused


# Cuts the cheer and hands the bed back from its duck at once.
func stop_cheer() -> void:
	for p: AudioStreamPlayer in _cheer_pool:
		p.stop()
	if _tween != null and _tween.is_valid():
		_tween.kill()


func _cheer() -> void:
	if _cheer_stream != null:
		for p: AudioStreamPlayer in _cheer_pool:
			if not p.playing:
				p.stream = _cheer_stream
				p.volume_db = cheer_volume_db
				p.pitch_scale = randf_range(0.95, 1.05)
				p.play()
				break
	_duck_ambient()


func _duck_ambient() -> void:
	if _ambient_player == null:
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_ambient_player, "volume_db", duck_volume_db, 0.15)
	_tween.tween_property(_ambient_player, "volume_db", ambient_volume_db, duck_recover_time)


# Brief crowd murmur swell on a whistle stoppage, easing back to baseline. Rides
# the ambient bed (no cheer one-shot) so it reads as the crowd reacting to the
# stop rather than celebrating. Shares _tween with the duck — last trigger wins,
# which is fine since a stoppage and a goal cheer never overlap.
func settle() -> void:
	if _ambient_player == null:
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_ambient_player, "volume_db",
			ambient_volume_db + settle_swell_db, settle_rise_time)
	_tween.tween_property(_ambient_player, "volume_db",
			ambient_volume_db, settle_recover_time)
