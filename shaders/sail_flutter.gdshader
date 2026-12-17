shader_type canvas_item;

uniform vec4 sail_area = vec4(0.31, 0.54, 0.16, 0.20);
uniform float phase = 0.0;

void fragment() {
	// Confine the motion to the canvas of the main sail, clear of the yard and hull.
	vec2 sail = (UV - sail_area.xy) / sail_area.zw;
	float weight = 1.0 - smoothstep(0.25, 1.0, length(sail));
	float wind = TIME * 4.2 + phase;
	float ripple = sin(UV.y * 34.0 - wind);
	float gust = 0.7 + 0.3 * sin(wind * 0.37);
	vec2 displacement = vec2(ripple * 0.017, ripple * 0.006) * weight * gust;
	vec4 sample_color = texture(TEXTURE, UV + displacement);
	sample_color.rgb *= 1.0 + ripple * weight * gust * 0.075;
	COLOR = sample_color;
}
