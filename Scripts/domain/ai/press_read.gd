class_name AIPressRead
extends RefCounted

# When a bot's press is worth its commit, read from what the bot can see. The
# pair's motion is the one both bodies' movement steps would lay (PressRules, on
# the league body scaled by each build's caps), against the man as he stands
# now: his facing, whether he is engaged, his brake, stagger and intent (not a
# planted shot state, which the domain does not name; a planted screener reads
# as standing on his own edges). The push runs along the
# contact normal, from the presser through the man, so a press clears a screen
# only from the side that moves him off the sightline. Pure/static, no
# allocation.

# A press is priced over this long: about a point shot's wind-up and flight, the
# time the screen it clears has to be gone by. A starting value.
const READ_S: float = 1.0
# A man this close (body edge to body edge, m) is leaned on, not skated to: the
# step that closes it is the press's first stride.
const STEP_IN_M: float = 0.3

static var _league: SkaterMovementRules.MovementConfig = SkaterMovementRules.league_config()
static var _check_cfg := BodyCheckRules.Config.new()


# Body edge to body edge (m) between two bodies of the bots' body radius
# (GameRules.OFFSIDE_LINE_SLACK, the radius every bot read touches at).
static func gap_m(a: Vector3, b: Vector3) -> float:
	return Vector2(b.x - a.x, b.z - a.z).length() - 2.0 * GameRules.OFFSIDE_LINE_SLACK


# How far (m) a committed press from `me` (driving straight at him, chest-on,
# at the build's thrust) moves `man` along the normal in READ_S; `*_caps` null
# reads a league body. Never negative: a press he holds moves him nowhere. With
# his drive in hand (CheckDriveRules) the press opens with a shove, which
# staggers the man and breaks his set.
static func displacement_m(me: SkaterNetworkState, my_caps: AISkaterCaps,
		man: SkaterNetworkState, man_caps: AISkaterCaps) -> float:
	var d := Vector2(man.position.x - me.position.x, man.position.z - me.position.z)
	if d.length_squared() < 0.0001:
		return 0.0
	var n: Vector2 = d.normalized()
	var shove_s: float = 0.0
	if me.check_drive_phase == CheckDriveRules.Phase.IDLE:
		shove_s = BodyCheckRules.stagger_seconds_from_impulse(CheckDriveRules.kick_dv(
				_thrust(my_caps), my_caps.weight if my_caps != null else 1.0,
				man_caps.weight if man_caps != null else 1.0), _check_cfg)
	var a: float = pair_accel(me, my_caps, SkaterMovementRules.Posture.COMMIT, n, n, man,
			man_caps, shove_s)
	return PressRules.displacement(a, READ_S)


# The pair's acceleration (m/s²) as a press starts, along the normal from `me`
# toward `man` (positive moves him back), with `me` skating `intent` in
# `posture` facing `my_facing`, against the man as he stands now, staggered for
# at least `man_stagger_s`. Zero when neither body drives into the other.
static func pair_accel(me: SkaterNetworkState, my_caps: AISkaterCaps, posture: int,
		intent: Vector2, my_facing: Vector2, man: SkaterNetworkState,
		man_caps: AISkaterCaps, man_stagger_s: float = 0.0) -> float:
	var d := Vector2(man.position.x - me.position.x, man.position.z - me.position.z)
	if d.length_squared() < 0.0001:
		return 0.0
	var n: Vector2 = d.normalized()
	var my_mass: float = my_caps.weight if my_caps != null else 1.0
	var man_mass: float = man_caps.weight if man_caps != null else 1.0
	var drive_me: float = PressRules.drive(_league, _thrust(my_caps), posture, false, false,
			BodyCheckRules.thrust_mult(me.stagger_timer, _check_cfg), my_facing, intent, n, 0.0)
	var hold_me: float = PressRules.hold(_league, _hold_decel(my_caps), posture, false, false,
			BodyCheckRules.grip_mult(me.stagger_timer, _check_cfg), my_facing, n, 0.0)
	var man_posture: int = SkaterMovementRules.posture_of(man.stance_active, man.hit_committed)
	var man_stagger: float = maxf(man.stagger_timer, man_stagger_s)
	var drive_man: float = PressRules.drive(_league, _thrust(man_caps), man_posture,
			man.brake_intent, false, BodyCheckRules.thrust_mult(man_stagger, _check_cfg),
			man.facing, man.move_intent, -n, 0.0)
	var hold_man: float = PressRules.hold(_league, _hold_decel(man_caps), man_posture,
			man.brake_intent, false,
			BodyCheckRules.grip_mult(man_stagger, _check_cfg), man.facing, n, 0.0)
	if not PressRules.pressing(drive_me, drive_man):
		return 0.0
	return PressRules.pair_accel(my_mass, drive_me, hold_me, man_mass, drive_man, hold_man,
			0.0, READ_S)


# The grip (m/s², on the man's mass) the lean from `holder` lays on `man`
# (PressRules.grip_force, both leans from rest): `holder` in `holder_posture`
# skating `holder_intent` facing `holder_facing`, the man skating `man_intent`,
# engaged or not, each as staggered as he stands. Zero when nothing grips.
static func grip_m_s2(holder: SkaterNetworkState, holder_caps: AISkaterCaps, holder_posture: int,
		holder_intent: Vector2, holder_facing: Vector2, man: SkaterNetworkState,
		man_caps: AISkaterCaps, man_intent: Vector2, man_engaged: bool) -> float:
	var d := Vector2(man.position.x - holder.position.x, man.position.z - holder.position.z)
	if d.length_squared() < 0.0001:
		return 0.0
	var n: Vector2 = d.normalized()
	var holder_mass: float = holder_caps.weight if holder_caps != null else 1.0
	var man_mass: float = man_caps.weight if man_caps != null else 1.0
	var lean: float = PressRules.drive(_league, _thrust(holder_caps), holder_posture, false, false,
			BodyCheckRules.thrust_mult(holder.stagger_timer, _check_cfg), holder_facing,
			holder_intent, n, 0.0)
	var man_posture: int = SkaterMovementRules.posture_of(man.stance_active, man_engaged)
	var back: float = PressRules.drive(_league, _thrust(man_caps), man_posture, man.brake_intent,
			false, BodyCheckRules.thrust_mult(man.stagger_timer, _check_cfg), man.facing,
			man_intent, -n, 0.0)
	return PressRules.grip_force(holder_mass, lean,
			holder_posture == SkaterMovementRules.Posture.COMMIT, man_mass, back, man_engaged,
			holder.stagger_timer > 0.0 or man.stagger_timer > 0.0) / man_mass


# How much of a full stride (0..1) `man`, skating `man_intent`, puts across
# `holder` or away from him: what of it is not into the holder. Zero braking.
static func leaving_share(holder: SkaterNetworkState, man: SkaterNetworkState,
		man_intent: Vector2) -> float:
	var d := Vector2(holder.position.x - man.position.x, holder.position.z - man.position.z)
	if d.length_squared() < 0.0001 or man.brake_intent:
		return 0.0
	return _stride_off(d.normalized(), man_intent).length()


# How much of a full stride (0..1) `man` puts off `holder` toward `point`: the
# part of his leaving that takes him there. Zero braking, or leaving the other
# way.
static func leaving_toward(holder: SkaterNetworkState, man: SkaterNetworkState,
		man_intent: Vector2, point: Vector3) -> float:
	var d := Vector2(holder.position.x - man.position.x, holder.position.z - man.position.z)
	var to_point := Vector2(point.x - man.position.x, point.z - man.position.z)
	if d.length_squared() < 0.0001 or to_point.length_squared() < 0.0001 or man.brake_intent:
		return 0.0
	return maxf(_stride_off(d.normalized(), man_intent).dot(to_point.normalized()), 0.0)


# The stride `man_intent` less what of it goes into the holder, `to_holder`
# (unit) away.
static func _stride_off(to_holder: Vector2, man_intent: Vector2) -> Vector2:
	var stride: Vector2 = man_intent.limit_length(1.0)
	return stride - to_holder * maxf(stride.dot(to_holder), 0.0)


# The acceleration (m/s², on the man's mass) a grip has to reach to keep `man`
# on `holder`: the stride he puts off him (leaving_share), on the share of the
# pair's mass the holder is (PressRules.grip_dv's shared velocity).
static func leaving_m_s2(holder: SkaterNetworkState, holder_caps: AISkaterCaps,
		man: SkaterNetworkState, man_caps: AISkaterCaps, man_intent: Vector2) -> float:
	var holder_mass: float = holder_caps.weight if holder_caps != null else 1.0
	var man_mass: float = man_caps.weight if man_caps != null else 1.0
	return leaving_share(holder, man, man_intent) * _thrust(man_caps) \
			* BodyCheckRules.thrust_mult(man.stagger_timer, _check_cfg) \
			* holder_mass / maxf(holder_mass + man_mass, 0.001)


static func _hold_decel(caps: AISkaterCaps) -> float:
	return caps.press_hold_decel if caps != null else GameRules.DEFAULT_SKATER_STOP_DECEL_M_S2


static func _thrust(caps: AISkaterCaps) -> float:
	return caps.max_accel if caps != null else GameRules.DEFAULT_SKATER_THRUST_M_S2
