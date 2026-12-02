// Небо: градиент от горизонта к зениту, солнце с ореолом, луна, звёзды и облака.
// Цвета задаёт игра по времени суток (game/world/sky.gd).
shader_type sky;

uniform vec3 zenith : source_color = vec3(0.16, 0.34, 0.68);
uniform vec3 horizon : source_color = vec3(0.62, 0.74, 0.86);
uniform vec3 ground : source_color = vec3(0.2, 0.2, 0.2);
uniform vec3 cloud_lit : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 cloud_shade : source_color = vec3(0.55, 0.6, 0.7);
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.45;
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform float energy = 1.0;
uniform sampler2D cloud_noise : repeat_enable, filter_linear_mipmap;

float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float fbm(vec2 p) {
	float v = texture(cloud_noise, p).r * 0.55;
	v += texture(cloud_noise, p * 2.03 + 0.31).r * 0.28;
	v += texture(cloud_noise, p * 4.11 + 0.73).r * 0.17;
	return v;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float up = dir.y;
	vec3 col = mix(horizon, zenith, pow(clamp(up, 0.0, 1.0), 0.5));
	if (up < 0.0) {
		col = mix(horizon, ground, clamp(-up * 5.0, 0.0, 1.0));
	}
	float sun_amount = 0.0;
	if (LIGHT0_ENABLED) {
		float c = max(dot(dir, LIGHT0_DIRECTION), 0.0);
		// ореол вокруг солнца: широкий слабый и узкий яркий
		vec3 glow = LIGHT0_COLOR * (pow(c, 8.0) * 0.18 + pow(c, 180.0) * 0.6);
		col += glow * clamp(LIGHT0_ENERGY, 0.0, 2.0) * 0.5;
		sun_amount = c;
		if (!AT_CUBEMAP_PASS && up > -0.02) {
			float disk = smoothstep(0.99985, 0.99995, c);
			col += LIGHT0_COLOR * disk * 12.0 * clamp(LIGHT0_ENERGY, 0.0, 1.0);
		}
	}
	if (!AT_CUBEMAP_PASS && night > 0.01 && up > 0.0) {
		// звёзды: по одной на ячейку воображаемой сетки на небесной сфере
		vec3 p = dir * 140.0;
		vec3 ip = floor(p);
		float h = hash31(ip);
		float d = length(fract(p) - 0.5);
		float star = step(0.9965, h) * smoothstep(0.42, 0.0, d) * (0.4 + 0.6 * hash31(ip + 7.0));
		col += vec3(star) * night * smoothstep(0.0, 0.25, up) * 1.6;
	}
	if (LIGHT1_ENABLED && !AT_CUBEMAP_PASS) {
		float cm = dot(dir, LIGHT1_DIRECTION);
		float moon = smoothstep(0.99975, 0.99988, cm);
		col = mix(col, vec3(0.93, 0.94, 1.0) * 1.3, moon * night);
		col += vec3(0.5, 0.6, 0.9) * pow(max(cm, 0.0), 300.0) * 0.12 * night;
	}
	// облака — слой на большой высоте; у горизонта сходят на нет
	if (up > 0.02 && cloud_cover > 0.01) {
		vec2 uv = dir.xz / (up + 0.12) * 0.07 + vec2(TIME * 0.0012, TIME * 0.0004);
		float n = fbm(uv);
		float dens = smoothstep(1.0 - cloud_cover * 0.75, 1.0 - cloud_cover * 0.75 + 0.22, n + 0.18);
		dens *= smoothstep(0.02, 0.2, up);
		// свет: со стороны солнца облако светлее, в толще — темнее
		float n2 = fbm(uv + vec2(0.012, 0.006));
		float light = clamp(0.55 + (n - n2) * 6.0 + pow(sun_amount, 6.0) * 0.5, 0.0, 1.0);
		vec3 cc = mix(cloud_shade, cloud_lit, light);
		col = mix(col, cc, dens * 0.92);
	}
	COLOR = col * energy;
}
