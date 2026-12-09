shader_type spatial;
render_mode cull_back;

// The bowl's poured concrete (ArenaDeckMesh's terraces): its color, mottled the
// way a slab cures unevenly and speckled with aggregate, laid in world space so
// it runs unbroken across steps and sections.

uniform vec4 color : source_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform float mottle = 0.22;
uniform float speckle = 0.10;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	return mix(
			mix(mix(hash(i), hash(i + vec3(1.0, 0.0, 0.0)), u.x),
				mix(hash(i + vec3(0.0, 1.0, 0.0)), hash(i + vec3(1.0, 1.0, 0.0)), u.x), u.y),
			mix(mix(hash(i + vec3(0.0, 0.0, 1.0)), hash(i + vec3(1.0, 0.0, 1.0)), u.x),
				mix(hash(i + vec3(0.0, 1.0, 1.0)), hash(i + vec3(1.0, 1.0, 1.0)), u.x), u.y),
			u.z);
}

void fragment() {
	// Patches a metre or so across, broken up by a finer pass.
	float cure = value_noise(world_pos * 0.9) * 0.65 + value_noise(world_pos * 3.7) * 0.35;
	// Aggregate: a grain a few centimetres across, gone at a distance where it
	// would only shimmer.
	float grain_px = length(fwidth(world_pos)) * 40.0;
	float grain = (value_noise(world_pos * 40.0) - 0.5) * (1.0 - smoothstep(0.4, 1.0, grain_px));
	float shade = 1.0 + (cure - 0.5) * 2.0 * mottle + grain * 2.0 * speckle;
	ALBEDO = color.rgb * shade;
	ROUGHNESS = mix(0.85, 1.0, cure);
}
