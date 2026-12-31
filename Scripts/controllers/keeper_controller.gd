class_name KeeperController
extends GoalieController

const _PhysicsConstants: GDScript = preload("res://Scripts/game/constants.gd")

# The rebuilt goalie in a match (Scripts/domain/keeper/): the keeper drawn and
# saving in the Goalie node's place, where KeeperPositioning wants him and
# KeeperMotor gets him, the node placed on him every tick and his gear's save
# boxes on its part bodies, so the puck, the skaters and the bots address him
# through GoalieController's interface.
#
# He plays on the host (and offline); his pose goes on the wire, and a client
# or a replay poses him from it with no AI of its own. A shot is read
# from its release (KeeperShotRead, restarted by a tip) and saved with the
# save he is taught for where it passes him (KeeperSave, its low half through
# the motor), held until it is there and he has read the shot is over (it
# meets him, goes past, stops coming), or it is picked up; a shot that beat
# his read answered all the same once he has read it. His eyes follow the puck
# throughout (KeeperLook). A catch, in the glove or on his chest, is held and
# covered, him frozen where he made it; every other contact is the puck's
# rebound off the box it struck. A loose puck he can reach he covers
# (KeeperCover): down over it, the glove onto it, live until the glove is on
# it or his pads come down on it; one at his feet he plays where he is, never
# skating about with it under him; one a push away that no opponent can get to
# first he skates to and covers (KeeperFetch). A puck an opposing carrier
# drives at him with, out in front of the body, he jabs off the blade with his
# stick when his read says it gets there, the brain still placing him
# (KeeperPoke); one at his feet an opponent would get to before his glove he
# sweeps away to the corner with it, where the stick gets there first
# (KeeperClear). A shot a body hides from his eyes he reads only once it comes
# out of the body's shadow (GoalieScreenRules, as the shot log prices it), a
# puck a body hides breaks his look at it, and the brain looks round a screen
# (KeeperScreen). A rim or a dump-in of theirs he goes behind his net to stop,
# and a puck lying there he moves on before they get to it (KeeperTrip).
#
# His frame is the net's: the Goalie node's turn at the goal line's centre, x
# across (+ his blocker side), z back into the net, as KeeperPositioning reads.

# Ticks between the planner's runs: 30 Hz.
const PLANNER_EVERY: int = _PhysicsConstants.PHYSICS_TICK / 30
# A puck at his feet this near dead ahead of him he steps up to; one further
# round he turns to.
const STEP_UP_RAD: float = deg_to_rad(45.0)
# The turns tried on his feet to bring a puck beside or behind him into his
# glove's reach, least first; each stops this far short of facing it, so the
# blade held out ahead of him never sweeps round onto it.
const COVER_TURNS_RAD: Array[float] = [deg_to_rad(30.0), deg_to_rad(60.0), deg_to_rad(90.0), deg_to_rad(120.0)]
const BLADE_CLEAR_RAD: float = deg_to_rad(40.0)
# How long a cover goes on with the puck at his feet but out of the glove's
# reach before he gives it up and plays it from his feet again: a tick or two
# of a drop reshaping his reach, not a puck that has got away.
const COVER_GRACE_S: float = 0.1
# How long he holds a caught or covered puck before he plays it out, where no
# whistle has come for it (GameRules.whistles_a_cover).
const CATCH_HOLD_S: float = 1.0
# How fast a caught puck goes the last of the way into the pocket from where it
# met the glove: a tick or two for one met square, and from the glove's corner
# there before it has shut (Keeper.SHUT_S).
const INTO_POCKET_M_S: float = 3.5
# How near a poke's blade must come to the puck to knock it, on top of the
# puck's own radius: the carrier's blade the puck lies against stands between
# them.
const POKE_CONTACT_M: float = 0.02
# A puck lying this near his blade behind the net he draws onto it.
const DRAWN_M: float = 0.15
# Rounds of moving a hand off a post and solving him again: a forearm follows
# its hand by only part of the way, so one move leaves it short.
const LIMB_ROUNDS: int = 6
# Halvings of how far a pad out on a post folds: to within a centimetre of it.
const PAD_FOLD_ROUNDS: int = 5

var motor := KeeperMotor.new()
var brain := KeeperPositioning.new()
var read := KeeperShotRead.new()
var play := KeeperPlayRead.new()
var save := KeeperSave.new()
var cover := KeeperCover.new()
var look := KeeperLook.new()
var fetch := KeeperFetch.new()
var poke := KeeperPoke.new()
var clear := KeeperClear.new()
var reach := KeeperReach.new()
var trip := KeeperTrip.new()

var _keeper: Keeper = null
var _keeper_pose := KeeperPose.new()
var _seat_boxes: Array[Transform3D] = _part_boxes()
var _net := Transform3D.IDENTITY
var _ticks: int = 0
var _last_velocity := Vector3.ZERO
# The skaters in the net's frame, refilled for each read: an opposing
# carrier's teammates off the puck, every opponent, his own teammates.
var _attackers := PackedVector2Array()
var _opponents := PackedVector2Array()
var _defenders := PackedVector2Array()
# Seconds he has held a caught puck; below zero, none.
var _holding: float = -1.0
var _profile: GoalieSkillProfile = GoalieSkillProfile.hard()
# Whether the shot being read has had its save chosen; whether he is covering
# a loose puck.
var _chosen: bool = false
var _covering: bool = false
# Whether he is skating to a loose puck to cover it (KeeperFetch).
var _fetching: bool = false
# Whether a loose puck lies at his feet (KeeperCover.at_feet): he plays it where
# he is rather than skating about with it under him.
var _at_feet: bool = false
# Seconds a cover under way has had the puck out of the glove's reach.
var _out_of_reach_s: float = 0.0
# Skating onto the line of a shot he has read before he sets for its save.
var _squaring: bool = false
# Seconds into the read the save was chosen, and the shot over; below zero, not
# yet.
var _chosen_at: float = -1.0
var _over_at: float = -1.0
# Whether the shot being read has hit him.
var _felt: bool = false
# Where a puck caught on his chest is held, in the chest protector's frame;
# INF none (a glove catch is held in the glove).
var _chest_held := Vector3.INF
# Where a puck smothered on the ice, under his glove or his pads, is held, in
# the rink; INF none.
var _smothered_at := Vector3.INF
# Whether a poke check is under way, or a clear, and where the stick's blade
# was a tick ago in the rink (INF, nowhere yet).
var _poking: bool = false
var _clearing: bool = false
var _blade_was := Vector3.INF
# A release's launch (the rink), until his next tick reads it: the skaters
# release before he ticks and the puck launches only after him, so on that tick
# the puck's own velocity is still the carried puck's. INF, none.
var _launch := Vector3.INF
# Who played the puck last, a teammate or not, and how far out from his goal
# line they played it from: a teammate's rim is a pass, not his to stop, and one
# of theirs from beyond the red line he would wave the icing off by touching.
var _ours_last: bool = false
var _played_from_m: float = 0.0
# Whether icing is called (`icing_getter`, the game's), as he last asked.
var _icing: bool = false
var icing_getter := Callable()
# The skaters of each side as his trip prices them.
var _theirs_skating := KeeperTrip.Bodies.new()
var _ours_skating := KeeperTrip.Bodies.new()
var _hit := SweptDiscOBB.Result.new()
var _wire := KeeperWire.new()
# Seat only the boxes that place a part body: a predictor's shadow keeper
# (KeeperPredictor), whose own reads of his gear go through the glove, the mask
# and the blocker's places and whose boxes nothing else meets.
var seat_places_only: bool = false
# A client's keeper of its own, re-seeded from the host's blobs and stepped to
# the render instant; null where none is predicted (host, replays, a warm-up).
var _predictor: KeeperPredictor = null
var _world_source: KeeperWorldSource = null
var _restep_ease := KeeperRestepEase.new()
var _drew_predicted: bool = false


func setup(assigned_goalie: Goalie, assigned_puck: Puck, assigned_goal_line_z: float, assigned_is_server: bool,
		profile: GoalieSkillProfile = null) -> void:
	super.setup(assigned_goalie, assigned_puck, assigned_goal_line_z, assigned_is_server, profile)
	if profile != null:
		_profile = profile
	if is_server:
		puck.puck_touched_loose.connect(_on_puck_touched_loose)
		goalie.chest_contact = _chest_contact
	_net = Transform3D(Basis(Vector3.UP, goalie.get_goalie_rotation_y()), Vector3(0.0, 0.0, assigned_goal_line_z))
	_keeper = Keeper.new()
	goalie.set_stand_in(_keeper)
	for part: int in KeeperGear.PART_COUNT:
		goalie.add_save_box(KeeperGear.save_part(part), _glove_side(part), KeeperGear.half_extents(part))
	# Measured from his gear once a process, some tens of milliseconds: here,
	# not on the first tick a carrier comes into range.
	KeeperPositioning.closing_share()
	_place_in_crease()


# Scratch for every save box, filled before it is read (_seat).
static func _part_boxes() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	out.resize(KeeperGear.PART_COUNT)
	return out


static func _glove_side(part: int) -> bool:
	return String(KeeperGear.Part.keys()[part]).ends_with("_G")


func apply_skill_profile(profile: GoalieSkillProfile) -> void:
	super.apply_skill_profile(profile)
	if profile != null:
		_profile = profile
		_tier()
		if _predictor != null:
			_predictor.apply_skill_profile(profile)


# Client: draws him predicted on the render clock (KeeperPredictor) against
# `source`, this client's world, from the first blob a snapshot brings.
func predict_in(source: KeeperWorldSource) -> void:
	if not is_server:
		_world_source = source


func receive_wire_state(blob: PackedByteArray, host_ts: float, seq: int) -> void:
	super.receive_wire_state(blob, host_ts, seq)
	if _predictor == null and _world_source != null:
		_predictor = KeeperPredictor.new()
		_predictor.name = "Predictor"
		add_child(_predictor)
		_predictor.setup(_goal_line_z, team_id, _profile, _world_source)
	if _predictor != null:
		_predictor.offer(blob, host_ts, seq)


# The host's drawn goalie in the same snapshot: buffered for the interpolated
# fallback, and what the predictor confirms its own state against.
func apply_state(network_state: GoalieNetworkState, host_ts: float) -> void:
	super.apply_state(network_state, host_ts)
	if _predictor != null:
		_predictor.note_host_state(network_state, host_ts)


# Him drawn from his predictor at the render instant
# (PuckController._render_instant's), eased where the prediction jumped
# (KeeperRestepEase); false where it has nothing to draw, and he is drawn
# interpolated instead.
func _draw_predicted(delta: float) -> bool:
	var continues: bool = _drew_predicted
	_drew_predicted = false
	if _predictor == null:
		return false
	if not NetworkManager.is_clock_ready():
		NetworkTelemetry.record_keeper_predict_fallback()
		return false
	var render_t: float = NetworkManager.estimated_host_time() \
			+ LagCompRewind.clamped_lead_s(NetworkManager.get_input_lead_ms())
	var resteps: int = _predictor.resteps
	if not _predictor.advance(render_t):
		NetworkTelemetry.record_keeper_predict_fallback()
		return false
	NetworkTelemetry.record_keeper_predict_us(_predictor.last_frame_us)
	_drew_predicted = true
	is_extrapolating = false
	var jumped: bool = _predictor.resteps != resteps or not continues
	_apply_interpolated(_restep_ease.apply(_predictor.drawn, jumped, delta,
			Engine.get_physics_frames()))
	return true


# The tier's reads and speeds onto the read, the save and the motor's save.
func _tier() -> void:
	read.leg_delay_s = _profile.reaction_delay_s
	read.primed_delay_s = _profile.prearmed_reaction_delay_s
	play.primed_delay_s = _profile.prearmed_reaction_delay_s
	play.delay_s = _profile.reaction_delay_s
	save.glove_speed_m_s = _profile.glove_react_max_speed_mps
	save.blocker_speed_m_s = _profile.blocker_react_max_speed_mps
	save.drop_s = _profile.butterfly_drop_s
	motor.save_move.drop_s = _profile.butterfly_drop_s
	motor.pad_out.out_s = _profile.butterfly_drop_s
	motor.hands_low.speed_m_s = minf(_profile.glove_react_max_speed_mps, _profile.blocker_react_max_speed_mps)
	cover.glove_speed_m_s = _profile.glove_react_max_speed_mps


# On his feet at the top of the crease, square to the ice in front of him.
func _place_in_crease() -> void:
	motor = KeeperMotor.new()
	brain = KeeperPositioning.new()
	read = KeeperShotRead.new()
	play.reset()
	brain.play = play
	save = KeeperSave.new()
	cover = KeeperCover.new()
	look.reset()
	_keeper_pose = KeeperPose.new()
	_ticks = 0
	_chosen = false
	_covering = false
	_fetching = false
	_at_feet = false
	_out_of_reach_s = 0.0
	_squaring = false
	_chosen_at = -1.0
	_over_at = -1.0
	_felt = false
	_poking = false
	_clearing = false
	_blade_was = Vector3.INF
	_launch = Vector3.INF
	trip.reset()
	_ours_last = false
	_played_from_m = 0.0
	_tier()
	motor.z = -KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
	_holding = -1.0
	_chest_held = Vector3.INF
	_smothered_at = Vector3.INF
	_velocity_x = 0.0
	_velocity_z = 0.0
	_last_velocity = Vector3.ZERO
	_keeper.acceleration = Vector3.ZERO
	_place_body()
	goalie.reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	if goalie == null or puck == null:
		return
	var t0: int = Time.get_ticks_usec()
	if is_server:
		step_sim(delta)
	else:
		var was: Vector3 = goalie.global_position
		if not _draw_predicted(delta):
			if _rejoin_blend_elapsed >= 0.0:
				_rejoin_blend_elapsed += delta
			_interpolate_and_apply()
		_measure_motion(was, delta)
	HostCostProbe.record(HostCostProbe.Section.GOALIE_PHYS, Time.get_ticks_usec() - t0)


# One tick of him where he plays: the host's, and a client's predictor
# (KeeperPredictor) stepping its own keeper in its shadow world.
func step_sim(delta: float) -> void:
	var was: Vector3 = goalie.global_position
	_play(delta)
	_measure_motion(was, delta)
	if _holding >= 0.0:
		_hold_catch(delta)


# His tick on the host: what he reads of the play and the shot, the save and
# the cover, the brain at the planner's rate, and the motor moving him.
func _play(delta: float) -> void:
	var in_net: Vector3 = _net.affine_inverse() * puck.global_position
	var flight: Vector3 = _net.basis.inverse() * (_launch if _launch.is_finite() else puck.get_puck_velocity())
	_launch = Vector3.INF
	_read_play(delta, in_net, flight)
	read.step(delta, in_net, flight)
	_save_the_shot()
	_cover_the_puck(delta, in_net)
	if _ticks % PLANNER_EVERY == 0 and _holding < 0.0 and not _chosen and not _covering and not _squaring:
		_read_receivers()
		if _at_feet:
			if not _clearing:
				_play_at_feet(in_net)
		else:
			_read_skating()
			if not trip.active():
				_poke_check()
				_fetch_the_puck(in_net)
			if not _fetching:
				_go_behind_the_net(in_net)
			if not _fetching and not trip.active():
				brain.decide(play.puck, play.motion, motor)
	# After the brain, so a pad out and his hands answer whether it has him down
	# for the carrier this planner tick, not the last.
	if _ticks % PLANNER_EVERY == 0:
		_reach_wide()
		_set_hands()
	_ticks += 1
	var came_from := Vector2(motor.x, motor.z)
	motor.step(delta)
	_place_body()
	_stop_on_the_iron(came_from)
	_stick_step(delta)
	_stop_the_rim(delta)
	_smother(in_net)


# A pad out for a puck a carrier of theirs in tight has wide of him
# (KeeperReach), before any shot: asked of his motor while it shows the puck
# less of the low net than the butterfly would from where he is, a scoot or a
# slide that pad leads going on under it. Through a shot he is reading it
# stays as asked, for his read to answer from.
func _reach_wide() -> void:
	if read.reading():
		return
	var out: KeeperPadOut = motor.pad_out
	out.asked = 0.0
	if not (play.theirs and not play.loose and (brain.kept_down or brain.planted)) \
			or motor.rest != KeeperRoute.Rest.DOWN:
		return
	var mirrored: bool = _keeper.skeleton.mirrored
	var side: float = reach.plan(play.puck, motor, mirrored, _keeper.skeleton.world_side(out.side))
	if brain.planted and not _pad_leads_to_the_plant(side):
		return
	out.asked = KeeperReach.own_side(side, mirrored)


# Whether a pad out to `side` (keeper space) goes with his way to the plant he
# is asked to: on it already, or the plant lying to that side of where it
# faces him by no more than a slide goes off its line, so the slide there is
# one that pad leads. Any other way there the pad would turn him side-on to.
func _pad_leads_to_the_plant(side: float) -> bool:
	var to: Vector2 = motor.route.spot - Vector2(motor.x, motor.z)
	if to.length() <= KeeperPositioning.SEAL_NEAR_M:
		return true
	var across := Vector2(cos(motor.route.facing), -sin(motor.route.facing)) * side
	return to.normalized().dot(across) >= cos(KeeperSlide.MAX_OFF_LINE_RAD)


# His hands set for a carrier of theirs he is down against (KeeperHandsLow),
# before any shot: no higher than a puck from where it is can be lifted by the
# time it gets to him. Through a shot he is reading they stay as asked.
func _set_hands() -> void:
	if read.reading():
		return
	var hands: KeeperHandsLow = motor.hands_low
	hands.asked = KeeperHandsLow.highest()
	if not (play.theirs and not play.loose) or not (motor.rest == KeeperRoute.Rest.DOWN or motor.drops()):
		return
	hands.asked = GameRules.PUCK_COLLISION_HALF_HEIGHT \
			+ PlayerAttributes.steepest_loft_tan() * play.puck.distance_to(Vector2(motor.x, motor.z))


# Out behind his net for a rim or a puck lying there, and back (KeeperTrip): his
# skates taken to it, his stick laid on the puck's line once he is there, and
# a puck he stopped sent on where he is not leaving it.
func _go_behind_the_net(in_net: Vector3) -> void:
	if not trip.active() and (_poking or _clearing or read.reading() or brain.crossing):
		return
	if icing_getter.is_valid():
		_icing = icing_getter.call()
	var v: Vector3 = _net.basis.inverse() * puck.get_puck_velocity()
	var iced: bool = _icing and _played_from_m > GameRules.GOAL_LINE_Z and trip.phase != KeeperTrip.Phase.STOPPED
	var was: int = trip.phase
	trip.decide(float(PLANNER_EVERY) * _PhysicsConstants.TICK_DURATION, in_net, v,
			puck.get_carrier() == null and not puck.pickup_locked, not _ours_last and not iced, motor,
			_theirs_skating, _ours_skating, play.delay_s)
	if trip.send != Vector2.ZERO:
		_send_round(trip.send)
	if not trip.active():
		if was != KeeperTrip.Phase.NONE:
			save.release()
		return
	motor.low_ready.asked = false
	motor.go_to(trip.spot, trip.facing, KeeperRoute.Rest.FEET, Vector2.ZERO, true, true)
	if trip.phase == KeeperTrip.Phase.BACK:
		save.release()
	elif trip.arriving and Vector2(motor.x, motor.z).distance_to(trip.spot) <= KeeperTrip.AT_SPOT_M:
		_lay_the_stick(trip.blade_at())


# His blade on the ice at `at` (net frame), turned toe forward as far as it
# takes to lie there.
func _lay_the_stick(at: Vector2) -> void:
	var want: Vector3 = KeeperPoke.in_his_space(at, motor, _keeper.skeleton.mirrored)
	for turn: float in KeeperClear.TURNS_RAD:
		poke.pose_from(motor)
		var yaw: float = poke.rest_yaw() + turn
		if poke.aim(want, yaw):
			save.poke(poke.target, yaw)
			return


# The puck come onto his blade behind the net: stopped dead on it, a tick's
# travel early as a clear's sweep is.
func _stop_the_rim(delta: float) -> void:
	if trip.phase != KeeperTrip.Phase.OUT or save.hand != KeeperSave.Hand.POKE:
		return
	if puck.get_carrier() != null or puck.pickup_locked:
		return
	var box: Transform3D = goalie.global_transform * KeeperGear.box(_keeper.skeleton, KeeperGear.Part.BLADE)
	var speed: float = puck.get_puck_velocity().length()
	if _on_blade(box, maxf(speed * delta, DRAWN_M if speed < KeeperTrip.LYING_M_S else 0.0)):
		puck.apply_goalie_stop(goalie)
		trip.stopped()


# A stopped puck sent round the boards, `way` along them or, with his body in
# that way, the other; left where it is with him in both.
func _send_round(way: Vector2) -> void:
	for side: float in [1.0, -1.0]:
		var along: Vector3 = _net.basis * Vector3(way.x * side, 0.0, way.y)
		if _clear_of_his_gear(puck.global_position, puck.global_position + along * KeeperClear.PATH_M):
			puck.apply_goalie_clear(goalie, along * KeeperTrip.SEND_M_S)
			return


# Whether a puck going from `from` to `to` (the rink) meets none of his gear but
# his stick, which sends it.
func _clear_of_his_gear(from: Vector3, to: Vector3) -> bool:
	for part: int in KeeperGear.PART_COUNT:
		if part not in KeeperClear.STICK and SweptDiscOBB.contact(from, to, GameRules.PUCK_COLLISION_RADIUS,
				goalie.global_transform * _seat_boxes[part], KeeperGear.half_extents(part), _hit):
			return false
	return true


func _read_skating() -> void:
	_theirs_skating.clear()
	_ours_skating.clear()
	_ensure_view()
	var to_net: Transform3D = _net.affine_inverse()
	for i: int in _view.opponents.size():
		_add_skating(_theirs_skating, to_net, _view.opponents[i], _view.opponent_velocities[i])
	for i: int in _view.teammates.size():
		_add_skating(_ours_skating, to_net, _view.teammates[i], _view.teammate_velocities[i])


static func _add_skating(to: KeeperTrip.Bodies, to_net: Transform3D, at: Vector3, going: Vector3) -> void:
	var mine: Vector3 = to_net * at
	var v: Vector3 = to_net.basis * going
	to.at.append(Vector2(mine.x, mine.z))
	to.going.append(Vector2(v.x, v.z))


# A poke check at the puck an opposing carrier drives at him with (KeeperPoke):
# started when his read says the blade gets to it, set on his feet or down, not
# sliding or sealed on a post, and no shot coming or wound up; under way, the
# blade sent on after the puck as he reads it, and back once it no longer
# lands. Only his stick: the brain goes on placing him.
func _poke_check() -> void:
	if _clearing:
		return
	var theirs: bool = play.theirs and not play.winding_up and not read.reading() and puck.get_carrier() != null
	if _poking:
		if save.returning() or not theirs:
			return
		if poke.track(play.puck, play.motion, play.carrier, puck.get_carrier().collision_radius(), motor,
				_keeper.skeleton.mirrored, save.blocker_speed_m_s, save.hand_out_at()):
			save.poke(poke.target)
		else:
			save.release()
		return
	if not theirs or motor.rest == KeeperRoute.Rest.POST or not (motor.can_save(false) or motor.can_save(true)):
		return
	if poke.plan(play.puck, play.motion, play.carrier, puck.get_carrier().collision_radius(), motor,
			_keeper.skeleton.mirrored, save.blocker_speed_m_s):
		save.poke(poke.target)
		_poking = true
		_blade_was = Vector3.INF


# The stick thrust out, a poke or a clear: a carried puck of theirs its blade
# meets on the way out knocked off its carrier, a loose one it meets on a clear
# swept away to the corner; back at once once it has, or once it gets where it
# was sent: a jab, never held out. Over once the stick is home, or once a save
# or a cover takes the hands.
func _stick_step(delta: float) -> void:
	if not _poking and not _clearing:
		return
	if save.hand != KeeperSave.Hand.POKE:
		_poking = false
		_clearing = false
		return
	var box: Transform3D = goalie.global_transform * KeeperGear.box(_keeper.skeleton, KeeperGear.Part.BLADE)
	var blade_vel: Vector3 = Vector3.ZERO if _blade_was == Vector3.INF else (box.origin - _blade_was) / maxf(delta, 1e-4)
	_blade_was = box.origin
	if save.returning():
		return
	var carrier: Skater = puck.get_carrier()
	if _poking and carrier != null and (team_id == -1 or carrier.get_team_id() != team_id) and _on_blade(box):
		puck.apply_goalie_poke_check(box.origin, blade_vel)
		save.release()
		return
	# A clear goes off as the blade comes onto the puck, a tick's travel early:
	# the sweep sends it, not the blade's box arriving on it.
	if _clearing and carrier == null and not puck.pickup_locked \
			and _on_blade(box, save.blocker_speed_m_s * delta):
		puck.apply_goalie_clear(goalie, _net.basis * Vector3(clear.way.x, 0.0, clear.way.y) * KeeperClear.SPEED_M_S)
		save.release()
		return
	if save.hand_there():
		save.release()


# The puck within the blade's box at `box` (the rink), grown by the puck's
# radius, POKE_CONTACT_M and `ahead`.
func _on_blade(box: Transform3D, ahead: float = 0.0) -> bool:
	var on: Vector3 = (box.affine_inverse() * puck.global_position).abs()
	var near: Vector3 = KeeperGear.half_extents(KeeperGear.Part.BLADE) \
			+ Vector3.ONE * (GameRules.PUCK_COLLISION_RADIUS + POKE_CONTACT_M + ahead)
	return on.x <= near.x and on.y <= near.y and on.z <= near.z


# A puck he is going down to cover that his pads come down on: smothered under
# them where it lies, dead and covered for the whistle as under the glove,
# rather than kicked away by the pads landing.
func _smother(in_net: Vector3) -> void:
	if not _covering:
		return
	var mine: Vector3 = Basis(Vector3.UP, motor.yaw).inverse() * (in_net - Vector3(motor.x, 0.0, motor.z))
	if KeeperCover.under_pads(_keeper.skeleton, mine):
		_covering = false
		_secure_where_it_lies()


# His velocity from where the node was a tick ago, and his acceleration in his
# own frame from it, which his jersey's tail swings to.
func _measure_motion(was: Vector3, delta: float) -> void:
	_velocity_x = (goalie.global_position.x - was.x) / maxf(delta, 1e-4)
	_velocity_z = (goalie.global_position.z - was.z) / maxf(delta, 1e-4)
	var velocity := Vector3(_velocity_x, 0.0, _velocity_z)
	_keeper.acceleration = _keeper.global_basis.orthonormalized().inverse() \
			* (velocity - _last_velocity) / maxf(delta, 1e-4)
	_last_velocity = velocity


# His look at the play: the carrier's body moving it, or the loose puck's own
# motion, and whether a body hides it from his eyes. A shot's flight reaches
# the brain no sooner than his legs read it, and by then the brain is resting
# on the save. `flight` is the loose puck's velocity in the net's frame.
func _read_play(delta: float, in_net: Vector3, flight: Vector3) -> void:
	var carrier: Skater = puck.get_carrier()
	var moving: Vector3 = _net.basis.inverse() * carrier.velocity if carrier != null else flight
	var holder: Vector2 = KeeperPlayRead.NO_CARRIER
	if carrier != null:
		var body: Vector3 = _net.affine_inverse() * carrier.global_position
		holder = Vector2(body.x, body.z)
	# A wind-up shows as the opposing carrier holding the puck on his blade for
	# a shot: the wrister's address, the slapper's charge, the one-timer's.
	var theirs: bool = carrier != null and (team_id == -1 or carrier.get_team_id() != team_id)
	if carrier != null:
		_ours_last = not theirs
		_played_from_m = -in_net.z
	var winding: bool = theirs and SkaterStateMachine.state_pins_puck(carrier.current_shot_state)
	play.eyes = Vector2(motor.x, motor.z)
	play.step(delta, Vector2(in_net.x, in_net.z), Vector2(moving.x, moving.z), winding, holder, theirs,
			_puck_hidden())


# Whether a skater stands between the puck and his eyes, where his mask is.
func _puck_hidden() -> bool:
	_ensure_view()
	if _view.screeners.is_empty():
		return false
	_screen_cfg.eye_height = goalie.get_mask_world_position().y - goalie.global_position.y
	return GoalieScreenRules.hidden_by(goalie.global_position, puck.global_position, _view.screeners,
			_screen_cfg) >= 0


# Who an opposing carrier could pass to, through which lanes; and which of
# them a puck he sees loose goes to.
func _read_receivers() -> void:
	_attackers.clear()
	_defenders.clear()
	_read_opponents()
	var to_net: Transform3D = _net.affine_inverse()
	brain.bodies.clear()
	for at: Vector3 in _view.screeners:
		brain.bodies.append(to_net * at)
	var carrier: Skater = puck.get_carrier()
	if carrier != null and (team_id == -1 or carrier.get_team_id() != team_id):
		for at: Vector3 in _view.off_puck_opponents:
			var mine: Vector3 = to_net * at
			_attackers.append(Vector2(mine.x, mine.z))
		for at: Vector3 in _view.teammates:
			var mine: Vector3 = to_net * at
			_defenders.append(Vector2(mine.x, mine.z))
	play.read_receivers(_attackers, _defenders)
	play.read_pass(_opponents, _view.opponent_one_timer_loaded)
	brain.opponents = _opponents


# Once his legs have read a shot on net, the save, the brain resting until it
# is over. A save under way goes on until it is there, and he lets it go once
# it is and the shot is over: at once for a puck that hit him, which he feels,
# as goalies are taught to start their recovery the moment it does; his leg
# read after it for one that went by him (past, off the iron or boards,
# stopped), which he has to see. So one made too late is still seen made. A shot over before he has
# read it at all he answers once he has: the save for the flight he saw leave
# the stick, however late. One chosen where he could not go down (mid-slide)
# is chosen again once he can, while the puck is still coming. One with time to
# spare he first skates onto the line of (`KeeperSave.square_up_spot`).
func _save_the_shot() -> void:
	if trip.active() and motor.z > 0.0:
		# Behind his net there is no save to make; he is on his way back already.
		if read.reading():
			_end_save()
		return
	if not read.reading():
		_squaring = false
		return
	if puck.get_carrier() != null:
		_end_save()
		return
	if trip.active() and read.legs_read() and read.on_net():
		trip.reset()
	if _over_at < 0.0 and (read.time_to_line() == INF or (_chosen and read.age > _chosen_at + save.impact_s)):
		_over_at = read.age
	if _chosen:
		if not save.lows_open and _over_at < 0.0 and (motor.can_save(false) or motor.can_save(true)):
			_choose()
			return
		# A puck off him he feels at once; one by him he has to see.
		var noticed: float = 0.0 if _felt else read.leg_delay_s
		if _over_at >= 0.0 and read.age >= maxf(_over_at, _chosen_at + save.ready_s) + noticed:
			_end_save()
		return
	if not read.legs_read():
		return
	if _over_at >= 0.0:
		read.rewind()
	if not read.on_net():
		read.stop()
		return
	if _square_up():
		return
	_chosen = true
	_choose()


# Onto the line of a shot with time to spare, on his feet, square to it; false
# once there, or once there is no time left to move before he sets.
func _square_up() -> bool:
	_squaring = false
	if motor.rest != KeeperRoute.Rest.FEET or motor.drops():
		return false
	var spot: Vector2 = KeeperSave.square_up_spot(read, motor, save.drop_s * motor.fall)
	if spot == Vector2.INF:
		return false
	_squaring = true
	motor.go_to(spot, KeeperPositioning.facing(spot, Vector2(read.at.x, read.at.z)), KeeperRoute.Rest.FEET,
			Vector2.ZERO, true)
	return true


func _choose() -> void:
	_chosen_at = read.age
	save.choose(read, motor, _keeper.skeleton.mirrored)
	if save.low != KeeperSaveMove.Low.NONE:
		motor.save(save.low, save.low_side)
	elif motor.rest == KeeperRoute.Rest.FEET and not motor.drops():
		# Set for it where he is: the hand was aimed from here.
		motor.go_to(Vector2(motor.x, motor.z), motor.route.facing)


func _end_save() -> void:
	read.stop()
	_squaring = false
	_chosen = false
	_chosen_at = -1.0
	_over_at = -1.0
	_felt = false
	save.release()
	motor.end_save()


func _read_opponents() -> void:
	_opponents.clear()
	_ensure_view()
	var to_net: Transform3D = _net.affine_inverse()
	for at: Vector3 in _view.opponents:
		var mine: Vector3 = to_net * at
		_opponents.append(Vector2(mine.x, mine.z))


# A puck at his feet (`in_net`) an opponent gets to before his glove would
# land on it (`cover_s` from now) cleared to the corner with his stick, if the
# blade gets there first (KeeperClear); set on his feet or down. Only his
# stick: he stays where he is, as at his feet.
func _clear(in_net: Vector3, cover_s: float) -> bool:
	if not (motor.can_save(false) or motor.can_save(true)):
		return false
	_read_opponents()
	if not clear.plan(Vector2(in_net.x, in_net.z), motor, _keeper.skeleton.mirrored, _opponents, play.delay_s,
			save.blocker_speed_m_s, cover_s):
		return false
	save.poke(clear.target, clear.blade_yaw)
	_clearing = true
	_fetching = false
	_blade_was = Vector3.INF
	return true


# A loose puck he can reach, with no shot to save: down over it and the glove
# onto it, the glove following it as it slides; secured once the glove is on
# it with the puck under it. Until then it is live. A puck at his feet he plays
# where he is, nothing more asked of his skates, and once he has gone down on
# it he stays at it while it is there, through a moment out of the glove's
# reach; one poked away from his feet, or out of reach for longer, ends the
# cover.
func _cover_the_puck(delta: float, in_net: Vector3) -> void:
	if trip.active():
		_at_feet = false
		return
	var v: Vector3 = _net.basis.inverse() * puck.get_puck_velocity()
	var loose: bool = _holding < 0.0 and not read.reading() and puck.get_carrier() == null and not puck.pickup_locked
	var was_at_feet: bool = _at_feet
	_at_feet = loose and KeeperCover.at_feet(in_net, v, motor)
	if _clearing:
		return
	if _at_feet and not was_at_feet and not _covering:
		_fetching = false
		# Asked to be where he is: a pivot stops where it has turned to, a
		# glide on its spot. Sealed on a post he already is.
		if motor.rest != KeeperRoute.Rest.POST:
			motor.go_to(Vector2(motor.x, motor.z), motor.yaw, motor.rest)
	# Skating to one further off, he stops on his spot before he goes down on it.
	var coverable: bool = loose and (_at_feet or _covering or not _fetching or motor.is_idle()) \
			and cover.plan(in_net, v, motor, _keeper.skeleton.mirrored)
	# One he can cover is weighed against the clear once, as the cover would
	# start; one out of the glove's reach at the planner's rate, the drop the
	# least a cover of it would take.
	if _at_feet and not _covering and not _poking and (coverable or _ticks % PLANNER_EVERY == 0) \
			and _clear(in_net, cover.land_s if coverable else motor.save_move.drop_s):
		return
	if not coverable:
		_out_of_reach_s += delta
		if _covering and (not _at_feet or _out_of_reach_s > COVER_GRACE_S):
			_covering = false
			save.release()
			motor.end_save()
		return
	_out_of_reach_s = 0.0
	if not _covering:
		_covering = true
		if motor.can_save(false):
			motor.save(KeeperSaveMove.Low.BUTTERFLY, signf(cover.target.x))
	save.cover(cover.target, cover.lean, cover.toward, cover.fingers)
	if save.hand_there() and _glove_on_puck():
		_covering = false
		_secure_where_it_lies()


# A puck at his feet out of his glove's reach: one ahead of him stepped up to,
# stopping short of it (KeeperFetch); one beside or behind him turned to on his
# feet, toward it but short of facing it, as far as brings it into reach, up
# off his knees first.
func _play_at_feet(in_net: Vector3) -> void:
	var bearing: float = wrapf(KeeperPositioning.facing(Vector2(motor.x, motor.z), Vector2(in_net.x, in_net.z))
			- motor.yaw, -PI, PI)
	if absf(bearing) <= STEP_UP_RAD:
		_fetch_the_puck(in_net)
		return
	_fetching = false
	if not motor.is_idle():
		return
	if motor.rest != KeeperRoute.Rest.FEET:
		motor.go_to(Vector2(motor.x, motor.z), motor.yaw)
		return
	var v: Vector3 = _net.basis.inverse() * puck.get_puck_velocity()
	var was: float = motor.yaw
	for turn: float in COVER_TURNS_RAD:
		if turn > absf(bearing) - BLADE_CLEAR_RAD:
			break
		motor.yaw = wrapf(was + signf(bearing) * turn, -PI, PI)
		var reaches: bool = cover.plan(in_net, v, motor, _keeper.skeleton.mirrored)
		var to: float = motor.yaw
		motor.yaw = was
		if reaches:
			motor.go_to(Vector2(motor.x, motor.z), to)
			return


# A loose puck in front of him that he has to be the one to get: skated to,
# square to it, until it is in his reach to cover (KeeperFetch).
func _fetch_the_puck(in_net: Vector3) -> void:
	var v: Vector3 = _net.basis.inverse() * puck.get_puck_velocity()
	_fetching = not read.reading() and not brain.crossing and puck.get_carrier() == null and not puck.pickup_locked \
			and fetch.plan(Vector2(in_net.x, in_net.z), Vector2(v.x, v.z), motor, _opponents, _ours_skating.at,
					play.delay_s, _fetching)
	if _fetching:
		motor.go_to(fetch.spot, fetch.facing, KeeperRoute.Rest.FEET, Vector2.ZERO, true, fetch.stride)


# The puck under the glove's palm, across the ice and no higher than the glove.
func _glove_on_puck() -> bool:
	var glove: Vector3 = goalie.get_glove_world_position()
	var at: Vector3 = puck.global_position
	return Vector2(glove.x - at.x, glove.z - at.z).length() <= KeeperCover.PIN_M \
			and at.y <= glove.y + KeeperGear.half_extents(KeeperGear.Part.GLOVE).y


# The node on him, his body posed with the save's hand over it and his eyes on
# the puck, and his gear's save boxes on it, where it moved.
func _place_body() -> void:
	var dt: float = get_physics_process_delta_time()
	motor.pose(_keeper_pose)
	save.step(dt, read.legs_read(), _keeper_pose)
	save.overlay(_keeper_pose)
	look.step(dt, _keeper_pose, _in_his_space(puck.global_position))
	_place_on_motor()


# The node where his motor has him, his body posed from his pose and his boxes
# on it.
func _place_on_motor() -> void:
	goalie.global_transform = _net * Transform3D(Basis(Vector3.UP, motor.yaw), Vector3(motor.x, 0.0, motor.z))
	_report_state()
	_seat(_keeper_pose)


# The posts are solid to him (KeeperIron): run onto one, he is moved back off
# it, the move under way with him; a hand or his stick in one is moved off it
# by itself and he is solved again. He comes off a post on the side he came
# onto it from, `came_from`, where he was before this tick's move.
func _stop_on_the_iron(came_from: Vector2) -> void:
	motor.post.iron.mirrored = _keeper.skeleton.mirrored
	var push := Vector2.ZERO
	if motor.meets_the_posts():
		push = _out_of_the_iron(came_from)
		if push != Vector2.ZERO and motor.pad_out.share > 0.0 and _fold_the_pad(came_from):
			push = Vector2.ZERO
	var was := Vector2(motor.x, motor.z)
	motor.shove(push)
	if was != Vector2(motor.x, motor.z):
		goalie.global_transform = _net * Transform3D(Basis(Vector3.UP, motor.yaw), Vector3(motor.x, 0.0, motor.z))
		_report_state()
	for _round: int in LIMB_ROUNDS:
		if not KeeperIron.limbs_off(_keeper_pose, _keeper.skeleton, _seat_boxes, Vector2(motor.x, motor.z), motor.yaw):
			break
		_seat(_keeper_pose)


func _out_of_the_iron(came_from: Vector2) -> Vector2:
	return KeeperIron.out(_seat_boxes, Vector2(motor.x, motor.z), motor.yaw, false, KeeperIron.PARTS, false,
			motor.off_a_post_toward(came_from))


# The pad he has out, run onto a post, folded back under him by as much as
# takes it off the iron, his body going on to his spot behind it. False, the
# pad left as it was, where folding it does not clear him: his body is on the
# post, and stops there.
func _fold_the_pad(came_from: Vector2) -> bool:
	var was: float = motor.pad_out.share
	_pose_with_pad(0.0)
	if _out_of_the_iron(came_from) != Vector2.ZERO:
		_pose_with_pad(was)
		return false
	var clears: float = 0.0
	var meets: float = was
	for _round: int in PAD_FOLD_ROUNDS:
		var share: float = 0.5 * (clears + meets)
		_pose_with_pad(share)
		if _out_of_the_iron(came_from) == Vector2.ZERO:
			clears = share
		else:
			meets = share
	_pose_with_pad(clears)
	return true


# This tick's body again, with the pad out `share`.
func _pose_with_pad(share: float) -> void:
	motor.pad_out.share = share
	motor.pose(_keeper_pose)
	save.overlay(_keeper_pose)
	look.step(0.0, _keeper_pose, _in_his_space(puck.global_position))
	_seat(_keeper_pose)


# `at` in the rink, in his authored space (KeeperPose's): from where the motor
# has him, turned his way, reflected for a right-catcher.
func _in_his_space(at: Vector3) -> Vector3:
	var mine: Vector3 = Basis(Vector3.UP, motor.yaw).inverse() * (_net.affine_inverse() * at - Vector3(motor.x, 0.0, motor.z))
	if _keeper.skeleton.mirrored:
		mine.x = -mine.x
	return mine


# His body posed from `p`, and his gear's save boxes on it where it moved.
func _seat(p: KeeperPose) -> void:
	if not _keeper.apply_pose(p):
		return
	KeeperGear.boxes(_keeper.skeleton, _seat_boxes)
	for part: int in KeeperGear.PART_COUNT:
		if not seat_places_only or goalie.places_save_box(part):
			goalie.seat_save_box(part, _seat_boxes[part])


# On a client, the snapshots' poses blended as their roots are
# (GoalieController._interpolate_and_apply).
func _lerp_goalie_state(from_s: GoalieNetworkState, to_s: GoalieNetworkState, t: float) -> GoalieNetworkState:
	var r: GoalieNetworkState = super._lerp_goalie_state(from_s, to_s, t)
	r.pose.blend(from_s.pose, to_s.pose, t)
	return r


func _apply_interpolated(s: GoalieNetworkState) -> void:
	_restep_ease.note_drawn(s, Engine.get_physics_frames())
	_current_x = s.position_x
	_follow(s)


func apply_replay_state(state: GoalieNetworkState, _delta: float) -> void:
	_follow(state)


# Him as a snapshot has him: the node where it was, his body posed from it and
# his gear's save boxes on that body, so the puck meets what the host's met.
func _follow(s: GoalieNetworkState) -> void:
	_sm.current = s.state_enum as GoalieStateMachine.State
	_keeper.holds_in_glove = GoalieStateMachine.holds_in_glove(_sm.current)
	goalie.set_goalie_position(s.position_x, s.position_z)
	goalie.set_goalie_rotation_y(s.rotation_y)
	_seat(s.pose)


# Where he stands as the shot log and the bots read him: his stance as the
# wire's, his lateral x and his challenge radius.
func _report_state() -> void:
	_sm.current = _stance()
	_keeper.holds_in_glove = GoalieStateMachine.holds_in_glove(_sm.current)
	_current_x = goalie.global_position.x
	_current_depth = Vector2(goalie.global_position.x - _goal_center_x,
			goalie.global_position.z - _goal_line_z).length()


func is_butterfly() -> bool:
	return motor.rest != KeeperRoute.Rest.FEET or motor.down_in_a_save()


func reset_to_crease() -> void:
	if puck != null:
		puck.motion_pinned = false
	_place_in_crease()


# Set in his crease, his stance's five-hole open between the pads.
func snap_to_standing_pose(_open_five_hole: bool = false) -> void:
	reset_to_crease()


func fill_state(s: GoalieNetworkState) -> void:
	super.fill_state(s)
	s.state_enum = _stance() as int
	s.pose.copy_from(_keeper_pose)


# His whole sim state on the wire (KeeperWire): every collaborator that steps,
# then his own flags and clocks. What is left off is the tier's, his world, and
# the scratch a tick writes before it reads (test_keeper_wire_set.gd holds the set).
func wire(w: KeeperWire) -> void:
	motor.wire(w)
	brain.wire(w)
	play.wire(w)
	read.wire(w)
	save.wire(w)
	look.wire(w)
	clear.wire(w)
	trip.wire(w)
	w.pose(_keeper_pose)
	_ticks = w.s8(_ticks % PLANNER_EVERY)
	_holding = w.s32(_holding, KeeperWire.MS)
	_chosen = w.bit(_chosen)
	_covering = w.bit(_covering)
	_fetching = w.bit(_fetching)
	_at_feet = w.bit(_at_feet)
	_out_of_reach_s = w.s32(_out_of_reach_s, KeeperWire.MS)
	_squaring = w.bit(_squaring)
	_chosen_at = w.s32(_chosen_at, KeeperWire.MS)
	_over_at = w.s32(_over_at, KeeperWire.MS)
	_felt = w.bit(_felt)
	_chest_held = w.v3_16(_chest_held, KeeperWire.MM)
	_smothered_at = w.v3_32(_smothered_at, KeeperWire.MM)
	_poking = w.bit(_poking)
	_clearing = w.bit(_clearing)
	_blade_was = w.v3_32(_blade_was, KeeperWire.MM)
	_ours_last = w.bit(_ours_last)
	_played_from_m = w.s32(_played_from_m, KeeperWire.MM)
	_icing = w.bit(_icing)
	# His tier, which no field above carries: a keeper rebuilt from the blob
	# plays the host's.
	var tier: int = w.s8(_profile.tier)
	if w.reading and tier >= 0 and tier != _profile.tier:
		apply_skill_profile(GoalieSkillProfile.for_difficulty(tier))


# His state onto the end of `out` as one blob, his own snapped to what it
# decodes to, and the node and his boxes placed on that.
func append_wire_state(out: PackedByteArray) -> void:
	_wire.begin_write(out)
	wire(_wire)
	_wire.finish_write()
	_place_on_motor()


# Him rebuilt from a blob `append_wire_state` wrote, placed on it; false when
# it is not one (and him then part-written).
func apply_wire_state(blob: PackedByteArray) -> bool:
	if not _wire.begin_read(blob):
		return false
	wire(_wire)
	var whole: bool = _wire.finish_read()
	_place_on_motor()
	return whole


# His rest as the wire's stances, for the bots' read of him and for whether his
# trapper is drawn shut: down in a low save that rests him there as in the
# butterfly.
func _stance() -> GoalieStateMachine.State:
	if _in_glove():
		return GoalieStateMachine.State.CATCHING_DOWN if is_butterfly() else GoalieStateMachine.State.CATCHING
	if motor.rest == KeeperRoute.Rest.FEET and motor.down_in_a_save():
		return GoalieStateMachine.State.BUTTERFLY
	match motor.rest:
		KeeperRoute.Rest.DOWN:
			return GoalieStateMachine.State.BUTTERFLY
		KeeperRoute.Rest.POST:
			return GoalieStateMachine.State.RVH_LEFT if motor.post.side < 0.0 \
					else GoalieStateMachine.State.RVH_RIGHT
	return GoalieStateMachine.State.READY


# A release is read from the tick it is fired on, a remote shooter's too: that
# tick is the one his own client drew it on (Scripts/networking/CLAUDE.md, shot
# lag compensation).
func _on_puck_released() -> void:
	_launch = puck.get_release_velocity()
	_end_save()
	read.start(play.primed(), 0.0, screen_delay_for(_launch), _across_m_s())


# How fast he is going across the puck's line.
func _across_m_s() -> float:
	var at: Vector3 = _net.affine_inverse() * puck.global_position
	var line := Vector2(at.x - motor.x, at.z - motor.z).normalized()
	return absf(motor.moving().cross(line))


# A tip or a deflection: a new shot to read from the start.
func _on_puck_touched_loose(skater: Skater) -> void:
	_ours_last = team_id != -1 and skater != null and skater.get_team_id() == team_id
	_played_from_m = -(_net.affine_inverse() * puck.global_position).z
	if read.reading():
		_end_save()
		read.start(false, 0.0, screen_delay_for(puck.get_puck_velocity()), _across_m_s())


# The puck off the boards, a post or the net: the shot is over.
func _on_reaction_resolved() -> void:
	if read.reading() and _over_at < 0.0:
		_over_at = read.age


func _on_puck_contact(contacted: Goalie) -> void:
	if contacted == goalie:
		_last_save_time = SimClock.now_s()
		if read.reading():
			_felt = true
			if _over_at < 0.0:
				_over_at = read.age


# Goalie.chest_contact: a contact on his chest's save part, given the puck's
# incoming velocity, the contact point and normal, the struck part's velocity
# and the shared rule's result, which it rewrites. Caught at the logo when his
# arms close on it before it comes off him (KeeperChestTrap); anywhere
# else, or too hard for that, it comes off the foam as any rebound does rather
# than dying on him whatever its pace.
func _chest_contact(incoming: Vector3, point: Vector3, normal: Vector3, surface: Vector3,
		result: GoalieSaveRules.ContactResult) -> void:
	if not result.trapped:
		return
	result.trapped = false
	var mine: Vector3 = goalie.global_transform.affine_inverse() * point
	var reach_s: float = minf(goalie.get_glove_world_position().distance_to(point) / save.glove_speed_m_s,
			goalie.get_blocker_world_position().distance_to(point) / save.blocker_speed_m_s)
	if KeeperChestTrap.at_logo(_keeper.skeleton, mine) and KeeperChestTrap.closes_on((surface - incoming).dot(normal), reach_s):
		result.velocity = Vector3.ZERO
		result.caught = true
		_chest_held = KeeperGear.box(_keeper.skeleton, KeeperGear.Part.CHEST).affine_inverse() * mine
		return
	result.velocity = GoalieSaveRules.rebound_velocity(incoming, GoalieSaveRules.SavePart.CHEST, normal, surface)


# Caught: in the glove, or held to his chest with the glove come over it; and
# covered for the whistle.
func _on_puck_caught(contacted: Goalie) -> void:
	if contacted != goalie or not is_server or _holding >= 0.0:
		_chest_held = Vector3.INF
		return
	if puck.pickup_locked or puck.get_carrier() != null:
		_chest_held = Vector3.INF
		return
	_secure()
	if _chest_held != Vector3.INF:
		var chest: Transform3D = KeeperGear.box(_keeper.skeleton, KeeperGear.Part.CHEST)
		var over: Vector3 = chest * _chest_held - chest.basis.z.normalized() * KeeperChestTrap.GLOVE_OFF_CHEST_M
		if _keeper.skeleton.mirrored:
			over.x = -over.x
		save.trap(over)


# Whether he holds a puck he caught in his glove.
func _in_glove() -> bool:
	return _holding >= 0.0 and _chest_held == Vector3.INF and _smothered_at == Vector3.INF


# Where the puck he holds belongs: in his glove's pocket, on his chest where it
# was caught, or on the ice where he smothered it.
func _held_at() -> Vector3:
	if _smothered_at != Vector3.INF:
		return _smothered_at
	if _chest_held == Vector3.INF:
		return goalie.global_transform * (KeeperGear.box(_keeper.skeleton, KeeperGear.Part.GLOVE) * KeeperGear.GLOVE_POCKET)
	return goalie.global_transform * (KeeperGear.box(_keeper.skeleton, KeeperGear.Part.CHEST) * _chest_held)


# A puck on the ice under his glove or his pads, held there.
func _secure_where_it_lies() -> void:
	_smothered_at = puck.global_position
	_secure()


# Held, dead, and covered for the whistle, him frozen where he holds it.
func _secure() -> void:
	_holding = 0.0
	motor.freeze()
	puck.pickup_locked = true
	puck.motion_pinned = true
	puck.set_puck_velocity(Vector3.ZERO)
	puck_covered.emit(team_id)


# Held in the glove or to his chest; with no whistle for it, set down and swept
# out from his glove side, away from his net (KeeperCover.play_out_way).
func _hold_catch(delta: float) -> void:
	var at_rest: Vector3 = _held_at()
	puck.set_puck_position(puck.global_position.move_toward(at_rest, INTO_POCKET_M_S * delta) if _in_glove() else at_rest)
	_holding += delta
	if _holding < CATCH_HOLD_S:
		return
	_holding = -1.0
	_chest_held = Vector3.INF
	_smothered_at = Vector3.INF
	var glove_side: float = 1.0 if _keeper.skeleton.mirrored else -1.0
	var way: Vector2 = KeeperCover.play_out_way(motor.yaw, glove_side)
	var at: Vector2 = KeeperCover.set_down_at(Vector2(motor.x, motor.z), way)
	var out: Vector3 = _net * Vector3(at.x, 0.0, at.y)
	puck.set_puck_position(Vector3(out.x, puck.ice_height, out.z))
	puck.set_puck_velocity(_net.basis * Vector3(way.x, 0.0, way.y) * KeeperCover.PLAY_OUT_M_S)
	puck.motion_pinned = false
	puck.pickup_locked = false
	motor.thaw()
	save.release()
	motor.end_save()
