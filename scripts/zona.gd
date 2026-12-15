extends Node3D
## Área no chão criada por uma habilidade: teia, poça de veneno, raízes,
## espinhos, onda do pisão. Primeiro avisa (círculo piscando, ou uma bola
## voando até o lugar quando `origem` é dada), depois aplica o efeito nos
## heróis que estiverem dentro.
##
## efeito:
##   "lento"    {fator, tempo}   enquanto estiver dentro (reaplica sempre)
##   "veneno"   {dps, tempo}     enquanto estiver dentro
##   "preso"    {tempo}          uma vez, ao ativar
##   "derrubar" {dano, tempo}    uma vez, ao ativar
##   "dano"     {dano}           uma vez, ao ativar

var raio := 3.0
var cor := Color(1, 1, 1, 0.5)
var atraso := 0.8          # aviso antes de ativar (s)
var duracao := 0.0         # quanto fica depois de ativar (0 = some logo)
var efeito := "lento"
var dados := {}
var fonte = null
var grupo_alvo := "heroes"
var origem = null          # Vector3: lança uma bola daqui até o centro

var _t := 0.0
var _ativa := false
var _disco: MeshInstance3D
var _anel: MeshInstance3D
var _bola: MeshInstance3D
var _mat: StandardMaterial3D
var _mat_anel: StandardMaterial3D
var _enfeites: Array = []


func _ready() -> void:
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.albedo_color = Color(cor.r, cor.g, cor.b, 0.0)
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_disco = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = raio
	cm.bottom_radius = raio
	cm.height = 0.04
	cm.radial_segments = 40
	_disco.mesh = cm
	_disco.material_override = _mat
	_disco.position.y = 0.04
	add_child(_disco)

	_mat_anel = StandardMaterial3D.new()
	_mat_anel.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_anel.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_anel.albedo_color = Color(cor.r, cor.g, cor.b, 0.9)
	_anel = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = raio - 0.12
	tm.outer_radius = raio
	tm.rings = 48
	_anel.mesh = tm
	_anel.material_override = _mat_anel
	_anel.position.y = 0.06
	add_child(_anel)

	if origem != null:
		_bola = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.3
		sm.height = 0.6
		_bola.mesh = sm
		var bm := StandardMaterial3D.new()
		bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bm.albedo_color = Color(cor.r, cor.g, cor.b, 1.0)
		_bola.material_override = bm
		add_child(_bola)
		_bola.top_level = true
		_bola.global_position = origem


func _physics_process(delta: float) -> void:
	_t += delta
	if not _ativa:
		var k := clampf(_t / maxf(atraso, 0.01), 0.0, 1.0)
		_anel.scale = Vector3.ONE * lerpf(0.3, 1.0, k)
		_mat_anel.albedo_color.a = 0.5 + 0.4 * sin(_t * 18.0)
		if _bola != null:
			var ini: Vector3 = origem
			var fim := global_position + Vector3(0, 0.3, 0)
			var p := ini.lerp(fim, k)
			p.y += sin(k * PI) * (2.0 + ini.distance_to(fim) * 0.15)
			_bola.global_position = p
		if _t >= atraso:
			_ativar()
		return
	var vida := _t - atraso
	if efeito in ["lento", "veneno"]:
		_aplicar_continuo()
	var some := maxf(duracao, 0.35)
	if vida > some:
		queue_free()
	elif vida > some - 0.5:
		_mat.albedo_color.a = cor.a * (some - vida) / 0.5
		_mat_anel.albedo_color.a = (some - vida) / 0.5


func _ativar() -> void:
	_ativa = true
	if _bola != null:
		_bola.queue_free()
		_bola = null
	_mat.albedo_color = cor
	_anel.scale = Vector3.ONE
	_mat_anel.albedo_color.a = 0.9
	_decorar()
	for u in _alvos():
		match efeito:
			"preso":
				u.aplicar_efeito("preso", {"tempo": dados.get("tempo", 2.0)})
			"derrubar":
				if dados.get("dano", 0.0) > 0.0:
					u.take_damage(dados["dano"], _fonte_valida())
				if not u.dead:
					u.aplicar_efeito("derrubado", {"tempo": dados.get("tempo", 1.2)})
			"dano":
				u.take_damage(dados.get("dano", 10.0), _fonte_valida())


func _aplicar_continuo() -> void:
	for u in _alvos():
		if efeito == "lento":
			u.aplicar_efeito("lento", {"fator": dados.get("fator", 0.5), "tempo": dados.get("tempo", 1.0)})
		else:
			u.aplicar_efeito("veneno", {"dps": dados.get("dps", 5.0), "tempo": dados.get("tempo", 2.0)}, _fonte_valida())


func _alvos() -> Array:
	var out := []
	for u in get_tree().get_nodes_in_group(grupo_alvo):
		if u.dead:
			continue
		var d: Vector3 = u.global_position - global_position
		d.y = 0.0
		if d.length() <= raio:
			out.append(u)
	return out


func _fonte_valida():
	return fonte if fonte != null and is_instance_valid(fonte) else null


## Enfeites simples para cada efeito (fios de teia, raízes, espinhos).
func _decorar() -> void:
	var cor_enf := Color(cor.r, cor.g, cor.b, 1.0)
	var m := StandardMaterial3D.new()
	m.albedo_color = cor_enf
	var n := 0
	match efeito:
		"preso":
			n = 9
			m.albedo_color = Color(0.32, 0.22, 0.12)
		"dano", "derrubar":
			n = 14 if efeito == "dano" else 0
			m.albedo_color = Color(0.25, 0.2, 0.15)
		"lento":
			n = 6
	for i in n:
		var a := TAU * float(i) / float(n) + randf() * 0.4
		var r := raio * (0.35 + 0.6 * randf())
		var mi := MeshInstance3D.new()
		if efeito == "lento":
			var bm := BoxMesh.new()
			bm.size = Vector3(0.03, 0.02, raio * 1.8)
			mi.mesh = bm
			mi.rotation.y = a
			mi.position = Vector3(0, 0.07, 0)
		else:
			var cm := CylinderMesh.new()
			cm.top_radius = 0.0
			cm.bottom_radius = 0.12 if efeito == "dano" else 0.09
			cm.height = 1.1 if efeito == "dano" else 0.9
			mi.mesh = cm
			mi.position = Vector3(cos(a) * r, 0.0, sin(a) * r)
			mi.rotation = Vector3(randf_range(-0.3, 0.3), 0, randf_range(-0.3, 0.3))
			mi.scale = Vector3(1, 0.01, 1)
			var tw := mi.create_tween()
			tw.tween_property(mi, "scale", Vector3.ONE, 0.15)
			mi.position.y = 0.45
		mi.material_override = m
		add_child(mi)
