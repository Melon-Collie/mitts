extends Node

# The body of tools/gait_strip.gd — see that file for what a strip is for.
#
# Each scenario gets a fresh skater and controller, driven by hand at a fixed DT
# through the same calls a live tick makes (as tools/pose_capture_runner.gd
# does, for the same determinism), facing up-ice as a spawn leaves it. It skates
# WARM ticks to settle into the scenario, then FRAMES captures STEP ticks apart;
# each capture is three tiles — behind, beside (the travel's right) and ahead —
# so the strip is FRAMES columns by three rows.

const State = SkaterStateMachine.State
const DT: float = 1.0 / 120.0
const FRAMES: int = 8
const VIEWS: int = 3
const OUT_DIR: String = "user://gait_strip"
# Ticks of straight skating before a turning scenario turns.
const TURN_AT: int = 180
# Ticks the dive holds block, past which it gets up.
const DIVE_HOLD: int = 110
# Ticks from the hit to the get-up: a maximal knockdown less its get-up tail.
const HIT_GETUP_AT: int = 128
# GAIT_STRIP_WAIST's camera distance, as a share of the whole figure's: the
# jersey's tail and the pants fill the tile.
const WAIST_CLOSE_UP: float = 0.5
const WAIST_ABOVE_AIM_M: float = 0.25
# One build for every strip, as the pose capture does.
const BUILD_HEIGHT_IN: int = 73
const BUILD_WEIGHT_LB: int = 201

# name: the stick it holds (see _steer), how long it settles, and the spacing of
# its captures. A stride cycle at cruise is ~1 s, so 8 captures 12 ticks apart
# cover one.
const SCENARIOS: Array[Dictionary] = [
	{"name": "stride", "warm": 240, "step": 12},
	# The same stride with a loose puck kept 2 m up-ice: the stick reaches for it
	# one-handed and the free arm swings with the stroke.
	{"name": "reach", "warm": 240, "step": 12},
	# From a standstill, the stick held up-ice from the first tick: the start's
	# chop lengthening into the stride over its first second.
	{"name": "start", "warm": 1, "step": 15},
	# The same start's first steps, a frame every 6 ticks: the V.
	{"name": "startsteps", "warm": 4, "step": 6},
	{"name": "stance", "warm": 240, "step": 12},
	# The stick held 45° off travel: a driven arc, the crossover's case.
	{"name": "turn45", "warm": 200, "step": 10},
	# The same arc once the crossover has committed: one whole over-step and the
	# push under it.
	{"name": "crossover", "warm": 300, "step": 14},
	# The loaded stance held through the same arc: the tight turn.
	{"name": "tightturn", "warm": 208, "step": 12},
	# The stick held across travel: the edges turn the skater with no thrust.
	{"name": "turn90", "warm": 200, "step": 10},
	# Keyboard: D alone, then W+D, from straight up-ice.
	{"name": "keyD", "warm": 200, "step": 10},
	{"name": "keyWD", "warm": 200, "step": 10},
	# Steering taps either side every quarter second.
	{"name": "tap", "warm": 200, "step": 10},
	{"name": "glide", "warm": 300, "step": 12},
	{"name": "stop", "warm": 200, "step": 6},
	# The same stop from where it digs in to standing: the sit and the rise out.
	{"name": "stopend", "warm": 212, "step": 12},
	# The same stop with the cursor swung from side to side through it: the hips
	# and skates hold while the shoulders follow.
	{"name": "stoplook", "warm": 200, "step": 10},
	# The stick held back with the cursor up-ice: skating backward, C-cuts.
	{"name": "back", "warm": 240, "step": 5},
	# Backward crossovers.
	{"name": "backcross", "warm": 300, "step": 16},
	# Skating backward, then the cursor swung down-ice along the travel: the
	# pivot to forward.
	{"name": "pivot", "warm": TURN_AT + 24, "step": 14},
	# Space + D tapped once from a standstill with the cursor up-ice: one
	# shuffle step, closed after the key lets go.
	{"name": "shuffle", "warm": 2, "step": 7},
	# Space + D held from a standstill: the shuffle, step after step.
	{"name": "sidehold", "warm": 2, "step": 6},
	# D held from a standstill with the cursor up-ice and no Space: a start
	# toward the key, never a shuffle step.
	{"name": "sidepush", "warm": 2, "step": 8},
	# A push to the side and the brake: standing while the lean settles, both
	# blades on the ice.
	{"name": "sidestop", "warm": 40, "step": 15},
	# Skating up-ice, then the dive (stance + block) laid out to the right,
	# across the travel, held DIVE_HOLD ticks: down, the slide, and the get-up.
	{"name": "dive", "warm": TURN_AT + 2, "step": 22},
	# The same dive's get-up alone, from the tick block is let go: onto the
	# knees, the free leg stepped up, and standing off that knee.
	{"name": "diveup", "warm": TURN_AT + DIVE_HOLD + 1, "step": 13},
	# Going down alone, a frame every few ticks: across the travel, and laid
	# out straight ahead, where he rolls onto his side as he goes over.
	{"name": "divedown", "warm": TURN_AT, "step": 5},
	{"name": "diveahead", "warm": TURN_AT, "step": 7},
	# Checked hard from the left while skating up-ice, from the start of the
	# get-up (HIT_GETUP_AT ticks after the hit).
	{"name": "hitup", "warm": TURN_AT + HIT_GETUP_AT, "step": 13},
	# Standing with the puck, the cursor swept DANGLE_HALF_WIDTH either side at
	# DANGLE_HZ: one stroke's release, hop and catch, seen from overhead first
	# (the gameplay camera's angle), then ahead and beside.
	{"name": "dangle", "warm": 150, "step": 4},
	# Standing with the puck, a slapshot at the net up-ice: pressed at SLAP_AT,
	# held to SLAP_RELEASE_AT. The whole swing, set-up to finish, then the
	# release and downswing tick by tick — whether the stick turns as one piece.
	{"name": "slapshot", "warm": SLAP_AT + 10, "step": 30},
	{"name": "slapdown", "warm": SLAP_RELEASE_AT - 4, "step": 3},
	# From contact: the finish, and the stick coming back down.
	{"name": "slapdone", "warm": SLAP_RELEASE_AT + 8, "step": 8},
	# The same wind-up called off at SLAP_RELEASE_AT (the wrister button): the
	# fake, and the stick coming back down to the puck over the recovery.
	{"name": "slapfake", "warm": SLAP_RELEASE_AT - 2, "step": 8},
	# Standing, wound up for a feed sent across the circle, the button let go on
	# FEED_AT's beat: the whole one-timer, then the swing and the finish frame by
	# frame. The line printed under each frame is where the puck and blade are.
	{"name": "onetimer", "warm": SLAP_AT + 40, "step": 15},
	{"name": "onetimerhit", "warm": ONE_TIMER_RELEASE_AT - 4, "step": 4},
	# Its finish, and the stick coming back down.
	{"name": "onetimerdone", "warm": FEED_AT, "step": 18},
	# The same swing let go late, the puck already through the circle.
	{"name": "onetimerlate", "warm": ONE_TIMER_RELEASE_AT + 3, "step": 3},
	# Skating with the puck, a wrister up-ice and to the forehand: pressed at
	# WRIST_AT, let go at WRIST_RELEASE_AT. The whole shot, then the release and
	# the finish tick by tick, then the stick coming back to the ice. Seen from
	# over the blade first, then beside and ahead.
	{"name": "wristshot", "warm": WRIST_AT - 10, "step": 14},
	{"name": "wristdown", "warm": WRIST_RELEASE_AT - 2, "step": 4},
	{"name": "wristup", "warm": WRIST_RELEASE_AT + 22, "step": 8},
	# The release and the finish again at the high loft: the finish is as high
	# as the shot.
	{"name": "wristhigh", "warm": WRIST_RELEASE_AT - 2, "step": 4},
]
# The slapshot scenarios' press and release ticks: past the set-up and a full
# wind-up.
const SLAP_AT: int = 60
const SLAP_RELEASE_AT: int = 190
# The tick the one-timer's feed reaches the strike spot, its pace, and the tick
# the button goes.
const FEED_AT: int = 160
const FEED_SPEED: float = 18.0
const ONE_TIMER_RELEASE_AT: int = FEED_AT - 6
const WRIST_AT: int = 200
const WRIST_RELEASE_AT: int = 260
# The dangle scenario's sweep: ~4.4 m/s across the middle, a hard dangle.
const DANGLE_HZ: float = 2.0
const DANGLE_HALF_WIDTH: float = 0.35


class StubGameState extends Node:
	var faceoff_prep: bool = false

	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return false

	func is_faceoff_prep() -> bool:
		return faceoff_prep


# Each view's size in pixels, square (tools/gait_strip.gd's --tile).
var tile: int = 320
var _scenarios: Array[Dictionary] = []
var _index: int = -1
var _camera: Camera3D = null
var _state: StubGameState = null
var _skater: Skater = null
var _controller: SkaterController = null
var _puck: Puck = null
var _tick: int = 0
var _shuffle_steps := ShuffleStepShaper.new()
var _frame: int = 0
var _view: int = 0
var _grab: bool = false
var _images: Array[Image] = []


func begin(only: String) -> void:
	# Every frame posed, whatever Animation Detail the local prefs carry.
	SkaterAnimationLod.detail = SkaterAnimationLod.DETAIL_FULL
	for s: Dictionary in SCENARIOS:
		if only == "" or only.split(",").has(String(s["name"])):
			_scenarios.append(s)
	if _scenarios.is_empty():
		push_error("no scenario matches --only=%s" % only)
		get_tree().quit()
		return
	CosmeticFreeze.vfx = true
	CosmeticFreeze.hud = true
	_state = StubGameState.new()
	add_child(_state)
	_build_stage()
	_next_scenario()


func _build_stage() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.10, 0.11, 0.14)
	env.environment = e
	add_child(env)
	_camera = Camera3D.new()
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_camera.fov = 40.0
	add_child(_camera)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-42.0, 35.0, 0.0)
	key.light_energy = 1.3
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-15.0, -140.0, 0.0)
	fill.light_energy = 0.5
	add_child(fill)
	# Big enough that a long turn never skates off it.
	var ice := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400.0, 400.0)
	ice.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.60, 0.66)
	ice.material_override = mat
	add_child(ice)


func _next_scenario() -> void:
	if _skater != null:
		_save_strip()
		_controller.queue_free()
		_skater.queue_free()
		_puck.queue_free()
		_skater = null
	_index += 1
	if _index >= _scenarios.size():
		get_tree().quit()
		return
	_build_actor()
	_shuffle_steps.reset()
	_tick = 0
	_frame = 0
	_view = 0
	_images.clear()
	print("── %s" % String(_scenarios[_index]["name"]))
	_skate(int(_scenarios[_index]["warm"]))


func _build_actor() -> void:
	_puck = (load("res://Scenes/Puck.tscn") as PackedScene).instantiate() as Puck
	add_child(_puck)
	_puck.visible = false
	_puck.set_physics_process(false)
	_puck.set_process(false)
	_skater = (load("res://Scenes/Skater.tscn") as PackedScene).instantiate() as Skater
	_skater.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_skater)
	_skater.global_position = Vector3(0.0, GameRules.FACEOFF_SPAWN_HEIGHT, 0.0)
	_skater.set_process(false)
	_skater.set_physics_process(false)
	var attrs := PlayerAttributes.new(BUILD_HEIGHT_IN, BUILD_WEIGHT_LB, 1, 1, 1, 1)
	_skater.set_uniform(TeamColorRegistry.get_colors(5, 0))
	_skater.set_jersey_info("POSE", 8)
	_skater.apply_appearance(attrs)
	_skater.set_world_hud_hidden(true)
	_controller = SkaterController.new()
	add_child(_controller)
	_controller.setup(_skater, _puck, _state)
	_controller.apply_attributes(attrs)
	if _one_timing():
		_puck.visible = true
		_controller.one_timer_release_requested.connect(_strike)
		_controller.one_timer_trap_requested.connect(func(position: Vector3) -> void:
			_puck.global_position = position
			_puck.linear_velocity = _skater.velocity)
	elif _dangling() or _slapping() or _wristing():
		_puck.visible = true
		_puck.set_carrier(_skater)
		_controller.on_puck_picked_up_network()
		if _slapping():
			_controller.puck_release_requested.connect(
					func(direction: Vector3, power: float, _is_slapper: bool) -> void:
						_strike(direction, power)
						_puck.clear_carrier()
						_controller.on_puck_released_network())
	# Facing up-ice, as a spawn leaves it. From the default facing the cursor
	# ahead sits in the wedge behind the body that freezes facing, and the
	# skater would skate the whole strip backward.
	_controller._pose.facing = Vector2(0.0, -1.0)
	_skater.set_facing(Vector2(0.0, -1.0))


# The stick and cursor for this tick, from the scenario and the current travel.
# The cursor leads along travel, so facing follows the skate.
func _steer(input: InputState) -> void:
	var v := Vector2(_skater.velocity.x, _skater.velocity.z)
	var travel: Vector2 = v.normalized() if v.length() > 0.5 else Vector2(0.0, -1.0)
	var right := Vector2(-travel.y, travel.x)
	var up_ice := Vector2(0.0, -1.0)
	var turning: bool = _tick > TURN_AT
	var move: Vector2 = up_ice
	input.stance_held = false
	input.brake = false
	match String(_scenarios[_index]["name"]):
		"stance":
			input.stance_held = true
		"reach":
			_puck.global_position = _skater.global_position + Vector3(travel.x, 0.0, travel.y) * 2.0
			_puck.global_position.y = 0.0
		"turn45", "crossover":
			if turning:
				move = (travel + right).normalized()
		"tightturn":
			if turning:
				move = (travel + right).normalized()
				input.stance_held = true
		"turn90":
			if turning:
				move = right
		"keyD":
			if turning:
				move = Vector2(1.0, 0.0)
		"keyWD":
			if turning:
				move = Vector2(0.7071, -0.7071)
		"tap":
			if turning:
				var side: float = 1.0 if (_tick / 30) % 2 == 0 else -1.0
				move = Vector2(0.7071 * side, -0.7071)
		"glide":
			if turning:
				move = Vector2.ZERO
		"stop", "stopend", "stoplook":
			if turning:
				move = Vector2.ZERO
				input.brake = true
	var aim: Vector2 = travel
	if _dangling():
		move = Vector2.ZERO
		var x: float = DANGLE_HALF_WIDTH * sin(TAU * DANGLE_HZ * maxf(_tick - 30, 0) * DT)
		input.mouse_world_pos = _skater.global_position + Vector3(x, 0.0, -1.2)
	match String(_scenarios[_index]["name"]):
		"stoplook":
			if turning:
				aim = travel.rotated(deg_to_rad(120.0) * sin(TAU * (_tick - TURN_AT) * DT))
		"back":
			move = -up_ice
			aim = up_ice
		"backcross":
			# Backward through a held turn: the stick into the turn, the cursor
			# kept behind the travel.
			move = (travel + right).normalized() if turning else -up_ice
			aim = -travel if turning else up_ice
		"pivot":
			move = -up_ice
			# Just off straight behind, where the facing holds, and past the pivot's edge.
			aim = (Vector2(0.25, 0.0) - up_ice).normalized() if turning else up_ice
		"shuffle":
			move = Vector2(1.0, 0.0) if _tick < 6 else Vector2.ZERO
			aim = up_ice
			input.brake = true
		"sidehold":
			move = Vector2(1.0, 0.0)
			aim = up_ice
			input.brake = true
		"sidepush":
			move = Vector2(1.0, 0.0)
			aim = up_ice
		"sidestop":
			move = Vector2(1.0, 0.0) if _tick < 20 else Vector2.ZERO
			aim = up_ice
			input.brake = _tick >= 20
		"hitup":
			if _tick == TURN_AT:
				_controller._on_body_check_received(Vector3(5.3, 0.0, 0.0))
		"dive", "diveup", "divedown", "diveahead":
			input.stance_held = turning and _tick <= TURN_AT + DIVE_HOLD
			input.block_held = input.stance_held
			if turning and String(_scenarios[_index]["name"]) != "diveahead":
				aim = Vector2(1.0, 0.0)
	input.slap_pressed = false
	input.slap_held = false
	input.shoot_pressed = false
	input.shoot_held = false
	if _slapping():
		move = Vector2.ZERO
		aim = up_ice
		input.slap_pressed = _tick == SLAP_AT
		input.slap_held = _tick >= SLAP_AT and _tick < SLAP_RELEASE_AT
		if String(_scenarios[_index]["name"]) == "slapfake" and _tick == SLAP_RELEASE_AT:
			input.slap_held = true
			input.shoot_pressed = true
			input.shoot_held = true
	if _one_timing():
		move = Vector2.ZERO
		aim = up_ice
		var let_go: int = ONE_TIMER_RELEASE_AT
		if String(_scenarios[_index]["name"]) == "onetimerlate":
			let_go = FEED_AT + 4
		input.slap_pressed = _tick == SLAP_AT
		input.slap_held = _tick >= SLAP_AT and _tick < let_go
	if _wristing():
		aim = Vector2(0.26, -0.97)
		input.elevation_level = ShotMechanics.ELEVATION_HIGH \
				if String(_scenarios[_index]["name"]) == "wristhigh" else ShotMechanics.ELEVATION_FLAT
		input.shoot_pressed = _tick == WRIST_AT
		input.shoot_held = _tick >= WRIST_AT and _tick < WRIST_RELEASE_AT
	input.move_vector = move
	if String(_scenarios[_index]["name"]) in ["shuffle", "sidehold", "sidestop"]:
		_shuffle_steps.shape(input, _skater.velocity, _controller.shuffle_step_distance,
				_controller.stop_decel)
	if not _dangling():
		input.mouse_world_pos = _skater.global_position + Vector3(aim.x, 0.0, aim.y) * 4.0
	input.mouse_world_pos.y = 0.0
	input.delta = DT
	input.host_timestamp += DT


func _skate(ticks: int) -> void:
	var input := InputState.new()
	for _t: int in ticks:
		_steer(input)
		if _one_timing():
			_fly_feed()
		_controller._process_input(input, DT)
		_skater._physics_process(DT)
		_skater._process(DT)
		if _dangling() or (_slapping() and _controller.has_puck):
			_puck.global_position = _skater.get_carry_target_global()
		elif _slapping():
			_puck.global_position += _puck.linear_velocity * DT
		_tick += 1


func _dangling() -> bool:
	return String(_scenarios[_index]["name"]) == "dangle"


func _one_timing() -> bool:
	return String(_scenarios[_index]["name"]).begins_with("onetimer")


# The feed comes from up-ice and across, through the strike spot on FEED_AT; the
# shot flies on at the velocity it left with.
func _fly_feed() -> void:
	if _tick <= FEED_AT - 40:
		var spot: Vector3 = _skater.get_slapper_zone_global_position()
		_puck.linear_velocity = Vector3(0.55, 0.0, 0.835) * FEED_SPEED
		_puck.global_position = spot - _puck.linear_velocity * DT * (FEED_AT - _tick)
	else:
		_puck.global_position += _puck.linear_velocity * DT
	_puck.global_position.y = _puck.ice_height


func _strike(direction: Vector3, power: float) -> void:
	var from: Vector3 = _puck.global_position
	_puck.global_position = _puck.release_origin(_skater)
	_puck.linear_velocity = direction * power
	print("      shot at t%d: the puck moved %.2f m to be struck" % [
			_tick, Vector2(_puck.global_position.x - from.x, _puck.global_position.z - from.z).length()])


func _wristing() -> bool:
	return String(_scenarios[_index]["name"]) in ["wristshot", "wristdown", "wristup", "wristhigh"]


func _slapping() -> bool:
	return String(_scenarios[_index]["name"]) in ["slapshot", "slapdown", "slapdone", "slapfake"]


func _place_camera(view: int) -> void:
	var v := Vector3(_skater.velocity.x, 0.0, _skater.velocity.z)
	var travel: Vector3 = v.normalized() if v.length() > 0.5 else Vector3(0.0, 0.0, -1.0)
	var aim: Vector3 = _skater.global_position + Vector3(0.0, -0.35, 0.0)
	var offset: Vector3
	if _dangling():
		aim = _skater.global_position + Vector3(0.0, -0.9, -1.0)
		if view == 0:
			view = -1
	elif _wristing() and view == 0:
		# From behind the body hides the stick: over the blade instead.
		aim = _skater.global_position + travel * 1.7 + Vector3(0.0, -0.9, 0.0)
		view = -1
	match view:
		-1:
			offset = -travel * 0.6 + Vector3(0.0, 2.0, 0.0)
		0:
			offset = -travel * 3.6 + Vector3(0.0, 0.4, 0.0)
		1:
			offset = travel.cross(Vector3.UP) * 3.6 + Vector3(0.0, 0.3, 0.0)
		_:
			offset = travel * 3.6 + Vector3(0.0, 0.4, 0.0)
	if view >= 0 and OS.get_environment("GAIT_STRIP_WAIST") != "":
		offset *= WAIST_CLOSE_UP
		aim.y += WAIST_ABOVE_AIM_M
	_camera.global_position = aim + offset
	_camera.look_at(aim, Vector3.UP)


func _report() -> void:
	var m: LocomotionRules.Mix = _controller._skating.locomotion_mix()
	var v := Vector2(_skater.velocity.x, _skater.velocity.z)
	print("  f%d t%d %.2f m/s %4.0f° | glide %.2f stride %.2f cross %.2f carve %.2f back %.2f shuffle %.2f skid %.2f tight %.2f stop %.2f | lean %.1f°" % [
			_frame, _tick, v.length(), rad_to_deg(atan2(v.x, -v.y)), m.glide, m.stride,
			m.crossover, m.carve, m.backward, m.shuffle, m.skid, m.tight, m.stop,
			rad_to_deg(_skater.balance_tilt().length())])
	if _one_timing() or _slapping():
		var blade: Vector3 = _skater.get_blade_contact_global()
		var state: String = State.keys()[_skater.current_shot_state]
		print("      %s, puck %.2f m from the blade, blade %.2f m up" % [state,
				Vector2(blade.x - _puck.global_position.x, blade.z - _puck.global_position.z).length(),
				blade.y])
	if _dangling():
		print("      carry side %+.2f hop %.2f gap %.2f %s" % [_skater.get_carry_forehand_factor(),
				_skater.get_carry_transit_factor(), _skater._free_gap_blend,
				"release" if _skater._release_hop else ""])


# One capture is three rendered frames, one per view. get_texture() returns the
# LAST PRESENTED frame, so each grab happens on the frame after its camera move.
func _process(_delta: float) -> void:
	if _index >= _scenarios.size():
		return
	if _grab:
		_grab = false
		_images.append(get_viewport().get_texture().get_image())
	if _view == 0:
		if _frame >= FRAMES:
			_next_scenario()
			return
		if _frame > 0:
			_skate(int(_scenarios[_index]["step"]))
		_report()
		_frame += 1
	_place_camera(_view)
	_view = (_view + 1) % VIEWS
	_grab = true


func _save_strip() -> void:
	var sheet := Image.create(tile * FRAMES, tile * VIEWS, false, Image.FORMAT_RGBA8)
	for i: int in _images.size():
		var img: Image = _images[i]
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(0, 0, tile, tile),
				Vector2i((i / VIEWS) * tile, (i % VIEWS) * tile))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var path: String = "%s/%s.png" % [OUT_DIR, String(_scenarios[_index]["name"])]
	sheet.save_png(path)
	print("  saved %s" % ProjectSettings.globalize_path(path))
