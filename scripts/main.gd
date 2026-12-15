extends Node3D
## Monta a cena de teste: mapa, navegação, grupo, acampamentos de inimigos,
## câmera e interface. Também cuida dos cliques e atalhos do jogador.

const GameData := preload("res://scripts/game_data.gd")
const HERO := preload("res://scripts/hero.gd")
const ENEMY := preload("res://scripts/enemy.gd")
const PARTY := preload("res://scripts/party.gd")
const CAMERA_RIG := preload("res://scripts/camera_rig.gd")
const HUD := preload("res://scripts/hud.gd")

const MAP_SIZE := 90.0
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


func _add_tree(parent: Node, pos: Vector3) -> void:
	var trunk := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.35
	cyl.bottom_radius = 0.5
	cyl.height = 2.5
	trunk.mesh = cyl
	trunk.material_override = _material(Color(0.4, 0.27, 0.15))
	trunk.position = pos + Vector3(0, 1.25, 0)
	parent.add_child(trunk)

	var leaves := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 1.6
	sphere.height = 3.2
	leaves.mesh = sphere
	leaves.material_override = _material(Color(0.2, 0.42, 0.2))
	leaves.position = pos + Vector3(0, 3.4, 0)
	parent.add_child(leaves)

	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var cs := CylinderShape3D.new()
	cs.radius = 0.5
	cs.height = 2.5
	shape.shape = cs
	body.position = trunk.position
	body.add_child(shape)
	parent.add_child(body)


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
		h.position = PARTY_START + offsets[i]
		units.add_child(h)
		party.add_hero(h)
		i += 1


func _spawn_camps() -> void:
	for camp in CAMPS:
		var center: Vector3 = camp[0]
		for entry in camp[1]:
			var e := ENEMY.new()
			e.configure(GameData.INIMIGOS[entry[0]])
			e.position = center + entry[1]
			units.add_child(e)
			e.died.connect(_on_enemy_died)


# --- Eventos ----------------------------------------------------------------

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
