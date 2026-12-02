// Дорожное полотно: асфальт и разметка в одном слое — разметка рисуется шейдером, а не лежит отдельной
// плоскостью поверх асфальта.  Двум слоям на одной высоте видеокарта не может точно сказать, какой ближе,
// и они мерцают; здесь слой один, и мерцать нечему.
// UV — (поперёк дороги от оси, м; вдоль дороги, м), UV2 — (до начала полотна, до конца полотна),
// CUSTOM0 — (число полос, односторонняя ли, половина ширины, вид дороги).  У перекрёстков полос 0.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform bool use_textures = false;
uniform float tile = 4.0;
uniform vec3 base_color : source_color = vec3(0.09, 0.09, 0.095);
uniform vec3 paint_color : source_color = vec3(0.78, 0.78, 0.76);

global uniform float dd_wet;

varying vec3 wpos;
varying flat vec4 par;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	par = CUSTOM0;
}

// полоса шириной w вокруг линии x = c, со сглаженным краем
float line(float x, float c, float w) {
	float d = abs(x - c) - w * 0.5;
	float aa = max(fwidth(x), 1e-4);
	return 1.0 - smoothstep(-aa, aa, d);
}

float dash(float s, float on, float period) {
	float f = mod(s, period);
	float aa = max(fwidth(s), 1e-4);
	return smoothstep(0.0, aa, f) * (1.0 - smoothstep(on - aa, on, f));
}

void fragment() {
	vec2 uv = wpos.xz / tile;
	vec3 albedo = base_color;
	float rough = 0.9;
	float ao = 1.0;
	vec3 nm = vec3(0.5, 0.5, 1.0);
	if (use_textures) {
		albedo = texture(albedo_tex, uv).rgb;
		// тот же асфальт крупнее и повёрнутый: издали плитка текстуры не читается
		vec3 far_tex = texture(albedo_tex, uv.yx * 0.23 + 0.37).rgb;
		albedo = mix(albedo, far_tex, 0.35);
		vec3 arm = texture(arm_tex, uv).rgb;
		ao = arm.r;
		rough = arm.g;
		nm = texture(normal_tex, uv).rgb;
	}
	float n1 = texture(noise_tex, wpos.xz * 0.011).r;
	float n2 = texture(noise_tex, wpos.xz * 0.07 + 0.5).r;
	albedo *= 0.82 + 0.36 * n1;                        // пятна: где-то асфальт светлее, где-то темнее

	float lanes = floor(par.x + 0.5);
	float hw = par.z;
	float paint = 0.0;
	if (lanes > 0.5) {
		float x = UV.x;
		float s = UV.y;
		float d0 = UV2.x;
		float d1 = UV2.y;
		float near_end = min(d0, d1);
		bool oneway = par.y > 0.5;
		float lw = (2.0 * hw - 0.9) / lanes;            // ширина полосы; у бордюра — лоток 0,45 м
		// «зебра» и стоп-линия у перекрёстка
		float zebra = 0.0;
		if (near_end > 0.9 && near_end < 4.9 && par.w > 0.5) {
			float aa = max(fwidth(x), 1e-4);
			float st = mod(x + hw, 1.0);
			zebra = smoothstep(0.0, aa, st) * (1.0 - smoothstep(0.42 - aa, 0.42, st)) * step(abs(x), hw - 0.35);
		}
		float stop = 0.0;
		if (par.w > 0.5) {
			// стоп-линия — только на «своей» стороне дороги (правой по ходу)
			stop = line(d1, 6.0, 0.4) * step(x, -0.08) * step(-hw + 0.45, x);
			stop = max(stop, line(d0, 6.0, 0.4) * step(0.08, x) * step(x, hw - 0.45));
			if (oneway) stop = line(d1, 6.0, 0.4) * step(abs(x), hw - 0.45);
		}
		float mid = step(6.4, near_end);                // у перекрёстка продольных линий нет
		float lines = 0.0;
		if (!oneway) {
			if (lanes > 2.5) {
				lines = max(line(x, -0.14, 0.12), line(x, 0.14, 0.12));     // двойная сплошная
			} else {
				lines = line(x, 0.0, 0.12) * dash(s, 3.0, 4.5);             // осевая прерывистая (короткий разрыв)
			}
		}
		for (float k = 1.0; k < lanes - 0.5; k += 1.0) {
			float c = -hw + 0.45 + lw * k;
			if (!oneway && abs(c) < 0.3) continue;
			lines = max(lines, line(x, c, 0.12) * dash(s, 1.5, 6.0));
		}
		lines = max(lines, line(abs(x), hw - 0.45, 0.1) * step(3.5, hw));   // краевая — на широких дорогах
		paint = max(max(lines * mid, zebra), stop);
		paint *= 0.55 + 0.45 * smoothstep(0.25, 0.6, n2);                   // краска стёрта пятнами
	}
	albedo = mix(albedo, paint_color, paint);
	rough = mix(rough, 0.62, paint);

	// дождь: мокрый асфальт темнее и глаже, в низинах — лужи
	float wet = dd_wet;
	float puddle = wet * smoothstep(0.52, 0.66, n1 * 0.6 + n2 * 0.4);
	albedo *= 1.0 - 0.45 * wet;
	rough = mix(rough, 0.32, wet * 0.8);
	rough = mix(rough, 0.03, puddle);
	nm = mix(nm, vec3(0.5, 0.5, 1.0), puddle);

	ALBEDO = albedo;
	ROUGHNESS = rough;
	METALLIC = 0.0;
	AO = ao;
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = 1.0;
}
