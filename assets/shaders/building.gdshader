shader_type spatial;
// Placeholder building facade: a coloured box with a procedural window grid.
// Used with a MultiMesh: each instance's colour comes from COLOR and its
// "glassiness" (0 = plaster house, 1 = glass tower) from INSTANCE_CUSTOM.r.

uniform vec3 window_color : source_color = vec3(0.10, 0.15, 0.20);
uniform float floor_height = 3.4;
uniform float window_spacing = 3.2;

varying vec3 local_pos;     // metres from the building centre
varying vec3 local_normal;
varying vec3 building_size;
varying vec3 base_color;
varying float glass;

void vertex() {
	building_size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	local_pos = VERTEX * building_size;
	local_normal = NORMAL;
	base_color = pow(COLOR.rgb, vec3(2.2));  // sRGB colour picks -> linear light
	glass = INSTANCE_CUSTOM.r;
}

void fragment() {
	if (abs(local_normal.y) > 0.5) {
		// Roof
		ALBEDO = base_color * 0.6;
		ROUGHNESS = 0.95;
	} else {
		float along = abs(local_normal.x) > 0.5 ? local_pos.z : local_pos.x;
		float height_above_ground = local_pos.y + building_size.y * 0.5;
		float floor_index = height_above_ground / floor_height;

		float margin_x = mix(0.22, 0.04, glass);
		float margin_y = mix(0.28, 0.08, glass);
		float wx = fract(along / window_spacing);
		float wy = fract(floor_index);
		float window = step(margin_x, wx) * step(wx, 1.0 - margin_x)
			* step(margin_y, wy) * step(wy, 1.0 - margin_y * 0.6);
		// No windows on the ground floor or in the top parapet.
		window *= step(1.0, floor_index) * step(height_above_ground, building_size.y - 1.0);

		vec3 glass_tint = mix(window_color, base_color * 0.5 + window_color, glass * 0.5);
		ALBEDO = mix(base_color, glass_tint, window);
		ROUGHNESS = mix(0.85, 0.12, window);
		METALLIC = window * mix(0.2, 0.7, glass);
	}
}
