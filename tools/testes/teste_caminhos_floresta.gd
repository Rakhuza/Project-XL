extends SceneTree
## Confere a navegação da floresta: do início até cada local nomeado deve
## existir caminho, e quem atravessa o rio tem de passar por uma ponte.
##
## Uso: godot --headless --path . --script res://tools/testes/teste_caminhos_floresta.gd

var main
var _f := 0


func _initialize() -> void:
	change_scene_to_file("res://scenes/floresta.tscn")


func _process(_d: float) -> bool:
	_f += 1
	if main == null:
		main = current_scene
		return false
	var mapa_nav: RID = main.get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(mapa_nav) == 0:
		return false   # espera o mapa de navegação sincronizar
	var reg = main.world.get_node("Navegacao")
	print("polígonos na malha de navegação: ", reg.navigation_mesh.get_polygon_count())
	var ini: Vector3 = main._ponto_inicial()
	var falhas := 0
	for nome in main.mapa["locais"]:
		var l: Array = main.mapa["locais"][nome]
		var alvo := Vector3(l[0], 0, l[1])
		var cam := NavigationServer3D.map_get_path(mapa_nav, ini, alvo, true)
		var chegou := cam.size() > 0 and Vector2(cam[-1].x - alvo.x, cam[-1].z - alvo.z).length() < 3.0
		var comp := 0.0
		var pontes := 0
		var rio_cruzado := false
		for i in range(1, cam.size()):
			comp += cam[i].distance_to(cam[i - 1])
		# atravessou o rio? confere se passou perto de alguma ponte
		if cam.size() > 0 and signf(ini.z - 0.0) != signf(alvo.z - 0.0) and absf(alvo.z) > 15:
			rio_cruzado = true
			for p in cam:
				for b in main.mapa["pontes"]:
					if Vector2(p.x - b["x"], p.z - b["z"]).length() < 9.0:
						pontes += 1
						break
		var ok := chegou and (not rio_cruzado or pontes > 0)
		if not ok:
			falhas += 1
		print("%s %-14s %5.0f m%s" % ["ok  " if ok else "FALHA", nome, comp, "  (pela ponte)" if rio_cruzado and pontes > 0 else ""])
	print("falhas: ", falhas)
	quit()
	return false
