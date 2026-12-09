// A whole player body in one material. Each vertex carries its ZONE in UV2.x
// (BodyZoneMesh); a zone is one surface of the body as it was authored, painted
// from per-zone arrays that BodyZonePaint compiles out of StandardMaterial3D
// records. Reproduces the standard material for the subset the bodies use:
// albedo × texture × vertex colour, roughness, metallic, the rim, specular 0.5.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Sized by BodyZonePaint.MAX_ZONES.
uniform vec4 zone_albedo[48];   // sRGB rgb, alpha
uniform vec4 zone_pbr[48];      // roughness, metallic, rim, rim tint
uniform vec4 zone_tex[48];      // texture slot (-1 none), u offset, vertex colour (0/1)
uniform vec4 zone_finish[48];   // weave (BodyZonePaint.Weave), clearcoat, clearcoat roughness

// Every body texture is mip-less (stripe ImageTextures, decal viewports), so
// LOD 0 is what the standard material samples too, and it keeps the branch below
// free of derivatives.
uniform sampler2D tex0 : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex1 : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex2 : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex3 : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex4 : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex5 : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex6 : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex7 : source_color, filter_linear_mipmap, repeat_enable;

#ifdef GHOST
uniform float ghost_alpha = 0.3;
#endif

// 1 on a body whose faces bend as they are skinned (SkaterConnectedMesh): each
// fragment is then lit by its face's own facing as drawn, from the position's
// screen derivatives, so every face stays flat however the weights across it
// pull. The vertex normals, set in the bind pose, would be skinned apart from
// each other and shade a bent face as a smear.
instance uniform float flat_from_position = 0.0;

// A quad's two halves are lit as one facet (ConnectedSkinBuilder): `facet` is
// each corner's share on the two ends of the quad's split (xy) and 1 on a quad
// (z); `facet_facing` the quad's normal as skinning carried it at each corner,
// view space.
varying vec3 facet;
varying vec3 facet_facing;

void vertex() {
	facet = CUSTOM0.xyz;
	facet_facing = (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

// A source_color albedo: linear where the renderer lights in linear space, left as
// authored on Compatibility, which does not convert one either.
vec3 albedo_to_light_space(vec3 c) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return c;
#else
	return mix(pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), c * (1.0 / 12.92),
			lessThan(c, vec3(0.04045)));
#endif
}

vec4 sample_slot(int slot, vec2 uv) {
	if (slot == 0) { return textureLod(tex0, uv, 0.0); }
	if (slot == 1) { return textureLod(tex1, uv, 0.0); }
	if (slot == 2) { return textureLod(tex2, uv, 0.0); }
	if (slot == 3) { return textureLod(tex3, uv, 0.0); }
	if (slot == 4) { return textureLod(tex4, uv, 0.0); }
	if (slot == 5) { return textureLod(tex5, uv, 0.0); }
	if (slot == 6) { return textureLod(tex6, uv, 0.0); }
	if (slot == 7) { return textureLod(tex7, uv, 0.0); }
	return vec4(1.0);
}

// A weave's cell across the surface and the depth of its relief, metres. Both
// are a few times life size: at life size neither survives a replay's zoom.
const float KNIT_PITCH_M = 0.008;
const float KNIT_DEPTH_M = 0.0008;
const float GRAIN_PITCH_M = 0.011;
const float GRAIN_DEPTH_M = 0.0009;
// A weave fades out as its cell nears this many cells a pixel, where it would
// shimmer instead of read.
// The fewest and most cells a weave lays across one turn of a part's UVs.
const vec2 WEAVE_CELLS = vec2(32.0, 128.0);
const vec2 WEAVE_FADE_CELLS_PER_PX = vec2(0.22, 0.5);

float weave_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Value noise and its slope: (d/dx, d/dy, value).
vec3 weave_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	vec2 du = 6.0 * f * (1.0 - f);
	float a = weave_hash(i);
	float b = weave_hash(i + vec2(1.0, 0.0));
	float c = weave_hash(i + vec2(0.0, 1.0));
	float d = weave_hash(i + vec2(1.0, 1.0));
	float k = a - b - c + d;
	return vec3(du.x * ((b - a) + k * u.y), du.y * ((c - a) + k * u.x),
			a + (b - a) * u.x + (c - a) * u.y + k * u.x * u.y);
}

// A weave's relief over cell coordinates `q`: (slope in x, slope in y, height
// 0..1). Knit is an air-knit mesh, rows of raised cells staggered by half a
// cell with the holes between them; grain is a leather's pebble.
vec3 weave_relief(int weave, vec2 q) {
	if (weave == 1) {
		// The stagger steps where the row's height is zero, so it never shows.
		q.x += 0.5 * floor(q.y + 0.5);
		float a = 0.5 + 0.5 * cos(TAU * q.x);
		float b = 0.5 + 0.5 * cos(TAU * q.y);
		return vec3(-PI * sin(TAU * q.x) * b, -PI * sin(TAU * q.y) * a, a * b);
	}
	vec3 coarse = weave_noise(q);
	vec3 fine = weave_noise(q * 2.3 + vec2(17.0, 5.0));
	return vec3(coarse.xy + fine.xy * 1.15, coarse.z + fine.z * 0.5) / 1.5;
}

void fragment() {
	int zone = int(round(UV2.x));
	vec4 albedo = zone_albedo[zone];
	albedo.rgb = albedo_to_light_space(albedo.rgb);
	vec4 tex = zone_tex[zone];
	int slot = int(round(tex.x));
	if (slot >= 0) {
		albedo *= sample_slot(slot, UV + vec2(tex.y, 0.0));
	}
	if (tex.z > 0.5) {
		albedo *= COLOR;
	}
	vec4 pbr = zone_pbr[zone];
	// The normal the fragment is lit by, kept in hand: NORMAL read back after a
	// write still gives the interpolated one.
	vec3 lit_normal = normalize(NORMAL);
	if (flat_from_position > 0.5) {
		vec3 px = dFdx(VERTEX);
		vec3 py = dFdy(VERTEX);
		vec3 n = normalize(cross(px, py));
		// Back faces are culled, so the face looks toward the camera at the origin.
		n = dot(n, VERTEX) > 0.0 ? -n : n;
		// A quad is lit by one normal across both halves: the skinned one read
		// where the halves agree on it, at the split's middle, and squared to
		// the split itself, which is this triangle's own edge and exact from
		// the position's derivatives against the corner shares'.
		vec2 sx = dFdx(facet.xy);
		vec2 sy = dFdy(facet.xy);
		float det = sx.x * sy.y - sy.x * sx.y;
		if (facet.z > 0.5 && abs(det) > 1e-12) {
			vec3 split = py * (sx.x + sx.y) - px * (sy.x + sy.y);
			vec2 to_middle = vec2(0.5) - facet.xy;
			vec2 step = vec2(sy.y * to_middle.x - sy.x * to_middle.y,
					sx.x * to_middle.y - sx.y * to_middle.x) / det;
			vec3 q = facet_facing + dFdx(facet_facing) * step.x + dFdy(facet_facing) * step.y;
			q -= split * (dot(q, split) / max(dot(split, split), 1e-30));
			float len = length(q);
			if (len > 1e-6) {
				n = q / len;
			}
		}
		lit_normal = n;
		NORMAL = n;
	}
	vec4 finish = zone_finish[zone];
	int weave = int(round(finish.x));
	float rough = pbr.x;
	if (weave > 0) {
		// The body's UVs wrap each part, U round it and V along it, at whatever
		// stretch the part's size gives. The weave is laid in them at the power
		// of two nearest its real pitch, so it closes round the wrap and its
		// cells stay near one size on a sleeve and a torso alike. Where a face's
		// UVs are sheared the estimate runs away, and the bounds hold it to
		// what a body part can measure.
		vec3 px = dFdx(VERTEX);
		vec3 py = dFdy(VERTEX);
		vec2 ux = dFdx(UV);
		vec2 uy = dFdy(UV);
		float det = ux.x * uy.y - uy.x * ux.y;
		if (abs(det) > 1e-12) {
			vec2 metres = vec2(length(px * uy.y - py * ux.y), length(py * ux.x - px * uy.x))
					/ abs(det);
			float pitch = weave == 1 ? KNIT_PITCH_M : GRAIN_PITCH_M;
			float depth = weave == 1 ? KNIT_DEPTH_M : GRAIN_DEPTH_M;
			vec2 cells = clamp(exp2(round(log2(metres / pitch))), WEAVE_CELLS.x, WEAVE_CELLS.y);
			vec2 cells_per_px = abs(ux) * cells.x + abs(uy) * cells.y;
			float seen = 1.0 - smoothstep(WEAVE_FADE_CELLS_PER_PX.x,
					WEAVE_FADE_CELLS_PER_PX.y, max(cells_per_px.x, cells_per_px.y));
			if (seen > 0.0) {
				vec3 relief = weave_relief(weave, UV * cells);
				// The relief's slope across the screen, turned into the surface's
				// own tilt: no tangents, so a sheared UV tilts it truly.
				vec2 rise = relief.xy * cells;
				float rise_x = dot(rise, ux);
				float rise_y = dot(rise, uy);
				vec3 r1 = cross(py, lit_normal);
				vec3 r2 = cross(lit_normal, px);
				float area = dot(px, r1);
				vec3 tilt = sign(area) * (rise_x * r1 + rise_y * r2);
				NORMAL = normalize(abs(area) * lit_normal - tilt * depth * seen);
				// The hollows hold shadow and a mesh's holes show the dark under it.
				float hollow = (1.0 - relief.z) * seen;
				albedo.rgb *= 1.0 - hollow * (weave == 1 ? 0.12 : 0.10);
				rough = mix(rough, min(rough + 0.12, 1.0), hollow);
			}
		}
	}
	ALBEDO = albedo.rgb;
	ROUGHNESS = rough;
	CLEARCOAT = finish.y;
	CLEARCOAT_ROUGHNESS = finish.z;
	METALLIC = pbr.y;
	SPECULAR = 0.5;
	RIM = pbr.z;
	RIM_TINT = pbr.w;
#ifdef GHOST
	ALPHA = albedo.a * ghost_alpha;
#endif
}
