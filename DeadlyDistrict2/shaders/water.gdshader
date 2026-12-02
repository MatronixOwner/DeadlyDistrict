// Море: рябь из двух бегущих слоёв шума, отражение неба и блики солнца.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 deep : source_color = vec3(0.012, 0.055, 0.075);
uniform vec3 shallow : source_color = vec3(0.03, 0.16, 0.17);
uniform float wave = 1.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float height(vec2 p) {
	float a = texture(noise_tex, p * 0.013 + TIME * vec2(0.006, 0.004)).r;
	float b = texture(noise_tex, p * 0.047 - TIME * vec2(0.011, 0.017)).r;
	float c = texture(noise_tex, p * 0.19 + TIME * vec2(0.03, -0.02)).r;
	return a * 0.55 + b * 0.3 + c * 0.15;
}

void fragment() {
	vec2 p = wpos.xz;
	float e = 0.35;
	float h0 = height(p);
	float hx = height(p + vec2(e, 0.0));
	float hz = height(p + vec2(0.0, e));
	// вдали рябь сглаживается: иначе она рябит в глазах
	float dist = length(VERTEX);
	float calm = 1.0 / (1.0 + dist * 0.006);
	vec3 n = normalize(vec3((h0 - hx) * 2.4 * wave * calm, 1.0, (h0 - hz) * 2.4 * wave * calm));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float crest = smoothstep(0.55, 0.75, h0);
	ALBEDO = mix(deep, shallow, crest * 0.6);
	ROUGHNESS = 0.035 + 0.05 * (1.0 - calm);
	METALLIC = 0.0;
	SPECULAR = 0.65;
}
