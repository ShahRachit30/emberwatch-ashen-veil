shader_type canvas_item;

uniform vec4 dark_color : source_color = vec4(0.055, 0.055, 0.065, 1.0);
uniform vec4 light_color : source_color = vec4(0.91, 0.90, 0.84, 1.0);
uniform vec4 accent_color : source_color = vec4(0.90, 0.22, 0.22, 1.0);
uniform float dither_strength : hint_range(0.0, 1.0) = 1.0;
uniform float pixel_scale : hint_range(1.0, 8.0) = 2.0;
uniform float glitch_amount : hint_range(0.0, 1.0) = 0.0;
uniform float invert_flash : hint_range(0.0, 1.0) = 0.0;

float bayer4x4(vec2 pos) {
	int x = int(mod(pos.x, 4.0));
	int y = int(mod(pos.y, 4.0));
	int idx = y * 4 + x;
	float m[16] = float[16](
		 0.0/16.0,  8.0/16.0,  2.0/16.0, 10.0/16.0,
		12.0/16.0,  4.0/16.0, 14.0/16.0,  6.0/16.0,
		 3.0/16.0, 11.0/16.0,  1.0/16.0,  9.0/16.0,
		15.0/16.0,  7.0/16.0, 13.0/16.0,  5.0/16.0
	);
	return m[idx];
}

void fragment() {
	vec2 uv = UV;
	if (glitch_amount > 0.001) {
		float band = floor(uv.y * 28.0);
		float jitter = fract(sin(band * 91.7 + TIME * 43.0) * 43758.5453) - 0.5;
		uv.x += jitter * 0.03 * glitch_amount;
	}

	vec4 src = texture(TEXTURE, uv);
	if (dither_strength < 0.05) {
		COLOR = mix(src, vec4(1.0 - src.rgb, src.a), invert_flash);
	} else {
		// Detect danger accent pixels (strong red/warm saturation relative to green/blue)
		float accent_signal = src.r - max(src.g, src.b);
		vec2 px = floor(FRAGCOORD.xy / pixel_scale);
		float threshold = bayer4x4(px);

		float lum = dot(src.rgb, vec3(0.299, 0.587, 0.114));
		vec3 dithered = lum > threshold ? light_color.rgb : dark_color.rgb;

		if (accent_signal > 0.22 && src.r > 0.35) {
			float accent_mask = step(threshold * 0.65, src.r);
			dithered = mix(dark_color.rgb, accent_color.rgb, accent_mask);
		}

		vec3 final_rgb = mix(src.rgb, dithered, dither_strength);
		final_rgb = mix(final_rgb, vec3(1.0) - final_rgb, invert_flash);
		COLOR = vec4(final_rgb, src.a);
	}
}
