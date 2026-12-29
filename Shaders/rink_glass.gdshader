// The glass above the boards. Premultiplied alpha, so the reflection is added at
// full strength while the glass's own tint stays as faint as it is: under plain
// alpha blending every reflection is scaled by that same low alpha and the glass
// mirrors nothing.
//
// ALPHA is how much of what lies behind the pane it blocks. Head-on that is only
// the tint; toward grazing, Fresnel turns more light away, so the pane reads as a
// surface. What it turns away comes back as the specular term's reflection, not
// as tint, so the diffuse albedo stays at the head-on absorption.
//
// Both grazing terms are held under a physical pane's (see specular_strength):
// at full strength the glass becomes a white wall hiding the crowd behind it.
shader_type spatial;
render_mode blend_premul_alpha, cull_disabled, specular_schlick_ggx;

// rgb is the tint; a is how much it blocks head-on.
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 0.03);
// Godot's grazing reflectance is clamp(50 * F0, 0, 1), with F0 = 0.16 * SPECULAR².
// Real glass (IOR ~1.5, F0 0.04) is SPECULAR 0.5. But in linear light the ice is
// far brighter than the crowd behind the pane (eight spots on a white sheet,
// folded back to near-white by the tonemap), so a physical reflection of it
// washes the crowd out to a white band. 0.12 keeps the sheen and the crowd.
uniform float specular_strength : hint_range(0.0, 1.0) = 0.12;
// The most of the background the pane hides, however edge-on it is seen.
uniform float grazing_block : hint_range(0.0, 1.0) = 0.18;
uniform float roughness_clean : hint_range(0.0, 1.0) = 0.03;
// Puck marks and glove smudges collect low on the pane, where play hits it.
uniform float smudge_roughness : hint_range(0.0, 1.0) = 0.3;
uniform float smudge_height = 0.6;
// Height of the pane's bottom edge in the rink's space, written by HockeyRink.
uniform float pane_bottom_y;
// The top edge of a pane catches the light along its polished cut: it is the
// line that tells you where the glass stops.
uniform vec3 edge_colour : source_color = vec3(0.82, 0.86, 0.88);
uniform float edge_strength : hint_range(0.0, 2.0) = 0.15;
// Two panes meet in a steel separator, drawn on the pane rather than stood
// beside it. Half its width, in metres.
uniform float seam_half_width = 0.022;
uniform vec3 separator_colour : source_color = vec3(0.47, 0.49, 0.53);
uniform float separator_roughness : hint_range(0.0, 1.0) = 0.45;

// A body driven into the boards rattles the pane (BoardCheckVFX): the glass
// either side of where he hit it flexes back and forth, its whole height, and
// dies away, its reflection swinging and the pane frosting and catching the
// light as it goes. The glass is a few long flat quads, so this is drawn rather
// than bent. `rattle_t` runs 0 → 1 over the rattle; `rattle_pos` is where it
// struck, in world space.
uniform vec3 rattle_pos = vec3(0.0, -100.0, 0.0);
uniform float rattle_t : hint_range(0.0, 1.0) = 1.0;
uniform float rattle_strength : hint_range(0.0, 1.0) = 0.0;
// How far along the boards the pane flexes, how many times it swings over the
// rattle, how its swing varies along the pane (radians a metre: the panes are
// ~1.5 m wide), and at full strength how far it bends the normal, how much it
// frosts and the sheen it catches: the pane is nearly clear, so a swung
// reflection alone does not show.
const float RATTLE_REACH_M = 3.0;
const float RATTLE_SWINGS = 7.0;
const float RATTLE_ALONG = 2.1;
const float RATTLE_BEND = 0.28;
const float RATTLE_FROST = 0.17;
const vec3 RATTLE_SHEEN = vec3(0.2, 0.22, 0.26);

// A puck driven into the glass (BoardCheckVFX.puck_struck_glass) rings the one
// pane it struck: the pane bows in and out between its seams, which hold, and
// frosts for a moment round the mark. `puck_rattle_pane` is that pane's middle
// in UV.x and `puck_rattle_pos` the mark, in world space; `puck_rattle_t` runs
// 0 → 1 over the ring.
uniform vec3 puck_rattle_pos = vec3(0.0, -100.0, 0.0);
uniform float puck_rattle_pane = -10.0;
uniform float puck_rattle_t : hint_range(0.0, 1.0) = 1.0;
uniform float puck_rattle_strength : hint_range(0.0, 1.0) = 0.0;
// How many times the pane swings over the ring, and at full strength how far
// its bow bends the normal, how much it frosts at the mark and how far round it.
const float PUCK_SWINGS = 9.0;
const float PUCK_BEND = 0.22;
const float PUCK_FROST = 0.14;
const float PUCK_MARK_REACH_M = 0.7;

const float F0_GLASS = 0.04;

// World space, so a pane that is not the rink's own mesh (a leaf of the crew
// door) rattles where it stands.
varying vec3 v_world;
varying vec3 v_world_normal;
// Height in the mesh's space, the rink's: pane_bottom_y is measured in it.
varying float v_height;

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

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_height = VERTEX.y;
}

void fragment() {
	float facing = abs(dot(NORMAL, VIEW));
	float fresnel = F0_GLASS + (1.0 - F0_GLASS) * pow(1.0 - facing, 5.0);
	float block = mix(tint.a, max(tint.a, grazing_block), fresnel);

	// Smudges: a low band of patchy haze. Noise runs along the pane (x + z, so
	// both the side and end runs get it) and up it.
	float along = v_world.x + v_world.z;
	float haze = smoothstep(0.45, 0.8, value_noise(vec2(along * 1.7, v_height * 3.0)));
	float low = 1.0 - smoothstep(pane_bottom_y, pane_bottom_y + smudge_height, v_height);
	float smudge = haze * low;

	float top_edge = step(0.9, v_world_normal.y);

	// UV.x counts panes along the band, UV.y is their width (HockeyRink).
	float to_seam = abs(fract(UV.x + 0.5) - 0.5) * UV.y;
	float seam_soft = max(fwidth(to_seam), 1e-4);
	float seam = 1.0 - smoothstep(seam_half_width, seam_half_width + seam_soft, to_seam);
	block = mix(block, 1.0, seam);

	// The rattle: a damped swing of the pane near the hit, fading along it.
	vec2 from_hit = v_world.xz - rattle_pos.xz;
	float reach = 1.0 - smoothstep(0.0, RATTLE_REACH_M, length(from_hit));
	float life = rattle_strength * (1.0 - rattle_t) * (1.0 - rattle_t);
	float run = (from_hit.x + from_hit.y) * RATTLE_ALONG;
	float swing = sin(rattle_t * RATTLE_SWINGS * 6.2831853 + run);
	float rattle = life * reach * swing;
	vec3 sheen = vec3(0.0);
	if (life * reach > 1e-4) {
		vec3 sideways = normalize(vec3(from_hit.x, 0.0, from_hit.y) + vec3(1e-4, 0.0, 0.0));
		vec3 bend = (VIEW_MATRIX * vec4(sideways, 0.0)).xyz;
		NORMAL = normalize(NORMAL + bend * rattle * RATTLE_BEND);
		block = min(block + life * reach * RATTLE_FROST, 1.0);
		sheen = RATTLE_SHEEN * life * reach * (0.5 + 0.5 * swing);
	}

	float across = UV.x - puck_rattle_pane;
	float ring = puck_rattle_strength * (1.0 - puck_rattle_t) * (1.0 - puck_rattle_t)
			* step(abs(across), 0.5);
	if (ring > 1e-4) {
		float puck_swing = sin(puck_rattle_t * PUCK_SWINGS * 6.2831853);
		// The bow is cos across the pane, so its slope, which is what turns
		// the normal, is -sin: none at the middle, most at the seams.
		vec3 along_pane = cross(vec3(0.0, 1.0, 0.0), v_world_normal);
		vec3 puck_bend = (VIEW_MATRIX * vec4(along_pane, 0.0)).xyz;
		NORMAL = normalize(NORMAL
				- puck_bend * sin(across * 3.14159265) * puck_swing * ring * PUCK_BEND);
		float bow = cos(across * 3.14159265);
		float mark = 1.0 - smoothstep(0.0, PUCK_MARK_REACH_M, distance(v_world, puck_rattle_pos));
		block = min(block + ring * mark * PUCK_FROST, 1.0);
		sheen += RATTLE_SHEEN * ring * bow * (0.5 + 0.5 * puck_swing);
	}

	ALBEDO = mix(tint.rgb * tint.a, separator_colour, seam);
	ALPHA = block;
	METALLIC = 0.0;
	SPECULAR = mix(specular_strength, 0.5, seam);
	ROUGHNESS = mix(mix(roughness_clean, smudge_roughness, smudge), separator_roughness, seam);
	EMISSION = edge_colour * edge_strength * top_edge * (1.0 - seam) + sheen;
}
