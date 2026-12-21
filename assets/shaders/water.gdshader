shader_type spatial;
// Simple animated sea: two scrolling noise normal maps over a deep teal colour.

uniform vec3 water_color : source_color = vec3(0.02, 0.22, 0.26);
uniform sampler2D normal_noise : hint_normal, repeat_enable;
uniform float uv_scale = 0.015;
uniform float wave_speed = 0.02;

void fragment() {
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 uv = world.xz * uv_scale;
	vec3 n1 = texture(normal_noise, uv + TIME * wave_speed * vec2(1.0, 0.4)).rgb;
	vec3 n2 = texture(normal_noise, uv * 1.7 - TIME * wave_speed * vec2(0.3, 1.0)).rgb;
	NORMAL_MAP = mix(n1, n2, 0.5);
	NORMAL_MAP_DEPTH = 0.5;
	ALBEDO = water_color;
	ROUGHNESS = 0.08;
	METALLIC = 0.1;
	SPECULAR = 0.6;
}
