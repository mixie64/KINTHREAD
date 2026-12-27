shader_type canvas_item;
// 主标题金属质感：自上而下由暖象牙色过渡到古金色，带极轻的顶部高光。
uniform vec4 top_color : source_color = vec4(0.992, 0.953, 0.847, 1.0);
uniform vec4 bottom_color : source_color = vec4(0.816, 0.612, 0.337, 1.0);
uniform float gradient_top = 24.0;
uniform float gradient_bottom = 124.0;

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float g = clamp((VERTEX.y - gradient_top) / max(gradient_bottom - gradient_top, 1.0), 0.0, 1.0);
	g = g * g * (3.0 - 2.0 * g);
	vec3 col = mix(top_color.rgb, bottom_color.rgb, g);
	// 顶部窄高光，模拟旧书烫金字在烛光下的反射
	float sheen = smoothstep(0.0, 0.10, g) * (1.0 - smoothstep(0.10, 0.30, g));
	col += vec3(0.06, 0.05, 0.035) * sheen;
	COLOR = vec4(col, tex.a) * COLOR;
}
