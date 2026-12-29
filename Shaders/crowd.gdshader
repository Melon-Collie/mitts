// Spectator crowd animation and shading. Both crowd MultiMeshes (bodies +
// heads) share one material with this shader, so the whole bowl animates off
// what each side's fans feel and one clock write a frame.
//
// Per-instance INSTANCE_CUSTOM (written by ArenaCrowd as it paints them):
//   .x = phase (0..1)      — de-syncs motion between neighbours, and seeds the
//                            per-person shade and hair rolls below
//   .y = sway amplitude    — how much this fan rocks side to side
//   .z = hop amplitude     — how hard this fan jumps when excited
//   .w = side              — 0 the home team's fan, 1 the visitors'
// Per-instance COLOR: the paint, with alpha 0 marking a bare head (skin, no hat
// or hair colour of its own) for the hair pass.
//
// The head mesh shares the body's instance transform and custom data, and
// displacement is a continuous function of local VERTEX.y — so head and body
// move as one person even though they're separate draw calls.
//
// The figure (ArenaFigureMesh) tags each vertex's part in UV.x: 0 torso, 1
// upper arm, 2 forearm, 3 leg, 4 shoe, 5 head, 6 a far figure's one-piece arm. The arms are posed here, rigidly
// about the shoulder and elbow pivots, and the trunk leans back about the hips
// when startled, forward when dejected, the head bowed on it — the cull bounds rely on nothing else moving them
// (ArenaFigureMesh.crowd_pose_bounds). The rinkside staff use this shader too,
// on a material nobody excites, with no wall written and no sway or hop rolled.
shader_type spatial;
render_mode cull_disabled;

// The clock the sway, hop and pounding run on: the engine's, until ArenaStands
// takes it over (engine_time 0) and writes `clock` itself, which is what lets a
// paused replay hold the bowl still.
uniform float engine_time = 1.0;
uniform float clock = 0.0;

// What each side's fans feel, all 0 an idle murmur sway: x 1 celebrating a goal
// to -1 dejected at one, y applauding, z booing, w the "ohh" at a near thing.
// Written by ArenaCrowd.feeling, tweened by ArenaCrowdReactions.
uniform vec4 home_feeling = vec4(0.0);
uniform vec4 visitor_feeling = vec4(0.0);
// Where the seated torso ends, written from ArenaFigureMesh.
uniform float body_top_y;
// The right arm's joints (the left mirrors them in X), and the turn at the
// elbow that straightens the forearm onto the upper arm.
uniform vec3 shoulder;
uniform vec3 elbow;
uniform vec3 hand;
uniform float elbow_unbend;
// The hips a startled trunk leans back about, and how far (radians).
uniform vec3 hip;
uniform float startle_lean;
// Where a dejected head bows about, and the most it bows and the trunk under it
// slumps forward about the hips (radians).
uniform vec3 neck;
uniform float bow_max;
uniform float slump_max;
// ArenaFigureMesh's bare-skin tones: the face under a cap or hair paint.
uniform vec3 skin_tones[5];
// Something on the ice to watch (a fight), in world space, and how far the bowl
// has turned to it, 0..1. Each fan turns about its own vertical axis toward it:
// the head as far as head_turn_max, the trunk as far as trunk_turn_max, eased
// in from the seat so the hips stay on the thighs. ArenaFigureMesh writes the
// limits, and its crowd_pose_bounds holds the turned figure.
uniform vec3 look_at = vec3(0.0);
uniform float look_weight : hint_range(0.0, 1.0) = 0.0;
uniform float head_turn_max;
uniform float trunk_turn_max;
// A body driven into the boards (ArenaStands): the fans behind that stretch of
// glass jump up as if the whole bowl had, the nearest hardest. `bang_pos` is the
// point on the glass in world space, `bang` how hard, 0..1, eased off over a
// couple of seconds. `bang_startle` is the jolt as he lands, 0..1 and gone in
// under half a second: the fans at the glass there lean back from it, hands up.
uniform vec3 bang_pos = vec3(0.0, -100.0, 0.0);
uniform float bang = 0.0;
uniform float bang_startle = 0.0;
// Fans this far along the boards from it jump fully, out to BANG_REACH_M not at all.
const float BANG_FULL_M = 3.0;
const float BANG_REACH_M = 9.0;
const float STARTLE_FULL_M = 2.0;
const float STARTLE_REACH_M = 5.0;
// The rink's wall as the stands see it (ArenaCrowd, in the bowl's frame): the
// glass's outer face as a rounded rectangle in plan, half extents in x and z
// and its corner radius; below `wall_board_top_y` the boards stand
// `wall_board_out` further out than the glass. No arm passes it. A zero half
// extent is no wall.
uniform vec2 wall_half = vec2(0.0);
uniform float wall_corner_radius = 0.0;
uniform float wall_board_top_y = 0.0;
uniform float wall_board_out = 0.0;
// A fan whose seat is within this of the glass (figure units) can reach it, and
// pounds on it instead of throwing the arms up through it.
const float WALL_REACH = 0.45;
// How far off the wall a palm's centre is held, and the least any arm vertex is.
const float PALM_STANDOFF = 0.032;
const float WALL_SKIN = 0.004;
// Where on the glass the palms land, above the shoulder: rolled per fan.
const float PALM_LOW = 0.1;
const float PALM_HIGH = 0.24;
// How far a palm comes back off the glass between slaps.
const float POUND_BACK = 0.075;
// A fan at the glass is up and pounding or is not: each starts at a level of
// their own, up to POUND_LATEST, and is fully up POUND_RAMP past it.
const float POUND_LATEST = 0.5;
const float POUND_RAMP = 0.22;
// The hands rise this share of the way before they press forward to the glass,
// which carries them over the boards' cap rail first.
const float PRESS_FROM = 0.4;
// Startled, the hands come up this share of the way and back toward the chest.
const float STARTLE_HANDS = 0.75;
const float STARTLE_PULL = 0.3;
// The bowl's dimmer light and the colour it leaves (ArenaBowlSpec). 1 for
// figures down at the ice, the rinkside staff.
uniform float house_light = 1.0;
uniform float house_saturation = 1.0;

// The crowd casts no shadows (ArenaCrowd.attach), so nothing darkens a lap in
// the row's shade of the seat back and the fan in front; this does instead, from
// LAP_SHADE at the seat up to full at the shoulders.
const float LAP_SHADE = 0.55;
// Per-person brightness spread, so a block of one team colour reads as people
// in slightly different light and fabric rather than one painted slab.
const float SHADE_MIN = 0.86;
const float SHADE_MAX = 1.08;
// Share of bare heads that stay bare.
const float BALD_SHARE = 0.12;
// Share of the crowd that gets its arms up for a goal, how far up (radians
// forward from hanging), how far they spread outward, and the fist pump on top.
const float CHEER_SHARE = 0.7;
const float ARM_RAISE = 2.75;
const float ARM_SPREAD = 0.35;
const float ARM_PUMP = 0.22;
// A dejected fan does one of three things, by share: holds the head in both
// hands, buries the face in them, or (the rest) hangs the head and shakes it.
const float HOLD_HEAD_SHARE = 0.38;
const float BURY_FACE_SHARE = 0.34;
// Each sinks into it from a level of their own, up to GLOOM_LATEST, over GLOOM_RAMP.
const float GLOOM_LATEST = 0.4;
const float GLOOM_RAMP = 0.5;
// What each does with the bow and the slump, as shares of the most.
const float HOLD_BOW = 0.3;
const float HANG_BOW = 0.85;
const float HANG_SLUMP = 0.4;
// Where the palms go, on the upright head (y, z): over the crown, and the face.
const vec2 CROWN_PALM = vec2(0.69, -0.03);
const vec2 FACE_PALM = vec2(0.565, -0.135);
// The arm's turn about the vertical through the shoulder: elbows out with the
// hands on the crown, hands in with them on the face (radians).
const float CROWN_ELBOWS_OUT = 0.6;
const float FACE_HANDS_IN = 0.24;
// And the tilt across the shoulders that brings the palms in onto the crown.
const float CROWN_HANDS_IN = 0.24;
// The slow shake of a hung head: how far each way (radians) and how fast.
const float SHAKE_TURN = 0.4;
const float SHAKE_RATE = 3.6;
// Fans join the applause, the boos and the "ohh" one by one as it builds, up to
// JOIN_LATEST, so a small moment draws a scatter of them.
const float JOIN_LATEST = 0.7;
const float JOIN_RAMP = 0.2;
// The clap, held up under the chin: the hands' turn in about the shoulders apart
// and together, and how many hops' beats it runs at.
const vec2 CLAP_PALM = vec2(0.50, -0.205);
const float CLAP_OPEN = -0.25;
const float CLAP_SHUT = 0.32;
const float CLAP_RATE = 1.8;
// A booing fan cups the hands to the mouth and leans into it, or (this share)
// swats one arm at the ice: how far up, how far it swings and how fast.
const float SWAT_SHARE = 0.45;
const vec2 MOUTH_PALM = vec2(0.525, -0.165);
const float BOO_SLUMP = 0.4;
const float SWAT_RAISE = 1.9;
const float SWAT_SWING = 0.5;
const float SWAT_RATE = 7.0;
// At a near thing half grab the head and the rest rock back in the seat, by
// this share of a startle's lean.
const float GASP_HOLD_SHARE = 0.5;
const float GASP_LEAN = 0.9;
// Where hair or a cap starts on the head: high on the face, low at the back.
const float HAIRLINE_FRONT = 0.655;
const float HAIRLINE_SIDE = 0.615;
const float HAIRLINE_BACK = 0.53;
// The face, on the head's front facet (figure-local metres, x from the centre
// line): eyes, the brows over them, a mouth. Each is a box; the brows take the
// hair's colour on a bare head and a dark one under a cap.
const vec2 EYE = vec2(0.024, 0.583);
const vec2 EYE_HALF = vec2(0.0085, 0.011);
const vec2 BROW = vec2(0.025, 0.607);
const vec2 BROW_HALF = vec2(0.014, 0.0045);
const vec2 MOUTH = vec2(0.0, 0.515);
const vec2 MOUTH_HALF = vec2(0.017, 0.0045);
const vec3 EYE_COLOUR = vec3(0.05, 0.04, 0.04);
// Features fade out as an eye shrinks below this many pixels across, so a far
// face is plain skin rather than a shimmer of sub-pixel dots.
const vec2 FACE_FADE_PX = vec2(1.0, 2.5);
const vec3 SHOE = vec3(0.06, 0.05, 0.05);

varying float v_height;
varying flat float v_shade;
varying flat vec3 v_hair;
varying flat vec3 v_skin;
varying flat vec3 v_trousers;
varying flat float v_bald;
varying flat float v_leg;
varying flat float v_shoe;
varying flat float v_head;
varying flat vec3 v_normal;
varying float v_x;

// 1 inside the box of half-size `half_size` about `centre`, 0 outside, with an
// edge `aa` wide.
float crowd_clock() {
	return TIME * engine_time + clock;
}

float box(vec2 p, vec2 centre, vec2 half_size, float aa) {
	vec2 d = abs(p - centre) - half_size;
	return 1.0 - smoothstep(-aa * 0.5, aa * 0.5, max(d.x, d.y));
}

float roll(float seed, float salt) {
	return fract(sin(seed * salt) * 43758.5453);
}

vec3 hair_colour(float r) {
	if (r < 0.34) return vec3(0.07, 0.06, 0.05);  // black
	if (r < 0.64) return vec3(0.20, 0.13, 0.08);  // dark brown
	if (r < 0.82) return vec3(0.40, 0.28, 0.17);  // light brown
	if (r < 0.92) return vec3(0.70, 0.56, 0.34);  // blond
	return vec3(0.62, 0.60, 0.58);                // grey
}

vec3 trouser_colour(float r) {
	if (r < 0.45) return vec3(0.16, 0.22, 0.36);  // denim
	if (r < 0.70) return vec3(0.09, 0.09, 0.10);  // black
	if (r < 0.85) return vec3(0.42, 0.36, 0.26);  // khaki
	return vec3(0.30, 0.30, 0.32);                // grey
}

// Turn `v` by `a` about the X axis through the point (`pivot_yz`).
vec3 turn_x(vec3 v, vec2 pivot_yz, float a) {
	vec2 d = v.yz - pivot_yz;
	float c = cos(a);
	float s = sin(a);
	return vec3(v.x, pivot_yz + vec2(d.x * c - d.y * s, d.x * s + d.y * c));
}

// Turn `v` by `a` about the figure's vertical axis (x = z = 0); 0 faces -Z.
vec3 turn_y(vec3 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(v.x * c + v.z * s, v.y, -v.x * s + v.z * c);
}

// Turn `v` by `a` about the Z axis through the point (`pivot_xy`).
vec3 turn_z(vec3 v, vec2 pivot_xy, float a) {
	vec2 d = v.xy - pivot_xy;
	float c = cos(a);
	float s = sin(a);
	return vec3(pivot_xy + vec2(d.x * c - d.y * s, d.x * s + d.y * c), v.z);
}

// How far `p` (xz, the bowl's frame) stands outside the wall, negative inside
// the rink, and the unit direction out through the wall there.
float wall_distance(vec2 p, out vec2 outward) {
	vec2 q = abs(p) - (wall_half - vec2(wall_corner_radius));
	vec2 side = vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
	if (q.x > 0.0 && q.y > 0.0) {
		float from_centre = length(q);
		outward = side * q / from_centre;
		return from_centre - wall_corner_radius;
	}
	if (q.x > q.y) {
		outward = vec2(side.x, 0.0);
		return q.x - wall_corner_radius;
	}
	outward = vec2(0.0, side.y);
	return q.y - wall_corner_radius;
}

// The way `v` (y, z in the figure's frame) points, as turn_x turns a hanging
// arm: 0 down, a quarter turn forward (-Z), a half turn up.
float bearing(vec2 v) {
	return atan(-v.y, -v.x);
}

// The arm's turns about the shoulder (x) and then the elbow (y), as turn_x
// takes them, that put the hand at `target` (y, z in the figure's frame) with
// the elbow down and back, where it hangs at rest. Out of reach, the arm
// points at it.
vec2 reach_turns(vec2 target) {
	float upper = distance(elbow.yz, shoulder.yz);
	float fore = distance(hand.yz, elbow.yz);
	vec2 to = target - shoulder.yz;
	float d = clamp(length(to), abs(upper - fore) + 0.001, (upper + fore) * 0.999);
	float aim = bearing(to);
	float upper_at = aim - acos(clamp(
			(upper * upper + d * d - fore * fore) / (2.0 * upper * d), -1.0, 1.0));
	float fore_at = aim + acos(clamp(
			(fore * fore + d * d - upper * upper) / (2.0 * fore * d), -1.0, 1.0));
	float at_shoulder = upper_at - bearing(elbow.yz - shoulder.yz);
	return vec2(at_shoulder, fore_at - bearing(hand.yz - elbow.yz) - at_shoulder);
}

// How far a fan who joins at `starts` (0..1) has joined something at `level`.
float joined(float level, float starts) {
	float from = starts * JOIN_LATEST;
	return smoothstep(from, from + JOIN_RAMP, level);
}

// Takes an arm `amount` of the way to its palm at `palm` (y, z): the turns at
// the shoulder and elbow, turned in about the shoulder by `swing_to` and across
// it by `spread_to`. A far figure's arm (part 6) has no elbow, so it folds:
// shortens to end at the palm, and cannot point an elbow out.
void take_palm(int part, float side, vec2 palm, float swing_to, float spread_to,
		float amount, inout vec2 turns, inout float swing, inout float spread,
		inout float fold) {
	if (part == 6) {
		vec2 to_palm = palm - shoulder.yz;
		vec2 to_hand = hand.yz - shoulder.yz;
		turns.x = mix(turns.x, bearing(to_palm) - bearing(to_hand), amount);
		fold = mix(fold, length(to_palm) / length(to_hand), amount);
		swing = mix(swing, side * max(swing_to, 0.0), amount);
	} else {
		turns = mix(turns, reach_turns(palm), amount);
		swing = mix(swing, side * swing_to, amount);
	}
	spread = mix(spread, side * spread_to, amount);
}

void vertex() {
	float seed = INSTANCE_CUSTOM.x;
	float phase = seed * 6.2831853;
	float hop_freq = 4.2 + 2.4 * seed;
	v_shade = mix(SHADE_MIN, SHADE_MAX, roll(seed, 12.9898));
	v_hair = hair_colour(roll(seed, 78.233));
	v_skin = skin_tones[int(roll(seed, 3.731) * 4.999)];
	v_trousers = trouser_colour(roll(seed, 27.119));
	v_bald = step(roll(seed, 39.346), BALD_SHARE);
	int part = int(UV.x + 0.5);
	float from_bang = distance(MODEL_MATRIX[3].xz, bang_pos.xz);
	float near_bang = bang * (1.0 - smoothstep(BANG_FULL_M, BANG_REACH_M, from_bang));
	vec4 feeling = INSTANCE_CUSTOM.w > 0.5 ? visitor_feeling : home_feeling;
	float roused = clamp(max(feeling.x, near_bang), 0.0, 1.0);
	v_leg = part == 3 ? 1.0 : 0.0;
	v_shoe = part == 4 ? 1.0 : 0.0;
	v_head = part == 5 ? 1.0 : 0.0;

	// The wall in the figure's own frame: a plane `wall_d` in front of its seat,
	// facing `wall_n` (a unit, near +Z: a fan sits square to the row, give or
	// take the turn rolled for them).
	vec2 wall_out;
	float to_wall = wall_distance(MODEL_MATRIX[3].xz, wall_out);
	float figure_scale = length(MODEL_MATRIX[0].xyz);
	vec3 wall_n = transpose(mat3(MODEL_MATRIX)) * vec3(wall_out.x, 0.0, wall_out.y)
			/ figure_scale;
	float wall_d = to_wall / figure_scale;
	bool at_wall = wall_half.x > 0.0 && wall_d < WALL_REACH && wall_n.z > 0.7;
	float startle = at_wall ? bang_startle
			* (1.0 - smoothstep(STARTLE_FULL_M, STARTLE_REACH_M, from_bang)) : 0.0;

	// A body on the glass in front of them takes over from whatever they felt.
	float unshaken = 1.0 - max(near_bang, startle);
	float gloom_starts = roll(seed, 21.17) * GLOOM_LATEST;
	float gloom = smoothstep(gloom_starts, gloom_starts + GLOOM_RAMP, -feeling.x)
			* unshaken;
	float gloom_roll = roll(seed, 33.71);
	bool holds_head = gloom_roll < HOLD_HEAD_SHARE;
	bool buries_face = !holds_head && gloom_roll < HOLD_HEAD_SHARE + BURY_FACE_SHARE;
	// The glass is nearer than a slump reaches.
	if (at_wall && buries_face) {
		buries_face = false;
		holds_head = true;
	}
	float bow = -bow_max * (holds_head ? HOLD_BOW : buries_face ? 1.0 : HANG_BOW);
	float slump = at_wall || holds_head ? 0.0 : -slump_max * (buries_face ? 1.0 : HANG_SLUMP);

	float joins = roll(seed, 45.233);
	float clap = joined(feeling.y, joins) * unshaken;
	float boo = joined(feeling.z, joins) * unshaken;
	float gasp = joined(feeling.w, joins) * unshaken;
	bool gasp_holds = roll(seed, 61.07) < GASP_HOLD_SHARE;
	// A swat needs the room the glass takes.
	bool swats = !at_wall && roll(seed, 52.91) < SWAT_SHARE;

	bool is_arm = part == 1 || part == 2 || part == 6;
	if (is_arm) {
		float side = sign(VERTEX.x);
		float cheer;
		// The arm's turns about the shoulder (x) and the elbow (y).
		vec2 turns;
		if (at_wall) {
			float starts = roll(seed, 5.731) * POUND_LATEST;
			cheer = smoothstep(starts, starts + POUND_RAMP, roused);
			float up = max(cheer, startle * STARTLE_HANDS);
			float palm_y = mix(hand.y, shoulder.y
					+ mix(PALM_LOW, PALM_HIGH, roll(seed, 9.137)), up);
			// Where the spread below carries the hand across the row, which is
			// where the wall's distance is read: a fan sits turned to it.
			vec2 from_shoulder = vec2(side * (hand.x - shoulder.x), palm_y - shoulder.y);
			float spread_at = -side * cheer * ARM_SPREAD;
			float palm_x = side * shoulder.x + from_shoulder.x * cos(spread_at)
					- from_shoulder.y * sin(spread_at);
			float glass = (wall_d + wall_n.x * palm_x) / wall_n.z - PALM_STANDOFF;
			// One hand a half beat behind the other for half the fans.
			float beat = crowd_clock() * hop_freq * 2.0 + phase
					+ (side > 0.0 ? 0.0 : 1.5708 * step(0.5, roll(seed, 17.413)));
			float press = smoothstep(PRESS_FROM, 1.0, cheer) * (1.0 - startle);
			float reach = mix(-hand.z * (1.0 - STARTLE_PULL * startle),
					glass - POUND_BACK * abs(sin(beat)), press);
			turns = reach_turns(vec2(palm_y, -reach));
		} else {
			cheer = roused * step(roll(seed, 5.731), CHEER_SHARE)
					* mix(0.75, 1.0, roll(seed, 9.137));
			float pump = ARM_PUMP * sin(crowd_clock() * hop_freq + phase);
			turns = vec2(cheer * (ARM_RAISE + pump), elbow_unbend * cheer);
		}
		float swing = 0.0;
		float spread = -side * cheer * ARM_SPREAD;
		float fold = 1.0;
		if (gloom > 0.0 && holds_head) {
			take_palm(part, side, turn_x(vec3(0.0, CROWN_PALM), neck.yz, bow).yz,
					-CROWN_ELBOWS_OUT, CROWN_HANDS_IN, gloom, turns, swing, spread, fold);
		} else if (gloom > 0.0 && buries_face) {
			take_palm(part, side, turn_x(vec3(0.0, FACE_PALM), neck.yz, bow).yz,
					FACE_HANDS_IN, 0.0, gloom, turns, swing, spread, fold);
		}
		if (clap > 0.0) {
			float beat = abs(sin(crowd_clock() * hop_freq * CLAP_RATE + phase));
			take_palm(part, side, CLAP_PALM, mix(CLAP_SHUT, CLAP_OPEN, beat), 0.0,
					clap, turns, swing, spread, fold);
		}
		if (boo > 0.0 && !swats) {
			take_palm(part, side, MOUTH_PALM, FACE_HANDS_IN, 0.0, boo,
					turns, swing, spread, fold);
		} else if (boo > 0.0 && side == (joins < 0.5 ? 1.0 : -1.0)) {
			float swat = SWAT_SWING * sin(crowd_clock() * SWAT_RATE + phase);
			turns = mix(turns, vec2(SWAT_RAISE + swat, elbow_unbend), boo);
		}
		if (gasp > 0.0 && gasp_holds) {
			take_palm(part, side, CROWN_PALM, -CROWN_ELBOWS_OUT, CROWN_HANDS_IN, gasp,
					turns, swing, spread, fold);
		}
		vec3 root = vec3(side * shoulder.x, shoulder.yz);
		vec3 v = root + (VERTEX - root) * fold;
		vec3 n = NORMAL;
		if (part == 2) {
			v = turn_x(v, elbow.yz, turns.y);
			n = turn_x(n, vec2(0.0), turns.y);
		}
		vec3 at_shoulder = vec3(side * shoulder.x, 0.0, shoulder.z);
		v = turn_y(turn_x(v, shoulder.yz, turns.x) - at_shoulder, swing) + at_shoulder;
		n = turn_y(turn_x(n, vec2(0.0), turns.x), swing);
		v = turn_z(v, vec2(side * shoulder.x, shoulder.y), spread);
		n = turn_z(n, vec2(0.0), spread);
		VERTEX = v;
		NORMAL = n;
	}
	// The paint reads the figure as built, so a face turned to the ice keeps its
	// eyes; only the drawn geometry and its lighting turn.
	v_height = VERTEX.y;
	v_normal = NORMAL;
	v_x = VERTEX.x;
	if (gloom > 0.0 && part == 5) {
		float shake = holds_head || buries_face ? 0.0
				: gloom * SHAKE_TURN * sin(crowd_clock() * SHAKE_RATE + phase);
		VERTEX = turn_x(turn_y(VERTEX, shake), neck.yz, bow * gloom);
		NORMAL = turn_x(turn_y(NORMAL, shake), vec2(0.0), bow * gloom);
	}
	float hip_lean = startle_lean * (startle + (gasp_holds ? 0.0 : GASP_LEAN * gasp))
			+ slump * gloom - (at_wall || swats ? 0.0 : slump_max * BOO_SLUMP * boo);
	if (hip_lean != 0.0 && part != 3 && part != 4) {
		// Eased in from the seat like the look below, so the hips stay put.
		float lean = hip_lean
				* (part == 5 ? 1.0 : smoothstep(0.0, body_top_y, VERTEX.y));
		VERTEX = turn_x(VERTEX, hip.yz, lean);
		NORMAL = turn_x(NORMAL, vec2(0.0), lean);
	}
	if (look_weight > 0.0 && part != 3 && part != 4) {
		// The watched point in the figure's frame: the basis's transpose carries
		// it in up to the instance's (positive, uniform) scale, which the
		// bearing ignores.
		vec3 to_it = transpose(mat3(MODEL_MATRIX)) * (look_at - MODEL_MATRIX[3].xyz);
		float bearing = atan(-to_it.x, -to_it.z);
		float turn = part == 5 ? clamp(bearing, -head_turn_max, head_turn_max)
				: clamp(bearing, -trunk_turn_max, trunk_turn_max)
						* smoothstep(0.0, body_top_y, VERTEX.y);
		VERTEX = turn_y(VERTEX, turn * look_weight);
		NORMAL = turn_y(NORMAL, turn * look_weight);
	}

	float sway_amp = INSTANCE_CUSTOM.y;
	float hop_amp = INSTANCE_CUSTOM.z;
	// Sway: lean grows with height, so heads move more than hips.
	float sway = sin(crowd_clock() * 1.4 + phase) * mix(0.03, 0.10, roused) * sway_amp;
	VERTEX.x += sway * VERTEX.y;
	// Celebration hop: whole spectator bounces, frequency de-synced per fan.
	float hop = abs(sin(crowd_clock() * hop_freq + phase)) * 0.18 * hop_amp * roused;
	VERTEX.y += hop;

	// The wall itself, last: whatever of an arm the turn to a fight or the sway
	// would still carry through it lies flat against it instead.
	if (at_wall && is_arm) {
		float height = MODEL_MATRIX[3].y + VERTEX.y * figure_scale;
		float clear = wall_d - WALL_SKIN
				- (height < wall_board_top_y ? wall_board_out / figure_scale : 0.0);
		VERTEX += wall_n * max(-(dot(wall_n, VERTEX) + clear), 0.0);
	}
}

void fragment() {
	vec3 paint = mix(mix(COLOR.rgb, v_trousers, v_leg), SHOE, v_shoe);
	if (v_head > 0.5) {
		// A bare head (alpha 0) is painted its skin, with hair rolled here; any
		// other head is painted its cap or hair, with skin rolled here.
		bool bare = COLOR.a < 0.5;
		vec3 skin = bare ? COLOR.rgb : v_skin;
		vec3 top = bare ? v_hair : COLOR.rgb;
		float hairline = v_normal.z < 0.0
				? mix(HAIRLINE_SIDE, HAIRLINE_FRONT, -v_normal.z)
				: mix(HAIRLINE_SIDE, HAIRLINE_BACK, v_normal.z);
		bool covered = v_height > hairline && !(bare && v_bald > 0.5);
		paint = covered ? top : skin;
		if (!covered && v_normal.z < -0.9) {
			float px = max(fwidth(v_x), 1e-6);
			float detail = smoothstep(FACE_FADE_PX.x, FACE_FADE_PX.y, EYE_HALF.x * 2.0 / px);
			vec2 p = vec2(abs(v_x), v_height);
			vec3 brow_colour = bare ? v_hair : EYE_COLOUR * 2.0;
			paint = mix(paint, brow_colour, detail * box(p, BROW, BROW_HALF, px));
			paint = mix(paint, EYE_COLOUR, detail * box(p, EYE, EYE_HALF, px));
			paint = mix(paint, skin * 0.55, detail * box(p, MOUTH, MOUTH_HALF, px));
		}
	}
	float lap = v_head > 0.5 ? 1.0
			: mix(LAP_SHADE, 1.0, smoothstep(0.0, body_top_y, v_height));
	vec3 lit = paint * v_shade * lap;
	float luma = dot(lit, vec3(0.2126, 0.7152, 0.0722));
	ALBEDO = mix(vec3(luma), lit, house_saturation) * house_light;
	ROUGHNESS = 0.85;
	// Cloth and skin, not plastic: well under the 0.5 default's F0.
	SPECULAR = 0.3;
}
