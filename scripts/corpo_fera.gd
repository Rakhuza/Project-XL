extends Node3D
## Corpo de fera com animação procedural (sem clipes), no mesmo esquema do
## corpo humano: cada osso recebe um giro no espaço do modelo e os filhos
## acompanham os giros dos pais.
##
## Quadrúpedes (lobo, javali, urso, cervo) andam em trote: pernas em diagonal
## juntas, a pata se levanta na volta, o corpo sobe e desce duas vezes por
## passada, a cabeça balança e a cauda abana. A aranha anda com as oito pernas
## em dois grupos alternados (quatro no chão enquanto as outras avançam).
##
## Ataques e gestos (veja DURACAO): mordida, patada, chifrada, picada, teia,
## uivo, pisao, grito, invocar. O dano sai no instante IMPACTO do gesto.
## Também: investida (cabeça baixa enquanto corre), recuo ao levar dano e
## morte (tomba de lado; a aranha encolhe as pernas).
##
## No modelo importado a fera olha para +Z, a esquerda é +X e Y é para cima.
## Giro positivo em X abaixa o focinho e joga a pata para trás.

const ESPECIES := {
	"lobo": {"arquivo": "res://assets/modelos/feras/lobo.glb", "passo": 0.95, "amp": 30.0, "altura": 0.65, "ataque": "mordida"},
	"javali": {"arquivo": "res://assets/modelos/feras/javali.glb", "passo": 0.80, "amp": 26.0, "altura": 0.66, "ataque": "chifrada"},
	"urso": {"arquivo": "res://assets/modelos/feras/urso.glb", "passo": 1.25, "amp": 22.0, "altura": 0.95, "ataque": "patada"},
	"cervo": {"arquivo": "res://assets/modelos/feras/cervo.glb", "passo": 1.50, "amp": 26.0, "altura": 1.15, "ataque": "chifrada"},
	"aranha": {"arquivo": "res://assets/modelos/feras/aranha.glb", "passo": 0.85, "amp": 18.0, "altura": 0.45, "ataque": "picada"},
}

## Duração natural de cada gesto (s) e fração em que acontece o impacto.
const DURACAO := {
	"mordida": 0.55, "patada": 0.85, "chifrada": 0.70, "picada": 0.60, "teia": 0.75,
	"uivo": 1.20, "pisao": 1.10, "grito": 1.00, "invocar": 1.20,
}
const IMPACTO := {
	"mordida": 0.45, "patada": 0.55, "chifrada": 0.50, "picada": 0.50, "teia": 0.60,
	"uivo": 0.55, "pisao": 0.62, "grito": 0.60, "invocar": 0.60,
}
const X := Vector3(1, 0, 0)
const Y := Vector3(0, 1, 0)
const Z := Vector3(0, 0, 1)
## Pernas da aranha: grupo da passada (0 ou 1)
const GRUPO_ARANHA := {"Left1": 0, "Right2": 0, "Left3": 0, "Right4": 0,
	"Right1": 1, "Left2": 1, "Right3": 1, "Left4": 1}

var especie := "lobo"
var skeleton: Skeleton3D
var _modelo: Node3D
var _e: Dictionary
var _aranha := false
var _mat_pelo: StandardMaterial3D
var _mat_olhos: StandardMaterial3D
var _tinta := Color.WHITE
var _rest := []
var _pai := []
var _idx := {}
var _pernas_aranha := {}   # "Left1" -> {"dir": Vector3 horizontal, "eixo": eixo para levantar}
var _pe_tras := 0.0        # z (modelo) das patas de trás: pivô para empinar

var _tempo := 0.0
var _fase := 0.0
var _vel := 0.0
var _ataque := 0.0
var _dur_ataque := 0.6
var _tipo_ataque := "mordida"
var _golpe := 0.0
var _flash := 0.0
var _cor_flash := Color.WHITE
var _olhar := 0.0
var _olhar_alvo := 0.0
var _prox_olhar := 3.0
var _investida := 0.0      # 0..1, cabeça baixa enquanto investe
var _investindo := false
var _morte := -1.0
var _rolar := 1.0          # lado para onde tomba


func setup(tipo: String, tinta: Color, cor_olhos: Color, brilho_olhos: float = 1.0) -> void:
	especie = tipo if ESPECIES.has(tipo) else "lobo"
	_e = ESPECIES[especie]
	_aranha = especie == "aranha"
	_modelo = (load(_e["arquivo"]) as PackedScene).instantiate()
	add_child(_modelo)
	skeleton = _modelo.find_children("*", "Skeleton3D", true, false)[0]

	_tinta = tinta
	_mat_pelo = StandardMaterial3D.new()
	_mat_pelo.vertex_color_use_as_albedo = true
	_mat_pelo.albedo_color = tinta
	_mat_pelo.roughness = 0.88
	_mat_pelo.metallic_specular = 0.25
	_mat_olhos = StandardMaterial3D.new()
	_mat_olhos.albedo_color = cor_olhos.darkened(0.3)
	_mat_olhos.roughness = 0.1
	_mat_olhos.emission_enabled = true
	_mat_olhos.emission = cor_olhos
	_mat_olhos.emission_energy_multiplier = brilho_olhos
	for n in _modelo.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			var nome := mi.mesh.surface_get_material(s).resource_name
			if nome.begins_with("Pelo"):
				mi.set_surface_override_material(s, _mat_pelo)
			elif nome.begins_with("Olhos"):
				mi.set_surface_override_material(s, _mat_olhos)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

	for i in skeleton.get_bone_count():
		_idx[skeleton.get_bone_name(i)] = i
		_rest.append(skeleton.get_bone_global_rest(i).basis.orthonormalized())
		_pai.append(skeleton.get_bone_parent(i))
	if _aranha:
		for lado in ["Left", "Right"]:
			for n in 4:
				var nome := "%s%d" % [lado, n + 1]
				var a: Vector3 = skeleton.get_bone_global_rest(_idx["Leg" + nome + "A"]).origin
				var c: Vector3 = skeleton.get_bone_global_rest(_idx["Leg" + nome + "C"]).origin
				var d := Vector3(c.x - a.x, 0.0, c.z - a.z).normalized()
				_pernas_aranha[nome] = {"dir": d, "eixo": Y.cross(d).normalized(), "lado": 1.0 if lado == "Left" else -1.0}
	elif _idx.has("HindLeftFoot"):
		_pe_tras = skeleton.get_bone_global_rest(_idx["HindLeftFoot"]).origin.z
	_tempo = randf() * 10.0
	_fase = randf()
	_aplicar()


func duracao(tipo: String) -> float:
	return DURACAO.get(tipo, 0.6)


func ataque_padrao() -> String:
	return _e.get("ataque", "mordida")


## velocidade: em m/s (a do corpo no chão), já sem a escala da fera.
func atualizar(delta: float, velocidade: float) -> void:
	_tempo += delta
	var sc := maxf(scale.x, 0.01)
	_vel = lerpf(_vel, velocidade / sc, clampf(delta * 8.0, 0.0, 1.0))
	_fase = fmod(_fase + delta * _vel / float(_e["passo"]), 1.0)
	_ataque = maxf(_ataque - delta, 0.0)
	_golpe = maxf(_golpe - delta, 0.0)
	_investida = move_toward(_investida, 1.0 if _investindo else 0.0, delta * 5.0)
	_prox_olhar -= delta
	if _prox_olhar <= 0.0:
		_prox_olhar = randf_range(2.0, 5.0)
		_olhar_alvo = randf_range(-25.0, 25.0) if randf() < 0.6 else 0.0
	_olhar = lerpf(_olhar, _olhar_alvo, clampf(delta * 3.0, 0.0, 1.0))
	_atualizar_flash(delta)
	_aplicar()


func atacar(tipo: String, dur: float = -1.0) -> float:
	_tipo_ataque = tipo
	_dur_ataque = dur if dur > 0.0 else DURACAO.get(tipo, 0.6)
	_ataque = _dur_ataque
	return _dur_ataque * IMPACTO.get(tipo, 0.5)


func investir(ativo: bool) -> void:
	_investindo = ativo


func reagir() -> void:
	_golpe = 0.3


func bloquear() -> void:
	reagir()


func piscar(cor: Color, dur: float) -> void:
	_cor_flash = cor
	_flash = minf(dur, 0.15)


# Feras não vestem nada (mantém a mesma interface do corpo humano).
func vestir(_slot: String, _id: String) -> void:
	pass


func despir(_slot: String) -> void:
	pass


func cair(cenario: Node) -> void:
	var t := global_transform
	get_parent().remove_child(self)
	cenario.add_child(self)
	global_transform = t
	_morte = 0.0
	_ataque = 0.0
	_rolar = 1.0 if randf() < 0.5 else -1.0
	set_process(true)


func _process(delta: float) -> void:
	if _morte < 0.0:
		return
	_morte += delta
	_atualizar_flash(delta)
	if _morte > 4.0:
		position.y -= delta * 0.4 * scale.x
	if _morte > 5.5:
		queue_free()
		return
	_aplicar()


func _atualizar_flash(delta: float) -> void:
	if _flash <= 0.0:
		return
	_flash = maxf(_flash - delta, 0.0)
	var k := clampf(_flash * 4.0, 0.0, 1.0)
	# brilho curto: com o grupo todo batendo, a fera não pode ficar sempre vermelha
	_mat_pelo.albedo_color = _tinta.lerp(_cor_flash, k * 0.35)
	_mat_pelo.emission_enabled = k > 0.0
	_mat_pelo.emission = _cor_flash * k * 0.25


# --------------------------------------------------------------------------
# Poses
# --------------------------------------------------------------------------
func _q(eixo: Vector3, graus: float) -> Quaternion:
	return Quaternion(eixo, deg_to_rad(graus))


func _somar(p: Dictionary, osso: String, q: Quaternion) -> void:
	p[osso] = p.get(osso, Quaternion.IDENTITY) * q


## Curva de um gesto: sobe até o pico em `pico`, desce até 0 no fim.
func _sino(t: float, ini: float, pico: float, fim: float) -> float:
	if t <= ini or t >= fim:
		return 0.0
	if t < pico:
		return smoothstep(ini, pico, t)
	return 1.0 - smoothstep(pico, fim, t)


func _aplicar() -> void:
	var p := {}
	var desloc := Vector3.ZERO
	var inclina := 0.0   # empinar (negativo = frente para cima), pivô nas patas de trás
	var rolar := 0.0
	if _aranha:
		var r := _pose_aranha(p)
		desloc = r[0]
		inclina = r[1]
	else:
		var r := _pose_quadrupede(p)
		desloc = r[0]
		inclina = r[1]
	if _morte >= 0.0:
		var q := smoothstep(0.05, 0.6, _morte)
		if _aranha:
			desloc.y -= float(_e["altura"]) * 0.75 * q
		else:
			rolar = _rolar * q * q * PI * 0.47
			desloc.y += float(_e["altura"]) * 0.15 * sin(q * PI)

	for i in _rest.size():
		var giro: Quaternion = p.get(skeleton.get_bone_name(i), Quaternion.IDENTITY)
		var rp: Basis = _rest[_pai[i]] if _pai[i] >= 0 else Basis.IDENTITY
		var local: Basis = rp.inverse() * Basis(giro) * _rest[i]
		skeleton.set_bone_pose_rotation(i, local.get_rotation_quaternion())

	# O modelo olha para +Z; as unidades do jogo andam para -Z.
	var piv := Vector3(0.0, 0.0, _pe_tras)
	var b := Basis(Z, rolar) if rolar != 0.0 else Basis.IDENTITY
	b = Basis(X, deg_to_rad(inclina)) * b
	var t := Transform3D(Basis(Y, PI), Vector3.ZERO)
	t = t * Transform3D(Basis.IDENTITY, piv + desloc) * Transform3D(b, Vector3.ZERO) * Transform3D(Basis.IDENTITY, -piv)
	_modelo.transform = t


func _pose_quadrupede(p: Dictionary) -> Array:
	var s := clampf(_vel / 4.0, 0.0, 1.3)          # quanto está andando/correndo
	var amp: float = _e["amp"] * minf(s, 1.15)
	var h: float = _e["altura"]
	var desloc := Vector3.ZERO
	var inclina := 0.0

	# --- passada (trote: diagonais juntas)
	for perna in [["FrontLeft", 0.0], ["HindRight", 0.0], ["FrontRight", 0.5], ["HindLeft", 0.5]]:
		var nome: String = perna[0]
		var ang := TAU * (_fase + float(perna[1]))
		var lev := maxf(0.0, cos(ang)) * minf(s * 1.5, 1.0)
		var tras := nome.begins_with("Hind")
		_somar(p, nome + "Upper", _q(X, -amp * sin(ang) * (0.85 if tras else 1.0)))
		if tras:
			_somar(p, nome + "Lower", _q(X, -28.0 * lev))
			_somar(p, nome + "Foot", _q(X, 30.0 * lev))
		else:
			_somar(p, nome + "Lower", _q(X, 45.0 * lev))
			_somar(p, nome + "Foot", _q(X, 25.0 * lev))
	desloc.y = h * 0.025 * s * cos(TAU * _fase * 2.0)
	_somar(p, "Spine", _q(Z, 2.5 * s * sin(TAU * _fase)))
	_somar(p, "Chest", _q(Z, -2.0 * s * sin(TAU * _fase)))

	# --- respiração, olhar, cauda
	var resp := sin(_tempo * 1.7)
	_somar(p, "Chest", _q(X, 1.2 * resp))
	_somar(p, "Neck", _q(X, 3.5 * s * sin(TAU * _fase * 2.0 + 0.6) - 1.5 * resp))
	_somar(p, "Neck", _q(Y, _olhar * (1.0 - minf(s, 1.0)) * 0.6))
	_somar(p, "Head", _q(Y, _olhar * (1.0 - minf(s, 1.0)) * 0.4))
	_somar(p, "Tail1", _q(Y, 12.0 * sin(_tempo * (2.0 + 6.0 * s))))
	_somar(p, "Tail1", _q(X, -18.0 * minf(s, 1.0)))
	_somar(p, "Tail2", _q(Y, 10.0 * sin(_tempo * (2.0 + 6.0 * s) - 0.8)))

	# --- investida: cabeça baixa, corpo à frente
	if _investida > 0.0:
		_somar(p, "Neck", _q(X, 22.0 * _investida))
		_somar(p, "Head", _q(X, 12.0 * _investida))
		inclina += 4.0 * _investida

	# --- recuo ao levar dano
	if _golpe > 0.0:
		var g := sin(_golpe / 0.3 * PI)
		_somar(p, "Neck", _q(X, -10.0 * g))
		_somar(p, "Head", _q(X, -8.0 * g))
		desloc.z -= 0.05 * h * g

	# --- gestos de ataque
	if _ataque > 0.0:
		var t := 1.0 - _ataque / _dur_ataque
		var imp: float = IMPACTO.get(_tipo_ataque, 0.5)
		match _tipo_ataque:
			"mordida":
				var prep := _sino(t, 0.0, imp * 0.6, imp)
				var bote := _sino(t, imp * 0.6, imp, 1.0)
				_somar(p, "Neck", _q(X, -14.0 * prep + 26.0 * bote))
				_somar(p, "Head", _q(X, -10.0 * prep + 10.0 * bote))
				_somar(p, "Jaw", _q(X, 32.0 * _sino(t, imp * 0.4, imp * 0.85, imp + 0.05)))
				desloc.z += h * (0.30 * bote - 0.08 * prep)
				desloc.y -= h * 0.06 * prep
			"chifrada":
				var prep := _sino(t, 0.0, imp * 0.75, imp)
				var golpe := _sino(t, imp * 0.75, imp, 1.0)
				_somar(p, "Neck", _q(X, 28.0 * prep - 20.0 * golpe))
				_somar(p, "Head", _q(X, 14.0 * prep - 12.0 * golpe))
				desloc.z += h * (0.35 * golpe - 0.10 * prep)
				inclina += 5.0 * prep - 6.0 * golpe
			"patada", "pisao":
				var alto := 30.0 if _tipo_ataque == "patada" else 42.0
				var sobe := _sino(t, 0.0, imp * 0.8, imp)
				var bate := _sino(t, imp * 0.8, imp, 1.0)
				inclina -= alto * sobe - (6.0 if _tipo_ataque == "pisao" else 0.0) * bate
				_somar(p, "Neck", _q(X, -12.0 * sobe + 10.0 * bate))
				_somar(p, "Jaw", _q(X, 25.0 * sobe))
				var lado := "FrontRight" if _tipo_ataque == "patada" else "FrontLeft"
				_somar(p, lado + "Upper", _q(X, -70.0 * sobe + 30.0 * bate))
				_somar(p, lado + "Lower", _q(X, 50.0 * sobe))
				_somar(p, "FrontRightUpper" if lado == "FrontLeft" else "FrontLeftUpper", _q(X, -45.0 * sobe))
				_somar(p, "FrontRightLower" if lado == "FrontLeft" else "FrontLeftLower", _q(X, 60.0 * sobe))
				_somar(p, "HindLeftUpper", _q(X, 18.0 * sobe))
				_somar(p, "HindRightUpper", _q(X, 18.0 * sobe))
				desloc.z += h * 0.15 * bate
			"uivo":
				var u := _sino(t, 0.0, 0.3, 1.0)
				var boca := _sino(t, 0.15, 0.35, 0.95)
				_somar(p, "Neck", _q(X, -40.0 * u))
				_somar(p, "Head", _q(X, -25.0 * u))
				_somar(p, "Jaw", _q(X, 28.0 * boca))
				_somar(p, "HindLeftUpper", _q(X, -25.0 * u))
				_somar(p, "HindRightUpper", _q(X, -25.0 * u))
				_somar(p, "HindLeftLower", _q(X, -30.0 * u))
				_somar(p, "HindRightLower", _q(X, -30.0 * u))
				desloc.y -= h * 0.12 * u
				inclina -= 8.0 * u
			"grito", "invocar", "teia":
				var sobe := _sino(t, 0.0, imp * 0.9, 1.0)
				inclina -= 22.0 * sobe
				_somar(p, "Neck", _q(X, -30.0 * sobe))
				_somar(p, "Head", _q(X, -15.0 * sobe))
				_somar(p, "Jaw", _q(X, 20.0 * sobe))
				_somar(p, "FrontLeftUpper", _q(X, -40.0 * sobe))
				_somar(p, "FrontRightUpper", _q(X, -30.0 * sobe))
				_somar(p, "FrontLeftLower", _q(X, 55.0 * sobe))
				_somar(p, "FrontRightLower", _q(X, 50.0 * sobe))

	# --- morte: patas esticadas, cabeça cai
	if _morte >= 0.0:
		var q := smoothstep(0.1, 0.7, _morte)
		for nome in ["FrontLeft", "FrontRight", "HindLeft", "HindRight"]:
			_somar(p, nome + "Upper", _q(X, (-20.0 if nome.begins_with("Front") else 20.0) * q))
		_somar(p, "Neck", _q(Y, 25.0 * _rolar * q))
		_somar(p, "Jaw", _q(X, 15.0 * q))
	return [desloc, inclina]


func _pose_aranha(p: Dictionary) -> Array:
	var s := clampf(_vel / 3.0, 0.0, 1.4)
	var amp: float = _e["amp"] * minf(s, 1.2)
	var desloc := Vector3.ZERO
	var inclina := 0.0
	var h: float = _e["altura"]
	var morto := smoothstep(0.0, 0.5, _morte) if _morte >= 0.0 else 0.0

	var t := 1.0 - _ataque / _dur_ataque if _ataque > 0.0 else -1.0
	var imp: float = IMPACTO.get(_tipo_ataque, 0.5)
	var ergue := 0.0    # pernas da frente erguidas (picada / grito)
	if t >= 0.0 and _tipo_ataque in ["picada", "grito", "uivo"]:
		ergue = _sino(t, 0.0, imp * 0.85, 1.0)

	for nome in _pernas_aranha:
		var info: Dictionary = _pernas_aranha[nome]
		var lado: float = info["lado"]
		var n := int(nome.right(1))
		var ang := TAU * (_fase + 0.5 * float(GRUPO_ARANHA[nome]) + 0.06 * n)
		var lev := maxf(0.0, cos(ang)) * minf(s * 1.5, 1.0)
		var varre := -amp * sin(ang) * lado     # para frente/trás (em volta de Y)
		var levanta := -22.0 * lev               # negativo levanta a ponta
		# ondulação parada: as pernas "tateiam" o chão
		levanta += -3.0 * sin(_tempo * 2.3 + n * 1.7 + lado) * (1.0 - minf(s, 1.0))
		if n <= 2:
			levanta -= ergue * (55.0 if n == 1 else 25.0)
		if morto > 0.0:
			levanta -= 35.0 * morto
		var eixo: Vector3 = info["eixo"]
		_somar(p, "Leg%sA" % nome, _q(Y, varre) * _q(eixo, levanta))
		var dobra := 18.0 * lev + (40.0 if n == 1 else 15.0) * ergue + 70.0 * morto
		_somar(p, "Leg%sB" % nome, _q(eixo, dobra))
		_somar(p, "Leg%sC" % nome, _q(eixo, 25.0 * morto + 10.0 * lev))
	desloc.y = h * 0.04 * s * absf(sin(TAU * _fase * 2.0)) + h * 0.015 * sin(_tempo * 1.5)
	_somar(p, "Abdomen", _q(X, 3.0 * sin(_tempo * 1.3)) * _q(Y, 4.0 * s * sin(TAU * _fase)))

	if _golpe > 0.0:
		var g := sin(_golpe / 0.3 * PI)
		desloc.z -= 0.06 * h * g
		inclina -= 6.0 * g

	if t >= 0.0:
		match _tipo_ataque:
			"picada":
				var bote := _sino(t, imp * 0.7, imp, 1.0)
				inclina -= 14.0 * ergue - 22.0 * bote
				desloc.z += h * 0.5 * bote
				var presas := -25.0 * ergue + 40.0 * bote
				_somar(p, "FangLeft", _q(X, presas) * _q(Z, -10.0 * ergue))
				_somar(p, "FangRight", _q(X, presas) * _q(Z, 10.0 * ergue))
			"teia":
				var sobe := _sino(t, 0.0, imp, 1.0)
				_somar(p, "Abdomen", _q(X, 30.0 * sobe))
				inclina += 10.0 * sobe
			"invocar":
				var pulso := _sino(t, 0.0, 0.3, 0.6) + _sino(t, 0.45, 0.7, 1.0)
				_somar(p, "Abdomen", _q(X, 22.0 * pulso))
				desloc.y -= h * 0.15 * pulso
			"grito", "uivo":
				inclina -= 20.0 * ergue
				_somar(p, "FangLeft", _q(Z, -25.0 * ergue))
				_somar(p, "FangRight", _q(Z, 25.0 * ergue))
	if _investida > 0.0:
		inclina += 6.0 * _investida
	return [desloc, inclina]
