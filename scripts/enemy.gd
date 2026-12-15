extends "res://scripts/unit.gd"
## Inimigo: fica no acampamento, ataca quem chega perto, chama os vizinhos
## e volta para casa se for puxado longe demais.
##
## Habilidades ("habilidades" nos dados, veja game_data.gd): cada uma tem uma
## recarga própria e é usada quando há alvo e a condição dela vale.
## Chefes têm "fases": ao cair abaixo de uma fração da vida, ganham
## habilidades novas, um bônus permanente e mostram um aviso.
## Ao morrer, rola os "materiais" e deixa o que cair no chão.

const ZONA := preload("res://scripts/zona.gd")
const SAQUE := preload("res://scripts/saque.gd")

signal aviso(texto)

var aggro_range := 9.0
var leash_range := 22.0
var group_alert_range := 7.0
var gold_value := 5
var home := Vector3.ZERO
var tipo_id := ""
var chefe := ""            # "" | "secundario" | "principal"
var materiais: Array = []  # [[id, chance, min, max], ...]
var invocado := false      # criado por outra fera: sem ouro nem saque

var habilidades: Array = []
var fases: Array = []
var _fase_atual := 0
var _recargas := {}        # índice da habilidade -> tempo que falta
var _gesto := 0.0          # parado fazendo um gesto (uivo, pisão...)
var _investida := {}       # dados da investida em andamento
var _returning := false


func configure(data: Dictionary) -> void:
	super.configure(data)
	gold_value = data.get("ouro", gold_value)
	aggro_range = data.get("aggro", aggro_range)
	leash_range = data.get("coleira", leash_range)
	group_alert_range = data.get("alerta", group_alert_range)
	chefe = data.get("chefe", "")
	materiais = data.get("materiais", [])
	habilidades = data.get("habilidades", []).duplicate(true)
	fases = data.get("fases", [])
	for i in habilidades.size():
		_recargas[i] = float(habilidades[i].get("recarga", 8.0)) * randf_range(0.3, 0.7)


func _ready() -> void:
	team = 1
	super._ready()
	home = global_position


func think(delta: float) -> void:
	for i in _recargas:
		_recargas[i] = maxf(_recargas[i] - delta * (1.0 / mult_recarga()), 0.0)
	if _returning:
		hp = minf(max_hp, hp + max_hp * 0.25 * delta)
		_update_bar()
		if not has_move_target or flat_distance_to_point(home) < 1.0:
			_returning = false
		return
	if has_valid_target():
		if flat_distance_to_point(home) > leash_range:
			_voltar_para_casa()
			return
		_usar_habilidades()
		return
	var h = find_nearest("heroes", aggro_range)
	if h != null:
		_aggro(h)


func _voltar_para_casa() -> void:
	target = null
	_returning = true
	move_target = home
	has_move_target = true
	_investida = {}
	if _corpo != null and _corpo.has_method("investir"):
		_corpo.investir(false)


func _aggro(hero) -> void:
	target = hero
	for e in get_tree().get_nodes_in_group("enemies"):
		if e == self or e.dead or e.has_valid_target():
			continue
		if flat_distance_to(e) < group_alert_range:
			e.target = hero


func on_damaged(source) -> void:
	_checar_fase()
	if source == null or not is_instance_valid(source):
		return
	if not has_valid_target() and not _returning:
		_aggro(source)


func die() -> void:
	if not invocado:
		_soltar_saque()
	super.die()


# --- Habilidades ----------------------------------------------------------------

## Movimento próprio: investida (corrida em linha reta) e gestos parados.
func controle_especial(delta: float) -> bool:
	if not _investida.is_empty():
		_passo_investida(delta)
		return true
	if _gesto > 0.0:
		_gesto -= delta
		velocity = Vector3.ZERO
		if has_valid_target():
			_face(target.global_position - global_position)
		return true
	return false


func _usar_habilidades() -> void:
	if _gesto > 0.0 or not _investida.is_empty():
		return
	var d := flat_distance_to(target)
	for i in habilidades.size():
		if _recargas[i] > 0.0:
			continue
		var hab: Dictionary = habilidades[i]
		if _pode_usar(hab, d):
			_recargas[i] = float(hab.get("recarga", 8.0))
			_usar(hab)
			return


func _pode_usar(hab: Dictionary, d: float) -> bool:
	match hab["tipo"]:
		"investida":
			return d >= hab.get("min", 4.0) and d <= hab.get("max", 12.0)
		"pisao", "espinhos":
			return d <= hab.get("raio", 4.0) * 0.9
		"teia", "poca_veneno", "raizes":
			return d <= hab.get("alcance", 12.0)
		"uivo", "invocar":
			return _contar_vivos(hab.get("invocar", "")) < int(hab.get("max_vivos", 4))
		"cura_feras":
			for e in get_tree().get_nodes_in_group("enemies"):
				if not e.dead and e != self and e.hp < e.max_hp * 0.8 and flat_distance_to(e) <= hab.get("raio", 10.0):
					return true
			return false
	return false


func _usar(hab: Dictionary) -> void:
	var anim: String = hab.get("anim", _anim_padrao(hab["tipo"]))
	var impacto := _gesto_parado(anim, hab.get("parado", 0.0))
	match hab["tipo"]:
		"investida":
			_gesto = 0.0
			_iniciar_investida(hab)
		"pisao":
			_zona_em(global_position, hab.get("raio", 4.0), Color(0.75, 0.6, 0.35, 0.35), impacto,
				0.0, "derrubar", {"dano": hab.get("dano", 20.0) * mult_dano(), "tempo": hab.get("derrubar", 1.4)})
		"espinhos":
			_zona_em(global_position, hab.get("raio", 5.0), Color(0.35, 0.55, 0.15, 0.35), impacto + 0.25,
				0.6, "dano", {"dano": hab.get("dano", 25.0) * mult_dano()})
		"teia":
			_zona_em(target.global_position, hab.get("raio", 3.0), Color(0.92, 0.92, 0.95, 0.35), impacto + 0.5,
				hab.get("duracao", 6.0), "lento", {"fator": hab.get("lento", 0.45), "tempo": 1.0}, true)
		"poca_veneno":
			_zona_em(target.global_position, hab.get("raio", 3.0), Color(0.35, 0.8, 0.15, 0.4), impacto + 0.5,
				hab.get("duracao", 6.0), "veneno", {"dps": hab.get("dps", 8.0), "tempo": 2.0}, true)
		"raizes":
			_zona_em(target.global_position, hab.get("raio", 3.0), Color(0.45, 0.3, 0.12, 0.35), impacto + 0.6,
				0.8, "preso", {"tempo": hab.get("preso", 2.5)})
		"uivo", "invocar":
			get_tree().create_timer(impacto, false, true).timeout.connect(_invocar.bind(hab))
		"cura_feras":
			get_tree().create_timer(impacto, false, true).timeout.connect(_curar_feras.bind(hab))


func _anim_padrao(tipo: String) -> String:
	match tipo:
		"uivo":
			return "uivo"
		"pisao":
			return "pisao"
		"teia", "poca_veneno":
			return "teia"
		"invocar":
			return "invocar"
	return "grito"


## Começa um gesto parado e devolve o tempo até o impacto.
func _gesto_parado(anim: String, minimo: float) -> float:
	if _corpo == null:
		_gesto = 0.6
		return 0.4
	var dur: float = _corpo.duracao(anim) if _corpo.has_method("duracao") else 0.8
	var impacto: float = _corpo.atacar(anim, dur)
	_gesto = maxf(dur, minimo)
	_attack_cd = maxf(_attack_cd, dur * 0.8)
	return impacto


func _zona_em(pos: Vector3, r: float, cor: Color, atraso: float, duracao: float,
		efeito: String, dados: Dictionary, lancar: bool = false) -> void:
	var z := ZONA.new()
	z.raio = r
	z.cor = cor
	z.atraso = atraso
	z.duracao = duracao
	z.efeito = efeito
	z.dados = dados
	z.fonte = self
	if lancar:
		z.origem = global_position + Vector3(0, (altura if altura > 0.0 else 1.8) * body_scale * 0.6, 0)
	get_parent().add_child(z)
	z.global_position = Vector3(pos.x, 0.0, pos.z)


func _iniciar_investida(hab: Dictionary) -> void:
	var alvo_pos: Vector3 = target.global_position
	var dir := alvo_pos - global_position
	dir.y = 0.0
	_investida = {
		"dir": dir.normalized(),
		"resta": dir.length() + 2.5,
		"vel": hab.get("velocidade", base_speed * 2.8),
		"preparo": 0.45,
		"dano": attack_damage * float(hab.get("dano_mult", 1.6)),
		"derrubar": hab.get("derrubar", 1.2),
		"atingidos": [],
	}
	if _corpo != null and _corpo.has_method("investir"):
		_corpo.investir(true)


func _passo_investida(delta: float) -> void:
	var inv := _investida
	_face(inv["dir"])
	if inv["preparo"] > 0.0:
		inv["preparo"] -= delta   # abaixa a cabeça e raspa o chão antes de correr
		velocity = Vector3.ZERO
		return
	velocity = inv["dir"] * float(inv["vel"]) * mult_velocidade()
	inv["resta"] -= velocity.length() * delta
	var r := (raio if raio > 0.0 else 0.45) * body_scale + 0.8
	for h in get_tree().get_nodes_in_group("heroes"):
		if h.dead or h in inv["atingidos"]:
			continue
		if flat_distance_to(h) <= r:
			inv["atingidos"].append(h)
			h.take_damage(inv["dano"] * mult_dano(), self)
			if not h.dead:
				h.aplicar_efeito("derrubado", {"tempo": inv["derrubar"]})
	if inv["resta"] <= 0.0 or get_slide_collision_count() > 0:
		_investida = {}
		if _corpo != null:
			_corpo.investir(false)
		_attack_cd = maxf(_attack_cd, 0.4)


func _invocar(hab: Dictionary) -> void:
	if dead:
		return
	var tipo: String = hab.get("invocar", "")
	var GameData := preload("res://scripts/game_data.gd")
	if hab.has("bonus"):
		# uivo: a matilha por perto fica mais rápida e forte
		for e in get_tree().get_nodes_in_group("enemies"):
			if not e.dead and flat_distance_to(e) <= hab.get("raio", 14.0):
				e.aplicar_efeito("bonus", hab["bonus"].duplicate())
	if tipo == "" or not GameData.INIMIGOS.has(tipo):
		return
	var cena := get_tree().current_scene
	var livres := int(hab.get("max_vivos", 4)) - _contar_vivos(tipo)
	for i in mini(int(hab.get("quantidade", 2)), livres):
		var e = get_script().new()
		e.configure(GameData.INIMIGOS[tipo])
		e.tipo_id = tipo
		e.invocado = true
		e.gold_value = 0
		var a := TAU * float(i) / float(hab.get("quantidade", 2)) + randf() * 0.5
		var dist := (raio if raio > 0.0 else 0.45) * body_scale + 1.5
		e.position = global_position + Vector3(cos(a), 0, sin(a)) * dist
		get_parent().add_child(e)
		e.home = home
		e.leash_range = leash_range + 6.0
		if cena != null and cena.has_method("registrar_inimigo"):
			cena.registrar_inimigo(e)
		if has_valid_target():
			e.target = target


func _contar_vivos(tipo: String) -> int:
	var n := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if not e.dead and e.invocado and e.tipo_id == tipo and flat_distance_to(e) < 40.0:
			n += 1
	return n


func _curar_feras(hab: Dictionary) -> void:
	if dead:
		return
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.dead or e == self or flat_distance_to(e) > hab.get("raio", 10.0):
			continue
		e.heal(e.max_hp * float(hab.get("porcento", 0.08)))
		e.flash(Color(0.4, 1.0, 0.3), 0.5)
	_zona_em(global_position, hab.get("raio", 10.0), Color(0.3, 0.9, 0.3, 0.18), 0.05, 0.5, "nada", {})


# --- Fases dos chefes -----------------------------------------------------------

func _checar_fase() -> void:
	while _fase_atual < fases.size() and hp <= max_hp * float(fases[_fase_atual]["abaixo"]):
		var f: Dictionary = fases[_fase_atual]
		_fase_atual += 1
		for nome in f.get("remover", []):
			for i in range(habilidades.size() - 1, -1, -1):
				if habilidades[i]["tipo"] == nome:
					habilidades[i]["recarga"] = 99999.0
					_recargas[i] = 99999.0
		for hab in f.get("habilidades", []):
			habilidades.append(hab.duplicate(true))
			_recargas[habilidades.size() - 1] = 1.0
		if f.has("bonus"):
			var b: Dictionary = f["bonus"].duplicate()
			b["tempo"] = 1.0e9
			aplicar_efeito("bonus", b)
		if f.has("aviso"):
			aviso.emit(f["aviso"])
		flash(Color(1.0, 0.9, 0.3), 0.5)


func fase_atual() -> int:
	return _fase_atual


# --- Saque ----------------------------------------------------------------------

func _soltar_saque() -> void:
	var pai := get_parent()
	if pai == null:
		return
	var n := 0
	for m in materiais:
		if randf() > float(m[1]):
			continue
		var qtd := randi_range(int(m[2]) if m.size() > 2 else 1, int(m[3]) if m.size() > 3 else 1)
		var s := SAQUE.new()
		s.setup(m[0], qtd)
		pai.add_child(s)
		var a := TAU * float(n) / 5.0 + randf() * 0.6
		s.global_position = Vector3(global_position.x, 0.0, global_position.z) + Vector3(cos(a), 0, sin(a)) * 0.9
		n += 1
