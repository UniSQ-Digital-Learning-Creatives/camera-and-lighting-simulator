shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx;

uniform float max_width = 0.0001;
uniform float width_scale = 1.0;
uniform float root_scale = 1.0;
uniform float tip_scale = 0.5;
// Below ~2 px a ribbon covers pixel centers only now and then and breaks into dots.
uniform float min_pixel_width = 2.0;
uniform vec3 root_color : source_color = vec3(0.02, 0.015, 0.01);
uniform vec3 tip_color : source_color = vec3(0.02, 0.015, 0.01);
// Per-channel factors on the root-to-tip color, picked per strand.
uniform vec3 variation_a = vec3(1.0);
uniform vec3 variation_b = vec3(1.0);
uniform float use_groom_color = 0.0;
uniform float roughness : hint_range(0.0, 1.0) = 0.4;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;
// Coverage of a sub-pixel strand is width / pixel; raised to this power. 1 is physically right, but
// one blended pass of strands that thin reads far lighter than the groom does with temporal
// accumulation, so brows and lashes default to 0.5.
uniform float coverage_exponent : hint_range(0.1, 1.0) = 0.5;
// Brows and lashes lie within a fraction of a millimeter of the skin; pulled this far toward the
// camera they stop depth-fighting it (seen as stipple at portrait distance).
uniform float depth_offset = 0.0005;
// Strands in the shadow map are drawn this much wider than they are, standing in for the clumped
// strands a decimated groom leaves out.
uniform float shadow_width_scale = 2.0;
uniform float specular : hint_range(0.0, 1.0) = 0.3;
uniform float root_darkening : hint_range(0.0, 1.0) = 1.0;

varying float v_coverage;
varying float v_t;
varying float v_seed;
varying vec3 v_groom_color;

// Hair simulation (MetaHumanHairSimulator): per guide point, how far it moved from where skinning
// puts it, in skeleton space; CUSTOM0 = (guide a, guide b, weight of a, position along the guide).
uniform sampler2D guide_offsets : hint_default_black, filter_nearest, repeat_disable;
uniform int guide_point_count = 0;

vec3 guide_offset(float p_guide, float p_t) {
	float x = clamp(p_t, 0.0, 1.0) * float(guide_point_count - 1);
	int i = int(floor(x));
	int j = min(i + 1, guide_point_count - 1);
	vec3 a = texelFetch(guide_offsets, ivec2(i, int(p_guide)), 0).xyz;
	vec3 b = texelFetch(guide_offsets, ivec2(j, int(p_guide)), 0).xyz;
	return mix(a, b, x - float(i));
}

vec3 simulated_offset(vec4 p_binding) {
	if (guide_point_count < 2) {
		return vec3(0.0);
	}
	return mix(guide_offset(p_binding.y, p_binding.w), guide_offset(p_binding.x, p_binding.w), p_binding.z);
}

void vertex() {
	VERTEX += simulated_offset(CUSTOM0);
	// Worked in world space (camera facing, pixel width), applied in model space: VERTEX here is the
	// skinned point, relative to the skeleton.
	mat3 to_world = mat3(MODEL_MATRIX);
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 t = normalize(to_world * TANGENT);
	// In a shadow pass the "camera" is the light's, often orthographic: face its view axis, and keep the
	// true width (the pixel clamp below is for the screen; there it would make giant shadow casters).
	vec3 to_camera = IN_SHADOW_PASS ? normalize(INV_VIEW_MATRIX[2].xyz) : normalize(CAMERA_POSITION_WORLD - world);
	vec3 side = cross(t, to_camera);
	float side_length = length(side);
	side = side_length > 1e-5 ? side / side_length : normalize(cross(t, vec3(0.0, 1.0, 0.0)));
	float width = UV2.x * max_width * width_scale * mix(root_scale, tip_scale, UV.y);
	float depth = max(distance(CAMERA_POSITION_WORLD, world), 1e-3);
	// abs(): the projection's Y can be flipped, making [1][1] negative.
	float pixel = depth * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float drawn = IN_SHADOW_PASS ? width * shadow_width_scale : max(width, pixel * min_pixel_width);
	v_coverage = clamp(width / drawn, 0.0, 1.0);
	mat3 to_model = inverse(to_world);
	VERTEX += to_model * (side * (UV.x - 0.5) * drawn + to_camera * depth_offset);
	vec3 n = normalize(cross(side, t));
	n = dot(n, to_camera) < 0.0 ? -n : n;
	NORMAL = normalize(to_model * n);
	TANGENT = normalize(to_model * t);
	BINORMAL = normalize(to_model * side);
	v_t = UV.y;
	v_seed = UV2.y;
	v_groom_color = COLOR.rgb;
}

void fragment() {
	vec3 base = mix(root_color, tip_color, v_t) * mix(variation_a, variation_b, v_seed);
	// Strands near the scalp sit under the rest of the hair and get less light.
	float root_light = mix(root_darkening, 1.0, smoothstep(0.0, 0.35, v_t));
	ALBEDO = mix(base, v_groom_color, use_groom_color) * root_light;
	AO = root_light;
	ROUGHNESS = roughness;
	SPECULAR = specular;
	ANISOTROPY = 0.6;
	// clamp() before pow(): grooms taper to a width of exactly 0 at the tip (Ava's eyelashes do), so
	// v_coverage is 0 at those vertices and interpolates to about -1e-9 at some pixels beside them.
	// pow() of a negative is undefined; NVIDIA computes NaN, and one NaN pixel turns into a black
	// hexagon the size of the DOF blur (webgpu_notes/TASKS.md Â§3).
	ALPHA = pow(clamp(v_coverage, 0.0, 1.0), coverage_exponent) * opacity * (1.0 - 0.6 * smoothstep(0.7, 1.0, v_t));
}
