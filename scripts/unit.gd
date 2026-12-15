extends CharacterBody3D
## Unidade base, herói ou inimigo: vida, movimento com navegação e ataque.
## Unidades com "modelo" nos dados usam um corpo humano animado
## (scripts/corpo_humano.gd); com "fera", um corpo de fera animado
## (scripts/corpo_fera.gd); as outras ainda são cápsulas criadas por código.
##
## Efeitos (aplicar_efeito): "veneno" (dano por segundo), "lento" (velocidade
## multiplicada), "preso" (não anda, mas ataca), "derrubado" (não faz nada) e
## "bonus" (multiplica velocidade, dano e recarga por um tempo).

signal died(unit)
signal hp_changed(unit)

const PROJECTILE := preload("res://scripts/projectile.gd")
const CORPO_HUMANO := preload("res://scripts/corpo_humano.gd")
const CORPO_FERA := preload("res://scripts/corpo_fera.gd")
const ITENS := preload("res://scripts/itens.gd")

## 0 = heróis, 1 = inimigos
var team := 0
var display_name := "Unidade"
var max_hp := 100.0
var hp := 100.0
var move_speed := 5.0
var base_speed := 5.0
var attack_damage := 10.0
var attack_range := 1.8
var attack_cooldown := 1.0
var ranged := false
var color := Color.WHITE
var projectile_color := Color.WHITE
var body_scale := 1.0
## "masculino" ou "feminino" para usar o modelo humano; vazio = cápsula
var model_type := ""
var skin_color := Color(0.78, 0.56, 0.42)
## "corpo", "arco" ou "magia": gesto do ataque no modelo humano
var attack_anim := "corpo"
## espécie para o corpo de fera ("lobo", "aranha"...); vazio = não é fera
var fera := ""
var cor_olhos := Color(1.0, 0.7, 0.2)
var brilho_olhos := 0.6
## altura e raio da cápsula de colisão (sem a escala); 0 = padrão humano
var altura := 0.0
var raio := 0.0
## efeitos do golpe: {"veneno": [dps, s], "lento": [fator, s], "derrubar": [chance, s]}
var ao_acertar := {}

## nome -> {"tempo": s, ...dados}
var efeitos := {}
var _tick_veneno := 0.0
var _marcas := {}       # nome do efeito -> nó visual

## slot -> id do item (veja scripts/itens.gd)
var equipamento := {}
## soma da defesa dos itens: dano recebido × 60 / (60 + defesa)
var defesa := 0.0
var bloqueio := 0.0  # chance de aparar um golpe com o escudo
var _dano_base := 10.0
var _equip_inicial: Array = []

var target = null
var move_target := Vector3.ZERO
var has_move_target := false
var dead := false

var _attack_cd := 0.0
var _agent: NavigationAgent3D
var _hp_bar: MeshInstance3D
var _ring: MeshInstance3D
var _body_mat: StandardMaterial3D
var _corpo = null
var _flash := 0.0
var _flash_color := Color.WHITE
var _last_nav_target := Vector3(INF, INF, INF)


## Chame antes de adicionar a unidade à cena.
func configure(data: Dictionary) -> void:
	display_name = data.get("nome", display_name)
	max_hp = data.get("vida", max_hp)
	move_speed = data.get("velocidade", move_speed)
	base_speed = move_speed
	attack_damage = data.get("dano", attack_damage)
	attack_range = data.get("alcance", attack_range)
	attack_cooldown = data.get("recarga", attack_cooldown)
	ranged = data.get("distancia", ranged)
	color = data.get("cor", color)
	projectile_color = data.get("cor_projetil", color)
	body_scale = data.get("escala", body_scale)
	model_type = data.get("modelo", model_type)
	skin_color = data.get("pele", skin_color)
	attack_anim = data.get("anim_ataque", "arco" if ranged else "corpo")
	_dano_base = attack_damage
	_equip_inicial = data.get("equipamento", [])
	fera = data.get("fera", "")
	cor_olhos = data.get("cor_olhos", cor_olhos)
	brilho_olhos = data.get("brilho_olhos", brilho_olhos)
	altura = data.get("altura", 0.0)
	raio = data.get("raio", 0.0)
	ao_acertar = data.get("ao_acertar", {})
	if fera != "" and not data.has("anim_ataque"):
		attack_anim = CORPO_FERA.ESPECIES.get(fera, {}).get("ataque", "mordida")


func _ready() -> void:
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	collision_layer = 2  # camada das unidades (clicáveis)
	collision_mask = 1   # só colide com o cenário, não com outras unidades
	hp = max_hp
	add_to_group("heroes" if team == 0 else "enemies")
	_build_visuals()
	for id in _equip_inicial:
		equipar(id)
	_update_bar()


func _build_visuals() -> void:
	var radius := (raio if raio > 0.0 else 0.45) * body_scale
	var height := (altura if altura > 0.0 else 1.8) * body_scale

	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius
	capsule.height = height
	shape.shape = capsule
	shape.position.y = height * 0.5
	add_child(shape)

	if fera != "":
		_corpo = CORPO_FERA.new()
		add_child(_corpo)
		_corpo.setup(fera, color, cor_olhos, brilho_olhos)
		_corpo.scale = Vector3.ONE * body_scale
	elif model_type != "":
		# Corpo humano animado; a roupa de baixo usa a cor da classe.
		_corpo = CORPO_HUMANO.new()
		add_child(_corpo)
		_corpo.setup(model_type, skin_color, color)
		_corpo.scale = Vector3.ONE * body_scale
	else:
		_body_mat = StandardMaterial3D.new()
		_body_mat.albedo_color = color

		var body := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = radius
		cm.height = height
		body.mesh = cm
		body.material_override = _body_mat
		body.position.y = height * 0.5
		add_child(body)

		# "Nariz" para mostrar para onde a unidade está virada.
		var nose := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.2, 0.2, 0.4) * body_scale
		nose.mesh = bm
		nose.material_override = _body_mat
		nose.position = Vector3(0.0, height * 0.7, -radius)
		add_child(nose)

	# Anel de seleção (aparece no líder do grupo).
	_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.6 * body_scale
	tm.outer_radius = 0.75 * body_scale
	_ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = Color(1.0, 0.85, 0.2)
	_ring.material_override = rm
	_ring.position.y = 0.05
	_ring.visible = false
	add_child(_ring)

	# Barra de vida que sempre olha para a câmera.
	_hp_bar = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1.2, 0.12)
	_hp_bar.mesh = qm
	var hm := StandardMaterial3D.new()
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	hm.billboard_keep_scale = true
	hm.no_depth_test = true
	hm.albedo_color = Color(0.2, 0.9, 0.3) if team == 0 else Color(0.9, 0.2, 0.2)
	_hp_bar.material_override = hm
	_hp_bar.position.y = height + 0.4
	add_child(_hp_bar)

	_agent = NavigationAgent3D.new()
	_agent.path_desired_distance = 0.6
	_agent.target_desired_distance = 0.4
	_agent.radius = radius
	add_child(_agent)


func _physics_process(delta: float) -> void:
	if dead:
		return
	_attack_cd = maxf(_attack_cd - delta, 0.0)
	if _flash > 0.0 and _body_mat != null:
		_flash = maxf(_flash - delta, 0.0)
		_body_mat.albedo_color = color.lerp(_flash_color, clampf(_flash * 4.0, 0.0, 1.0))

	_atualizar_efeitos(delta)
	if dead:
		return
	if efeitos.has("derrubado"):
		velocity = Vector3.ZERO
		if _corpo != null:
			_corpo.atualizar(delta, 0.0)
		return

	think(delta)
	if controle_especial(delta):
		move_and_slide()
		global_position.y = 0.0
		if _corpo != null:
			_corpo.atualizar(delta, velocity.length())
		return

	var vel := Vector3.ZERO
	if has_valid_target():
		var to_t: Vector3 = target.global_position - global_position
		to_t.y = 0.0
		if to_t.length() > attack_range:
			vel = _nav_velocity(target.global_position)
		else:
			_face(to_t)
			if _attack_cd <= 0.0:
				_attack_cd = attack_cooldown * mult_recarga()
				perform_attack(target)
	elif has_move_target:
		var to_m := move_target - global_position
		to_m.y = 0.0
		if to_m.length() > 0.35:
			vel = _nav_velocity(move_target)
		else:
			has_move_target = false

	if efeitos.has("preso"):
		vel = Vector3.ZERO
	velocity = vel
	if vel.length() > 0.1:
		_face(vel)
	move_and_slide()
	global_position.y = 0.0
	if _corpo != null:
		_corpo.atualizar(delta, velocity.length())


## Decisões de IA de cada frame. Heróis e inimigos sobrescrevem.
func think(_delta: float) -> void:
	pass


## Ações que controlam o próprio movimento (investida, gestos longos).
## Devolve true quando cuidou da velocidade neste frame.
func controle_especial(_delta: float) -> bool:
	return false


## Chamado quando a unidade leva dano e sobrevive.
func on_damaged(_source) -> void:
	pass


func has_valid_target() -> bool:
	return target != null and is_instance_valid(target) and not target.dead


func perform_attack(t) -> void:
	if _corpo == null:
		_acertar(t)
		return
	# o dano (ou a flecha/magia) sai no instante do golpe da animação
	var natural: float = _corpo.duracao(attack_anim) if _corpo.has_method("duracao") \
		else CORPO_HUMANO.DURACAO.get(attack_anim, 0.6)
	var espera: float = _corpo.atacar(attack_anim, minf(natural, attack_cooldown * 0.9))
	get_tree().create_timer(espera, false, true).timeout.connect(_acertar.bind(t))


func _acertar(t) -> void:
	if dead or not is_instance_valid(t) or t.dead:
		return
	if ranged:
		var p := PROJECTILE.new()
		p.setup(self, t, attack_damage * mult_dano(), projectile_color)
		get_parent().add_child(p)
		p.global_position = global_position + Vector3(0.0, 1.2 * body_scale, 0.0)
	else:
		t.take_damage(attack_damage * mult_dano(), self)
		efeitos_do_golpe(t)


## Efeitos que o golpe (ou o projétil) desta unidade deixa no alvo.
func efeitos_do_golpe(t) -> void:
	if ao_acertar.is_empty() or t == null or not is_instance_valid(t) or t.dead:
		return
	if ao_acertar.has("veneno"):
		t.aplicar_efeito("veneno", {"dps": ao_acertar["veneno"][0], "tempo": ao_acertar["veneno"][1]}, self)
	if ao_acertar.has("lento"):
		t.aplicar_efeito("lento", {"fator": ao_acertar["lento"][0], "tempo": ao_acertar["lento"][1]})
	if ao_acertar.has("derrubar") and randf() < float(ao_acertar["derrubar"][0]):
		t.aplicar_efeito("derrubado", {"tempo": ao_acertar["derrubar"][1]})


func take_damage(amount: float, source = null) -> void:
	if dead:
		return
	amount *= 60.0 / (60.0 + defesa)
	var aparou := _tenta_bloquear(source)
	if aparou:
		amount *= 0.25
	hp = maxf(hp - amount, 0.0)
	if aparou:
		flash(Color(0.75, 0.85, 1.0), 0.2)
	else:
		flash(Color(1.0, 0.3, 0.3), 0.25)
	if _corpo != null and hp > 0.0:
		if aparou:
			_corpo.bloquear()
		else:
			_corpo.reagir()
	_update_bar()
	hp_changed.emit(self)
	if hp <= 0.0:
		die()
		return
	on_damaged(source)


## Escudo: só apara o que vem pela frente.
func _tenta_bloquear(source) -> bool:
	if bloqueio <= 0.0 or source == null or not is_instance_valid(source):
		return false
	var para: Vector3 = source.global_position - global_position
	para.y = 0.0
	var frente := -global_transform.basis.z
	if para.length() > 0.01 and frente.dot(para.normalized()) < 0.2:
		return false
	return randf() < bloqueio


func heal(amount: float) -> void:
	if dead:
		return
	hp = minf(hp + amount, max_hp)
	_update_bar()
	hp_changed.emit(self)


func flash(col: Color, duration: float = 0.3) -> void:
	_flash_color = col
	_flash = duration
	if _corpo != null:
		_corpo.piscar(col, duration)


func die() -> void:
	dead = true
	for m in _marcas.values():
		if is_instance_valid(m):
			m.queue_free()
	_marcas.clear()
	target = null
	has_move_target = false
	died.emit(self)
	if _corpo != null:
		_corpo.cair(get_parent())
		_corpo = null
	queue_free()


func set_selected(selected: bool) -> void:
	if _ring:
		_ring.visible = selected


func find_nearest(group: String, max_range: float):
	var best = null
	var best_d := max_range
	for u in get_tree().get_nodes_in_group(group):
		if u.dead:
			continue
		var d := flat_distance_to(u)
		if d <= best_d:
			best_d = d
			best = u
	return best


func flat_distance_to(other) -> float:
	return flat_distance_to_point(other.global_position)


func flat_distance_to_point(p: Vector3) -> float:
	var d := p - global_position
	d.y = 0.0
	return d.length()


# --- Efeitos -------------------------------------------------------------------

## Aplica (ou renova) um efeito. Renovar fica com o mais forte/longo.
func aplicar_efeito(nome: String, dados: Dictionary, fonte = null) -> void:
	if dead:
		return
	var novo := dados.duplicate()
	if fonte != null:
		novo["fonte"] = fonte
	if efeitos.has(nome):
		var velho: Dictionary = efeitos[nome]
		novo["tempo"] = maxf(float(velho["tempo"]), float(novo["tempo"]))
		if nome == "lento":
			novo["fator"] = minf(float(velho.get("fator", 1.0)), float(novo.get("fator", 1.0)))
		elif nome == "veneno":
			novo["dps"] = maxf(float(velho.get("dps", 0.0)), float(novo.get("dps", 0.0)))
		elif nome == "derrubado":
			return  # não cai de novo enquanto está no chão
	elif nome == "derrubado":
		_cair_no_chao(float(novo["tempo"]))
	efeitos[nome] = novo
	_marcar(nome, true)


func tem_efeito(nome: String) -> bool:
	return efeitos.has(nome)


func mult_velocidade() -> float:
	var m := 1.0
	if efeitos.has("lento"):
		m *= float(efeitos["lento"].get("fator", 0.5))
	if efeitos.has("bonus"):
		m *= float(efeitos["bonus"].get("vel", 1.0))
	return m


func mult_dano() -> float:
	return float(efeitos["bonus"].get("dano", 1.0)) if efeitos.has("bonus") else 1.0


func mult_recarga() -> float:
	return float(efeitos["bonus"].get("recarga", 1.0)) if efeitos.has("bonus") else 1.0


func _atualizar_efeitos(delta: float) -> void:
	if efeitos.has("veneno"):
		_tick_veneno += delta
		if _tick_veneno >= 1.0:
			_tick_veneno -= 1.0
			var v: Dictionary = efeitos["veneno"]
			var f = v.get("fonte")
			_dano_direto(float(v["dps"]), f if f != null and is_instance_valid(f) else null)
			if dead:
				return
	for nome in efeitos.keys():
		efeitos[nome]["tempo"] = float(efeitos[nome]["tempo"]) - delta
		if efeitos[nome]["tempo"] <= 0.0:
			efeitos.erase(nome)
			_marcar(nome, false)
			if nome == "veneno":
				_tick_veneno = 0.0


## Dano que ignora armadura e escudo (veneno).
func _dano_direto(amount: float, _source = null) -> void:
	if dead:
		return
	hp = maxf(hp - amount, 0.0)
	flash(Color(0.4, 1.0, 0.2), 0.3)
	_update_bar()
	hp_changed.emit(self)
	if hp <= 0.0:
		die()


## Derrubado: o corpo tomba para trás e levanta quando o efeito acaba.
func _cair_no_chao(tempo: float) -> void:
	if _corpo == null or fera != "":
		return
	var tw: Tween = _corpo.create_tween()
	tw.tween_property(_corpo, "rotation:x", PI * 0.42, 0.25).set_ease(Tween.EASE_IN)
	tw.tween_interval(maxf(tempo - 0.6, 0.1))
	tw.tween_property(_corpo, "rotation:x", 0.0, 0.35).set_ease(Tween.EASE_OUT)


## Marcas visuais dos efeitos: teia nos pés, raízes, anel verde do veneno.
func _marcar(nome: String, ligar: bool) -> void:
	if not ligar:
		if _marcas.has(nome):
			if is_instance_valid(_marcas[nome]):
				_marcas[nome].queue_free()
			_marcas.erase(nome)
		return
	if _marcas.has(nome):
		return
	var cor := Color.WHITE
	match nome:
		"veneno":
			cor = Color(0.35, 0.9, 0.2, 0.55)
		"lento":
			cor = Color(0.95, 0.95, 0.95, 0.6)
		"preso":
			cor = Color(0.4, 0.26, 0.12, 0.9)
		"derrubado":
			cor = Color(1.0, 0.85, 0.2, 0.8)
		"bonus":
			cor = Color(1.0, 0.25, 0.1, 0.6)
	var mi := MeshInstance3D.new()
	var r := (raio if raio > 0.0 else 0.45) * body_scale
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = cor
	if nome == "preso":
		var cm := CylinderMesh.new()
		cm.top_radius = r * 1.05
		cm.bottom_radius = r * 1.35
		cm.height = 0.6
		cm.radial_segments = 10
		mi.mesh = cm
		mi.position.y = 0.3
		m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	elif nome == "derrubado":
		var tm := TorusMesh.new()
		tm.inner_radius = 0.25
		tm.outer_radius = 0.32
		mi.mesh = tm
		mi.position.y = (altura if altura > 0.0 else 1.8) * body_scale + 0.7
	else:
		var tm := TorusMesh.new()
		tm.inner_radius = r * (1.1 if nome == "lento" else 1.25)
		tm.outer_radius = r * (1.45 if nome == "lento" else 1.4)
		mi.mesh = tm
		mi.position.y = 0.08 if nome == "lento" else 0.12
	mi.material_override = m
	add_child(mi)
	_marcas[nome] = mi

func _nav_velocity(dest: Vector3) -> Vector3:
	if dest.distance_to(_last_nav_target) > 0.5:
		_agent.target_position = dest
		_last_nav_target = dest
	var dir := _agent.get_next_path_position() - global_position
	dir.y = 0.0
	if dir.length() < 0.05:
		# Caminho ainda não calculado: vai direto.
		dir = dest - global_position
		dir.y = 0.0
	return dir.normalized() * move_speed * mult_velocidade()


func _face(dir: Vector3) -> void:
	dir.y = 0.0
	if dir.length() < 0.01:
		return
	rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), 0.25)


func _update_bar() -> void:
	if _hp_bar:
		_hp_bar.scale.x = maxf(hp / max_hp, 0.001)


# --- Equipamento --------------------------------------------------------------

## Classe usada nas restrições dos itens (heróis definem class_id).
func classe_item() -> String:
	var c = get("class_id")
	return c if c != null else ""


## Equipa o item e devolve os ids que saíram (para voltar à bolsa).
func equipar(id: String) -> Array:
	var d := ITENS.dados(id)
	if d.is_empty():
		return []
	var saiu := []
	var slot: String = d["slot"]
	var outra_mao := ""
	if slot == "mao_direita":
		outra_mao = "mao_esquerda"
	elif slot == "mao_esquerda":
		outra_mao = "mao_direita"
	if equipamento.has(slot):
		saiu.append(desequipar(slot))
	if outra_mao != "" and equipamento.has(outra_mao):
		var outro := ITENS.dados(equipamento[outra_mao])
		if d.get("duas_maos", false) or outro.get("duas_maos", false):
			saiu.append(desequipar(outra_mao))
	equipamento[slot] = id
	if _corpo != null:
		_corpo.vestir(slot, id)
	_recalcular_bonus()
	return saiu


func desequipar(slot: String) -> String:
	var id: String = equipamento.get(slot, "")
	if id == "":
		return ""
	equipamento.erase(slot)
	if _corpo != null:
		_corpo.despir(slot)
	_recalcular_bonus()
	return id


func _recalcular_bonus() -> void:
	var dano := 0.0
	defesa = 0.0
	bloqueio = 0.0
	for slot in equipamento:
		var d := ITENS.dados(equipamento[slot])
		dano += d.get("dano", 0.0)
		defesa += d.get("defesa", 0.0)
		bloqueio += d.get("bloqueio", 0.0)
	attack_damage = _dano_base + dano
