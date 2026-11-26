shader_type spatial;
render_mode blend_premul_alpha, depth_draw_never, cull_back, specular_schlick_ggx;

uniform float roughness : hint_range(0.0, 1.0) = 0.04;

void fragment() {
	ALBEDO = vec3(0.0);
	ALPHA = 0.0;
	ROUGHNESS = roughness;
	SPECULAR = 0.5;
}
