extends Node3D
## Material caído de uma fera. Brilha no chão; o grupo pega quando um herói
## passa perto, e um texto sobe mostrando o que foi coletado.

const GameData := preload("res://scripts/game_data.gd")
const RAIO_PEGAR := 1.8

var material_id := ""
var quantidade := 1

var _t := 0.0
var _gema: MeshInstance3D
var _pego := false


func setup(id: String, qtd: int) -> void:
	material_id = id
	quantidade = qtd


func _ready() -> void:
	var d: Dictionary = GameData.MATERIAIS.get(material_id, {})
	var cor: Color = d.get("cor", Color(0.9, 0.8, 0.4))
	_gema = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.28, 0.18, 0.22)
	_gema.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = cor
	m.emission_enabled = true
	m.emission = cor
	m.emission_energy_multiplier = 0.6
	_gema.material_override = m
	add_child(_gema)
	# brilho no chão
	var luz := MeshInstance3D.new()
	var qm := CylinderMesh.new()
	qm.top_radius = 0.45
	qm.bottom_radius = 0.45
	qm.height = 0.02
	luz.mesh = qm
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lm.albedo_color = Color(cor.r, cor.g, cor.b, 0.35)
	luz.material_override = lm
	luz.position.y = 0.03
	add_child(luz)
	_t = randf() * 3.0


func _physics_process(delta: float) -> void:
	_t += delta
	_gema.position.y = 0.35 + 0.08 * sin(_t * 3.0)
	_gema.rotation.y += delta * 1.5
	if _pego:
		return
	for h in get_tree().get_nodes_in_group("heroes"):
		if h.dead:
			continue
		var d: Vector3 = h.global_position - global_position
		d.y = 0.0
		if d.length() < RAIO_PEGAR and h.get("party") != null:
			_pegar(h.party)
			return


func _pegar(party) -> void:
	_pego = true
	party.adicionar_material(material_id, quantidade)
	var nome: String = GameData.MATERIAIS.get(material_id, {}).get("nome", material_id)
	texto_flutuante(get_parent(), global_position + Vector3(0, 1.0, 0), "+%d %s" % [quantidade, nome],
		GameData.MATERIAIS.get(material_id, {}).get("cor", Color.WHITE))
	queue_free()


## Texto que sobe e some (também usado para avisos de efeitos).
static func texto_flutuante(pai: Node, pos: Vector3, texto: String, cor: Color, tamanho: int = 48) -> void:
	var l := Label3D.new()
	l.text = texto
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = tamanho
	l.outline_size = 10
	l.modulate = cor
	l.pixel_size = 0.006
	pai.add_child(l)
	l.global_position = pos
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "global_position", pos + Vector3(0, 1.4, 0), 1.6)
	tw.tween_property(l, "modulate:a", 0.0, 1.6).set_delay(0.6)
	tw.chain().tween_callback(l.queue_free)
