extends Node
## Controla o grupo: quem é o líder, a formação e as ordens do jogador.

signal changed
signal materiais_mudaram

const GameData := preload("res://scripts/game_data.gd")

## Posições dos seguidores em relação ao líder (frente do líder = -Z).
const FORMATIONS := [
	{"nome": "Cunha", "slots": [Vector3(-1.8, 0, 1.8), Vector3(1.8, 0, 1.8), Vector3(0, 0, 3.6)]},
	{"nome": "Linha", "slots": [Vector3(-2.0, 0, 0), Vector3(2.0, 0, 0), Vector3(-4.0, 0, 0)]},
	{"nome": "Coluna", "slots": [Vector3(0, 0, 2.0), Vector3(0, 0, 4.0), Vector3(0, 0, 6.0)]},
	{"nome": "Caixa", "slots": [Vector3(2.0, 0, 0), Vector3(0, 0, 2.0), Vector3(2.0, 0, 2.0)]},
]

var heroes: Array = []
var leader_index := 0
var formation_index := 0
var gold := 0
## Itens soltos do grupo (ids de scripts/itens.gd).
var bolsa: Array = GameData.BOLSA_INICIAL.duplicate()
## Materiais coletados das feras: id -> quantidade (veja GameData.MATERIAIS).
var materiais := {}


func adicionar_material(id: String, qtd: int) -> void:
	materiais[id] = int(materiais.get(id, 0)) + qtd
	materiais_mudaram.emit()


func add_hero(h) -> void:
	heroes.append(h)
	h.party = self
	h.died.connect(_on_hero_died)


func get_leader():
	if heroes.is_empty():
		return null
	return heroes[leader_index]


func set_leader(i: int) -> void:
	if i < 0 or i >= heroes.size():
		return
	for h in heroes:
		h.is_leader = false
		h.set_selected(false)
	leader_index = i
	var l = heroes[i]
	l.is_leader = true
	l.set_selected(true)
	changed.emit()


func cycle_formation() -> void:
	formation_index = (formation_index + 1) % FORMATIONS.size()
	changed.emit()


func formation_name() -> String:
	return FORMATIONS[formation_index]["nome"]


func get_slot_position(h) -> Vector3:
	var l = get_leader()
	if l == null:
		return h.global_position
	var followers := heroes.filter(func(x): return x != l)
	var idx := maxi(followers.find(h), 0)
	var slots: Array = FORMATIONS[formation_index]["slots"]
	var offset: Vector3 = slots[idx % slots.size()]
	return l.global_position + Basis(Vector3.UP, l.rotation.y) * offset


## Ordem de mover: o líder vai até o ponto e os seguidores largam a luta
## por um instante para acompanhá-lo.
func command_move(pos: Vector3) -> void:
	var l = get_leader()
	if l == null:
		return
	l.target = null
	l.move_target = pos
	l.has_move_target = true
	l.disengage_time = 1.0
	for h in heroes:
		if h != l:
			h.target = null
			h.disengage_time = 1.5


## Ordem de atacar: o líder ataca; os seguidores entram pela regra
## "líder tem alvo".
func command_attack(enemy) -> void:
	var l = get_leader()
	if l == null:
		return
	l.target = enemy
	l.has_move_target = false
	for h in heroes:
		h.disengage_time = 0.0


func _on_hero_died(h) -> void:
	var was_leader: bool = h == get_leader()
	var idx := heroes.find(h)
	heroes.erase(h)
	if heroes.is_empty():
		changed.emit()
		return
	if was_leader:
		set_leader(0)
	else:
		if idx < leader_index:
			leader_index -= 1
		changed.emit()
