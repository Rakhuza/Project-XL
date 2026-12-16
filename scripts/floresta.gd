extends "res://scripts/main.gd"
## Mapa "Floresta" (300 m x 300 m): trilha de terra, riacho com duas pontes,
## clareiras dos chefes, rochas, troncos caídos e uma caverna ao norte.
##
## O layout e os modelos são gerados fora do jogo (tools/floresta):
##   assets/mapas/floresta/mapa.json  trilhas, rio, pontes, locais, objetos
##   assets/mapas/floresta/*.glb      terreno, água e o morro da caverna
##   assets/modelos/floresta/*.glb    árvores, pedras, troncos, ponte...
## Aqui só montamos: cada tipo de objeto vira MultiMeshes em blocos de
## 50 m (para a câmera só desenhar os blocos à vista) e ganha colisão.
##
## As copas e o teto da caverna somem em pontilhado no "tubo" entre a câmera
## e o líder (shaders/vegetacao.gdshader, uniforme global foco_jogador).
##
## Teclas de diagnóstico (para problemas de imagem em alguma placa de vídeo):
##   F5 SSAO · F6 glow · F7 neblina · F8 luzes dos cogumelos · F9 shaders simples

const PASTA_MAPA := "res://assets/mapas/floresta/"
const PASTA_MODELOS := "res://assets/modelos/floresta/"
const SH_VEG := preload("res://shaders/vegetacao.gdshader")
const SH_CHAO := preload("res://shaders/chao.gdshader")
const SH_AGUA := preload("res://shaders/agua.gdshader")
const BLOCO := 50.0

## Colisão de cada tipo: ["cilindro", raio] | ["caixa", comprimento, largura] | null
const COLISAO := {
	"pinheiro_a": ["cilindro", 0.45], "pinheiro_b": ["cilindro", 0.35],
	"carvalho_a": ["cilindro", 0.5], "carvalho_b": ["cilindro", 0.42],
	"arvore_morta": ["cilindro", 0.45], "toco": ["cilindro", 0.5],
	"pedra_a": ["cilindro", 0.55], "pedra_b": ["cilindro", 0.85], "rocha_grande": ["cilindro", 2.2],
	"tronco_caido": ["caixa", 7.6, 1.0],
}
## Vento e altura de referência (m) por tipo; o resto fica parado.
const VENTO := {
	"pinheiro_a": [0.25, 13.0], "pinheiro_b": [0.25, 9.5], "carvalho_a": [0.3, 11.0], "carvalho_b": [0.3, 8.5],
	"arvore_morta": [0.12, 9.0], "arbusto_a": [0.06, 1.4], "arbusto_b": [0.06, 1.0],
	"capim": [0.12, 0.5], "samambaia": [0.08, 0.8],
}
## Até onde cada tipo é desenhado (m da câmera); 0 = sempre.
const ALCANCE := {"capim": 55.0, "samambaia": 70.0, "arbusto_a": 110.0, "arbusto_b": 110.0, "cogumelos": 80.0}
## Plantas baixas: não fazem sombra e não somem no tubo de visão.
const BAIXOS := ["capim", "samambaia", "cogumelos", "arbusto_a", "arbusto_b", "pedra_a", "pedra_b", "toco", "tronco_caido", "ponte"]

## Inimigos por local do mapa: [local, [[tipo, deslocamento], ...]]
const ACAMPAMENTOS := [
	["lobos", [["lobo", Vector3(-1.5, 0, 0)], ["lobo", Vector3(1.5, 0, 0.5)], ["lobo", Vector3(0, 0, -1.8)]]],
	["javalis", [["javali", Vector3(-1.5, 0, 0)], ["javali", Vector3(2.0, 0, 1.0)]]],
	["alfa", [["alfa", Vector3(0, 0, 0)], ["lobo", Vector3(-3, 0, 1)], ["lobo", Vector3(3, 0, 1)], ["lobo", Vector3(0, 0, -3)]]],
	["aranhas", [["aranha_venenosa", Vector3(-1.5, 0, 0)], ["aranha_venenosa", Vector3(1.8, 0, 0.5)], ["aranha_tecela", Vector3(0, 0, -3)]]],
	["aranhas_oeste", [["aranha_venenosa", Vector3(0, 0, 0)], ["aranha_tecela", Vector3(-2.5, 0, -2)], ["aranha_tecela", Vector3(2.5, 0, -2)],
		["filhote_aranha", Vector3(-1, 0, 2)], ["filhote_aranha", Vector3(1, 0, 2)], ["filhote_aranha", Vector3(0, 0, 3)]]],
	["urso", [["urso", Vector3(0, 0, 0)]]],
	["leste", [["lobo", Vector3(-1.5, 0, 0)], ["lobo", Vector3(1.5, 0, 0)], ["javali", Vector3(0, 0, -3)]]],
	["ninho", [["mae_teia", Vector3(0, 0, 0)], ["aranha_tecela", Vector3(-6, 0, 4)], ["aranha_tecela", Vector3(6, 0, 4)]]],
	["cervo", [["cervo_corrompido", Vector3(0, 0, 0)], ["lobo_corrompido", Vector3(-3, 0, 2)]]],
	["caverna", [["urso_anciao", Vector3(0, 0, -2)]]],
]

var mapa := {}
var _malhas := {}
var _env: Environment
var _luzes: Array = []
## [alvo, superfície, material próprio, material simples]; alvo é Mesh ou MeshInstance3D
var _trocas: Array = []
var _simples := false


func _ready() -> void:
	var f := FileAccess.open(PASTA_MAPA + "mapa.json", FileAccess.READ)
	mapa = JSON.parse_string(f.get_as_text())
	super._ready()


func _process(delta: float) -> void:
	super._process(delta)
	var lider = party.get_leader() if party != null else null
	if lider != null:
		RenderingServer.global_shader_parameter_set("foco_jogador", lider.global_position)


func _ponto_inicial() -> Vector3:
	return Vector3(mapa["inicio"][0], 0, mapa["inicio"][1])


# --- Ambiente ---------------------------------------------------------------

func _build_environment() -> void:
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var ceu := ProceduralSkyMaterial.new()
	ceu.sky_top_color = Color(0.32, 0.48, 0.68)
	ceu.sky_horizon_color = Color(0.62, 0.68, 0.70)
	ceu.ground_horizon_color = Color(0.40, 0.44, 0.38)
	ceu.ground_bottom_color = Color(0.18, 0.22, 0.16)
	sky.sky_material = ceu
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_hdr_threshold = 1.2
	# SSAO desligado: quase não aparece com a câmera de cima e deixou a tela
	# preta com blocos numa Radeon RX 580 (F5 liga para testar)
	env.ssao_enabled = false
	env.ssao_radius = 1.5
	env.ssao_intensity = 1.6
	env.fog_enabled = true
	env.fog_light_color = Color(0.55, 0.62, 0.62)
	env.fog_density = 0.004
	env.fog_sky_affect = 0.2
	env_node.environment = env
	add_child(env_node)
	_env = env

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, 35.0, 0.0)
	sun.light_color = Color(1.0, 0.95, 0.85)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	add_child(sun)


# --- Mapa -------------------------------------------------------------------

func _build_map() -> void:
	var region := NavigationRegion3D.new()
	region.name = "Navegacao"
	var nav := NavigationMesh.new()
	nav.agent_radius = 0.6
	nav.agent_height = 1.8
	nav.agent_max_climb = 0.3
	nav.cell_size = 0.25
	nav.cell_height = 0.25
	nav.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav.geometry_collision_mask = 1
	var meio: float = mapa["tamanho"] * 0.5
	nav.filter_baking_aabb = AABB(Vector3(-meio, -2, -meio), Vector3(meio * 2, 10, meio * 2))
	region.navigation_mesh = nav
	world.add_child(region)

	var corpo := StaticBody3D.new()
	corpo.name = "Colisoes"
	region.add_child(corpo)

	# chão (visual com o leito do rio; colisão plana em y = 0)
	var terreno := _carregar(PASTA_MAPA + "terreno.glb")
	var mat_chao := ShaderMaterial.new()
	mat_chao.shader = SH_CHAO
	_trocar_materiais(terreno, func(_n): return mat_chao)
	_registrar_no(terreno, _simples_cor(Color(0.3, 0.42, 0.18)))
	world.add_child(terreno)
	_caixa(corpo, Vector3(0, -0.5, 0), Vector3(meio * 2, 1.0, meio * 2), 0.0)
	# bordas
	for s in [-1.0, 1.0]:
		_caixa(corpo, Vector3(0, 1.5, s * (meio - 6)), Vector3(meio * 2, 3, 1), 0.0)
		_caixa(corpo, Vector3(s * (meio - 6), 1.5, 0), Vector3(1, 3, meio * 2), 0.0)

	# água e bloqueios do rio (menos onde passam as pontes)
	var agua := _carregar(PASTA_MAPA + "agua.glb")
	var mat_agua := ShaderMaterial.new()
	mat_agua.shader = SH_AGUA
	_trocar_materiais(agua, func(_n): return mat_agua)
	var agua_simples := _simples_cor(Color(0.15, 0.32, 0.36, 0.8))
	agua_simples.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_registrar_no(agua, agua_simples)
	for mi in agua.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(agua)
	for b in mapa["bloqueios_rio"]:
		_caixa(corpo, Vector3(b[0], 1.0, b[1]), Vector3(b[3], 2.0, b[2]), b[4])
	for p in mapa["pontes"]:
		# corrimãos: não deixam o grupo cair pela lateral da ponte
		var eixo := Vector3(sin(p["giro"]), 0, cos(p["giro"]))
		var lado := Vector3(eixo.z, 0, -eixo.x)
		for s in [-1.0, 1.0]:
			_caixa(corpo, Vector3(p["x"], 1.0, p["z"]) + lado * s * 2.3, Vector3(0.3, 2.0, 15.0), p["giro"])

	_montar_caverna(corpo)
	_montar_objetos(corpo)
	_decorar_ninho(region)

	region.bake_navigation_mesh(false)


func _carregar(caminho: String) -> Node3D:
	return (load(caminho) as PackedScene).instantiate()


func _trocar_materiais(no: Node, escolher: Callable) -> void:
	for mi in no.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var nome: String = mi.mesh.surface_get_material(s).resource_name
			mi.set_surface_override_material(s, escolher.call(nome))


func _caixa(corpo: StaticBody3D, pos: Vector3, tam: Vector3, giro: float) -> void:
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = tam
	cs.shape = bx
	cs.position = pos
	cs.rotation.y = giro
	corpo.add_child(cs)


func _material_veg(nome_sup: String, tipo: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SH_VEG
	var v: Array = VENTO.get(tipo, [0.0, 10.0])
	m.set_shader_parameter("vento", v[0] if nome_sup.begins_with("Folhas") or tipo == "arvore_morta" else v[0] * 0.15)
	m.set_shader_parameter("altura_ref", v[1])
	m.set_shader_parameter("cortar", not tipo in BAIXOS)
	if nome_sup.begins_with("Pedra"):
		m.set_shader_parameter("rugosidade", 0.95)
	elif nome_sup.begins_with("Folhas"):
		m.set_shader_parameter("rugosidade", 0.8)
		m.set_shader_parameter("tom", Color(1.0, 1.08, 0.95))
		if tipo in ["capim", "samambaia"]:
			m.shader = _sh_dupla_face()
			m.set_shader_parameter("vento", v[0])
			m.set_shader_parameter("altura_ref", v[1])
			m.set_shader_parameter("cortar", false)
			m.set_shader_parameter("tom", Color(1.0, 1.08, 0.95))
	elif nome_sup.begins_with("Brilho"):
		m.set_shader_parameter("emissao", Color(0.4, 0.8, 1.0))
		m.set_shader_parameter("emissao_forca", 3.0)
	return m


var _sh_duplo: Shader
func _sh_dupla_face() -> Shader:
	if _sh_duplo == null:
		_sh_duplo = Shader.new()
		_sh_duplo.code = SH_VEG.code.replace("render_mode cull_back", "render_mode cull_disabled")
	return _sh_duplo


func _malha(tipo: String) -> Mesh:
	if _malhas.has(tipo):
		return _malhas[tipo]
	var cena := _carregar(PASTA_MODELOS + tipo + ".glb")
	var mi: MeshInstance3D = cena.find_children("*", "MeshInstance3D", true, false)[0]
	var m: Mesh = mi.mesh.duplicate()
	for s in m.get_surface_count():
		var nome: String = m.surface_get_material(s).resource_name
		var proprio := _material_veg(nome, tipo)
		m.surface_set_material(s, proprio)
		_trocas.append([m, s, proprio, _simples_vertice(nome, tipo)])
	cena.free()
	_malhas[tipo] = m
	return m


## Agrupa os objetos por tipo e por bloco de 50 m e cria as MultiMeshes.
func _montar_objetos(corpo: StaticBody3D) -> void:
	var grupos := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for o in mapa["objetos"]:
		var tipo: String = o[0]
		var x: float = o[1]
		var z: float = o[2]
		var giro: float = o[3]
		var esc: float = o[4]
		var chave := "%s|%d|%d" % [tipo, floori(x / BLOCO), floori(z / BLOCO)]
		if not grupos.has(chave):
			grupos[chave] = []
		var t := Transform3D(Basis(Vector3.UP, giro).scaled(Vector3.ONE * esc), Vector3(x, 0, z))
		if tipo == "ponte":
			t.origin.y = 0.02
		grupos[chave].append(t)
		var col = COLISAO.get(tipo)
		if col != null:
			var cs := CollisionShape3D.new()
			if col[0] == "cilindro":
				var cy := CylinderShape3D.new()
				cy.radius = col[1] * esc
				cy.height = 3.0
				cs.shape = cy
				cs.position = Vector3(x, 1.5, z)
			else:
				var bx := BoxShape3D.new()
				bx.size = Vector3(col[1] * esc, 1.2, col[2] * esc)
				cs.shape = bx
				cs.position = Vector3(x, 0.6, z)
				cs.rotation.y = giro
			corpo.add_child(cs)

	var raiz := Node3D.new()
	raiz.name = "Vegetacao"
	world.add_child(raiz)
	for chave in grupos:
		var tipo: String = chave.get_slice("|", 0)
		var lista: Array = grupos[chave]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true   # sem cor de instância, alguns renderizadores zeram COLOR
		mm.mesh = _malha(tipo)
		mm.instance_count = lista.size()
		for i in lista.size():
			mm.set_instance_transform(i, lista[i])
			mm.set_instance_custom_data(i, Color(rng.randf(), 0, 0, 0))
			mm.set_instance_color(i, Color.WHITE)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = chave.replace("|", "_")
		mmi.multimesh = mm
		if tipo in ["capim", "samambaia", "cogumelos"]:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if ALCANCE.has(tipo):
			mmi.visibility_range_end = ALCANCE[tipo]
			mmi.visibility_range_end_margin = 8.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		raiz.add_child(mmi)

	# luz dos cogumelos (só alguns, para não pesar)
	var n := 0
	for o in mapa["objetos"]:
		if o[0] == "cogumelos" and n % 3 == 0:
			var luz := OmniLight3D.new()
			luz.light_color = Color(0.4, 0.75, 1.0)
			luz.light_energy = 2.5
			luz.omni_range = 9.0
			luz.position = Vector3(o[1], 0.8, o[2])
			raiz.add_child(luz)
			_luzes.append(luz)
		if o[0] == "cogumelos":
			n += 1


## Morro com túnel e câmara. O teto some perto do grupo (tubo de visão), mas
## uma cópia só de sombra, sem corte, mantém a câmara escura por dentro.
func _montar_caverna(corpo: StaticBody3D) -> void:
	var cav := _carregar(PASTA_MAPA + "caverna.glb")
	var mi: MeshInstance3D = cav.find_children("*", "MeshInstance3D", true, false)[0]
	var m := ShaderMaterial.new()
	m.shader = SH_VEG
	m.set_shader_parameter("rugosidade", 0.95)
	m.set_shader_parameter("raio_corte", 11.0)
	mi.set_surface_override_material(0, m)
	_trocas.append([mi, 0, m, _simples_vertice("Pedra", "caverna")])
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(cav)
	var sombra := MeshInstance3D.new()
	sombra.mesh = mi.mesh
	sombra.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	sombra.transform = mi.global_transform
	world.add_child(sombra)
	var cs := CollisionShape3D.new()
	cs.shape = mi.mesh.create_trimesh_shape()
	cs.transform = mi.global_transform
	corpo.add_child(cs)


## Ninho da Mãe-Teia: fios de teia no chão e sacos de ovos.
func _decorar_ninho(region: Node) -> void:
	var l: Array = mapa["locais"]["ninho"]
	var ninho := Vector3(l[0], 0, l[1])
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var mt := StandardMaterial3D.new()
	mt.albedo_color = Color(0.92, 0.92, 0.95, 0.5)
	mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in 16:
		var fio := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.05, 0.02, rng.randf_range(14.0, 30.0))
		fio.mesh = bm
		fio.material_override = mt
		fio.position = ninho + Vector3(rng.randf_range(-3, 3), 0.05 + 0.01 * i, rng.randf_range(-3, 3))
		fio.rotation.y = rng.randf() * PI
		region.add_child(fio)
	for r in [4.0, 8.0, 12.0, 16.0]:
		var anel := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = r - 0.05
		tm.outer_radius = r
		tm.rings = 64
		anel.mesh = tm
		anel.material_override = mt
		anel.position = ninho + Vector3(0, 0.05, 0)
		region.add_child(anel)
	var mo := StandardMaterial3D.new()
	mo.albedo_color = Color(0.9, 0.88, 0.78)
	mo.roughness = 0.4
	for i in 14:
		var a := rng.randf() * TAU
		var ovo := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = rng.randf_range(0.35, 0.6)
		sm.height = sm.radius * 2.6
		ovo.mesh = sm
		ovo.material_override = mo
		ovo.position = ninho + Vector3(cos(a), 0, sin(a)) * rng.randf_range(9.0, 17.0) + Vector3(0, sm.radius, 0)
		region.add_child(ovo)


func _spawn_camps() -> void:
	for camp in ACAMPAMENTOS:
		var l: Array = mapa["locais"][camp[0]]
		var centro := Vector3(l[0], 0, l[1])
		for entry in camp[1]:
			var e := ENEMY.new()
			e.configure(GameData.INIMIGOS[entry[0]])
			e.tipo_id = entry[0]
			e.position = centro + entry[1]
			e.rotation.y = randf() * TAU
			units.add_child(e)
			registrar_inimigo(e)


# --- Diagnóstico de imagem --------------------------------------------------

func _simples_cor(cor: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = cor
	m.roughness = 0.9
	return m


func _simples_vertice(nome: String, tipo: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.9
	if tipo in ["capim", "samambaia"]:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if nome.begins_with("Brilho"):
		m.emission_enabled = true
		m.emission = Color(0.4, 0.8, 1.0)
	return m


func _registrar_no(no: Node, simples: Material) -> void:
	for mi in no.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			_trocas.append([mi, s, mi.get_surface_override_material(s), simples])


func _usar_simples(sim: bool) -> void:
	_simples = sim
	for t in _trocas:
		var mat: Material = t[3] if sim else t[2]
		if t[0] is Mesh:
			t[0].surface_set_material(t[1], mat)
		else:
			t[0].set_surface_override_material(t[1], mat)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var txt := ""
		match event.keycode:
			KEY_F5:
				_env.ssao_enabled = not _env.ssao_enabled
				txt = "SSAO " + ("ligado" if _env.ssao_enabled else "desligado")
			KEY_F6:
				_env.glow_enabled = not _env.glow_enabled
				txt = "Glow " + ("ligado" if _env.glow_enabled else "desligado")
			KEY_F7:
				_env.fog_enabled = not _env.fog_enabled
				txt = "Neblina " + ("ligada" if _env.fog_enabled else "desligada")
			KEY_F8:
				var ligar: bool = _luzes.size() > 0 and not _luzes[0].visible
				for l in _luzes:
					l.visible = ligar
				txt = "Luzes dos cogumelos " + ("ligadas" if ligar else "desligadas")
			KEY_F9:
				_usar_simples(not _simples)
				txt = "Shaders " + ("simples (sem vento/transparência)" if _simples else "da floresta")
		if txt != "":
			hud.aviso(txt, 2.5)
			get_viewport().set_input_as_handled()
			return
	super._unhandled_input(event)

