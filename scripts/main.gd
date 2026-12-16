extends Node3D
## Monta a cena de teste: mapa, navegação, grupo, acampamentos de inimigos,
## câmera e interface. Também cuida dos cliques e atalhos do jogador.
##
## O centro do mapa é o acampamento goblin original; em volta fica a floresta
## das feras: lobos e javalis perto do início, aranhas a oeste (ninho da
## Mãe-Teia no canto), urso e Urso Ancião a leste e a clareira do Cervo
## Corrompido no canto sudeste.

const GameData := preload("res://scripts/game_data.gd")
const HERO := preload("res://scripts/hero.gd")
const ENEMY := preload("res://scripts/enemy.gd")
const PARTY := preload("res://scripts/party.gd")
const CAMERA_RIG := preload("res://scripts/camera_rig.gd")
const HUD := preload("res://scripts/hud.gd")

const MAP_SIZE := 150.0
const PARTY_START := Vector3(0, 0, 34)

## [posição, tamanho] de rochas e ruínas
const BLOCKS := [
	[Vector3(-8, 0, 22), Vector3(4, 2, 3)],
	[Vector3(9, 0, 18), Vector3(3, 2, 5)],
	[Vector3(-20, 0, 8), Vector3(6, 2.5, 4)],
	[Vector3(20, 0, 2), Vector3(5, 2, 5)],
	[Vector3(-6, 0, -12), Vector3(3, 2, 3)],
	[Vector3(18, 0, -28), Vector3(4, 2, 6)],
	# Arena do chefe (aberta para o sul)
	[Vector3(-9, 0, -32), Vector3(1, 3, 14)],
	[Vector3(9, 0, -32), Vector3(1, 3, 14)],
	[Vector3(0, 0, -39.5), Vector3(19, 3, 1)],
]

const TREES := [
	Vector3(-25, 0, 30), Vector3(-30, 0, 20), Vector3(28, 0, 28), Vector3(32, 0, 10),
	Vector3(-35, 0, -10), Vector3(30, 0, -20), Vector3(-28, 0, -30), Vector3(26, 0, -38),
	Vector3(-15, 0, 36), Vector3(18, 0, 38),
]

## [centro do acampamento, [[tipo, deslocamento], ...]]
const CAMPS := [
	# --- feras
	[Vector3(-20, 0, 55), [["lobo", Vector3(-1.5, 0, 0)], ["lobo", Vector3(1.5, 0, 0.5)], ["lobo", Vector3(0, 0, -1.8)]]],
	[Vector3(24, 0, 56), [["javali", Vector3(-1.5, 0, 0)], ["javali", Vector3(2.0, 0, 1.0)]]],
	[Vector3(45, 0, 40), [["lobo", Vector3(-1.5, 0, 0)], ["lobo", Vector3(1.5, 0, 0)], ["javali", Vector3(0, 0, -3)]]],
	[Vector3(-52, 0, 26), [["aranha_venenosa", Vector3(-1.5, 0, 0)], ["aranha_venenosa", Vector3(1.8, 0, 0.5)], ["aranha_tecela", Vector3(0, 0, -3)]]],
	[Vector3(-58, 0, -6), [["aranha_venenosa", Vector3(0, 0, 0)], ["aranha_tecela", Vector3(-2.5, 0, -2)], ["aranha_tecela", Vector3(2.5, 0, -2)],
		["filhote_aranha", Vector3(-1, 0, 2)], ["filhote_aranha", Vector3(1, 0, 2)], ["filhote_aranha", Vector3(0, 0, 3)]]],
	[Vector3(58, 0, 8), [["urso", Vector3(0, 0, 0)]]],
	[Vector3(-56, 0, 52), [["alfa", Vector3(0, 0, 0)], ["lobo", Vector3(-2.5, 0, 1)], ["lobo", Vector3(2.5, 0, 1)], ["lobo", Vector3(0, 0, -2.5)]]],
	[Vector3(60, 0, -28), [["urso_anciao", Vector3(0, 0, 0)]]],
	[Vector3(-56, 0, -52), [["mae_teia", Vector3(0, 0, 0)], ["aranha_tecela", Vector3(-5, 0, 3)], ["aranha_tecela", Vector3(5, 0, 3)]]],
	[Vector3(55, 0, -56), [["cervo_corrompido", Vector3(0, 0, 0)], ["lobo_corrompido", Vector3(-3, 0, 2)]]],
	# --- goblins (área original, no centro)
	[Vector3(0, 0, 12), [["goblin", Vector3(-1.5, 0, 0)], ["goblin", Vector3(1.5, 0, 0)], ["goblin", Vector3(0, 0, -1.5)]]],
	[Vector3(-20, 0, -4), [["goblin", Vector3(-1.5, 0, 0)], ["goblin", Vector3(1.5, 0, 0)], ["goblin_arqueiro", Vector3(-2, 0, -3)], ["goblin_arqueiro", Vector3(2, 0, -3)]]],
	[Vector3(20, 0, -12), [["ogro", Vector3(0, 0, 0)], ["goblin", Vector3(-2, 0, 1)], ["goblin", Vector3(2, 0, 1)]]],
	[Vector3(0, 0, -33), [["chefe", Vector3(0, 0, 0)], ["goblin_arqueiro", Vector3(-4, 0, -4)], ["goblin_arqueiro", Vector3(4, 0, -4)]]],
]

var world: Node3D
var units: Node3D
var party
var camera_rig
var hud
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	# A Main continua recebendo input com o jogo pausado; o mundo, não.
	process_mode = Node.PROCESS_MODE_ALWAYS
	world = Node3D.new()
	world.name = "Mundo"
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)

	_build_environment()
	_build_map()

	units = Node3D.new()
	units.name = "Unidades"
	world.add_child(units)

	party = PARTY.new()
	party.name = "Grupo"
	add_child(party)
	_spawn_party()
	_spawn_camps()

	camera_rig = CAMERA_RIG.new()
	add_child(camera_rig)

	hud = HUD.new()
	add_child(hud)
	hud.setup(party)

	party.changed.connect(_on_party_changed)
	party.set_leader(0)
	camera_rig.snap_to_target()


# --- Montagem da cena -------------------------------------------------------

func _build_environment() -> void:
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env_node.environment = env
	add_child(env_node)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, 30.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)


func _build_map() -> void:
	var region := NavigationRegion3D.new()
	region.name = "Navegacao"
	var nav_mesh := NavigationMesh.new()
	nav_mesh.agent_radius = 0.6
	nav_mesh.agent_height = 1.8
	nav_mesh.agent_max_climb = 0.3
	nav_mesh.cell_size = 0.25
	nav_mesh.cell_height = 0.25
	region.navigation_mesh = nav_mesh
	world.add_child(region)

	# Chão
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(MAP_SIZE, MAP_SIZE)
	ground.mesh = plane
	ground.material_override = _material(Color(0.36, 0.45, 0.25))
	region.add_child(ground)
	var ground_body := StaticBody3D.new()
	var ground_shape := CollisionShape3D.new()
	var ground_box := BoxShape3D.new()
	ground_box.size = Vector3(MAP_SIZE, 1.0, MAP_SIZE)
	ground_shape.shape = ground_box
	ground_shape.position.y = -0.5
	ground_body.add_child(ground_shape)
	region.add_child(ground_body)

	# Muros nas bordas
	var half := MAP_SIZE * 0.5
	var wall_color := Color(0.3, 0.28, 0.26)
	_add_block(region, Vector3(0, 0, -half), Vector3(MAP_SIZE, 3, 1), wall_color)
	_add_block(region, Vector3(0, 0, half), Vector3(MAP_SIZE, 3, 1), wall_color)
	_add_block(region, Vector3(-half, 0, 0), Vector3(1, 3, MAP_SIZE), wall_color)
	_add_block(region, Vector3(half, 0, 0), Vector3(1, 3, MAP_SIZE), wall_color)

	for b in BLOCKS:
		_add_block(region, b[0], b[1], Color(0.5, 0.48, 0.45))
	for t in TREES:
		_add_tree(region, t)
	_build_forest(region)

	# Gera a malha de navegação a partir das formas acima.
	region.bake_navigation_mesh(false)


func _add_block(parent: Node, pos: Vector3, size: Vector3, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _material(col)
	mi.position = pos + Vector3(0, size.y * 0.5, 0)
	parent.add_child(mi)

	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.position = mi.position
	body.add_child(shape)
	parent.add_child(body)


func _add_tree(parent: Node, pos: Vector3, morta: bool = false, tam: float = 1.0) -> void:
	var trunk := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.35 * (0.5 if morta else 1.0)
	cyl.bottom_radius = 0.5
	cyl.height = 2.5 * tam * (1.6 if morta else 1.0)
	trunk.mesh = cyl
	trunk.material_override = _material(Color(0.22, 0.2, 0.18) if morta else Color(0.4, 0.27, 0.15))
	trunk.position = pos + Vector3(0, cyl.height * 0.5, 0)
	parent.add_child(trunk)
	if morta:
		for i in 3:
			var galho := MeshInstance3D.new()
			var gm := CylinderMesh.new()
			gm.top_radius = 0.03
			gm.bottom_radius = 0.12
			gm.height = 1.6 * tam
			galho.mesh = gm
			galho.material_override = trunk.material_override
			var a := TAU * float(i) / 3.0 + pos.x
			galho.position = pos + Vector3(cos(a) * 0.5, cyl.height * (0.6 + 0.12 * i), sin(a) * 0.5)
			galho.rotation = Vector3(sin(a) * 0.9, 0, -cos(a) * 0.9)
			parent.add_child(galho)

	var leaves := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 1.6 * tam
	sphere.height = 3.2 * tam
	leaves.mesh = sphere
	leaves.material_override = _material(Color(0.2, 0.42, 0.2))
	leaves.position = pos + Vector3(0, 3.4 * tam, 0)
	if not morta:
		parent.add_child(leaves)

	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var cs := CylinderShape3D.new()
	cs.radius = 0.5
	cs.height = cyl.height
	shape.shape = cs
	body.position = trunk.position
	body.add_child(shape)
	parent.add_child(body)


## Floresta em volta da área central: árvores espalhadas longe dos
## acampamentos, árvores mortas na clareira do cervo, teias e ovos no ninho.
func _build_forest(region: Node) -> void:
	_rng.seed = 7
	var half := MAP_SIZE * 0.5 - 4.0
	var colocadas := 0
	var tentativas := 0
	while colocadas < 110 and tentativas < 2000:
		tentativas += 1
		var p := Vector3(_rng.randf_range(-half, half), 0, _rng.randf_range(-half, half))
		if absf(p.x) < 44.0 and absf(p.z) < 44.0:
			continue  # área dos goblins
		if p.distance_to(PARTY_START) < 10.0:
			continue
		var livre := true
		for camp in CAMPS:
			var raio_livre := 14.0 if camp[1][0][0] in ["mae_teia", "cervo_corrompido", "urso_anciao", "alfa"] else 9.0
			if p.distance_to(camp[0]) < raio_livre:
				livre = false
				break
		if not livre:
			continue
		var morta := p.distance_to(Vector3(55, 0, -56)) < 30.0
		_add_tree(region, p, morta, _rng.randf_range(0.8, 1.35))
		colocadas += 1
	# clareira do cervo: árvores mortas em círculo
	for i in 9:
		var a := TAU * float(i) / 9.0 + 0.2
		_add_tree(region, Vector3(55, 0, -56) + Vector3(cos(a), 0, sin(a)) * 15.0, true, 1.2)
	# ninho da Mãe-Teia: teias no chão, fios e sacos de ovos
	var ninho := Vector3(-56, 0, -52)
	var mt := StandardMaterial3D.new()
	mt.albedo_color = Color(0.92, 0.92, 0.95, 0.55)
	mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in 14:
		var fio := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.05, 0.02, _rng.randf_range(10.0, 22.0))
		fio.mesh = bm
		fio.material_override = mt
		fio.position = ninho + Vector3(_rng.randf_range(-3, 3), 0.05 + 0.01 * i, _rng.randf_range(-3, 3))
		fio.rotation.y = _rng.randf() * PI
		region.add_child(fio)
	for r in [3.0, 6.0, 9.0]:
		var anel := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = r - 0.05
		tm.outer_radius = r
		anel.mesh = tm
		anel.material_override = mt
		anel.position = ninho + Vector3(0, 0.05, 0)
		region.add_child(anel)
	var mo := StandardMaterial3D.new()
	mo.albedo_color = Color(0.9, 0.88, 0.78)
	mo.roughness = 0.4
	for i in 10:
		var a := _rng.randf() * TAU
		var ovo := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = _rng.randf_range(0.35, 0.6)
		sm.height = sm.radius * 2.6
		ovo.mesh = sm
		ovo.material_override = mo
		ovo.position = ninho + Vector3(cos(a), 0, sin(a)) * _rng.randf_range(7.0, 11.0) + Vector3(0, sm.radius, 0)
		region.add_child(ovo)
	# toca do Urso Ancião: rochas em meia-lua
	for i in 6:
		var a := PI * (0.2 + float(i) / 7.0) + PI * 0.5
		var c := Vector3(60, 0, -28) + Vector3(cos(a), 0, sin(a)) * 11.0
		_add_block(region, c, Vector3(_rng.randf_range(2.5, 4.0), _rng.randf_range(2.0, 3.5), _rng.randf_range(2.5, 4.0)), Color(0.42, 0.4, 0.38))


func _material(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	return m


func _spawn_party() -> void:
	var offsets := [Vector3(0, 0, 0), Vector3(-1.8, 0, 1.8), Vector3(1.8, 0, 1.8), Vector3(0, 0, 3.6)]
	var i := 0
	for class_id in GameData.ORDEM_DO_GRUPO:
		var h := HERO.new()
		h.configure(GameData.CLASSES[class_id])
		h.class_id = class_id
		h.team = 0
		h.position = _ponto_inicial() + offsets[i]
		units.add_child(h)
		party.add_hero(h)
		i += 1


## Onde o grupo começa (outros mapas, como a floresta, trocam).
func _ponto_inicial() -> Vector3:
	return PARTY_START


func _spawn_camps() -> void:
	for camp in CAMPS:
		var center: Vector3 = camp[0]
		for entry in camp[1]:
			var e := ENEMY.new()
			e.configure(GameData.INIMIGOS[entry[0]])
			e.tipo_id = entry[0]
			e.position = center + entry[1]
			e.rotation.y = randf() * TAU
			units.add_child(e)
			registrar_inimigo(e)


## Liga os sinais de um inimigo (também os invocados no meio da luta).
func registrar_inimigo(e) -> void:
	e.died.connect(_on_enemy_died)
	e.aviso.connect(func(t): hud.aviso(t))


# --- Eventos ----------------------------------------------------------------

func _process(_delta: float) -> void:
	# barra do chefe: o chefe em luta mais perto do líder
	var lider = party.get_leader() if party != null else null
	if lider == null or hud == null:
		return
	var melhor = null
	var melhor_d := 60.0
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.dead or e.chefe == "" or not e.has_valid_target():
			continue
		var d: float = e.global_position.distance_to(lider.global_position)
		if d < melhor_d:
			melhor_d = d
			melhor = e
	hud.mostrar_chefe(melhor)


func _on_party_changed() -> void:
	camera_rig.follow_target = party.get_leader()
	if party.heroes.is_empty():
		hud.show_message("Grupo derrotado!  Pressione R para tentar de novo.")


func _on_enemy_died(e) -> void:
	party.gold += e.gold_value
	var alive := 0
	for x in get_tree().get_nodes_in_group("enemies"):
		if not x.dead:
			alive += 1
	if alive == 0:
		hud.show_message("Área limpa!  Ouro coletado: %d   ·   R para jogar de novo" % party.gold)


# --- Input ------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				get_tree().paused = not get_tree().paused
			KEY_F:
				party.cycle_formation()
			KEY_I:
				hud.toggle_equipment()
			KEY_M:
				hud.toggle_materiais()
			KEY_1, KEY_F1:
				party.set_leader(0)
			KEY_2, KEY_F2:
				party.set_leader(1)
			KEY_3, KEY_F3:
				party.set_leader(2)
			KEY_4, KEY_F4:
				party.set_leader(3)
			KEY_R:
				get_tree().paused = false
				get_tree().reload_current_scene()
			KEY_T:
				# troca entre o mapa de teste e a floresta
				get_tree().paused = false
				var atual := get_tree().current_scene.scene_file_path
				get_tree().change_scene_to_file("res://scenes/main.tscn" if atual.ends_with("floresta.tscn")
					else "res://scenes/floresta.tscn")
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			_handle_click(event.position)


func _handle_click(screen_pos: Vector2) -> void:
	var cam: Camera3D = camera_rig.camera
	var from := cam.project_ray_origin(screen_pos)
	var to := from + cam.project_ray_normal(screen_pos) * 300.0
	var query := PhysicsRayQueryParameters3D.create(from, to, 3)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	var col = hit["collider"]
	if col.has_method("take_damage"):
		if col.team == 1:
			party.command_attack(col)
		else:
			party.set_leader(party.heroes.find(col))
	else:
		party.command_move(hit["position"])
		_spawn_marker(hit["position"])


func _spawn_marker(pos: Vector3) -> void:
	var m := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 0.35
	t.outer_radius = 0.5
	m.mesh = t
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.3, 0.9, 1.0)
	m.material_override = mat
	world.add_child(m)
	m.global_position = pos + Vector3(0, 0.05, 0)
	var tw := m.create_tween()
	tw.tween_property(m, "scale", Vector3(0.2, 0.2, 0.2), 0.4)
	tw.tween_callback(m.queue_free)
