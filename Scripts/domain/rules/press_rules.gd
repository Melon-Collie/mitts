class_name PressRules
extends RefCounted

# Two bodies pressed together: who gives ground (docs/net-front-battles-plan.md).
# A pressed pair moves as one body along the contact normal, driven by both
# bodies' strides and held by both bodies' edges, so each body's movement step
# lays the pair's acceleration along the normal in place of its own. Every input
# is replicated state (mass, posture, brake, intent, facing, stagger) and the
# rules are antisymmetric in the pair, so both bodies, on every machine and
# through reconcile, lay the same acceleration. All vectors are XZ; `n` points
# from the body asking toward the other.

# A press is a battle a body is in or out of: holding the check button (the
# COMMIT posture) engages it, and only an engaged body pushes with his whole
# stride or holds his ground. The loaded stance (Shift) is nothing here.

# An engaged body braking has set his edges against the push: the edges he
# holds with (`hold_decel`, PlayerAttributes.press_hold_mult) over a plain
# stop's. Sized for the ladder across builds (mass × thrust against mass × hold
# × this, where both rates fall with weight): an equal man's drive held on any
# skate, 170 lb never moving 235 lb, and 235 lb creeping 170 lb unless the
# light man is on Stability skates (test_press.gd).
const SET_ANCHOR: float = 1.14
# What edges that have broken loose hold of what set ones do, the way sliding
# friction is under static: a set man holds an equal drive, a sliding one is
# moved by it until he pushes back.
const LOOSE_SHARE: float = 0.6
# The pair speed (m/s) up to which edges are still set, and by which they are
# loose.
const SET_SPEED: float = 0.15
const LOOSE_SPEED: float = 0.45
# The stride an unengaged body drives into a man with, as a share: skating into
# him without putting the body into it slides off him, as an uncommitted bump
# transfers this share (Skater.hit_passive_transfer_mult).
const PASSIVE_DRIVE_SHARE: float = 0.3
# What an unengaged body's brake holds of a plain stop: a stop is not a stand.
const PASSIVE_BRAKE_SHARE: float = 0.3
# How hard a body pushes side-on to the man, over chest-on: the legs drive the
# way he faces.
const SIDE_ON_SHARE: float = 0.4
# A press moves a man no faster than this (m/s), a walking pace: the drive
# fades to nothing as the pair reaches it.
const MAX_SPEED_M_S: float = 1.5
# What the lean grips of the net push through the contact, as the most friction
# between the two bodies. Sliding off an equal man who is square on and leaning
# in takes half his push (the pair's reduced mass), so at 1 he holds through a
# slip to about 80 degrees off square and lets go side-on (SIDE_ON_SHARE), and a
# body skating in without the button (PASSIVE_DRIVE_SHARE) grips nothing anyway.
# A starting value.
const LEAN_GRIP: float = 1.0
# Discs this close count as touching: the resolver separates every overlap, so a
# pair pushing into each other sits just apart at the tick's start.
const CONTACT_SLACK_M: float = 0.02
# How long the lean holds a man pulling straight off it: the grip lets the pair
# part at the speed that opens the contact slack in this long, so a lean buys a
# beat and never a lock. A starting value.
const PART_HOLD_S: float = 1.0
const PART_LEAK_M_S: float = CONTACT_SLACK_M / PART_HOLD_S
# The slide across the contact the grip lets through: what carries a man round
# an equal one pushing straight on, and off his side, in a little under
# PART_HOLD_S. One who turns with him holds him near twice it. A starting value.
const SLIDE_LEAK_M_S: float = 0.75
# Below this pair speed (m/s) along the normal the pair is at rest, and the
# edges hold whatever they can.
const REST_SPEED: float = 0.01


# Whether two bodies `gap` apart (edge to edge, m) touch.
static func touching(gap: float) -> bool:
	return gap < CONTACT_SLACK_M


# The acceleration (m/s²) body X's legs push along `n` with: his whole stride
# engaged, the unengaged share otherwise, by how squarely he faces the man, the
# stagger's thrust penalty, and fading out as the pair nears a walking pace `u`
# along n. Signed: negative is skating away from the man, which is his own
# stride whole, whatever he holds and however he faces: nothing of it goes
# through the contact. Braking and planted bodies drive nothing. `thrust` is the
# build's base thrust (the config's is transient).
static func drive(cfg: SkaterMovementRules.MovementConfig, thrust: float, posture: int,
		braking: bool, planted: bool, stagger_thrust: float, facing: Vector2,
		intent: Vector2, n: Vector2, u: float) -> float:
	if braking or planted or intent.length_squared() <= cfg.move_deadzone * cfg.move_deadzone:
		return 0.0
	var share: float = 1.0 if posture == SkaterMovementRules.Posture.COMMIT \
			else PASSIVE_DRIVE_SHARE
	var along: float = minf(intent.length(), 1.0) * intent.normalized().dot(n)
	if along < 0.0:
		return thrust * stagger_thrust * along
	var square: float = lerpf(SIDE_ON_SHARE, 1.0, maxf(facing.dot(n) * signf(along), 0.0))
	var pace: float = 1.0
	if along * u > 0.0:
		pace = clampf(1.0 - absf(u) / MAX_SPEED_M_S, 0.0, 1.0)
	return thrust * share * stagger_thrust * square * pace * along


# The most (m/s²) body X's edges resist the pair's motion at `u` (m/s) with,
# of the `hold_decel` (m/s²) his build's edges hold a press at:
# engaged and braking, those edges set against the push (SET_ANCHOR), from
# any side, loose once the pair is sliding or while he is staggered
# (`stagger_grip` under 1); braking unengaged, or planted, a stop's share; else
# the glide's friction. `_facing` and `_n` are unread: a set man holds from any
# side.
static func hold(cfg: SkaterMovementRules.MovementConfig, hold_decel: float, posture: int,
		braking: bool, planted: bool, stagger_grip: float, _facing: Vector2, _n: Vector2, u: float) -> float:
	if braking and posture == SkaterMovementRules.Posture.COMMIT:
		var loose: float = smoothstep(SET_SPEED, LOOSE_SPEED, absf(u))
		if stagger_grip < 1.0:
			loose = 1.0
		return hold_decel * SET_ANCHOR * stagger_grip * lerpf(1.0, LOOSE_SHARE, loose)
	if planted:
		return hold_decel * stagger_grip
	if braking:
		return hold_decel * PASSIVE_BRAKE_SHARE * stagger_grip
	return cfg.friction + cfg.friction_drag * absf(u)


# How far (m) a press that starts the pair off at `accel` (m/s², pair_accel from
# rest) moves a man in `seconds`: the drive fades toward the walking pace, so
# the pair's speed runs up to it and the ground it covers falls short of
# ½·a·t² the longer it runs.
static func displacement(accel: float, seconds: float) -> float:
	if accel <= 0.0 or seconds <= 0.0:
		return 0.0
	var tau: float = MAX_SPEED_M_S / accel
	return MAX_SPEED_M_S * (seconds - tau * (1.0 - exp(-seconds / tau)))


# Whether the pair is pressed: their drives into each other (A's along n, B's
# along −n) add up to a push. Contact only pushes, so a pair neither body drives
# into moves as two; what holds them then is the lean's grip.
static func pressing(drive_a: float, drive_b: float) -> bool:
	return drive_a + drive_b > 0.0


# The most friction (mass × m/s²) the lean lays between a touching pair: the net
# of the two pushes through the contact (each body's drive into the other, an
# away stride counting nothing), and only an engaged body's on one who is not.
# So a man out of the battle is held by one leaning on him with the button
# down; engaging gets him out of the hold and into the press. `staggered` is
# either body's: a stagger breaks it, so a shove's kick parts them. Symmetric
# in the pair.
static func grip_force(mass_a: float, drive_a: float, engaged_a: bool,
		mass_b: float, drive_b: float, engaged_b: bool, staggered: bool) -> float:
	if staggered or engaged_a == engaged_b:
		return 0.0
	var net: float = mass_a * maxf(drive_a, 0.0) - mass_b * maxf(drive_b, 0.0)
	if (net > 0.0) != engaged_a:
		return 0.0
	return LEAN_GRIP * absf(net)


# The slide across the contact of `w`, A's velocity relative to B (XZ), with n
# from A toward B, that the grip holds: what is faster than SLIDE_LEAK_M_S.
static func across_part(w: Vector2, n: Vector2) -> Vector2:
	var across: Vector2 = w - n * w.dot(n)
	var speed: float = across.length()
	if speed <= SLIDE_LEAK_M_S:
		return Vector2.ZERO
	return across * ((speed - SLIDE_LEAK_M_S) / speed)


# The parting along the contact of `w` that the grip holds: what is faster than
# PART_LEAK_M_S. None for a pressed pair, whose motion along n is pair_accel's;
# closing is contact's, never the grip's.
static func parting_part(w: Vector2, n: Vector2, pressed: bool) -> Vector2:
	if pressed:
		return Vector2.ZERO
	return n * minf(w.dot(n) + PART_LEAK_M_S, 0.0)


# The change in A's velocity (XZ) the grip lays this tick on `w`: grip_dv on
# the slide across and on the parting it holds.
static func grip_on(mass_a: float, mass_b: float, w: Vector2, n: Vector2, pressed: bool,
		force: float, delta: float) -> Vector2:
	return grip_dv(mass_a, mass_b, across_part(w, n), force, delta) \
			+ grip_dv(mass_a, mass_b, parting_part(w, n, pressed), force, delta)


# The change in A's velocity (XZ) a grip of `force` lays this tick against
# `slide`: toward the velocity the two would share, as far as `force`
# reaches on his mass. B's is the same call with the pair swapped and the slide
# negated, so momentum is kept: a held man who skates drags the holder with him,
# the heavier moving less. Friction: it never reverses the slide.
static func grip_dv(mass_a: float, mass_b: float, slide: Vector2, force: float,
		delta: float) -> Vector2:
	var speed: float = slide.length()
	if speed < 0.000001 or force <= 0.0:
		return Vector2.ZERO
	var shared: float = speed * mass_b / maxf(mass_a + mass_b, 0.001)
	return slide * (-minf(shared, force * delta / maxf(mass_a, 0.001)) / speed)


# The pair's acceleration (m/s²) along n, from A toward B, for a pair moving at
# `u` (m/s) along it. The drives' net force against both bodies' edges, which
# oppose the motion (or, at rest, hold up to their sum and never push back):
# edges stop the pair rather than reverse it inside a tick. Antisymmetric:
# swapping A and B with u negated negates it.
static func pair_accel(mass_a: float, drive_a: float, hold_a: float,
		mass_b: float, drive_b: float, hold_b: float, u: float, delta: float) -> float:
	var f: float = mass_a * drive_a - mass_b * drive_b
	var h: float = mass_a * hold_a + mass_b * hold_b
	var m: float = maxf(mass_a + mass_b, 0.001)
	if absf(u) <= REST_SPEED:
		if absf(f) <= h:
			return -u / delta
		return (f - signf(f) * h) / m
	var a: float = (f - signf(u) * h) / m
	if signf(u + a * delta) != signf(u) and absf(f) <= h:
		return -u / delta
	return a


# `body`'s velocity after a tick pressed against `other`: laid over `velocity`,
# what his own movement made of the tick he started at body.velocity. Both
# bodies of a pair get theirs from this one function, on every machine.
static func press(body: PressBody, other: PressBody, velocity: Vector3,
		bc: BodyCheckRules.Config, delta: float) -> Vector3:
	var d: Vector3 = other.position - body.position
	d.y = 0.0
	var dist: float = d.length()
	if dist < 0.0001 or delta <= 0.0:
		return velocity
	var n3: Vector3 = d / dist
	var n := Vector2(n3.x, n3.z)
	var u: float = body.velocity.dot(n3)
	var drive_body: float = _drive_of(body, n, u, bc)
	var drive_other: float = _drive_of(other, -n, -u, bc)
	var pressed: bool = pressing(drive_body, drive_other)
	var out: Vector3 = velocity
	if pressed:
		var u_new: float = _pair_speed(body, other, n, u, drive_body, drive_other, bc, delta)
		out += n3 * (u_new - out.dot(n3))
		# Pressed into the boards he is held against them (BoardWallRules): what
		# presses him in, less what he pushes back with, grips his slide along the
		# wall, so he gets out by unloading it.
		var pressed_in: float = (other.weight * drive_other - body.weight * drive_body) \
				/ maxf(body.weight, 0.001)
		var wall_out: Vector2 = BoardWallRules.wall_normal(body.position, body.radius,
				BoardWallRules.SQUEEZE_MARGIN_M)
		var squeeze: float = BoardWallRules.squeeze_grip(pressed_in, -n, wall_out)
		out = BoardWallRules.gripped(out, wall_out, squeeze * delta)
		# The boards' squeeze is the hold on a pair it has: its grip counts the man
		# leaning on him already (BoardWallRules.SQUEEZE_GRIP).
		if squeeze > 0.0 or _is_squeezed(other, n, -pressed_in * body.weight):
			return out
	# The lean is the drive from rest: a pair the push has got moving is leaned
	# on as hard as a still one.
	var grip: float = grip_force(body.weight, _drive_of(body, n, 0.0, bc), body.is_committed(),
			other.weight, _drive_of(other, -n, 0.0, bc), other.is_committed(),
			body.stagger > 0.0 or other.stagger > 0.0)
	if grip <= 0.0:
		return out
	# Against the partner as the tick found him: a held pair's velocities then
	# trail each other by half a tick of stride, which is a creep of centimetres
	# a second and never a phantom push from a stride something else stopped.
	var w := Vector2(out.x - other.velocity.x, out.z - other.velocity.z)
	var dv: Vector2 = grip_on(body.weight, other.weight, w, n, pressed, grip, delta)
	return out + Vector3(dv.x, 0.0, dv.y)


# The pair's speed along the normal after the tick. A press fades out at a walk
# (MAX_SPEED_M_S); a pair already moving faster is never sped up by it.
static func _pair_speed(body: PressBody, other: PressBody, n: Vector2, u: float,
		drive_body: float, drive_other: float, bc: BodyCheckRules.Config, delta: float) -> float:
	var u_new: float = u + delta * pair_accel(body.weight, drive_body, _hold_of(body, n, u, bc),
			other.weight, drive_other, _hold_of(other, n, u, bc), u, delta)
	if absf(u_new) > absf(u):
		u_new = clampf(u_new, -maxf(other.cfg.max_speed, absf(u)), maxf(body.cfg.max_speed, absf(u)))
	return u_new


static func _is_squeezed(body: PressBody, into: Vector2, pressed_in_force: float) -> bool:
	var wall_out: Vector2 = BoardWallRules.wall_normal(body.position, body.radius,
			BoardWallRules.SQUEEZE_MARGIN_M)
	return BoardWallRules.squeeze_grip(pressed_in_force / maxf(body.weight, 0.001), into,
			wall_out) > 0.0


static func _drive_of(body: PressBody, n: Vector2, u: float, bc: BodyCheckRules.Config) -> float:
	return drive(body.cfg, body.thrust, body.posture, body.braking, body.planted,
			BodyCheckRules.thrust_mult(body.stagger, bc), body.facing, body.intent, n, u)


static func _hold_of(body: PressBody, n: Vector2, u: float, bc: BodyCheckRules.Config) -> float:
	return hold(body.cfg, body.hold_decel, body.posture, body.braking, body.planted,
			BodyCheckRules.grip_mult(body.stagger, bc), body.facing, n, u)
