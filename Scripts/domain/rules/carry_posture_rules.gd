class_name CarryPostureRules

# A skater with both hands on the stick folds his chest over it, so his
# shoulders, and with them his hands, sit out in front of his hips rather than
# over them; standing upright, the top hand hangs at his hip and the bottom one
# can only reach the shaft across his belly. The fold is the chest's alone (the
# trunk texture), never the frame the blade hangs from, and the hand solve
# measures both shoulders folded the same way, in the chest's own frame
# (SkaterIKCoordinator.arm_shoulder) — which is how the faceoff address folds.
#
# A pure function of state every peer has (the blade's place, the posture's own
# fold), so it needs no wire field and replays as it ran.


# How far the chest folds (radians, positive forward), from the blade's place
# across the ice in the skater's facing frame (−y ahead) and the posture's own
# fold (Skater.trunk_fold, negative forward): `carry_fold` while the blade is
# in front of him, out to ~37° either side, so a dangle across his front never
# moves it and the fold never feeds back into the strokes; none from ~78° round
# to behind, where a fold toward the facing carries the shoulders away from the
# blade. Pulled in tight he stands up out of it, the hands coming back to his
# hip, as far as the blade comes inside `out_m` (m off his centre: none inside
# the near end, all of it past the far one, where a standing carry with the
# fold rests). It tops the posture's own fold up to that, never adds to it: a
# skater already folded over his skating has his hands out front.
const _AHEAD := Vector2(0.2, 0.8)
const OUT_M := Vector2(0.55, 0.95)

static func fold(blade_in_facing: Vector2, posture_fold: float, carry_fold: float,
		out_m: Vector2 = OUT_M) -> float:
	var out: float = blade_in_facing.length()
	var ahead: float = 1.0
	if out > 0.01:
		ahead = smoothstep(_AHEAD.x, _AHEAD.y, -blade_in_facing.y / out)
	ahead *= smoothstep(out_m.x, out_m.y, out)
	return maxf(carry_fold * ahead - maxf(-posture_fold, 0.0), 0.0)


# A shoulder marker (UpperBody-local) as the folded chest carries it.
static func folded_shoulder(marker: Vector3, chest_fold: float) -> Vector3:
	if chest_fold < 0.00001:
		return marker
	return Basis(Vector3.RIGHT, -chest_fold) * marker


# Where a carrier reaches for the cursor (`target`, m across the ice from his
# centre in the facing frame): no closer in than `min_out`, along its bearing
# from that centre, which turning him does not move — from the shoulder, as the
# hand solve's own inner bound measures, the bearing to a cursor near his body
# swings with every turn of it and the puck swung round with it. A cursor on
# his centre has no bearing, and reaches straight ahead.
static func held_out(target: Vector2, min_out: float) -> Vector2:
	var out: float = target.length()
	if out >= min_out:
		return target
	if out < 0.001:
		return Vector2(0.0, -min_out)
	return target * (min_out / out)


# Where the stick reaches for a cursor behind him (`target`, m across the ice
# from his centre in the facing frame, +y behind): out to `rest_out` along its
# bearing however close in it is, eased in over the first `band` (m) behind his
# side line. The blade does not follow a cursor behind him, so one close in
# there would only stand the stick up at his heel.
static func reached_out_behind(target: Vector2, rest_out: float, band: float) -> Vector2:
	var out: float = target.length()
	if target.y <= 0.0 or out >= rest_out:
		return target
	var share: float = smoothstep(0.0, band, target.y) if band > 0.0 else 1.0
	return target * (lerpf(out, rest_out, share) / out)


# held_out in any frame: `offset` and `facing` (unit) share one, and a cursor on
# his centre reaches out along `facing`.
static func held_out_along(offset: Vector2, facing: Vector2, min_out: float) -> Vector2:
	if offset.length() < 0.001:
		return facing * min_out
	return held_out(offset, min_out)
