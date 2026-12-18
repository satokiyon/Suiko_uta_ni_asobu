shader_type canvas_item;

// 0: mincho_classic (明朝・典雅)
// 1: kaisho_brush   (毛筆・楷書)
// 2: gyosho_flow    (毛筆・行書)
// 3: sumi_bold      (豪快・太筆)
// 4: kana_delicate  (繊細・細筆)
// 5: sekihi_tall    (古碑・縦長明朝)
uniform int style_mode = 0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	vec4 base_tex = texture(TEXTURE, UV);
	float a_c = base_tex.a;

	vec2 px = TEXTURE_PIXEL_SIZE;
	float a_u  = texture(TEXTURE, UV + vec2(0.0, -px.y)).a;
	float a_d  = texture(TEXTURE, UV + vec2(0.0,  px.y)).a;
	float a_l  = texture(TEXTURE, UV + vec2(-px.x, 0.0)).a;
	float a_r  = texture(TEXTURE, UV + vec2( px.x, 0.0)).a;
	float a_ul = texture(TEXTURE, UV + vec2(-px.x, -px.y)).a;
	float a_ur = texture(TEXTURE, UV + vec2( px.x, -px.y)).a;
	float a_dl = texture(TEXTURE, UV + vec2(-px.x,  px.y)).a;
	float a_dr = texture(TEXTURE, UV + vec2( px.x,  px.y)).a;

	float col_lum = dot(COLOR.rgb, vec3(0.299, 0.587, 0.114));
	float is_fill = smoothstep(0.22, 0.42, col_lum);

	// Local stroke orientation cues
	float v_stroke = min(a_u, a_d);
	float h_stroke = min(a_l, a_r);
	float horiz_only = clamp(h_stroke - v_stroke * 0.62, 0.0, 1.0);
	float a_out = a_c;
	vec3 rgb_out = COLOR.rgb;

	if (style_mode == 0 || style_mode == 5) {
		// MINCHO / SEKIHI: thin horizontal hairlines, bold vertical pillars, subtle right-end uroko serif
		float strength = (style_mode == 5) ? 1.15 : 0.95;
		float eroded_h = min(a_c, min(a_u, a_d));
		float dilated_v = max(a_c, max(a_l, a_r));
		float vert_bias = clamp(v_stroke * 1.15, 0.0, 1.0);

		float shaped = mix(a_c, eroded_h, horiz_only * 0.78 * strength);
		shaped = mix(shaped, dilated_v, vert_bias * 0.68 * strength);

		// Uroko (triangular Mincho serif) at upper-right termination of horizontal strokes
		float uroko = clamp(a_dl * (1.0 - a_r) * (1.0 - a_u) * 1.6, 0.0, 1.0);
		shaped = max(shaped, uroko * 0.72);

		a_out = smoothstep(0.18, 0.76, shaped);
	} else if (style_mode == 1) {
		// KAISHO BRUSH (毛筆・楷書): crisp brush-entry flares (打ち込み), thin horizontals, strong verticals & \ diagonals
		float eroded_h = min(a_c, min(a_u, a_d));
		float nib_thick = max(a_c, max(a_ul, a_dr));
		float dilated_v = max(a_c, max(a_l, a_r));
		float wave = value_noise(FRAGCOORD.xy * 0.08);

		// Thin horizontal bars & thicken vertical + diagonal brush strokes
		float shaped = mix(a_c, eroded_h, horiz_only * 0.62);
		shaped = mix(shaped, max(dilated_v, nib_thick), clamp(v_stroke * 0.95, 0.0, 1.0) * (0.62 + 0.16 * wave));

		// Brush-entry uchikomi (打ち込み) flare at top/left stroke starts
		float entry_flare = clamp(a_dr * (1.0 - a_ul) * 1.35, 0.0, 1.0);
		shaped = max(shaped, entry_flare * 0.68);
		// Right-end brush stop (止め)
		float stop_flare = clamp(a_dl * (1.0 - a_r) * (1.0 - a_u) * 1.5, 0.0, 1.0);
		shaped = max(shaped, stop_flare * 0.66);

		a_out = smoothstep(0.18, 0.74, shaped);
	} else if (style_mode == 2) {
		// GYOSHO FLOW (毛筆・行書): smooth flowing cursive brush with calligraphic thick/thin modulation
		float eroded_h = min(a_c, min(a_u, a_d));
		float nib_thick = max(a_c, max(a_ul, a_dr));
		float flow = value_noise(FRAGCOORD.xy * 0.075);

		// Graceful brush contrast: thin horizontals, fluid swelling verticals & diagonals
		float shaped = mix(a_c, eroded_h, horiz_only * 0.56);
		shaped = mix(shaped, nib_thick, (0.34 + 0.24 * flow) * (1.0 - horiz_only * 0.7));

		// Soft organic ink flow edge (isotropic low-freq noise, zero striping)
		float ink_tex = value_noise(FRAGCOORD.xy * 0.16);
		float edge_band = smoothstep(0.10, 0.45, shaped) * (1.0 - smoothstep(0.55, 0.92, shaped));
		shaped -= edge_band * (1.0 - ink_tex) * 0.14 * is_fill;

		a_out = smoothstep(0.18, 0.76, shaped);
	} else if (style_mode == 3) {
		// SUMI BOLD (豪快・太筆): dramatic heavy calligraphy brush with strong vertical weight, tapered horizontals & tactile ink edges
		float eroded_h = min(a_c, min(a_u, a_d));
		float broad_v = max(a_c, max(a_l, a_r));
		float nib_diag = max(a_c, max(a_ul, a_dr));
		float swell = value_noise(FRAGCOORD.xy * 0.07);

		// Keep horizontal strokes slightly lighter than massive verticals so it reads as brush calligraphy, not heavy block Gothic
		float shaped = mix(a_c, eroded_h, horiz_only * 0.48);
		shaped = mix(shaped, max(broad_v, nib_diag), (0.68 + 0.22 * swell) * (1.0 - horiz_only * 0.6));

		// Strong brush-press flare on corners & terminals
		float press_flare = clamp((a_dr * (1.0 - a_ul) + a_dl * (1.0 - a_ur)) * 0.9, 0.0, 1.0);
		shaped = max(shaped, press_flare * 0.62);

		// Subtle organic dry-brush edge (kasure)
		float kasure = value_noise(FRAGCOORD.xy * 0.24);
		float edge_band = smoothstep(0.08, 0.50, shaped) * (1.0 - smoothstep(0.60, 0.95, shaped));
		shaped -= edge_band * (1.0 - kasure) * 0.24 * is_fill;

		a_out = smoothstep(0.16, 0.72, shaped);
		rgb_out = mix(rgb_out, rgb_out * (0.94 + 0.08 * kasure), is_fill * 0.55);
	} else if (style_mode == 4) {
		// KANA DELICATE (繊細・細筆): fine-tipped kofude brush, airy & graceful
		float thin_h = min(a_c, min(a_u, a_d));
		float thin_d = min(a_c, min(a_ur, a_dl));
		float shaped = mix(a_c, thin_h, 0.48);
		shaped = mix(shaped, thin_d, 0.28);

		float delicacy = value_noise(FRAGCOORD.xy * 0.12);
		a_out = smoothstep(0.24, 0.82, shaped + (delicacy - 0.5) * 0.05);
	}

	COLOR = vec4(rgb_out, COLOR.a * a_out);
}
