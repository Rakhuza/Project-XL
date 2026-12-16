extends SceneTree
## Teste automático das feras: leva o grupo até cada acampamento novo, deixa
## a luta rolar (heróis com vida "infinita") e confere se as feras morrem,
## se as fases dos chefes disparam e se os materiais são coletados.
##
## Uso:  godot --headless --path . --script res://tools/testes/teste_feras.gd
##       "-- --foto /tmp/f" salva uma imagem de cada luta (precisa de vídeo: xvfb-run
##       e --rendering-driver opengl3 no lugar de --headless)
##       "-- --floresta" faz o mesmo no mapa da floresta
##       (acrescente "-- --sem-cura" para ver se o grupo aguenta sozinho, com
##        a vida cheia no começo de cada acampamento)

const ACAMPAMENTOS := [
	["lobos", Vector3(-20, 0, 55)],
	["javalis", Vector3(24, 0, 56)],
	["aranhas", Vector3(-52, 0, 26)],
	["ninho pequeno", Vector3(-58, 0, -6)],
	["urso", Vector3(58, 0, 8)],
	["Alfa", Vector3(-56, 0, 52)],
	["Urso Ancião", Vector3(60, 0, -28)],
	["Mãe-Teia", Vector3(-56, 0, -52)],
	["Cervo Corrompido", Vector3(55, 0, -56)],
]

var main
var _acamp: Array = ACAMPAMENTOS
var _i := -1
var _t := 0.0
var _avisos: Array = []
var _ultimo_aviso := ""
var _efeitos_vistos := {}
var _quedas := 0
var _fotos := {}


var _floresta := false


func _initialize() -> void:
	Engine.time_scale = 4.0
	_floresta = "--floresta" in OS.get_cmdline_user_args()
	change_scene_to_file("res://scenes/floresta.tscn" if _floresta else "res://scenes/main.tscn")


func _process(delta: float) -> bool:
	if main == null:
		main = current_scene
		if main == null or main.party == null:
			main = null
			return false
		if _floresta:
			# mesmos acampamentos, nos locais do mapa da floresta
			var nomes := {"lobos": "lobos", "javalis": "javalis", "aranhas": "aranhas", "ninho pequeno": "aranhas_oeste",
				"urso": "urso", "Alfa": "alfa", "Urso Ancião": "caverna", "Mãe-Teia": "ninho", "Cervo Corrompido": "cervo"}
			var novos := []
			for c in ACAMPAMENTOS:
				var l: Array = main.mapa["locais"][nomes[c[0]]]
				novos.append([c[0], Vector3(l[0], 0, l[1])])
			_acamp = novos
		_proximo()
		return false
	_t += delta
	var party = main.party
	var args := OS.get_cmdline_user_args()
	var fi := args.find("--foto")
	for marca in [5.0, 14.0]:
		var chave := "%d_%d" % [_i, int(marca)]
		if fi >= 0 and _t > marca and not _fotos.has(chave):
			_fotos[chave] = true
			root.get_texture().get_image().save_png("%s_%d_%d.png" % [args[fi + 1], _i, int(marca)])
	for h in party.heroes:
		if is_instance_valid(h):
			if h.hp < h.max_hp * 0.5 and not "--sem-cura" in OS.get_cmdline_user_args():
				h.heal(h.max_hp)  # o teste quer ver a luta toda, não o grupo morrer
			for ef in h.efeitos:
				_efeitos_vistos[ef] = true
	var av: String = main.hud._aviso.text
	if av != "" and av != _ultimo_aviso:
		_ultimo_aviso = av
		_avisos.append(av)
	if party.heroes.is_empty():
		var chefes := []
		for e in main.get_tree().get_nodes_in_group("enemies"):
			if not e.dead and e.chefe != "":
				chefes.append("%s %d%%" % [e.display_name, roundi(100.0 * e.hp / e.max_hp)])
		print("  grupo derrotado em %s depois de %.0fs (restavam %d; %s)" % [_acamp[_i][0], _t,
			_vivos_perto(_acamp[_i][1], 16.0), ", ".join(chefes)])
		quit()
		return false
	var vivos := _vivos_perto(_acamp[_i][1], 16.0)
	if vivos == 0 and _t > 2.0:
		# espera um pouco para o grupo passar pelo saque
		var lider = party.get_leader()
		for s in main.world.find_children("*", "", true, false):
			if s.get_script() == preload("res://scripts/saque.gd"):
				lider.global_position = s.global_position
				for h in party.heroes:
					h.global_position = s.global_position + Vector3(randf(), 0, randf())
				return false
		print("  ok: %s limpo em %.0fs" % [_acamp[_i][0], _t * 1.0])
		_proximo()
	elif _t > 240.0:
		print("  FALHOU: %s ainda com %d vivos depois de %.0fs" % [_acamp[_i][0], vivos, _t])
		_proximo()
	else:
		var lider = party.get_leader()
		if not lider.has_valid_target():
			var e = lider.find_nearest("enemies", 40.0)
			if e != null:
				party.command_attack(e)
	return false


func _vivos_perto(p: Vector3, r: float) -> int:
	var n := 0
	for e in main.get_tree().get_nodes_in_group("enemies"):
		if not e.dead and Vector2(e.global_position.x - p.x, e.global_position.z - p.z).length() < r:
			n += 1
	return n


func _proximo() -> void:
	_i += 1
	_t = 0.0
	var args := OS.get_cmdline_user_args()
	var so := args.find("--so")
	if so >= 0:
		while _i < _acamp.size() and _acamp[_i][0] != args[so + 1]:
			_i += 1
	if _i >= _acamp.size():
		print("avisos de fase: ", _avisos)
		print("efeitos vistos nos heróis: ", _efeitos_vistos.keys())
		print("materiais: ", main.party.materiais)
		print("ouro: ", main.party.gold)
		quit()
		return
	var alvo: Vector3 = _acamp[_i][1] + Vector3(0, 0, 9)
	for k in main.party.heroes.size():
		var h = main.party.heroes[k]
		h.heal(h.max_hp)
		h.global_position = alvo + Vector3(k * 1.5 - 2.0, 0, 1.0)
		h.target = null
		h.has_move_target = false
	print("-> ", _acamp[_i][0])
