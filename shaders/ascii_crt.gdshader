shader_type canvas_item;

uniform float scanline_strength : hint_range(0.0, 0.5) = 0.14;
uniform float glitch_amount : hint_range(0.0, 1.0) = 0.0;
uniform float invert_flash : hint_range(0.0, 1.0) = 0.0;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.45;

void fragment() {
	vec2 uv = UV;
	if (glitch_amount > 0.001) {
		float band = floor(uv.y * 32.0);
		float jitter = fract(sin(band * 91.7 + TIME * 48.0) * 43758.5453) - 0.5;
		uv.x += jitter * 0.03 * glitch_amount;
	}

	vec4 c = texture(TEXTURE, uv);
	float scan = sin(FRAGCOORD.y * 1.5) * 0.5 + 0.5;
	c.rgb *= 1.0 - scanline_strength * scan;

	float dist = length(UV - vec2(0.5));
	float vig = smoothstep(0.45, 0.85, dist);
	c.rgb *= 1.0 - vig * vignette_strength;

	c.rgb = mix(c.rgb, vec3(1.0) - c.rgb, invert_flash);
	COLOR = c;
}
