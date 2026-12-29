// Tones a crest drawn behind lettering: its colour pulled toward its own grey,
// then darkened, then mixed into the flat ground it lies on. The mix is how a
// crest fades: its fruit is overlapping shapes, and alpha would show each one
// through the next.
shader_type canvas_item;

uniform float saturation : hint_range(0.0, 1.0) = 1.0;
uniform float value : hint_range(0.0, 1.0) = 1.0;
uniform vec4 ground : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float strength : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	float grey = dot(COLOR.rgb, vec3(0.299, 0.587, 0.114));
	vec3 toned = mix(vec3(grey), COLOR.rgb, saturation) * value;
	COLOR.rgb = mix(ground.rgb, toned, strength);
}
