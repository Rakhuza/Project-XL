extends "res://scripts/unit.gd"
## Herói do grupo. O líder obedece aos cliques do jogador; os outros seguem
## a formação e agem pelas regras de IA (SE condição ENTÃO ação).

var class_id := ""
var class_title := ""
var rules: Array = []
var heal_amount := 0.0
var heal_cooldown := 4.0

## Controlador do grupo (scripts/party.gd)
var party = null
var is_leader := false
## Tempo em que os seguidores ignoram ataques depois de uma ordem de mover
## (permite recuar de uma luta).
var disengage_time := 0.0

var _heal_cd := 0.0


func configure(data: Dictionary) -> void:
	super.configure(data)
	class_title = data.get("classe", "")
	rules = data.get("regras", [])
	heal_amount = data.get("cura", 0.0)
	heal_cooldown = data.get("recarga_cura", heal_cooldown)


func think(delta: float) -> void:
	_heal_cd = maxf(_heal_cd - delta, 0.0)
	disengage_time = maxf(disengage_time - delta, 0.0)
	move_speed = base_speed
	_regen_out_of_combat(delta)
	if is_leader:
		_think_leader()
	else:
		_think_follower()


func _think_leader() -> void:
	# O líder só reage sozinho quando está parado e é atacado de perto.
	if not has_valid_target() and not has_move_target and disengage_time <= 0.0:
		var e = find_nearest("enemies", 6.0)
		if e != null:
			target = e
	# Regras de suporte (cura) valem também para o líder.
	for rule in rules:
		if _evaluate_rule(rule, self, true):
			break


func _think_follower() -> void:
	var leader = party.get_leader() if party != null else null
	if leader == null:
		return
	# Coleira: não persegue inimigos longe demais do líder.
	if has_valid_target() and flat_distance_to(leader) > 16.0:
		target = null
	for rule in rules:
		if _evaluate_rule(rule, leader, false):
			break
	if not has_valid_target():
		_follow_formation(leader)


func _follow_formation(leader) -> void:
	var slot: Vector3 = party.get_slot_position(self)
	var dist := flat_distance_to_point(slot)
	if dist > 1.0:
		move_target = slot
		has_move_target = true
		# Corre um pouco mais quando ficou para trás.
		if dist > 4.0:
			move_speed = base_speed * 1.35


func _evaluate_rule(rule: Dictionary, leader, only_support: bool) -> bool:
	var action: String = rule.get("entao", "")
	if only_support and action != "curar":
		return false
	var subject = _check_condition(rule, leader)
	if subject == null:
		return false
	match action:
		"curar":
			return _do_heal(subject)
		"atacar":
			if disengage_time > 0.0:
				return false
			target = subject
			return true
	return false


## Devolve a unidade sobre a qual a regra age, ou null se a condição falhou.
func _check_condition(rule: Dictionary, leader):
	match rule.get("se", ""):
		"aliado_vida_abaixo":
			return _weakest_ally(rule.get("valor", 0.5), 14.0)
		"lider_tem_alvo":
			if leader != null and leader != self and leader.has_valid_target():
				return leader.target
		"inimigo_a_menos_de":
			if has_valid_target():
				return target
			return find_nearest("enemies", rule.get("valor", 8.0))
	return null


func _weakest_ally(threshold: float, max_range: float):
	var best = null
	var best_ratio := threshold
	for u in get_tree().get_nodes_in_group("heroes"):
		if u.dead:
			continue
		var ratio: float = u.hp / u.max_hp
		if ratio < best_ratio and flat_distance_to(u) <= max_range:
			best_ratio = ratio
			best = u
	return best


func _do_heal(subject) -> bool:
	if heal_amount <= 0.0 or _heal_cd > 0.0:
		return false
	subject.heal(heal_amount)
	if _humano != null:
		_humano.atacar("magia", 0.6)
	subject.flash(Color(0.3, 1.0, 0.4), 0.4)
	_heal_cd = heal_cooldown
	return true


func _regen_out_of_combat(delta: float) -> void:
	if hp >= max_hp or has_valid_target():
		return
	if find_nearest("enemies", 15.0) == null:
		heal(max_hp * 0.03 * delta)


func on_damaged(source) -> void:
	if source == null or not is_instance_valid(source):
		return
	if not has_valid_target() and not has_move_target and disengage_time <= 0.0:
		target = source


## Texto curto das regras, mostrado no HUD.
func rules_text() -> String:
	var parts := PackedStringArray()
	for rule in rules:
		var cond := ""
		match rule.get("se", ""):
			"aliado_vida_abaixo":
				cond = "aliado < %d%% de vida" % int(rule.get("valor", 0.5) * 100.0)
			"lider_tem_alvo":
				cond = "líder tem alvo"
			"inimigo_a_menos_de":
				cond = "inimigo a < %d m" % int(rule.get("valor", 8.0))
		parts.append("SE %s → %s" % [cond, rule.get("entao", "")])
	return "\n".join(parts)
