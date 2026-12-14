extends "res://scripts/unit.gd"
## Inimigo: fica no acampamento, ataca quem chega perto, chama os vizinhos
## e volta para casa se for puxado longe demais.

var aggro_range := 9.0
var leash_range := 22.0
var group_alert_range := 7.0
var gold_value := 5
var home := Vector3.ZERO

var _returning := false


func configure(data: Dictionary) -> void:
	super.configure(data)
	gold_value = data.get("ouro", gold_value)


func _ready() -> void:
	team = 1
	super._ready()
	home = global_position


func think(delta: float) -> void:
	if _returning:
		hp = minf(max_hp, hp + max_hp * 0.25 * delta)
		_update_bar()
		if not has_move_target or flat_distance_to_point(home) < 1.0:
			_returning = false
		return
	if has_valid_target():
		if flat_distance_to_point(home) > leash_range:
			target = null
			_returning = true
			move_target = home
			has_move_target = true
		return
	var h = find_nearest("heroes", aggro_range)
	if h != null:
		_aggro(h)


func _aggro(hero) -> void:
	target = hero
	for e in get_tree().get_nodes_in_group("enemies"):
		if e == self or e.dead or e.has_valid_target():
			continue
		if flat_distance_to(e) < group_alert_range:
			e.target = hero


func on_damaged(source) -> void:
	if source == null or not is_instance_valid(source):
		return
	if not has_valid_target() and not _returning:
		_aggro(source)
