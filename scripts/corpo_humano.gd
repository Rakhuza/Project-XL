extends Node3D
## Corpo humano com animação procedural (sem clipes de animação).
##
## Locomoção: caminhada e corrida se misturam pela velocidade real (m/s).
## Os pés ficam plantados: a posição de cada tornozelo é calculada (IK de duas
## articulações) para avançar exatamente com o chão, e a cadência e o tamanho
## do passo saem da velocidade. O quadril sobe e desce (com fase de voo na
## corrida), gira com as pernas, o tronco compensa e inclina nas curvas.
##
## Ações: ataques em fases (preparação, golpe, acompanhamento, recuperação),
## com o instante do impacto em IMPACTO, para o jogo aplicar o dano no golpe.
## Também: recuo ao levar dano, gesto de cura, repouso com troca de peso e
## olhar, e queda com os joelhos cedendo.
##
## Como as poses são descritas: cada osso recebe uma rotação no espaço do
## esqueleto em repouso (pose T, personagem olhando para +Z, esquerda em +X).
## A rotação local é rest(pai)⁻¹ · giro · rest(osso), então o giro de um osso
## é levado junto pelos giros dos pais (o antebraço acompanha o braço).

const MODELOS := {
	"masculino": "res://assets/modelos/humanos/humano_masculino.glb",
	"feminino": "res://assets/modelos/humanos/humano_feminino.glb",
}
const ITENS := preload("res://scripts/itens.gd")
const DEDOS := ["Index", "Middle", "Ring", "Little"]
const SEGMENTOS := ["Proximal", "Intermediate", "Distal"]
const X := Vector3(1, 0, 0)
const Y := Vector3(0, 1, 0)
const Z := Vector3(0, 0, 1)

## Fração da duração de cada gesto em que acontece o impacto (golpe acerta,
## flecha sai, magia é lançada).
## Golpes de espada em sequência: corte diagonal, corte horizontal de volta, estocada.
const IMPACTO_CORPO := [0.40, 0.40, 0.46]
const DUR_BLOQUEIO := 0.45
const IMPACTO := {"corpo": 0.40, "arco": 0.62, "magia": 0.46, "cura": 0.45}
## Duração natural de cada gesto (s); o jogo encurta se a recarga for menor.
const DURACAO := {"corpo": 0.62, "arco": 0.85, "magia": 0.70, "cura": 0.80}

var skeleton: Skeleton3D
var _modelo: Node3D
var _mat_pele: StandardMaterial3D
var _mat_roupa: StandardMaterial3D
var _cor_pele := Color.WHITE
var _cor_roupa := Color.WHITE
var _rest := []        # índice do osso -> Basis global em repouso
var _rest_t := []      # índice do osso -> Transform3D global em repouso
var _tipo := "masculino"
var _itens := {}       # slot -> nó do item vestido
var _armas := {"Left": "", "Right": ""}  # tipo de arma em cada mão
var _pai := []         # índice do osso -> índice do pai (-1 se raiz)
var _idx := {}         # nome do osso -> índice
var _perna := {}       # lado -> medidas da perna em repouso

var _tempo := 0.0
var _fase := 0.0       # ciclo da passada, 0..1 (0 = pé esquerdo tocando o chão)
var _vel := 0.0        # velocidade suavizada (m/s)
var _giro := 0.0       # velocidade de giro suavizada (rad/s)
var _yaw_ant := 0.0
var _ataque := 0.0     # tempo que falta do gesto
var _dur_ataque := 0.6
var _tipo_ataque := "corpo"
var _variante := 0         # qual golpe da sequência de espada
var _ultimo_golpe := -10.0
var _investida := 0.0
var _bloqueio := 0.0       # tempo que falta do bloqueio com escudo
const DUR_GOLPE := 0.36
var _golpe := 0.0      # tempo que falta do recuo por dano
var _flash := 0.0
var _cor_flash := Color.WHITE
var _olhar := 0.0      # giro da cabeça olhando em volta (graus)
var _olhar_alvo := 0.0
var _prox_olhar := 3.0
var _soltas: Array = []  # armas que caíram da mão ao morrer
var _morte := -1.0     # >= 0 enquanto cai
var _desloc := Vector3.ZERO  # deslocamento do modelo (quique, peso, investida)
var _dt := 1.0 / 60.0
var _ajuste_quadril := 0.0   # descida extra do quadril para alcançar os pés (suavizada)


func setup(tipo: String, cor_pele: Color, cor_roupa: Color) -> void:
	var cena: PackedScene = load(MODELOS.get(tipo, MODELOS["masculino"]))
	_tipo = tipo if MODELOS.has(tipo) else "masculino"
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
		_rest_t.append(skeleton.get_bone_global_rest(i))
		_rest.append(_rest_t[i].basis.orthonormalized())
		_pai.append(skeleton.get_bone_parent(i))
	for lado in ["Left", "Right"]:
		var h: Vector3 = _rest_t[_idx[lado + "UpperLeg"]].origin
		var k: Vector3 = _rest_t[_idx[lado + "LowerLeg"]].origin
		var a: Vector3 = _rest_t[_idx[lado + "Foot"]].origin
		_perna[lado] = {
			"quadril": h, "tornozelo": a, "coxa": h.distance_to(k), "canela": k.distance_to(a),
			"ang_coxa": atan2(k.z - h.z, h.y - k.y), "ang_canela": atan2(a.z - k.z, k.y - a.y),
		}
	_tempo = randf() * 10.0  # cada um respira e olha em volta num ritmo diferente
	_yaw_ant = global_rotation.y
	set_process(false)
	_aplicar(_pose())


func _material(cor: Color, rugosidade: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = cor
	m.roughness = rugosidade
	m.metallic_specular = 0.3  # pele e pano quase não refletem
	return m


## velocidade: em m/s (a do corpo no chão).
func atualizar(delta: float, velocidade: float) -> void:
	_dt = delta
	_tempo += delta
	_vel = lerpf(_vel, velocidade, clampf(delta * 10.0, 0.0, 1.0))
	var yaw := global_rotation.y
	var dyaw := wrapf(yaw - _yaw_ant, -PI, PI)
	_yaw_ant = yaw
	_giro = lerpf(_giro, dyaw / maxf(delta, 1e-4), clampf(delta * 6.0, 0.0, 1.0))
	var g := smoothstep(2.0, 3.6, _vel)
	var cadencia := lerpf(0.70 + 0.18 * _vel, 1.28 + 0.08 * _vel, g)
	_fase = fmod(_fase + delta * cadencia * smoothstep(0.05, 0.4, _vel), 1.0)
	_ataque = maxf(_ataque - delta, 0.0)
	_golpe = maxf(_golpe - delta, 0.0)
	_bloqueio = maxf(_bloqueio - delta, 0.0)
	_prox_olhar -= delta
	if _prox_olhar <= 0.0:
		_prox_olhar = randf_range(2.5, 6.0)
		_olhar_alvo = randf_range(-28.0, 28.0) if randf() < 0.6 else 0.0
	_olhar = lerpf(_olhar, _olhar_alvo, clampf(delta * 3.0, 0.0, 1.0))
	if _flash > 0.0:
		_flash = maxf(_flash - delta, 0.0)
		var k := clampf(_flash * 4.0, 0.0, 1.0)
		_mat_pele.albedo_color = _cor_pele.lerp(_cor_flash, k)
		_mat_roupa.albedo_color = _cor_roupa.lerp(_cor_flash, k)
	_aplicar(_pose())


## tipo: "corpo" (golpe com o braço direito), "arco", "magia" ou "cura".
## Devolve o tempo (s) até o impacto.
func atacar(tipo: String, duracao: float = -1.0) -> float:
	_tipo_ataque = tipo
	_dur_ataque = duracao if duracao > 0.0 else DURACAO.get(tipo, 0.6)
	_ataque = _dur_ataque
	if tipo == "corpo":
		# encadeia os golpes enquanto o combate continua; recomeça depois de uma pausa
		_variante = 0 if _tempo - _ultimo_golpe > 2.5 else (_variante + 1) % 3
		_ultimo_golpe = _tempo
		return _dur_ataque * float(IMPACTO_CORPO[_variante])
	return _dur_ataque * IMPACTO.get(tipo, 0.4)


## Ergue o escudo e apara o golpe.
func bloquear() -> void:
	_bloqueio = DUR_BLOQUEIO


## Recuo rápido ao levar dano (soma por cima do que estiver fazendo).
func reagir() -> void:
	_golpe = DUR_GOLPE


func piscar(cor: Color, duracao: float) -> void:
	_cor_flash = cor
	_flash = duracao


## Solta o corpo no cenário: os joelhos cedem e ele cai de costas; some depois.
func cair(cenario: Node) -> void:
	var t := global_transform
	get_parent().remove_child(self)
	cenario.add_child(self)
	global_transform = t
	_soltar_armas(cenario, t.origin.y)
	_morte = 0.0
	_ataque = 0.0
	set_process(true)


func _process(delta: float) -> void:
	if _morte < 0.0:
		return
	_morte += delta
	var q := smoothstep(0.30, 0.85, _morte)  # tombando
	rotation.x = q * q * PI * 0.49
	if _morte > 4.0:
		position.y -= delta * 0.5
		for a in _soltas:
			if is_instance_valid(a):
				a.position.y -= delta * 0.5
	if _morte > 5.0:
		for a in _soltas:
			if is_instance_valid(a):
				a.queue_free()
		queue_free()
		return
	_aplicar(_pose())


# --------------------------------------------------------------------------
# Equipamento
# --------------------------------------------------------------------------
func vestir(slot: String, id: String) -> void:
	despir(slot)
	var d: Dictionary = ITENS.dados(id)
	var cena: PackedScene = load(ITENS.caminho_modelo(id, _tipo))
	if cena == null:
		push_warning("Modelo do item não encontrado: %s" % id)
		return
	var inst: Node3D = cena.instantiate()
	if d.has("arma"):
		_vestir_arma(slot, d, inst)
	else:
		_vestir_armadura(slot, d, inst)


func despir(slot: String) -> void:
	if _itens.has(slot):
		_itens[slot].queue_free()
		_itens.erase(slot)
	if slot == "mao_esquerda":
		_armas["Left"] = ""
	elif slot == "mao_direita":
		_armas["Right"] = ""


## Armadura/roupa: a malha usa o esqueleto do personagem (mesmos ossos, mesma ordem).
func _vestir_armadura(slot: String, d: Dictionary, inst: Node3D) -> void:
	var suporte := Node3D.new()
	suporte.name = "item_" + slot
	skeleton.add_child(suporte)
	var cores: Dictionary = d.get("cores", {})
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var skin := mi.skin
		mi.get_parent().remove_child(mi)
		mi.owner = null
		suporte.add_child(mi)
		mi.transform = Transform3D.IDENTITY
		mi.skin = skin
		mi.skeleton = mi.get_path_to(skeleton)
		_recolorir(mi, cores)
	inst.free()
	_itens[slot] = suporte


## Ao morrer, a arma escapa da mão e cai deitada ao lado do corpo (o escudo fica no braço).
func _soltar_armas(cenario: Node, chao: float) -> void:
	for slot in ["mao_direita", "mao_esquerda"]:
		var suporte: Node3D = _itens.get(slot)
		if suporte == null or suporte.get_child_count() == 0:
			continue
		var lado := "Left" if slot == "mao_esquerda" else "Right"
		if _armas.get(lado, "") == "escudo":
			continue
		var arma := suporte.get_child(0) as Node3D
		var g := arma.global_transform
		suporte.remove_child(arma)
		arma.owner = null
		cenario.add_child(arma)
		arma.global_transform = g
		# deita a arma: o eixo do cabo (+Y) fica horizontal, mantendo a direção
		var eixo := g.basis.y.normalized()
		var plano := Vector3(eixo.x, 0.0, eixo.z)
		if plano.length() < 0.2:
			plano = g.basis.x
			plano.y = 0.0
		plano = plano.normalized()
		var giro := Quaternion(eixo, plano)
		var fim := Transform3D(Basis(giro) * g.basis, g.origin)
		var lado_x := g.basis.x  # escapa um pouco para fora da mão
		lado_x.y = 0.0
		fim.origin = Vector3(g.origin.x, chao + 0.03, g.origin.z) + lado_x.normalized() * 0.15
		var tw := create_tween()
		tw.tween_property(arma, "global_transform", fim, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_soltas.append(arma)
		_itens.erase(slot)
		_armas[lado] = ""


## Arma: presa ao osso da mão (escudo: ao antebraço), sem deformar.
func _vestir_arma(slot: String, d: Dictionary, inst: Node3D) -> void:
	var lado := "Left" if slot == "mao_esquerda" else "Right"
	var osso := lado + "Hand"
	var alvo: Transform3D  # onde a arma fica, no esqueleto em repouso (pose T)
	if d["arma"] == "escudo":
		osso = lado + "LowerArm"
		var a: Vector3 = _rest_t[_idx[lado + "LowerArm"]].origin
		var b: Vector3 = _rest_t[_idx[lado + "Hand"]].origin
		# no meio do antebraço, do lado de fora (costas da mão = +Y na pose T)
		alvo = Transform3D(Basis.IDENTITY, (a + b) * 0.5 + Vector3(0, 0.055, 0))
	else:
		alvo = _empunhadura(lado)
	var suporte := BoneAttachment3D.new()
	suporte.name = "item_" + slot
	skeleton.add_child(suporte)
	suporte.bone_name = osso
	suporte.add_child(inst)
	inst.transform = _rest_t[_idx[osso]].affine_inverse() * alvo
	_recolorir_tudo(inst, d.get("cores", {}))
	_itens[slot] = suporte
	_armas[lado] = d["arma"]


## Centro do punho fechado, com o eixo +Y da arma no eixo do punho
## (+Z do esqueleto na pose T, para onde apontam os polegares).
func _empunhadura(lado: String) -> Transform3D:
	var pulso: Vector3 = _rest_t[_idx[lado + "Hand"]].origin
	var nos: Vector3 = _rest_t[_idx[lado + "MiddleProximal"]].origin
	var ponto := pulso + (nos - pulso) * 0.80 + Vector3(0, -0.022, 0)
	return Transform3D(Basis(Vector3.RIGHT, PI * 0.5), ponto)


func _recolorir_tudo(raiz: Node, cores: Dictionary) -> void:
	for n in raiz.find_children("*", "MeshInstance3D", true, false):
		_recolorir(n, cores)


func _recolorir(mi: MeshInstance3D, cores: Dictionary) -> void:
	if cores.is_empty():
		return
	for s in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(s)
		if m == null:
			continue
		for nome in cores:
			if m.resource_name.begins_with(nome) and m is BaseMaterial3D:
				var novo := (m as BaseMaterial3D).duplicate() as BaseMaterial3D
				novo.albedo_color = cores[nome]
				mi.set_surface_override_material(s, novo)


# --------------------------------------------------------------------------
# Poses
# --------------------------------------------------------------------------
static func _r(eixo: Vector3, graus: float) -> Quaternion:
	return Quaternion(eixo, deg_to_rad(graus))


static func _suave(a: float, b: float, x: float) -> float:
	return smoothstep(a, b, x)


## Curva por pontos (t, valor), interpolada suavemente. t em 0..1.
static func _curva(pts: Array, t: float) -> float:
	if t <= pts[0][0]:
		return pts[0][1]
	for i in range(1, pts.size()):
		if t <= pts[i][0]:
			var a: Array = pts[i - 1]
			var b: Array = pts[i]
			var u: float = (t - float(a[0])) / maxf(float(b[0]) - float(a[0]), 1e-5)
			return lerpf(a[1], b[1], u * u * (3.0 - 2.0 * u))
	return pts[pts.size() - 1][1]


## IK de duas articulações no plano da perna (Y para cima, Z para a frente),
## no espaço do esqueleto. alvo_z/alvo_y: onde o tornozelo deve ficar.
## pe: inclinação do pé em graus (positivo = ponta para baixo).
func _ik_perna(p: Dictionary, n: String, alvo_z: float, alvo_y: float, pe: float, pose: Dictionary) -> void:
	var h: Vector3 = p["quadril"]
	var lt: float = p["coxa"]
	var ls: float = p["canela"]
	var dz := alvo_z - h.z
	var dy := alvo_y - h.y
	var d := sqrt(dz * dz + dy * dy)
	var dmax := (lt + ls) * 0.998
	if d > dmax:
		dz *= dmax / d
		dy *= dmax / d
		d = dmax
	var linha := atan2(dz, -dy)
	var alfa := acos(clampf((lt * lt + d * d - ls * ls) / (2.0 * lt * d), -1.0, 1.0))
	var joelho := PI - acos(clampf((lt * lt + ls * ls - d * d) / (2.0 * lt * ls), -1.0, 1.0))
	var coxa := linha + alfa
	var canela := coxa - joelho
	var dc := coxa - float(p["ang_coxa"])
	var ds := canela - float(p["ang_canela"])
	pose[n + "UpperLeg"] = Quaternion(X, -dc)
	pose[n + "LowerLeg"] = Quaternion(X, dc - ds)
	pose[n + "Foot"] = Quaternion(X, deg_to_rad(pe) + ds)


func _pose() -> Dictionary:
	var p := {}
	var v := _vel
	var g := smoothstep(2.0, 3.6, v)          # 0 caminhada .. 1 corrida
	var mov := smoothstep(0.05, 0.6, v)       # 0 parado .. 1 em movimento
	var resp := sin(_tempo * 1.7)
	_desloc = Vector3.ZERO

	# ---- passada: alvos dos pés para caminhada e para corrida, misturados pela
	# velocidade (misturar os alvos, e não os parâmetros, evita saltos na troca)
	var cadencia := lerpf(0.70 + 0.18 * v, 1.28 + 0.08 * v, g)
	var alvos_a := _alvos_pes(0.60, v * 0.60 / maxf(cadencia, 0.1) * 0.88, 0.07, 0.0, 0.0)
	var alvos_c := _alvos_pes(0.26, v * 0.26 / maxf(cadencia, 0.1), 0.20, 0.16, 1.0)
	var passo := v * lerpf(0.60, 0.26, g) / maxf(cadencia, 0.1)
	var duty := lerpf(0.60, 0.26, g)
	var alvos := {}                           # lado -> [z, y_extra, pé, no_chão]
	for n in ["Left", "Right"]:
		var a: Array = alvos_a[n]
		var c: Array = alvos_c[n]
		alvos[n] = [lerpf(a[0], c[0], g) * mov, lerpf(a[1], c[1], g) * mov, lerpf(a[2], c[2], g) * mov,
			a[3] if g < 0.5 else c[3]]

	# ---- quadril: sobe e desce, desce para alcançar os pés plantados
	var osc := 0.0
	if g < 1.0:
		# caminhada: mais baixo quando os dois pés estão no chão (fase 0 e 0,5)
		osc += (1.0 - g) * 0.045 * pow(0.5 + 0.5 * cos(TAU * 2.0 * _fase), 1.5) * smoothstep(0.3, 1.2, v)
	if g > 0.0:
		osc += g * 0.028 * (0.5 + 0.5 * cos(TAU * 2.0 * (_fase - 0.13)))
	var bob := -(lerpf(0.015, 0.018, g) + osc) * mov
	bob += -0.006 * (1.0 - mov) + 0.003 * resp * (1.0 - mov)
	# troca de peso parado (devagar, de um pé para o outro)
	var peso := sin(_tempo * 0.55) * (1.0 - mov)
	var ataque_t := 1.0 - _ataque / _dur_ataque if _ataque > 0.0 else -1.0
	var p_ataque := _ataque_quadril(ataque_t)  # x: agacha, y: investida
	# o pé da frente sobe um pouco enquanto a investida avança ou recua
	var passinho := clampf(absf(p_ataque.y - _investida) / maxf(_dt, 0.001) * 0.05, 0.0, 0.05)
	_investida = p_ataque.y
	bob += p_ataque.x
	# se um pé no chão está longe demais, o quadril desce um pouco (suave, sem pulo)
	var ajuste := 0.0
	for n in ["Left", "Right"]:
		var a: Array = alvos[n]
		var pp: Dictionary = _perna[n]
		if a[3]:
			var h: Vector3 = pp["quadril"]
			var tz: float = pp["tornozelo"].z + a[0]
			var lmax: float = (float(pp["coxa"]) + float(pp["canela"])) * 0.99
			var dz: float = tz - h.z
			var limite: float = sqrt(maxf(lmax * lmax - dz * dz, 0.0)) - (h.y - float(pp["tornozelo"].y) - float(a[1]))
			ajuste = minf(ajuste, limite - bob)
	_ajuste_quadril = lerpf(_ajuste_quadril, ajuste, clampf(_dt * 14.0, 0.0, 1.0))
	bob += _ajuste_quadril
	if _morte >= 0.0:
		# joelhos cedem e depois as pernas esticam enquanto tomba
		var agacha := smoothstep(0.0, 0.32, _morte) * (1.0 - smoothstep(0.35, 0.9, _morte))
		bob = -0.28 * agacha
	_desloc.y = bob
	# lado: o peso vai para o pé de apoio (no modelo girado, +X do esqueleto = -X do nó)
	var lateral := (1.0 - g) * 0.018 * sin(TAU * _fase) * mov
	_desloc.x = -(lateral + 0.014 * peso)
	_desloc.z = -p_ataque.y  # investida para a frente (frente do nó = -Z)

	# ---- quadril, tronco e cabeça
	var frente_e: float = alvos["Left"][0]
	var frente_d: float = alvos["Right"][0]
	var torcao := (frente_e - frente_d) / maxf(passo, 0.15) * mov   # -1..1: perna esquerda à frente
	var inclina := lerpf(4.0, 13.0, g) * mov
	var curva := clampf(-_giro * 7.0 * mov, -12.0, 12.0)
	var giro_bacia := -lerpf(7.0, 9.0, g) * torcao
	p["Hips"] = _r(Y, giro_bacia) * _r(Z, curva * 0.4 + 2.0 * peso)

	# pernas: a coxa gira ao contrário da bacia (o plano da perna segue a direção do
	# passo) e o alvo do pé desconta o quanto a articulação do quadril andou com o giro;
	# assim o pé plantado não escorrega
	var centro: Vector3 = _rest_t[_idx["Hips"]].origin
	var gira := Basis(Y, deg_to_rad(giro_bacia))
	for n in ["Left", "Right"]:
		var a: Array = alvos[n]
		var pp: Dictionary = _perna[n]
		var h: Vector3 = pp["quadril"]
		var anda_quadril: Vector3 = centro + gira * (h - centro) - h
		# investida: o pé de trás fica plantado; o da frente (direito) acompanha com um passinho
		var inv_z := -p_ataque.y
		var inv_y := 0.0
		if n == "Right":
			inv_z = 0.0
			inv_y = passinho
		_ik_perna(pp, n, float(pp["tornozelo"].z) + a[0] - anda_quadril.z + inv_z,
			float(pp["tornozelo"].y) + a[1] - bob - anda_quadril.y + inv_y, a[2], p)
		p[n + "UpperLeg"] = _r(Y, -giro_bacia) * p[n + "UpperLeg"]
	p["Spine"] = _r(X, inclina * 0.6) * _r(Y, lerpf(4.0, 7.0, g) * torcao) * _r(Z, curva * 0.6 - 2.5 * peso)
	p["Chest"] = _r(X, inclina * 0.4 + 1.2 * resp) * _r(Y, lerpf(3.0, 6.0, g) * torcao)
	p["Neck"] = _r(X, -inclina * 0.6) * _r(Y, _olhar * (1.0 - mov) * 0.5)
	p["Head"] = _r(Y, _olhar * (1.0 - mov) * 0.5) * _r(Z, -curva * 0.3)

	# ---- braços: balançam ao contrário das pernas; na corrida, cotovelos dobrados
	for lado in [["Left", 1.0, frente_d], ["Right", -1.0, frente_e]]:
		var n: String = lado[0]
		var f: float = lado[1]
		var oposta := clampf(float(lado[2]) / maxf(passo * 0.5, 0.08), -1.0, 1.0) * mov
		var arma: String = _armas[n]
		var segura := arma != ""
		var amp := lerpf(16.0, 36.0, g) * (0.35 if segura else 1.0)
		var balanco := amp * oposta + 2.0 * resp * (1.0 - mov) + 1.5 * peso * f
		var abaixa := lerpf(72.0, 76.0, g)
		var cotovelo := lerpf(12.0, 80.0, g) + lerpf(10.0, 14.0, g) * maxf(oposta, 0.0)
		var ergue := 0.0
		match arma:
			"espada":
				cotovelo = maxf(cotovelo, 40.0)
			"cajado":
				cotovelo = 80.0
				ergue = 8.0
			"arco":
				cotovelo = maxf(cotovelo, 60.0)
			"escudo":
				cotovelo = maxf(cotovelo, 45.0)
		p[n + "Shoulder"] = _r(Z, -4.0 * f)
		p[n + "UpperArm"] = _r(X, -balanco - ergue) * _r(Z, -abaixa * f)
		p[n + "LowerArm"] = _r(Y, -f * cotovelo)
		p[n + "Hand"] = _r(Z, -f * 6.0 * (1.0 - g))
		var curva_dedo := lerpf(14.0, 34.0, g)
		for d in DEDOS:
			for i in SEGMENTOS.size():
				p[n + d + SEGMENTOS[i]] = _r(Z, -f * (curva_dedo + 6.0 * i))
		p[n + "ThumbProximal"] = _r(Z, -f * 10.0)
		if segura and arma != "escudo":
			for d in DEDOS:
				for i in SEGMENTOS.size():
					p[n + d + SEGMENTOS[i]] = _r(Z, -f * [72.0, 88.0, 55.0][i])
			p[n + "ThumbProximal"] = _r(Z, -f * 25.0)
			p[n + "ThumbDistal"] = _r(Z, -f * 35.0)

	if ataque_t >= 0.0:
		_pose_ataque(p, ataque_t)
	if _bloqueio > 0.0:
		# escudo sobe à frente do peito, corpo firma e recua meio passo
		var u := 1.0 - _bloqueio / DUR_BLOQUEIO
		var k := smoothstep(0.0, 0.15, u) * (1.0 - smoothstep(0.6, 1.0, u))
		var alvo_b := {
			"LeftUpperArm": _r(Y, -45.0) * _r(Z, -45.0),
			"LeftLowerArm": _r(Y, -95.0) * _r(X, -35.0),
			"Spine": _r(X, -6.0) * _r(Y, 12.0),
			"Neck": _r(X, 8.0),
		}
		for nome in alvo_b:
			var base: Quaternion = p.get(nome, Quaternion.IDENTITY)
			p[nome] = base.slerp(alvo_b[nome], k)
		_desloc.y -= 0.03 * k
	if _golpe > 0.0:
		# tranco rápido para trás e volta devagar
		var u := 1.0 - _golpe / DUR_GOLPE
		var k := smoothstep(0.0, 0.18, u) * (1.0 - smoothstep(0.18, 1.0, u))
		_somar(p, "Spine", _r(X, -14.0 * k) * _r(Y, 8.0 * k))
		_somar(p, "Chest", _r(X, -9.0 * k))
		_somar(p, "Neck", _r(X, -16.0 * k) * _r(Z, 6.0 * k))
		_somar(p, "LeftUpperArm", _r(X, -12.0 * k))
		_somar(p, "RightUpperArm", _r(X, -12.0 * k))
		_desloc.z += 0.07 * k
		_desloc.y -= 0.025 * k
	if _morte >= 0.0:
		_pose_morte(p)
	return p


## Alvo de cada tornozelo no ciclo: [frente, altura extra, inclinação do pé, no chão].
## corrida: 0 = caminhada (rola do calcanhar à ponta), 1 = corrida (pé sobe para trás).
func _alvos_pes(duty: float, passo: float, levanta: float, chute: float, corrida: float) -> Dictionary:
	var r := {}
	for lado in [["Left", 0.0], ["Right", 0.5]]:
		var fi := fmod(_fase + float(lado[1]), 1.0)
		var x := 0.0
		var y := 0.0
		var pe := 0.0
		var chao := true
		# na caminhada o pé toca mais perto do corpo e sai mais atrás (o calcanhar
		# sobe e alonga a perna); na corrida o apoio é simétrico
		var frente := lerpf(0.46, 0.5, corrida)
		if fi < duty:
			var u := fi / duty
			x = passo * (frente - u)
			# calcanhar toca com a ponta erguida; no fim o calcanhar sobe
			pe = -14.0 * (1.0 - corrida) * (1.0 - smoothstep(0.0, 0.18, u)) \
				+ lerpf(38.0, 34.0, corrida) * smoothstep(lerpf(0.5, 0.62, corrida), 1.0, u)
			# o calcanhar sobe antes de o pé sair do chão (dá alcance à perna de trás)
			y = lerpf(0.11, 0.05, corrida) * smoothstep(lerpf(0.5, 0.6, corrida), 1.0, u)
		else:
			var u := (fi - duty) / (1.0 - duty)
			chao = false
			x = passo * (frente - 1.0) + passo * smoothstep(0.0, 1.0, u) - chute * sin(PI * u) * (1.0 - u)
			y = levanta * sin(PI * pow(u, lerpf(1.0, 0.7, corrida)))
			pe = lerpf(30.0, 40.0, corrida) * (1.0 - smoothstep(0.0, 0.45, u)) - 12.0 * smoothstep(0.6, 1.0, u)
		r[lado[0]] = [x, y, pe, chao]
	return r


func _somar(p: Dictionary, osso: String, q: Quaternion) -> void:
	p[osso] = q * p.get(osso, Quaternion.IDENTITY)


## Deslocamento do quadril durante o ataque: x = sobe/desce, y = investida à frente.
func _ataque_quadril(t: float) -> Vector2:
	if t < 0.0:
		return Vector2.ZERO
	match _tipo_ataque:
		"corpo":
			match _variante:
				1:
					return Vector2(_curva([[0.0, 0.0], [0.3, -0.04], [0.45, -0.05], [1.0, 0.0]], t),
						_curva([[0.0, 0.0], [0.3, 0.0], [0.42, 0.06], [0.7, 0.05], [1.0, 0.0]], t))
				2:
					return Vector2(_curva([[0.0, 0.0], [0.32, -0.05], [0.48, -0.07], [0.75, -0.05], [1.0, 0.0]], t),
						_curva([[0.0, 0.0], [0.32, -0.07], [0.48, 0.20], [0.72, 0.15], [1.0, 0.0]], t))
			return Vector2(_curva([[0.0, 0.0], [0.3, -0.03], [0.42, -0.06], [0.7, -0.04], [1.0, 0.0]], t),
				_curva([[0.0, 0.0], [0.25, -0.04], [0.42, 0.14], [0.65, 0.10], [1.0, 0.0]], t))
		"magia":
			return Vector2(_curva([[0.0, 0.0], [0.48, -0.03], [1.0, 0.0]], t),
				_curva([[0.0, 0.0], [0.35, -0.02], [0.48, 0.07], [0.75, 0.04], [1.0, 0.0]], t))
		"cura":
			return Vector2(_curva([[0.0, 0.0], [0.4, 0.015], [0.8, 0.0]], t), 0.0)
	return Vector2.ZERO


func _pose_ataque(p: Dictionary, t: float) -> void:
	# entra rápido e sai devagar
	var w := smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.78, 1.0, t))
	var alvo := {}
	var cajado: bool = _armas["Right"] == "cajado"
	match _tipo_ataque:
		"corpo" when _variante == 1:
			# corte horizontal: a lâmina vem de trás pela esquerda e varre à frente
			var gira := _curva([[0.0, 60.0], [0.30, 140.0], [0.40, 85.0], [0.50, 40.0], [0.75, 35.0], [1.0, 60.0]], t)
			var cot := _curva([[0.0, 40.0], [0.30, 110.0], [0.42, 30.0], [0.55, 10.0], [1.0, 40.0]], t)
			var torce := _curva([[0.0, 0.0], [0.30, 26.0], [0.45, -10.0], [0.60, -26.0], [1.0, 0.0]], t)
			alvo["RightUpperArm"] = _r(Y, gira) * _r(Z, _curva([[0.0, 72.0], [0.3, 25.0], [0.55, 20.0], [1.0, 72.0]], t))
			alvo["RightLowerArm"] = _r(Y, cot)
			# punho vira para a lâmina seguir a linha do braço, na horizontal
			alvo["RightHand"] = _r(Y, -_curva([[0.0, 0.0], [0.25, 60.0], [0.6, 60.0], [1.0, 0.0]], t))
			alvo["Spine"] = _r(Y, torce) * _r(X, 6.0)
			alvo["Chest"] = _r(Y, torce * 0.6)
			alvo["Neck"] = _r(Y, -torce * 0.8)
			alvo["LeftUpperArm"] = _r(X, -_curva([[0.0, 10.0], [0.3, 30.0], [1.0, 10.0]], t)) * _r(Z, -66.0)
			alvo["LeftLowerArm"] = _r(Y, -70.0)
		"corpo" when _variante == 2:
			# estocada: recolhe a espada junto ao quadril e estende o braço com o corpo
			var frente := _curva([[0.0, 60.0], [0.32, 10.0], [0.46, 88.0], [0.72, 85.0], [1.0, 60.0]], t)
			var cot := _curva([[0.0, 40.0], [0.32, 115.0], [0.46, 5.0], [0.72, 8.0], [1.0, 40.0]], t)
			alvo["RightUpperArm"] = _r(Y, frente) * _r(Z, _curva([[0.0, 72.0], [0.32, 60.0], [0.46, 12.0], [0.72, 14.0], [1.0, 72.0]], t))
			alvo["RightLowerArm"] = _r(Y, cot)
			alvo["RightHand"] = _r(Y, -_curva([[0.0, 0.0], [0.32, 20.0], [0.46, 80.0], [0.72, 80.0], [1.0, 0.0]], t))
			var torce := _curva([[0.0, 0.0], [0.32, -22.0], [0.46, 18.0], [0.72, 14.0], [1.0, 0.0]], t)
			alvo["Spine"] = _r(Y, torce) * _r(X, _curva([[0.0, 4.0], [0.32, 0.0], [0.46, 16.0], [1.0, 4.0]], t))
			alvo["Chest"] = _r(Y, torce * 0.5)
			alvo["Neck"] = _r(Y, -torce * 0.8) * _r(X, -8.0)
			alvo["LeftUpperArm"] = _r(X, -_curva([[0.0, 10.0], [0.32, 40.0], [0.5, 15.0], [1.0, 10.0]], t)) * _r(Z, -66.0)
			alvo["LeftLowerArm"] = _r(Y, -70.0)
		"corpo":
			# braço direito sobe por trás do ombro, desce cortando na diagonal e acompanha
			var ergue := _curva([[0.0, 30.0], [0.30, 170.0], [0.42, 40.0], [0.55, -5.0], [0.75, 10.0], [1.0, 30.0]], t)
			var abre := _curva([[0.0, 72.0], [0.30, 60.0], [0.42, 82.0], [0.6, 88.0], [1.0, 72.0]], t)
			var cot := _curva([[0.0, 40.0], [0.30, 85.0], [0.40, 20.0], [0.6, 25.0], [1.0, 40.0]], t)
			var torce := _curva([[0.0, 0.0], [0.30, -24.0], [0.44, 20.0], [0.65, 24.0], [1.0, 0.0]], t)
			alvo["RightUpperArm"] = _r(X, -ergue) * _r(Z, abre)
			alvo["RightLowerArm"] = _r(Y, cot)
			alvo["RightHand"] = _r(X, _curva([[0.0, 0.0], [0.30, -30.0], [0.42, 25.0], [1.0, 0.0]], t))
			alvo["Spine"] = _r(Y, torce) * _r(X, _curva([[0.0, 4.0], [0.30, -6.0], [0.44, 14.0], [1.0, 4.0]], t))
			alvo["Chest"] = _r(Y, torce * 0.6)
			alvo["Neck"] = _r(Y, -torce * 0.7) * _r(X, -6.0)
			# braço esquerdo (escudo) vem à frente para proteger
			alvo["LeftUpperArm"] = _r(X, -_curva([[0.0, 10.0], [0.3, 35.0], [0.5, 30.0], [1.0, 10.0]], t)) * _r(Z, -66.0)
			alvo["LeftLowerArm"] = _r(Y, -70.0)
		"arco":
			# ergue o arco, puxa a corda até o rosto, segura, solta (a mão recua) e baixa
			var puxa := _curva([[0.0, 15.0], [0.18, 20.0], [0.55, 140.0], [0.62, 142.0], [0.66, 150.0], [1.0, 120.0]], t)
			var braco_d := _curva([[0.0, 85.0], [0.18, 82.0], [0.55, 70.0], [0.62, 70.0], [0.68, 55.0], [1.0, 60.0]], t)
			alvo["LeftUpperArm"] = _r(Y, -88.0) * _r(Z, -8.0)
			alvo["LeftLowerArm"] = _r(Y, -6.0)
			alvo["LeftHand"] = _r(X, -90.0)  # gira o punho: o arco fica em pé
			alvo["RightUpperArm"] = _r(Y, braco_d) * _r(Z, _curva([[0.0, 2.0], [0.55, 8.0], [0.68, 14.0], [1.0, 10.0]], t))
			alvo["RightLowerArm"] = _r(Y, puxa)
			alvo["Spine"] = _r(Y, -16.0)
			alvo["Chest"] = _r(Y, -6.0)
			alvo["Neck"] = _r(Y, 16.0) * _r(Z, _curva([[0.0, 0.0], [0.5, 6.0], [0.7, 6.0], [1.0, 0.0]], t))
			# dedos da mão da corda abrem ao soltar
			if t > 0.62:
				for d in DEDOS:
					for i in SEGMENTOS.size():
						alvo["Right" + d + SEGMENTOS[i]] = _r(Z, 10.0 + 4.0 * i)
		"magia":
			# junta energia com a mão livre perto do peito e empurra à frente
			var mao := "Left" if cajado else "Right"
			var f := 1.0 if mao == "Left" else -1.0
			var estende := _curva([[0.0, 40.0], [0.36, 35.0], [0.48, 88.0], [0.7, 85.0], [1.0, 60.0]], t)
			var cot := _curva([[0.0, 90.0], [0.36, 125.0], [0.48, 8.0], [0.7, 10.0], [1.0, 40.0]], t)
			alvo[mao + "UpperArm"] = _r(Y, -f * estende) * _r(Z, -f * _curva([[0.0, 30.0], [0.36, 40.0], [0.48, 12.0], [1.0, 20.0]], t))
			alvo[mao + "LowerArm"] = _r(Y, -f * cot)
			alvo[mao + "Hand"] = _r(Z, f * _curva([[0.0, 0.0], [0.4, 0.0], [0.48, 35.0], [1.0, 10.0]], t))
			for d in DEDOS:
				for i in SEGMENTOS.size():
					alvo[mao + d + SEGMENTOS[i]] = _r(Z, -f * _curva([[0.0, 40.0], [0.36, 60.0], [0.46, 5.0], [1.0, 15.0]], t))
			alvo["Spine"] = _r(X, _curva([[0.0, 0.0], [0.36, -6.0], [0.48, 10.0], [1.0, 2.0]], t)) * _r(Y, f * _curva([[0.0, 0.0], [0.36, 12.0], [0.48, -8.0], [1.0, 0.0]], t))
			if cajado:
				# o cajado sobe em pé enquanto a outra mão empurra
				# o cotovelo abre na mesma medida em que o braço sobe: o cajado fica em pé
				var sobe_c := _curva([[0.0, 15.0], [0.36, 40.0], [0.48, 55.0], [0.75, 45.0], [1.0, 15.0]], t)
				alvo["RightUpperArm"] = _r(X, -sobe_c) * _r(Z, 72.0)
				alvo["RightLowerArm"] = _r(Y, 80.0 - sobe_c * 0.9)
			else:
				var o := "Right" if mao == "Left" else "Left"
				var g2 := -f
				alvo[o + "UpperArm"] = _r(Y, -g2 * estende) * _r(Z, -g2 * 15.0)
				alvo[o + "LowerArm"] = _r(Y, -g2 * cot * 0.6)
		"cura":
			# ergue o cajado bem alto e a mão livre aberta para cima
			var sobe := _curva([[0.0, 15.0], [0.38, 150.0], [0.7, 150.0], [1.0, 20.0]], t)
			if cajado:
				# cajado erguido à frente, ainda em pé
				var sobe_c := sobe * 0.55
				alvo["RightUpperArm"] = _r(X, -sobe_c) * _r(Z, 66.0)
				alvo["RightLowerArm"] = _r(Y, maxf(80.0 - sobe_c * 0.9, 0.0))
			alvo["LeftUpperArm"] = _r(X, -sobe) * _r(Z, -55.0)
			alvo["LeftLowerArm"] = _r(Y, -20.0)
			for d in DEDOS:
				for i in SEGMENTOS.size():
					alvo["Left" + d + SEGMENTOS[i]] = _r(Z, -5.0)
			alvo["Neck"] = _r(X, -_curva([[0.0, 0.0], [0.38, 18.0], [0.7, 18.0], [1.0, 0.0]], t))
			alvo["Chest"] = _r(X, -_curva([[0.0, 0.0], [0.38, 8.0], [0.7, 8.0], [1.0, 0.0]], t))
	for nome in alvo:
		var base: Quaternion = p.get(nome, Quaternion.IDENTITY)
		p[nome] = base.slerp(alvo[nome], w)


func _pose_morte(p: Dictionary) -> void:
	var t := _morte
	var cede := smoothstep(0.0, 0.32, t)          # joelhos cedem, tronco desaba
	var tomba := smoothstep(0.30, 0.85, t)        # cai de costas, braços abrem
	var alvo := {
		"Spine": _r(X, 22.0 * cede * (1.0 - tomba) - 6.0 * tomba),
		"Chest": _r(X, 10.0 * cede * (1.0 - tomba)),
		"Neck": _r(X, 25.0 * cede * (1.0 - tomba) - 20.0 * tomba) * _r(Y, 25.0 * tomba),
		"LeftUpperArm": _r(X, 10.0 * tomba) * _r(Z, -lerpf(82.0, 25.0, tomba)),
		"RightUpperArm": _r(X, 20.0 * tomba) * _r(Z, lerpf(82.0, 40.0, tomba)),
		"LeftLowerArm": _r(Y, -lerpf(20.0, 45.0, tomba)),
		"RightLowerArm": _r(Y, lerpf(20.0, 15.0, tomba)),
	}
	for nome in alvo:
		var base: Quaternion = p.get(nome, Quaternion.IDENTITY)
		p[nome] = base.slerp(alvo[nome], smoothstep(0.0, 0.15, t))
	# perna esquerda fica meio dobrada no chão
	if tomba > 0.0:
		var pp: Dictionary = _perna["Left"]
		_ik_perna(pp, "Left", float(pp["tornozelo"].z) + 0.10 * tomba,
			float(pp["tornozelo"].y) + 0.22 * tomba - _desloc.y, 20.0 * tomba, p)


func _aplicar(giros: Dictionary) -> void:
	for i in _rest.size():
		var giro: Quaternion = giros.get(skeleton.get_bone_name(i), Quaternion.IDENTITY)
		var rp: Basis = _rest[_pai[i]] if _pai[i] >= 0 else Basis.IDENTITY
		var local: Basis = rp.inverse() * Basis(giro) * _rest[i]
		skeleton.set_bone_pose_rotation(i, local.get_rotation_quaternion())
	_modelo.position = _desloc
