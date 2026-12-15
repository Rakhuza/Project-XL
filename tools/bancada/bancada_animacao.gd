extends SceneTree
## Bancada de animação: dirige um corpo humano com passo de tempo fixo, mede o
## escorregamento dos pés no chão e grava quadros para conferir.
##
## Uso (na pasta do projeto):
##   godot --path . -s res://tools/bancada/bancada_animacao.gd -- <modo> [opções]
## modos: correr, andar, parado, espada, arco, magia, cura, golpe, morte, arrancar
## opções: --corpo feminino  --itens id1,id2  --quadros N  --saida /tmp/anim  --sem-fotos
##         --vel m/s  --lado / --frente / --tres-quartos (câmera)

const CORPO := preload("res://scripts/corpo_humano.gd")
const DT := 1.0 / 30.0

var modo := "correr"
var opc := {}
var corpo
var cam: Camera3D
var quadro := 0
var total := 60
var saida := "/tmp/anim"
var fotos := true
var vel := 0.0
var vel_q := 0.0  # velocidade usada neste quadro
var pes_ant := {}
var deslize := {"soma": 0.0, "n": 0, "max": 0.0}
var altura_min := 9.0
var salto_max := 0.0   # maior salto de um pé entre dois quadros, além do esperado
var bob_ant := 0.0
var bob_salto := 0.0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		modo = args[0]
	for i in args.size():
		if args[i].begins_with("--"):
			opc[args[i].substr(2)] = args[i + 1] if i + 1 < args.size() and not args[i + 1].begins_with("--") else "1"
	total = int(opc.get("quadros", "60"))
	saida = opc.get("saida", "/tmp/anim")
	fotos = not opc.has("sem-fotos")
	DirAccess.make_dir_recursive_absolute(saida)

	var mundo := Node3D.new()
	root.add_child(mundo)
	var sol := DirectionalLight3D.new()
	sol.rotation_degrees = Vector3(-50, -35, 0)
	sol.shadow_enabled = true
	mundo.add_child(sol)
	var amb := WorldEnvironment.new()
	amb.environment = Environment.new()
	amb.environment.background_mode = Environment.BG_COLOR
	amb.environment.background_color = Color(0.55, 0.62, 0.70)
	amb.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	amb.environment.ambient_light_color = Color(0.6, 0.62, 0.66)
	amb.environment.ambient_light_energy = 0.6
	mundo.add_child(amb)
	var chao := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(200, 200)
	chao.mesh = pm
	var mc := StandardMaterial3D.new()
	mc.albedo_texture = _xadrez()
	mc.uv1_scale = Vector3(100, 100, 1)
	chao.material_override = mc
	mundo.add_child(chao)

	corpo = CORPO.new()
	mundo.add_child(corpo)
	corpo.setup(opc.get("corpo", "masculino"), Color(0.74, 0.53, 0.40), Color(0.5, 0.5, 0.55))
	for id in opc.get("itens", "").split(",", false):
		var d = load("res://scripts/itens.gd").dados(id)
		corpo.vestir(d["slot"], id)

	cam = Camera3D.new()
	cam.fov = 35.0
	mundo.add_child(cam)
	match modo:
		"correr", "arrancar":
			vel = float(opc.get("vel", "5.0"))
		"andar":
			vel = float(opc.get("vel", "1.5"))
	if modo in ["espada", "arco", "magia", "cura"]:
		total = int(opc.get("quadros", "30"))
	if modo == "morte":
		total = int(opc.get("quadros", "36"))


func _xadrez() -> ImageTexture:
	var img := Image.create(2, 2, false, Image.FORMAT_RGB8)
	img.set_pixel(0, 0, Color(0.42, 0.55, 0.36))
	img.set_pixel(1, 1, Color(0.42, 0.55, 0.36))
	img.set_pixel(1, 0, Color(0.36, 0.48, 0.31))
	img.set_pixel(0, 1, Color(0.36, 0.48, 0.31))
	var t := ImageTexture.create_from_image(img)
	return t


func _process(_delta: float) -> bool:
	quadro += 1
	var v := vel
	if modo == "arrancar":
		# parado, arranca, corre e para
		v = 0.0 if quadro < 10 else (vel if quadro < 40 else 0.0)
	if quadro == 2:
		match modo:
			"espada":
				corpo._variante = int(opc.get("variante", "0")) - 1
				corpo._ultimo_golpe = corpo._tempo
				corpo.atacar("corpo")
			"bloqueio":
				corpo.bloquear()
			"arco":
				corpo.atacar("arco")
			"magia":
				corpo.atacar("magia")
			"cura":
				corpo.atacar("cura")
			"golpe":
				corpo.reagir()
			"morte":
				corpo.cair(corpo.get_parent())
	vel_q = v
	# anda para -Z (a frente das unidades)
	corpo.position.z -= v * DT
	if modo != "morte" or quadro < 2:
		corpo.atualizar(DT, v)
	else:
		corpo._process(DT)
	_medir()
	var alvo: Vector3 = corpo.global_position + Vector3(0, 0.95, 0)
	if opc.has("frente"):
		cam.position = alvo + Vector3(0.0, 0.3, -4.2)
	elif opc.has("tres-quartos"):
		cam.position = alvo + Vector3(3.0, 0.9, -3.0)
	else:
		cam.position = alvo + Vector3(4.2, 0.25, 0.0)
	cam.look_at(alvo)
	if fotos and quadro > 1:
		root.get_viewport().get_texture().get_image().save_png("%s/%s_%03d.png" % [saida, modo, quadro])
	if quadro >= total:
		_relatorio()
		return true
	return false


func _medir() -> void:
	var sk: Skeleton3D = corpo.skeleton
	for lado in ["Left", "Right"]:
		var b := sk.find_bone(lado + "Foot")
		var p: Vector3 = sk.global_transform * sk.get_bone_global_pose(b).origin
		altura_min = minf(altura_min, p.y)
		if pes_ant.has(lado) and quadro > 12:
			var ant: Vector3 = pes_ant[lado]
			# pé plantado = tornozelo na altura de repouso (até 6 mm acima)
			if p.y < 0.094 and ant.y < 0.094:
				var d := Vector2(p.x - ant.x, p.z - ant.z).length() / DT
				deslize["soma"] += d
				deslize["n"] += 1
				deslize["max"] = maxf(deslize["max"], d)
		if pes_ant.has(lado) and quadro > 12 and p.y < 0.12 and pes_ant[lado].y < 0.12:
			# pé perto do chão: quanto ele andou no mundo neste quadro
			var dp: Vector3 = p - pes_ant[lado]
			if dp.length() > salto_max:
				salto_max = dp.length()
				if opc.has("debug"):
					print("salto q=%d %s %.3f fase=%.2f vel=%.2f" % [quadro, lado, dp.length(), corpo._fase, corpo._vel])
		pes_ant[lado] = p
	if quadro > 12:
		bob_salto = maxf(bob_salto, absf(corpo._desloc.y - bob_ant))
	bob_ant = corpo._desloc.y


func _relatorio() -> void:
	var media: float = deslize["soma"] / maxf(deslize["n"], 1)
	print("BANCADA modo=%s vel=%.2f no_chao=%d deslize_medio=%.3f deslize_max=%.3f m/s | tornozelo_min=%.3f | salto_pe_max=%.3f m/quadro | salto_quadril_max=%.3f"
		% [modo, vel, deslize["n"], media, deslize["max"], altura_min, salto_max, bob_salto])
