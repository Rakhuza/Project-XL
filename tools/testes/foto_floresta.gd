extends SceneTree
## Fotos do mapa da floresta: vista de cima do mapa inteiro e a câmera do jogo
## em alguns pontos (início, ponte, ninho, clareira do cervo, boca e dentro da
## caverna). Precisa de vídeo (xvfb-run + --rendering-driver opengl3).
##
## Uso: godot --path . --rendering-driver opengl3 --script res://tools/testes/foto_floresta.gd -- /tmp/floresta [ponte,ninho]

const PONTOS := [
	["inicio", Vector3(0, 0, 128)],
	["ponte", Vector3(9, 0, 6)],
	["lobos", Vector3(-24, 0, 74)],
	["ninho", Vector3(-88, 0, -84)],
	["cervo", Vector3(88, 0, -84)],
	["boca_caverna", Vector3(8, 0, -100)],
	["dentro_caverna", Vector3(8, 0, -128)],
]

var main
var _i := -1
var _f := 0
var _prefixo := "/tmp/floresta"
var _pontos: Array = PONTOS
var _com_mapa := false


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0:
		_prefixo = a[0]
	if a.size() > 1:
		var so := a[1].split(",")
		_com_mapa = "mapa" in so
		var filtrados := []
		for p in PONTOS:
			if p[0] in so:
				filtrados.append(p)
		_pontos = filtrados
	change_scene_to_file("res://scenes/floresta.tscn")


func _process(_d: float) -> bool:
	if main == null:
		main = current_scene
		if main == null or main.party == null:
			main = null
		else:
			paused = true   # inimigos parados: só fotos
			_proximo()
		return false
	_f += 1
	if _f == 25:
		root.get_texture().get_image().save_png("%s_%s.png" % [_prefixo, _pontos[_i][0] if _i < _pontos.size() else "mapa"])
		_proximo()
	return false


func _proximo() -> void:
	_i += 1
	_f = 0
	if _i < _pontos.size():
		var p: Vector3 = _pontos[_i][1]
		var k := 0
		for h in main.party.heroes:
			h.global_position = p + Vector3((k % 2) * 1.6 - 0.8, 0, (k / 2) * 1.6)
			k += 1
		main.camera_rig.snap_to_target()
		RenderingServer.global_shader_parameter_set("foco_jogador", p)
	elif _i == _pontos.size() and (_pontos.size() == PONTOS.size() or _com_mapa):
		# vista de cima do mapa inteiro
		var cam := Camera3D.new()
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = 300.0
		cam.far = 500.0
		main.add_child(cam)
		cam.global_position = Vector3(0, 200, 0)
		cam.rotation_degrees = Vector3(-90, 0, 0)
		cam.current = true
		main.hud.visible = false
		for n in main.get_children():
			if n is WorldEnvironment:
				n.environment.fog_enabled = false
		RenderingServer.global_shader_parameter_set("foco_jogador", Vector3(0, -100, 0))
	else:
		quit()
