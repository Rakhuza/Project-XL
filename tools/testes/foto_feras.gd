extends SceneTree
## Tira fotos das feras em várias poses (parada, andando, atacando, morta),
## para conferir a animação procedural sem abrir o editor.
##
## Uso (precisa de vídeo; num servidor use xvfb-run):
##   godot --path . --rendering-driver opengl3 --script res://tools/testes/foto_feras.gd -- saida.png [pose]
## pose: parada | andando | correndo | ataque | especial | morte | todas

const CORPO := preload("res://scripts/corpo_fera.gd")
const ESPECIES := ["lobo", "javali", "urso", "cervo", "aranha"]
const ESPECIAL := {"lobo": "uivo", "javali": "chifrada", "urso": "pisao", "cervo": "grito", "aranha": "teia"}
const ESCALA := {"lobo": 1.0, "javali": 1.0, "urso": 0.8, "cervo": 0.7, "aranha": 0.9}

var _frames := 0
var _saida := "/tmp/feras.png"
var _poses: Array = ["parada", "andando", "ataque", "especial", "morte"]
var _corpos := []


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_saida = args[0]
	if args.size() > 1 and args[1] != "todas":
		_poses = [args[1]]
	var raiz := Node3D.new()
	root.add_child(raiz)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	# mesma luz do jogo (céu procedural + sol)
	e.background_mode = Environment.BG_SKY
	var ceu := Sky.new()
	ceu.sky_material = ProceduralSkyMaterial.new()
	e.sky = ceu
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	raiz.add_child(env)
	var sol := DirectionalLight3D.new()
	sol.rotation_degrees = Vector3(-55, 30, 0)
	sol.shadow_enabled = true
	raiz.add_child(sol)
	var chao := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	chao.mesh = pm
	var cm := StandardMaterial3D.new()
	cm.albedo_color = Color(0.36, 0.45, 0.25)
	chao.material_override = cm
	raiz.add_child(chao)

	for j in _poses.size():
		for i in ESPECIES.size():
			var c := CORPO.new()
			raiz.add_child(c)
			c.setup(ESPECIES[i], Color.WHITE, Color(1.0, 0.6, 0.1), 1.0)
			c.scale = Vector3.ONE * ESCALA[ESPECIES[i]]
			c.position = Vector3((i - 2) * 3.0, 0, -j * 3.2)
			c.rotation.y = deg_to_rad(-90)   # de lado: a frente aponta para +X na tela
			c.set_meta("pose", _poses[j])
			_corpos.append(c)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(9.0, 3.6 * _poses.size())
	cam.position = Vector3(0, 9, 7 - 1.6 * (_poses.size() - 1))
	cam.rotation_degrees = Vector3(-42, 0, 0)
	raiz.add_child(cam)
	cam.current = true
	root.size = Vector2i(1500, maxi(420, 300 * _poses.size()))


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 2:
		for c in _corpos:
			_posar(c, c.get_meta("pose"))
	if _frames == 6:
		var img := root.get_texture().get_image()
		img.save_png(_saida)
		print("salvo ", _saida)
		quit()
	return false


func _posar(c, pose: String) -> void:
	var dt := 1.0 / 60.0
	match pose:
		"parada":
			for k in 30:
				c.atualizar(dt, 0.0)
		"andando", "correndo":
			var v := 2.0 if pose == "andando" else 6.0
			for k in 60 + ESPECIES.find(c.especie) * 7:
				c.atualizar(dt, v * c.scale.x)
		"ataque", "especial":
			var tipo: String = c.ataque_padrao() if pose == "ataque" else ESPECIAL[c.especie]
			var imp: float = c.atacar(tipo)
			var n := int(imp / dt) - 1
			for k in n:
				c.atualizar(dt, 0.0)
		"morte":
			c.cair(c.get_parent())
			for k in 90:
				c._process(dt)
