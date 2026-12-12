shader_type canvas_item;

uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float invert_amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = UV;
	if (amount > 0.001) {
		float slice = floor(uv.y * 24.0);
		float rnd = fract(sin(slice * 12.9898 + TIME * 60.0) * 43758.5453) - 0.5;
		uv.x += rnd * 0.04 * amount;
	}
	vec4 c = texture(TEXTURE, uv);
	c.rgb = mix(c.rgb, 1.0 - c.rgb, invert_amount);
	COLOR = c;
}
