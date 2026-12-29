extends GutTest

# The shots of live matches (tools/goalie_hunt_runner.gd's CLIP lines) faced
# again by the goalie as he is now: the play before each fed to him a tick at a
# time, then the shot taken, and the net shot at from the same spot at the same
# pace. The same shots for every version of him, so two versions compare on a
# few hundred plays where two sets of matches need thousands. The play does not
# answer him: it is what it was against the goalie it was recorded on.
#
#   GOALIE_CLIPS=<logs, comma separated>  the matches' logs (needed)
#   GOALIE_TIER=<0..2>                    default 1, Normal
#   GOALIE_SHARD=<i/n>                    every n-th clip from the i-th

const Harness := preload("res://tests/unit/ai/real_goalie_shot_harness.gd")
const _GOALIE_SCENE: PackedScene = preload("res://Scenes/Goalie.tscn")
const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
# Where a shooter who has not looked at him puts it: low and high to each side,
# and through his middle. In the mouth, whatever a stick's loft can do.
const AIMS: Array[Vector2] = [Vector2(-0.78, 0.1), Vector2(0.78, 0.1), Vector2(-0.78, 0.9), Vector2(0.78, 0.9),
		Vector2(0.0, 0.1)]

var _puck: KeeperShadowPuck
var _skaters: Array[KeeperShadowSkater] = []


func _clips() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for path: String in OS.get_environment("GOALIE_CLIPS").split(",", false):
		var log_file := FileAccess.open(path, FileAccess.READ)
		while log_file != null and not log_file.eof_reached():
			var line: String = log_file.get_line()
			if line.begins_with("[goalie-hunt] CLIP "):
				out.append(JSON.parse_string(line.trim_prefix("[goalie-hunt] CLIP ")))
	return out


func _stage(frame: Array) -> void:
	_puck.global_position = Vector3(frame[0], frame[1], frame[2])
	_puck.linear_velocity = Vector3(frame[3], frame[4], frame[5])
	var bodies: Array = frame[7]
	while _skaters.size() < bodies.size():
		var s := KeeperShadowSkater.new()
		add_child_autofree(s)
		_skaters.append(s)
	for i: int in bodies.size():
		var b: Array = bodies[i]
		_skaters[i].shadow_team = int(b[0])
		_skaters[i].global_position = Vector3(b[1], 0.0, b[2])
		_skaters[i].velocity = Vector3(b[3], 0.0, b[4])
		_skaters[i].current_shot_state = int(b[5])
		_skaters[i].is_ghost = int(b[6]) == 1
		_skaters[i].shadow_blade = _puck.global_position if i == int(frame[6]) else _skaters[i].global_position
	_puck.carrier = _skaters[int(frame[6])] if int(frame[6]) >= 0 else null


func test_replay() -> void:
	var clips: Array[Dictionary] = _clips()
	if clips.is_empty():
		pass_test("no clips given (GOALIE_CLIPS)")
		return
	var shard: PackedStringArray = (OS.get_environment("GOALIE_SHARD") if OS.has_environment("GOALIE_SHARD") else "0/1").split("/")
	var tier: int = int(OS.get_environment("GOALIE_TIER")) if OS.has_environment("GOALIE_TIER") else 1
	var profile: GoalieSkillProfile = GoalieSkillProfile.for_difficulty(tier)
	_puck = KeeperShadowPuck.new()
	add_child_autofree(_puck)
	var nets: Dictionary = {}
	for i: int in range(int(shard[0]), clips.size(), int(shard[1])):
		var clip: Dictionary = clips[i]
		if (clip["v"] as Array).is_empty():
			continue
		var key: float = clip["z"]
		if not nets.has(key):
			nets[key] = _harness(key, int(clip["team"]), profile)
		_face(i, clip, nets[key])
	pass_test("%d clips" % clips.size())


func _harness(line_z: float, team: int, profile: GoalieSkillProfile) -> Harness:
	var h := Harness.new()
	var goalie: Node = _GOALIE_SCENE.instantiate()
	add_child_autofree(goalie)
	var ctrl := KeeperController.new()
	ctrl.team_id = team
	add_child_autofree(ctrl)
	ctrl.set_physics_process(false)
	ctrl.set_skater_getter(func() -> Array: return _skaters)
	ctrl.setup(goalie, _puck, line_z, true, profile)
	ctrl.apply_skill_profile(profile)
	h.set("_goalie", goalie)
	h.set("_puck", _puck)
	h.set("_ctrl", ctrl)
	h.set("_goal_z", line_z)
	return h


func _face(index: int, clip: Dictionary, h: Harness) -> void:
	var ctrl: KeeperController = h.get("_ctrl")
	var net: Transform3D = ctrl.get("_net")
	_puck.pickup_locked = false
	_puck.motion_pinned = false
	ctrl.reset_to_crease()
	var frames: Array = clip["frames"]
	for f: int in frames.size() - 1:
		_stage(frames[f])
		ctrl.invalidate_world_view()
		ctrl.step_sim(DT)
	_stage(frames[-1])
	_puck.carrier = null
	var at := Vector3(clip["at"][0], clip["at"][1], clip["at"][2])
	var v := Vector3(clip["v"][0], clip["v"][1], clip["v"][2])
	var line := Vector2(at.x, at.z).normalized()
	var stood := Vector2(ctrl.motor.x, ctrl.motor.z)
	var primed: bool = ctrl.play.primed()
	var rest: int = ctrl.motor.rest
	# How far off the puck's line, where he is, his read of the puck has it, and
	# how far the spot he is skating to is off it.
	var read_off: float = (ctrl.play.puck.normalized() * stood.length()).dot(line.orthogonal())
	var spot_off: float = ctrl.motor.route.spot.dot(line.orthogonal())
	var down: bool = ctrl.brain.kept_down or ctrl.brain.planted
	var blob := PackedByteArray()
	ctrl.append_wire_state(blob)
	var taken: int = _shoot(h, net, at, v)
	var stopped: int = 0
	var beaten: Array[int] = []
	for i: int in AIMS.size():
		var aim: Vector2 = AIMS[i]
		ctrl.apply_wire_state(blob)
		var flat := Vector2(aim.x - at.x, -at.z)
		var t: float = flat.length() / v.length()
		if _shoot(h, net, at, Vector3(flat.x / t, (aim.y - at.y) / t + 0.5 * GameRules.GRAVITY_M_S2 * t,
				flat.y / t)) != Harness.GOAL:
			stopped += 1
		else:
			beaten.append(i)
	print("[replay] %s" % JSON.stringify({"clip": index, "live": clip["outcome"], "range": snappedf(at.length(), 0.01),
			"off": snappedf(stood.dot(line.orthogonal()), 0.001), "depth": snappedf(stood.length(), 0.001),
			"primed": primed, "rest": rest, "down": down, "read_off": snappedf(read_off, 0.001), "spot_off": snappedf(spot_off, 0.001),
			"beaten": beaten, "goal": taken == Harness.GOAL, "stopped": stopped,
			"side": 1 if at.x > 0.0 else -1, "aims": AIMS.size()}))


# A shot in the net's frame, released as a skater's is and marched to him.
func _shoot(h: Harness, net: Transform3D, at: Vector3, v: Vector3) -> int:
	_puck.pickup_locked = false
	_puck.motion_pinned = false
	var from: Vector3 = net * at
	var launch: Vector3 = net.basis * v
	_puck.global_position = from
	_puck.apply_release_velocity(launch)
	_puck.puck_released.emit()
	return h._march(from, launch)
