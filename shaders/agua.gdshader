// Água do riacho: corre ao longo do UV.x, ondula, reflete o céu na borda.
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, specular_schlick_ggx;

uniform vec4 cor_funda : source_color = vec4(0.07, 0.17, 0.19, 1.0);
uniform vec4 cor_rasa : source_color = vec4(0.22, 0.40, 0.38, 1.0);
uniform float velocidade = 0.35;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float ruido(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	vec2 uv = UV;
	float centro = 1.0 - abs(uv.y - 0.5) * 2.0;
	vec2 q = vec2(uv.x * 8.0 - TIME * velocidade * 2.0, uv.y * 3.0);
	float a = ruido(q * 2.0);
	float b = ruido(q * 4.3 + vec2(TIME * 0.3, 0.0));
	ALBEDO = mix(cor_rasa.rgb, cor_funda.rgb, smoothstep(0.0, 0.7, centro));
	// ondulação direto na normal (sem NORMAL_MAP, que depende de tangentes)
	vec3 desvio = vec3(a - 0.5, 0.0, b - 0.5) * 0.35;
	vec3 n = normalize(NORMAL + (VIEW_MATRIX * vec4(desvio, 0.0)).xyz);
	NORMAL = any(isnan(n)) ? NORMAL : n;
	ROUGHNESS = 0.08;
	METALLIC = 0.0;
	SPECULAR = 0.6;
	// espuma clarinha junto às margens
	float espuma = (1.0 - smoothstep(0.0, 0.18, centro)) * (0.5 + 0.5 * b);
	ALBEDO = mix(ALBEDO, vec3(0.75, 0.8, 0.78), espuma * 0.5);
	ALPHA = mix(0.55, 0.9, smoothstep(0.0, 0.5, centro));
}
