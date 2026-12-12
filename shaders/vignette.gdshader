shader_type canvas_item;

uniform float radius : hint_range(0.1, 1.5) = 0.85;
uniform float softness : hint_range(0.05, 1.0) = 0.45;
uniform float darkness : hint_range(0.0, 1.0) = 0.72;

void fragment() {
	vec2 centered = UV - vec2(0.5);
	float dist = length(centered);
	float vig = smoothstep(radius - softness, radius, dist);
	COLOR = vec4(0.02, 0.02, 0.03, vig * darkness);
}
