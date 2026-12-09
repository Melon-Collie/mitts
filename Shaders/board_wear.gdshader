shader_type spatial;
render_mode cull_disabled;

// A band of the rink's boards (HockeyRink): a flat color that glows a little
// under the ceiling rig, worn with what play leaves on it. Black streaks where
// pucks and stick blades have rubbed along it, and a grey haze of fine scuffing
// under them, both thickest at the ice and gone by wear_top_y.

uniform vec4 color : source_color = vec4(1.0);
uniform float emission_energy = 0.0;
uniform float wear_top_y = 1.07;
uniform vec3 mark_color : source_color = vec3(0.05, 0.05, 0.06);
uniform float mark_strength = 0.75;
uniform float haze_strength = 0.22;

// A streak layer's cell, metres along the wall and up it. One streak a cell at
// most, so the cell's length bounds a streak's.
const vec2 LONG_CELL_M = vec2(0.9, 0.05);
const vec2 SHORT_CELL_M = vec2(0.28, 0.035);

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

// One layer of streaks over `p` (metres along, metres up): each cell holds one
// with chance `density`, at its own height, length, slant and weight.
float streaks(vec2 p, vec2 cell, float density, float seed) {
	vec2 q = p / cell;
	// Rows slide against each other so the cells never line up as a grid.
	q.x += hash(vec2(floor(q.y), seed)) * 7.0;
	vec2 id = floor(q) + seed;
	vec2 f = fract(q);
	float r = hash(id);
	if (r > density) {
		return 0.0;
	}
	float centre = mix(0.25, 0.75, hash(id + 3.1));
	float half_len = mix(0.12, 0.42, hash(id + 5.7));
	float slant = (hash(id + 9.2) - 0.5) * 0.5;
	float across = abs(f.y - 0.5 - (f.x - centre) * slant) * cell.y;
	float thick = mix(0.004, 0.011, hash(id + 1.3));
	float body = 1.0 - smoothstep(thick * 0.5, thick, across);
	float run = 1.0 - smoothstep(half_len * 0.6, half_len, abs(f.x - centre));
	return body * run * mix(0.35, 1.0, hash(id + 7.7));
}

void fragment() {
	vec2 flat_normal = normalize(world_normal.xz + vec2(1e-5));
	float along = dot(world_pos.xz, vec2(-flat_normal.y, flat_normal.x));
	vec2 p = vec2(along, world_pos.y);
	// Pucks ride the ice: most marks sit in the bottom third, few reach the rail.
	float low = 1.0 - smoothstep(0.0, wear_top_y, world_pos.y);
	low *= low;
	float mark = max(streaks(p, LONG_CELL_M, 0.55 * low, 0.0),
			streaks(p + vec2(3.3, 0.017), SHORT_CELL_M, 0.7 * low, 41.0));
	// Marks break up where the rub was light.
	mark *= mix(0.55, 1.0, value_noise(p * vec2(90.0, 240.0)));
	float haze = low * value_noise(p * vec2(2.2, 14.0)) * value_noise(p * vec2(30.0, 60.0));
	vec3 worn = mix(color.rgb, mark_color, clamp(haze * haze_strength, 0.0, 1.0));
	worn = mix(worn, mark_color, mark * mark_strength);
	ALBEDO = worn;
	ROUGHNESS = 1.0;
	EMISSION = worn * emission_energy;
}
