// Vegetação, pedras e madeira da floresta.
// - cor por vértice (sRGB) x tom, com variação por instância (INSTANCE_CUSTOM.r)
// - vento: balança mais quanto mais alto (só onde "vento" > 0)
// - "tubo de visão": o que fica entre a câmera e o grupo some em pontilhado,
//   para as copas e o teto da caverna não esconderem os heróis
shader_type spatial;
render_mode cull_back, diffuse_burley;

global uniform vec3 foco_jogador;
uniform vec4 tom : source_color = vec4(1.0);
uniform float vento = 0.0;
uniform float altura_ref = 10.0;
uniform float rugosidade = 0.85;
uniform float raio_corte = 6.0;
uniform bool cortar = true;
uniform vec4 emissao : source_color = vec4(0.0);
uniform float emissao_forca = 0.0;

varying vec3 pos_mundo;
varying float variacao;

void vertex() {
	variacao = INSTANCE_CUSTOM.r;
	vec3 base = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	if (vento > 0.0) {
		float h = clamp(VERTEX.y / altura_ref, 0.0, 1.5);
		float fase = TIME * 1.3 + base.x * 0.11 + base.z * 0.07;
		float onda = sin(fase) * 0.6 + sin(fase * 2.3 + VERTEX.x) * 0.25;
		VERTEX.x += onda * vento * h * h;
		VERTEX.z += cos(fase * 0.8) * vento * 0.5 * h * h;
	}
	pos_mundo = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float bayer4(vec2 p) {
	int x = int(mod(p.x, 4.0));
	int y = int(mod(p.y, 4.0));
	int i = x + y * 4;
	float m[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return (m[i] + 0.5) / 16.0;
}

void fragment() {
	if (cortar) {
		vec3 a = foco_jogador + vec3(0.0, 1.0, 0.0);
		vec3 b = CAMERA_POSITION_WORLD;
		vec3 ab = b - a;
		float t = clamp(dot(pos_mundo - a, ab) / max(dot(ab, ab), 0.001), 0.0, 1.0);
		float d = length(pos_mundo - (a + ab * t));
		float k = (1.0 - smoothstep(raio_corte * 0.8, raio_corte, d)) * step(foco_jogador.y + 1.3, pos_mundo.y);
		if (k > 0.0 && bayer4(FRAGCOORD.xy) < k) {
			discard;
		}
	}
	// a cor por vértice vem em sRGB (8 bits); converte para linear
	vec3 c = pow(COLOR.rgb, vec3(2.2)) * tom.rgb * (0.88 + 0.24 * variacao);
	ALBEDO = any(isnan(c)) ? vec3(0.2, 0.3, 0.15) : clamp(c, 0.0, 1.0);
	ROUGHNESS = rugosidade;
	SPECULAR = 0.25;
	if (emissao_forca > 0.0) {
		EMISSION = emissao.rgb * pow(COLOR.rgb, vec3(2.2)) * emissao_forca;
	}
}
