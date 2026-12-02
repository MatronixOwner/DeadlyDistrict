// Фасад дома.  Стена — плоскость; окна, рамы, откосы и комнаты за стёклами рисует шейдер:
//   * проём утоплен в стену — откосы видны под углом (сдвиг по лучу зрения);
//   * за стеклом «комната»: луч зрения продолжается внутрь и упирается в стену, пол или потолок;
//   * ночью часть комнат светится (у каждой свой оттенок света), днём стекло отражает небо.
// Данные дома приходят с вершинами: UV — метры вдоль стены и вверх, UV2 — ширина и высота стены,
// CUSTOM0 — (шаг окон, высота этажа, высота первого этажа, случайное число дома),
// CUSTOM1 — (ширина окна и высота окна в долях ячейки, стиль, первый этаж: 0 — жильё, 1 — витрины).
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D wall_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wall_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wall_arm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_textures = false;
uniform float wall_tile = 2.5;
uniform float wall_roughness = 0.85;
uniform float normal_strength = 1.0;
uniform vec3 frame_color : source_color = vec3(0.86, 0.86, 0.84);
uniform vec3 trim_color : source_color = vec3(0.72, 0.70, 0.66);
uniform vec3 plinth_color : source_color = vec3(0.36, 0.35, 0.34);
uniform float glass_wall = 0.0;         // 1 — стена из стекла целиком (офисные башни)

global uniform float dd_night;

varying flat vec4 par0;
varying flat vec4 par1;
varying flat vec2 wall_size;
varying flat vec3 tint;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec3 hash23(vec2 p) {
	return vec3(hash21(p), hash21(p + 17.13), hash21(p + 39.7));
}

void vertex() {
	par0 = CUSTOM0;
	par1 = CUSTOM1;
	wall_size = UV2;
	tint = COLOR.rgb;
}

// комната за стеклом: rp — точка входа (x, y — в ячейке, м), dir — луч внутрь, box — ширина, высота, глубина
vec3 room(vec3 rp, vec3 dir, vec3 box, vec2 cell, float seed, bool shop, out float depth_k) {
	float tx = dir.x > 0.0 ? (box.x - rp.x) / max(dir.x, 1e-4) : rp.x / max(-dir.x, 1e-4);
	float ty = dir.y > 0.0 ? (box.y - rp.y) / max(dir.y, 1e-4) : rp.y / max(-dir.y, 1e-4);
	float tz = box.z / max(-dir.z, 1e-4);
	float t = min(tz, min(tx, ty));
	vec3 hit = rp + dir * t;
	vec3 base = 0.45 + 0.5 * hash23(cell + seed);
	base = mix(vec3(dot(base, vec3(0.333))), base, 0.35);       // стены комнат — приглушённых цветов
	vec3 col;
	if (t == tz) {
		col = base * 0.9;
		if (shop) {
			// магазин: на дальней стене полки с товаром — ряды цветных пятен
			float shelf = fract(hit.y * 1.9);
			vec2 item = floor(vec2(hit.x * 3.3, hit.y * 1.9));
			vec3 goods = 0.25 + 0.7 * hash23(item + seed);
			col = shelf < 0.12 ? base * 0.35 : mix(base * 0.5, goods, step(0.3, hash21(item * 1.3 + seed)) * step(shelf, 0.78));
		} else {
			// комната: на дальней стене тёмный прямоугольник — дверь или шкаф, рядом картина
			float door = hash21(cell * 1.7 + seed);
			float dx = abs(hit.x / box.x - (0.25 + 0.5 * door));
			if (dx < 0.13 && hit.y < box.y * 0.72) col *= 0.4;
			float px = abs(hit.x / box.x - fract(door + 0.45));
			if (px < 0.07 && abs(hit.y / box.y - 0.55) < 0.09) col = 0.3 + 0.5 * hash23(cell + 5.0);
		}
	} else if (t == ty) {
		col = dir.y > 0.0 ? vec3(0.85, 0.85, 0.83) : vec3(0.3, 0.24, 0.18);
		// на потолке — светильники
		if (dir.y > 0.0 && shop && fract(hit.z * 0.6) < 0.2 && fract(hit.x * 0.5) < 0.6) col = vec3(1.6);
	} else {
		col = base * 0.6;
	}
	depth_k = clamp(-hit.z / box.z, 0.0, 1.0);
	return col;
}

void fragment() {
	vec3 T = normalize(TANGENT);
	vec3 N = normalize(NORMAL);
	vec3 UPV = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	vec3 V = normalize(VIEW);
	vec3 vts = vec3(dot(V, T), dot(V, UPV), max(dot(V, N), 0.06));     // к камере: вправо, вверх, от стены

	float bay_w = max(par0.x, 0.5);
	float floor_h = max(par0.y, 1.0);
	float gf_h = max(par0.z, 1.0);
	float seed = floor(par0.w * 16.0 + 0.5) / 16.0;     // округлено: иначе случайные числа «шумят» от точки к точке
	float W = wall_size.x;
	float H = wall_size.y;
	float x = UV.x;
	float y = UV.y;
	float parapet = 0.9;

	float nb = max(1.0, floor(W / bay_w + 0.5));
	float bw = W / nb;
	float bx = floor(x / bw);
	float fx = x - bx * bw;
	bool ground = y < gf_h;
	float fl = ground ? 0.0 : 1.0 + floor((y - gf_h) / floor_h);
	float fh = ground ? gf_h : floor_h;
	float fy = ground ? y : (y - gf_h) - (fl - 1.0) * floor_h;
	bool top = y > H - parapet;
	bool shop = par1.w > 0.5 && ground;
	vec2 cell = vec2(bx, fl);

	// проём в ячейке (метры)
	float ww = clamp(par1.x, 0.2, 0.96) * bw;
	float wh = clamp(par1.y, 0.2, 0.9) * floor_h;
	float x0 = (bw - ww) * 0.5;
	float y0 = (floor_h - wh) * 0.5 + 0.08;
	float inset = 0.16;
	float room_d = 4.6;
	bool door = false;
	if (ground) {
		if (shop) {
			// витрина: почти во всю ячейку, над ней — полоса вывески
			ww = bw - 0.7;
			x0 = 0.35;
			y0 = 0.45;
			wh = gf_h - 0.95 - y0;
			inset = 0.28;
			room_d = 7.0;
			if (hash21(vec2(bx, seed)) < 0.3) { y0 = 0.06; wh = 2.45; ww = min(ww, 1.9); x0 = (bw - ww) * 0.5; door = true; }
		} else {
			y0 = 1.25;
			wh = min(wh, gf_h - y0 - 0.5);
			// подъезд — в средней ячейке стены
			if (abs(bx - floor(nb * 0.5)) < 0.5 && W > 9.0) { ww = 1.5; x0 = (bw - ww) * 0.5; y0 = 0.06; wh = 2.3; door = true; }
		}
	}
	if (glass_wall > 0.5 && !ground) {
		ww = bw - 0.16; x0 = 0.08; y0 = 0.12; wh = floor_h - 0.24; inset = 0.05;
	}

	vec2 p0 = vec2(fx, fy);
	vec2 p1 = p0 - vts.xy / vts.z * inset;
	bool in0 = !top && p0.x > x0 && p0.x < x0 + ww && p0.y > y0 && p0.y < y0 + wh;
	bool in1 = p1.x > x0 && p1.x < x0 + ww && p1.y > y0 && p1.y < y0 + wh;

	// --- стена
	vec3 albedo;
	float rough = wall_roughness;
	float ao = 1.0;
	vec3 nrm = N;
	vec2 wuv = vec2(x, -y) / wall_tile + vec2(seed * 7.3, seed * 3.1);
	if (use_textures) {
		albedo = texture(wall_albedo, wuv).rgb * tint;
		vec3 arm = texture(wall_arm, wuv).rgb;
		ao = arm.r;
		rough = arm.g;
		// карта нормалей хранит только два канала (так она сжата): третий восстанавливается
		vec2 nxy = (texture(wall_normal, wuv).rg * 2.0 - 1.0) * normal_strength;
		float nz = sqrt(max(1.0 - dot(nxy, nxy), 0.05));
		nrm = normalize(T * nxy.x + UPV * nxy.y + N * nz);
	} else {
		albedo = tint;
	}
	float metallic = 0.0;
	float spec = 0.5;
	vec3 emission = vec3(0.0);

	if (!in0) {
		// отделка вокруг проёма: подоконник, пояс между этажами, цоколь, парапет
		bool sill = !top && p0.x > x0 - 0.1 && p0.x < x0 + ww + 0.1 && p0.y > y0 - 0.13 && p0.y <= y0 && !door;
		bool band = !ground && fy < 0.14 && par1.z > 0.5;
		bool cornice = top && y < H - parapet + 0.32;
		if (sill || band || cornice) { albedo = trim_color; rough = 0.7; nrm = N; }
		if (y < 0.5) { albedo = mix(albedo, plinth_color, 0.85); rough = 0.8; }
		if (shop && fy > gf_h - 0.88 && fy < gf_h - 0.14 && fx > 0.25 && fx < bw - 0.25) {
			// вывеска: у каждого магазина своя — тёмная или цветная полоса с «буквами».
			// Буквы — условные: ряд светлых знаков разной ширины, издали читается как надпись
			vec3 sc = hash23(vec2(bx, seed * 3.7));
			bool dark = hash21(vec2(bx * 5.1, seed)) < 0.45;
			vec3 bg = dark ? vec3(0.05, 0.05, 0.06) : mix(vec3(0.5), 0.15 + 0.6 * sc, 0.8);
			vec3 ink = dark ? mix(vec3(0.95), 0.4 + 0.6 * sc, 0.5) : vec3(0.96);
			float cw = 0.26;
			float margin = 0.5 + 0.8 * hash21(vec2(bx, seed + 2.0));
			float gx = (fx - margin) / cw;
			float gid = floor(gx);
			float gh = hash21(vec2(gid + bx * 17.0, seed));
			float yy = (fy - (gf_h - 0.51)) / 0.2;                 // -1..1 по высоте строки
			bool inside = fx > margin && fx < bw - margin && abs(yy) < 1.0 && gh > 0.16;
			float gf_ = fract(gx);
			// знак: вертикальные и горизонтальные штрихи в клетке
			bool stroke = gf_ > 0.14 && gf_ < 0.86 && (gf_ < 0.32 || gf_ > 0.68 || abs(yy - (gh * 2.0 - 1.0) * 0.7) < 0.22 || (gh > 0.6 && abs(yy) > 0.78));
			bool letter = inside && stroke;
			albedo = letter ? ink : bg; rough = 0.45; nrm = N;
			emission = (letter ? ink * 1.6 : bg * 0.25) * dd_night;
		}
	} else if (!in1) {
		// откос проёма: сверху тёмный, снизу — подоконник, по бокам — стена в тени
		if (p1.y <= y0) { albedo = trim_color; rough = 0.7; }
		else if (p1.y >= y0 + wh) { albedo *= 0.35; }
		else { albedo *= 0.6; }
		nrm = N;
	} else {
		vec2 q = (p1 - vec2(x0, y0)) / vec2(ww, wh);
		vec2 qm = (p1 - vec2(x0, y0));
		float fr = 0.055;
		bool frame = qm.x < fr || qm.x > ww - fr || qm.y < fr || qm.y > wh - fr;
		if (ww > 1.05 && !door) frame = frame || abs(qm.x - ww * 0.5) < fr * 0.5;
		if (shop && !door && ww > 3.2) frame = frame || abs(qm.x - ww * 0.33) < fr * 0.5 || abs(qm.x - ww * 0.66) < fr * 0.5;
		if (!shop && !door && par1.z > 1.5) frame = frame || abs(qm.y - wh * 0.72) < fr * 0.5;
		float h = hash21(cell + seed * 1.3);
		float hl = hash21(cell * 1.9 + seed * 2.1);
		// какая доля окон горит: вечером больше, глубокой ночью меньше — здесь просто по силе ночи
		bool lit = dd_night > 0.02 && hl < (shop ? 0.75 : 0.42);
		vec3 lamp = mix(vec3(1.0, 0.72, 0.42), vec3(0.95, 0.9, 0.82), hash21(cell * 3.3 + seed));
		if (hash21(cell * 0.7 + seed * 5.0) > 0.9) lamp = vec3(0.55, 0.7, 1.0);       // телевизор
		if (door && !shop) {
			// дверь подъезда: глухая, с окошком
			albedo = vec3(0.23, 0.16, 0.11); rough = 0.55; nrm = N;
			if (q.x > 0.3 && q.x < 0.7 && q.y > 0.62 && q.y < 0.86) { albedo = vec3(0.04); rough = 0.08; }
			if (frame) { albedo = frame_color * 0.5; }
		} else if (frame) {
			albedo = frame_color; rough = 0.45; nrm = N;
		} else {
			float curtain = shop ? 1.0 : hash21(cell * 2.3 + seed * 0.7);
			bool cloth = false;
			if (curtain < 0.28) cloth = q.x < 0.2 || q.x > 0.8;                      // шторы по бокам
			else if (curtain < 0.5) cloth = q.y > 1.0 - 0.25 - 0.5 * hash21(cell + 9.1);   // жалюзи сверху
			if (cloth) {
				vec3 cc = mix(vec3(0.82, 0.8, 0.74), 0.5 + 0.5 * hash23(cell + 3.0), 0.3);
				if (curtain >= 0.28) cc *= 0.82 + 0.18 * step(0.5, fract(qm.y * 14.0));
				albedo = cc; rough = 0.9; nrm = N;
				if (lit) emission = cc * lamp * 0.3 * dd_night;
			} else {
				float dk;
				vec3 rc = room(vec3(p1.x, p1.y, 0.0), -vts, vec3(bw, fh, room_d), cell, seed, shop, dk);
				vec3 day = rc * mix(0.34, 0.1, dk);
				albedo = day * (1.0 - 0.6 * dd_night);
				// днём в комнате светло от окна (в витрине ещё и свой свет): её видно сквозь отражение неба
				emission = rc * mix(1.0, 0.3, dk) * (shop ? 0.2 : 0.07) * (1.0 - dd_night);
				if (lit) emission = rc * lamp * mix(0.6, 0.3, dk) * dd_night;
				rough = 0.06; spec = shop ? 0.35 : 0.5; nrm = N;
			}
		}
		ao = 1.0;
	}
	ALBEDO = albedo;
	ROUGHNESS = rough;
	METALLIC = metallic;
	SPECULAR = spec;
	AO = ao;
	AO_LIGHT_AFFECT = 0.25;
	NORMAL = nrm;
	EMISSION = emission;
}
