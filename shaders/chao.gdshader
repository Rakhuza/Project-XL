// Chão da floresta. A cor por vértice é uma máscara:
//   R = trilha de terra, G = lama da margem, B = folhas no chão, A = pedra (caverna)
// Detalhe com ruído em espaço de mundo, sem texturas.
shader_type spatial;
render_mode diffuse_burley;

uniform vec4 grama : source_color = vec4(0.26, 0.38, 0.14, 1.0);
uniform vec4 grama_seca : source_color = vec4(0.42, 0.45, 0.20, 1.0);
uniform vec4 terra : source_color = vec4(0.42, 0.32, 0.21, 1.0);
uniform vec4 lama : source_color = vec4(0.26, 0.21, 0.15, 1.0);
uniform vec4 folhas : source_color = vec4(0.30, 0.24, 0.12, 1.0);
uniform vec4 pedra : source_color = vec4(0.30, 0.29, 0.27, 1.0);

varying vec3 pos_mundo;

void vertex() {
	pos_mundo = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float ruido(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * ruido(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 p = pos_mundo.xz;
	float n_grande = fbm(p * 0.05);
	float n_medio = fbm(p * 0.35);
	float n_fino = ruido(p * 3.1);
	vec4 m = COLOR;

	vec3 c = mix(grama.rgb, grama_seca.rgb, smoothstep(0.45, 0.75, n_grande));
	c *= 0.85 + 0.3 * n_medio;
	// folhas secas no chão da mata, em manchas
	float f = smoothstep(0.35, 0.65, m.b * (0.6 + 0.8 * n_medio));
	c = mix(c, folhas.rgb * (0.8 + 0.4 * n_fino), f * 0.8);
	// trilha: bordas irregulares
	float tr = smoothstep(0.3, 0.6, m.r + (n_medio - 0.5) * 0.5);
	c = mix(c, terra.rgb * (0.82 + 0.3 * n_fino) , tr);
	// margem do riacho
	float lm = smoothstep(0.2, 0.7, m.g + (n_medio - 0.5) * 0.3);
	c = mix(c, lama.rgb * (0.85 + 0.25 * n_fino), lm);
	// pedra da caverna
	float pd = smoothstep(0.3, 0.7, m.a + (n_medio - 0.5) * 0.3);
	c = mix(c, pedra.rgb * (0.75 + 0.4 * n_medio), pd);
	// fundo do leito fica escuro e molhado
	float fundo = (1.0 - smoothstep(-0.9, -0.2, pos_mundo.y));
	c *= 1.0 - 0.45 * fundo;

	ALBEDO = any(isnan(c)) ? grama.rgb : clamp(c, 0.0, 1.0);
	ROUGHNESS = mix(0.95, 0.55, max(lm * 0.6, fundo));
	SPECULAR = 0.3;
	// relevo fino sem NORMAL_MAP: a malha do terreno não tem UV nem tangentes,
	// e NORMAL_MAP sem tangente vira NaN em GPU de verdade (tela preta)
	vec3 desvio = vec3(n_fino - 0.5, 0.0, ruido(p * 3.1 + 7.0) - 0.5) * 0.12;
	vec3 n = normalize(NORMAL + (VIEW_MATRIX * vec4(desvio, 0.0)).xyz);
	NORMAL = any(isnan(n)) ? NORMAL : n;
}
