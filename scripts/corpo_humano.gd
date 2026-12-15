extends Node3D
## Corpo humano com animação procedural (sem clipes de animação):
## repouso com respiração, caminhada, ataque (corpo a corpo, arco ou magia)
## e queda ao morrer. Usa os modelos de assets/modelos/humanos, cujos ossos
## têm os nomes do perfil humanoide do Godot.
##
## Como as poses são descritas: cada osso recebe uma rotação no espaço do
## esqueleto em repouso (pose T, personagem olhando para +Z, esquerda em +X).
## A rotação local é rest(pai)⁻¹ · giro · rest(osso), então o giro de um osso
## é levado junto pelos giros dos pais (o antebraço acompanha o braço).

const MODELOS := {
	"masculino": "res://assets/modelos/humanos/humano_masculino.glb",
	"feminino": "res://assets/modelos/humanos/humano_feminino.glb",
}
const DEDOS := ["Index", "Middle", "Ring", "Little"]
const SEGMENTOS := ["Proximal", "Intermediate", "Distal"]

var skeleton: Skeleton3D
var _modelo: Node3D
var _mat_pele: StandardMaterial3D
var _mat_roupa: StandardMaterial3D
var _cor_pele := Color.WHITE
var _cor_roupa := Color.WHITE
var _rest := []        # índice do osso -> Basis global em repouso
var _pai := []         # índice do osso -> índice do pai (-1 se raiz)
var _idx := {}         # nome do osso -> índice

var _tempo := 0.0
var _fase := 0.0       # ciclo da caminhada (radianos)
var _anda := 0.0       # 0 parado .. 1 andando (suavizado)
var _ataque := 0.0     # tempo que falta do gesto de ataque
var _dur_ataque := 0.5
var _tipo_ataque := "corpo"
var _flash := 0.0
var _cor_flash := Color.WHITE


func setup(tipo: String, cor_pele: Color, cor_roupa: Color) -> void:
	var cena: PackedScene = load(MODELOS.get(tipo, MODELOS["masculino"]))
	_modelo = cena.instantiate()
	add_child(_modelo)
	# O modelo olha para +Z; as unidades do jogo andam para -Z.
	_modelo.rotation.y = PI
	skeleton = _modelo.find_children("*", "Skeleton3D", true, false)[0]

	_cor_pele = cor_pele
	_cor_roupa = cor_roupa
	_mat_pele = _material(cor_pele, 0.6)
	_mat_roupa = _material(cor_roupa, 0.9)
	for n in _modelo.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			var nome := mi.mesh.surface_get_material(s).resource_name
			if nome.begins_with("Pele"):
				mi.set_surface_override_material(s, _mat_pele)
			elif nome.begins_with("Roupa"):
				mi.set_surface_override_material(s, _mat_roupa)

	for i in skeleton.get_bone_count():
		_idx[skeleton.get_bone_name(i)] = i
		_rest.append(skeleton.get_bone_global_rest(i).basis.orthonormalized())
		_pai.append(skeleton.get_bone_parent(i))
	_tempo = randf() * 10.0  # cada um respira num ritmo diferente
	_aplicar({})


func _material(cor: Color, rugosidade: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = cor
	m.roughness = rugosidade
	m.metallic_specular = 0.3  # pele e pano quase não refletem
	return m


## velocidade: 0 parado, 1 andando na velocidade normal (pode passar de 1).
func atualizar(delta: float, velocidade: float) -> void:
	_tempo += delta
	_anda = lerpf(_anda, clampf(velocidade, 0.0, 1.4), clampf(delta * 8.0, 0.0, 1.0))
	_fase = fmod(_fase + delta * (2.0 + 7.5 * _anda) * (1.0 if _anda > 0.05 else 0.0), TAU)
	_ataque = maxf(_ataque - delta, 0.0)
	if _flash > 0.0:
		_flash = maxf(_flash - delta, 0.0)
		var k := clampf(_flash * 4.0, 0.0, 1.0)
		_mat_pele.albedo_color = _cor_pele.lerp(_cor_flash, k)
		_mat_roupa.albedo_color = _cor_roupa.lerp(_cor_flash, k)
	_aplicar(_pose())


## tipo: "corpo" (golpe com o braço direito), "arco" ou "magia".
func atacar(tipo: String, duracao: float = 0.5) -> void:
	_tipo_ataque = tipo
	_dur_ataque = duracao
	_ataque = duracao


func piscar(cor: Color, duracao: float) -> void:
	_cor_flash = cor
	_flash = duracao


## Solta o corpo no cenário e faz ele cair de costas; some depois de um tempo.
func cair(cenario: Node) -> void:
	var t := global_transform
	get_parent().remove_child(self)
	cenario.add_child(self)
	global_transform = t
	_aplicar(_pose())
	set_process(false)
	var tw := create_tween()
	tw.tween_property(self, "rotation:x", rotation.x + PI * 0.47, 0.55) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_interval(3.0)
	tw.tween_property(self, "position:y", position.y - 0.5, 1.0)
	tw.tween_callback(queue_free)


# --------------------------------------------------------------------------
# Poses
# --------------------------------------------------------------------------
static func _r(eixo: Vector3, graus: float) -> Quaternion:
	return Quaternion(eixo, deg_to_rad(graus))


const X := Vector3(1, 0, 0)
const Y := Vector3(0, 1, 0)
const Z := Vector3(0, 0, 1)


func _pose() -> Dictionary:
	var p := {}
	var a := _anda
	var s := sin(_fase)
	var c := cos(_fase)
	var resp := sin(_tempo * 1.7)

	# ---- pernas: a esquerda vai à frente quando sin(fase) > 0
	for lado in [["Left", 1.0], ["Right", -1.0]]:
		var n: String = lado[0]
		var f: float = lado[1]
		var passo := s * f
		var vindo := c * f                 # > 0 enquanto a perna avança
		var coxa := 28.0 * a * passo
		var joelho := a * (8.0 + 50.0 * maxf(vindo, 0.0))
		p[n + "UpperLeg"] = _r(X, -coxa)
		p[n + "LowerLeg"] = _r(X, joelho)
		p[n + "Foot"] = _r(X, -0.35 * joelho + 10.0 * a * passo)

	# ---- tronco
	p["Hips"] = _r(Y, 7.0 * a * s)
	p["Spine"] = _r(Y, -5.0 * a * s) * _r(X, 4.0 * a)
	p["Chest"] = _r(X, 1.2 * resp)
	p["Neck"] = _r(X, -2.0 * a)

	# ---- braços: abaixados, balançando ao contrário das pernas
	for lado in [["Left", 1.0], ["Right", -1.0]]:
		var n: String = lado[0]
		var f: float = lado[1]
		var balanco := -22.0 * a * s * f + 2.0 * resp
		p[n + "Shoulder"] = _r(Z, -4.0 * f)
		p[n + "UpperArm"] = _r(X, -balanco) * _r(Z, -72.0 * f)
		p[n + "LowerArm"] = _r(Y, -f * (14.0 + 18.0 * a * maxf(-s * f, 0.0)))
		# dedos relaxados, levemente curvados
		for d in DEDOS:
			for i in SEGMENTOS.size():
				p[n + d + SEGMENTOS[i]] = _r(Z, -f * (14.0 + 6.0 * i))
		p[n + "ThumbProximal"] = _r(Z, -f * 10.0)

	if _ataque > 0.0:
		_pose_ataque(p, 1.0 - _ataque / _dur_ataque)
	return p


func _pose_ataque(p: Dictionary, t: float) -> void:
	# envelope: entra rápido, sai devagar
	var w := clampf(t / 0.2, 0.0, 1.0) * clampf((1.0 - t) / 0.35, 0.0, 1.0)
	var alvo := {}
	match _tipo_ataque:
		"corpo":
			# ergue o braço direito à frente e desce num golpe
			var ergue := 150.0 if t < 0.35 else lerpf(150.0, 15.0, clampf((t - 0.35) / 0.2, 0.0, 1.0))
			alvo["RightUpperArm"] = _r(X, -ergue) * _r(Z, 72.0)
			alvo["RightLowerArm"] = _r(Y, 25.0)
			alvo["Spine"] = _r(Y, -18.0 if t < 0.35 else 14.0)
		"arco":
			# braço esquerdo estica para a frente, o direito puxa a corda
			alvo["LeftUpperArm"] = _r(Y, -88.0) * _r(Z, -8.0)
			alvo["LeftLowerArm"] = _r(Y, -6.0)
			alvo["RightUpperArm"] = _r(Y, 70.0) * _r(Z, 6.0)
			alvo["RightLowerArm"] = _r(Y, 135.0)
			alvo["Spine"] = _r(Y, 20.0)
			alvo["Neck"] = _r(Y, -16.0)
		"magia":
			# as duas mãos empurram para a frente
			var empurra := 70.0 + 18.0 * sin(t * PI)
			alvo["LeftUpperArm"] = _r(Y, -empurra) * _r(Z, -15.0)
			alvo["RightUpperArm"] = _r(Y, empurra) * _r(Z, 15.0)
			alvo["LeftLowerArm"] = _r(Y, -20.0)
			alvo["RightLowerArm"] = _r(Y, 20.0)
			alvo["Chest"] = _r(X, -6.0)
	for nome in alvo:
		var base: Quaternion = p.get(nome, Quaternion.IDENTITY)
		p[nome] = base.slerp(alvo[nome], w)


func _aplicar(giros: Dictionary) -> void:
	for i in _rest.size():
		var giro: Quaternion = giros.get(skeleton.get_bone_name(i), Quaternion.IDENTITY)
		var rp: Basis = _rest[_pai[i]] if _pai[i] >= 0 else Basis.IDENTITY
		var local: Basis = rp.inverse() * Basis(giro) * _rest[i]
		skeleton.set_bone_pose_rotation(i, local.get_rotation_quaternion())
	# sobe e desce um pouco a cada passo
	_modelo.position.y = -0.025 * _anda * absf(cos(_fase))
