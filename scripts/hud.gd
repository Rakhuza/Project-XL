extends CanvasLayer
## Interface: retratos do grupo com vida e regras de IA, ouro, formação,
## aviso de pausa, mensagens, ajuda de controles, janela de equipamento (I),
## janela de materiais (M), barra de vida do chefe e avisos de fase.

const ITENS := preload("res://scripts/itens.gd")
const GameData := preload("res://scripts/game_data.gd")

const HELP := "Clique: mover / atacar   ·   Clique num herói, 1-4 ou F1-F4: trocar líder   ·   F: formação\nEspaço: pausa ativa (dá para dar ordens pausado)   ·   I: equipamento   ·   M: materiais   ·   Q / E: girar câmera   ·   Roda: zoom   ·   R: reiniciar   ·   T: trocar de mapa"

var party = null

var _list: VBoxContainer
var _rows: Array = []
var _info: Label
var _pause: Label
var _message: Label
var _equip: PanelContainer
var _equip_box: VBoxContainer
var _mats: PanelContainer
var _mats_box: VBoxContainer
var _aviso: Label
var _aviso_t := 0.0
var _chefe_box: VBoxContainer
var _chefe_nome: Label
var _chefe_barra: ProgressBar
var _chefe = null


func setup(p) -> void:
	party = p
	party.changed.connect(_rebuild)
	party.changed.connect(_rebuild_equip)
	party.materiais_mudaram.connect(_rebuild_mats)
	_rebuild()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	_list = VBoxContainer.new()
	_list.position = Vector2(12, 12)
	_list.add_theme_constant_override("separation", 8)
	add_child(_list)

	_info = _make_label(18)
	_info.anchor_left = 1.0
	_info.anchor_right = 1.0
	_info.offset_left = -360.0
	_info.offset_right = -16.0
	_info.offset_top = 12.0
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	_pause = _make_label(40)
	_pause.text = "PAUSADO"
	_pause.anchor_left = 0.5
	_pause.anchor_right = 0.5
	_pause.offset_left = -200.0
	_pause.offset_right = 200.0
	_pause.offset_top = 24.0
	_pause.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause.visible = false

	_message = _make_label(30)
	_message.anchor_left = 0.5
	_message.anchor_right = 0.5
	_message.anchor_top = 0.5
	_message.anchor_bottom = 0.5
	_message.offset_left = -450.0
	_message.offset_right = 450.0
	_message.offset_top = -40.0
	_message.offset_bottom = 40.0
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.visible = false

	_equip = PanelContainer.new()
	_equip.anchor_left = 1.0
	_equip.anchor_right = 1.0
	_equip.offset_left = -340.0
	_equip.offset_right = -16.0
	_equip.offset_top = 80.0
	_equip.visible = false
	_equip_box = VBoxContainer.new()
	_equip_box.add_theme_constant_override("separation", 3)
	_equip.add_child(_equip_box)
	add_child(_equip)

	_mats = PanelContainer.new()
	_mats.anchor_left = 1.0
	_mats.anchor_right = 1.0
	_mats.offset_left = -380.0
	_mats.offset_right = -16.0
	_mats.offset_top = 80.0
	_mats.visible = false
	_mats_box = VBoxContainer.new()
	_mats_box.add_theme_constant_override("separation", 2)
	_mats.add_child(_mats_box)
	add_child(_mats)

	_aviso = _make_label(26)
	_aviso.anchor_left = 0.5
	_aviso.anchor_right = 0.5
	_aviso.offset_left = -500.0
	_aviso.offset_right = 500.0
	_aviso.offset_top = 130.0
	_aviso.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_aviso.add_theme_color_override("font_color", Color(1.0, 0.75, 0.3))
	_aviso.visible = false

	_chefe_box = VBoxContainer.new()
	_chefe_box.anchor_left = 0.5
	_chefe_box.anchor_right = 0.5
	_chefe_box.offset_left = -260.0
	_chefe_box.offset_right = 260.0
	_chefe_box.offset_top = 70.0
	_chefe_box.visible = false
	_chefe_nome = Label.new()
	_chefe_nome.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_chefe_nome.add_theme_font_size_override("font_size", 18)
	_chefe_nome.add_theme_constant_override("outline_size", 6)
	_chefe_nome.add_theme_color_override("font_outline_color", Color.BLACK)
	_chefe_box.add_child(_chefe_nome)
	_chefe_barra = ProgressBar.new()
	_chefe_barra.custom_minimum_size = Vector2(520, 16)
	_chefe_barra.show_percentage = false
	var fill_c := StyleBoxFlat.new()
	fill_c.bg_color = Color(0.75, 0.12, 0.1)
	_chefe_barra.add_theme_stylebox_override("fill", fill_c)
	_chefe_box.add_child(_chefe_barra)
	add_child(_chefe_box)

	var help := _make_label(14)
	help.text = HELP
	help.anchor_top = 1.0
	help.anchor_bottom = 1.0
	help.offset_left = 12.0
	help.offset_right = 1200.0
	help.offset_top = -56.0
	help.offset_bottom = -10.0


func _make_label(size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


func show_message(text: String) -> void:
	_message.text = text
	_message.visible = true


## Aviso que some sozinho (fases dos chefes).
func aviso(text: String, tempo: float = 4.0) -> void:
	_aviso.text = text
	_aviso.visible = true
	_aviso_t = tempo


## Mostra a barra do chefe no topo enquanto ele estiver lutando.
func mostrar_chefe(c) -> void:
	_chefe = c


func _atualizar_chefe(delta: float) -> void:
	if _aviso_t > 0.0:
		_aviso_t -= delta
		_aviso.modulate.a = clampf(_aviso_t, 0.0, 1.0)
		if _aviso_t <= 0.0:
			_aviso.visible = false
	if _chefe == null or not is_instance_valid(_chefe) or _chefe.dead or not _chefe.has_valid_target():
		if _chefe != null and (not is_instance_valid(_chefe) or _chefe.dead):
			_chefe = null
		_chefe_box.visible = false
		return
	_chefe_box.visible = true
	var etapa := ""
	if not _chefe.fases.is_empty():
		etapa = "   ·   fase %d/%d" % [_chefe.fase_atual() + 1, _chefe.fases.size() + 1]
	_chefe_nome.text = _chefe.display_name + etapa
	_chefe_barra.max_value = _chefe.max_hp
	_chefe_barra.value = _chefe.hp


# --- Janela de materiais ---------------------------------------------------

func toggle_materiais() -> void:
	_mats.visible = not _mats.visible
	if _mats.visible:
		_equip.visible = false
	_rebuild_mats()


func _rebuild_mats() -> void:
	if _mats == null or not _mats.visible:
		return
	for c in _mats_box.get_children():
		c.queue_free()
	var titulo := Label.new()
	titulo.text = "Materiais do grupo"
	titulo.add_theme_font_size_override("font_size", 18)
	_mats_box.add_child(titulo)
	if party.materiais.is_empty():
		var vazio := Label.new()
		vazio.text = "(nada ainda; as feras deixam materiais ao morrer)"
		vazio.modulate = Color(0.7, 0.7, 0.7)
		_mats_box.add_child(vazio)
	for id in GameData.MATERIAIS:
		if not party.materiais.has(id):
			continue
		var d: Dictionary = GameData.MATERIAIS[id]
		var l := Label.new()
		l.text = "%d × %s" % [party.materiais[id], d["nome"]]
		l.add_theme_color_override("font_color", d["cor"].lightened(0.3))
		l.tooltip_text = d.get("uso", "")
		l.mouse_filter = Control.MOUSE_FILTER_PASS
		_mats_box.add_child(l)
		var u := Label.new()
		u.text = "    " + d.get("uso", "")
		u.add_theme_font_size_override("font_size", 11)
		u.modulate = Color(0.75, 0.75, 0.75)
		_mats_box.add_child(u)


func _rebuild() -> void:
	for c in _list.get_children():
		c.queue_free()
	_rows.clear()
	if party == null:
		return
	for i in party.heroes.size():
		var h = party.heroes[i]
		var panel := PanelContainer.new()
		var box := VBoxContainer.new()
		panel.add_child(box)

		var btn := Button.new()
		btn.text = "%d. %s · %s" % [i + 1, h.display_name, h.class_title]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_NONE  # senão o Espaço "aperta" o botão
		btn.pressed.connect(party.set_leader.bind(i))
		box.add_child(btn)

		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(280, 14)
		bar.show_percentage = false
		bar.max_value = h.max_hp
		bar.value = h.hp
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(0.25, 0.8, 0.3)
		bar.add_theme_stylebox_override("fill", fill)
		box.add_child(bar)

		var rules_label := Label.new()
		rules_label.text = h.rules_text()
		rules_label.add_theme_font_size_override("font_size", 11)
		rules_label.modulate = Color(0.85, 0.85, 0.85)
		box.add_child(rules_label)

		_list.add_child(panel)
		_rows.append({"hero": h, "button": btn, "bar": bar})


func _process(delta: float) -> void:
	_pause.visible = get_tree().paused
	_atualizar_chefe(delta)
	if party == null:
		return
	var leader = party.get_leader()
	for row in _rows:
		var h = row["hero"]
		if not is_instance_valid(h):
			continue
		row["bar"].value = h.hp
		row["button"].modulate = Color(1.0, 0.85, 0.35) if h == leader else Color.WHITE
	_info.text = "Ouro: %d\nFormação: %s  (F)" % [party.gold, party.formation_name()]


# --- Janela de equipamento -------------------------------------------------

func toggle_equipment() -> void:
	_equip.visible = not _equip.visible
	if _equip.visible:
		_mats.visible = false
	_rebuild_equip()


func _rebuild_equip() -> void:
	if _equip == null or not _equip.visible:
		return
	for c in _equip_box.get_children():
		c.queue_free()
	var h = party.get_leader() if party != null else null
	if h == null:
		_equip.visible = false
		return

	var titulo := Label.new()
	titulo.text = "Equipamento · %s" % h.display_name
	titulo.add_theme_font_size_override("font_size", 18)
	_equip_box.add_child(titulo)
	var stats := Label.new()
	stats.text = "Dano %d   ·   Defesa %d" % [roundi(h.attack_damage), roundi(h.defesa)]
	if h.bloqueio > 0.0:
		stats.text += "   ·   Bloqueio %d%%" % roundi(h.bloqueio * 100.0)
	stats.modulate = Color(0.85, 0.85, 0.85)
	_equip_box.add_child(stats)

	for slot in ITENS.SLOTS:
		var id: String = h.equipamento.get(slot, "")
		var b := _botao("%s:  %s" % [ITENS.NOMES_SLOT[slot], ITENS.dados(id).get("nome", "—") if id != "" else "—"])
		if id != "":
			b.tooltip_text = "Clique para guardar na bolsa\n" + _bonus(id)
			b.pressed.connect(_desequipar.bind(h, slot))
		else:
			b.disabled = true
		_equip_box.add_child(b)

	var bolsa_t := Label.new()
	bolsa_t.text = "Bolsa do grupo"
	bolsa_t.add_theme_font_size_override("font_size", 16)
	_equip_box.add_child(HSeparator.new())
	_equip_box.add_child(bolsa_t)
	if party.bolsa.is_empty():
		var vazio := Label.new()
		vazio.text = "(vazia)"
		vazio.modulate = Color(0.7, 0.7, 0.7)
		_equip_box.add_child(vazio)
	for i in party.bolsa.size():
		var id: String = party.bolsa[i]
		var d := ITENS.dados(id)
		var b := _botao("%s  (%s)" % [d.get("nome", id), ITENS.NOMES_SLOT[d["slot"]]])
		b.tooltip_text = _bonus(id)
		if ITENS.pode_usar(id, h.classe_item()):
			b.pressed.connect(_equipar.bind(h, i))
		else:
			b.disabled = true
			b.tooltip_text += "\n(não serve para esta classe)"
		_equip_box.add_child(b)

	var dica := Label.new()
	dica.text = "Troque o líder (1-4) para equipar outro herói"
	dica.add_theme_font_size_override("font_size", 11)
	dica.modulate = Color(0.75, 0.75, 0.75)
	_equip_box.add_child(dica)


func _botao(texto: String) -> Button:
	var b := Button.new()
	b.text = texto
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	return b


func _bonus(id: String) -> String:
	var d := ITENS.dados(id)
	var partes := []
	if d.get("dano", 0.0) > 0.0:
		partes.append("+%d dano" % roundi(d["dano"]))
	if d.get("defesa", 0.0) > 0.0:
		partes.append("+%d defesa" % roundi(d["defesa"]))
	if d.get("bloqueio", 0.0) > 0.0:
		partes.append("%d%% bloqueio" % roundi(d["bloqueio"] * 100.0))
	return "  ·  ".join(partes)


func _desequipar(h, slot: String) -> void:
	var id: String = h.desequipar(slot)
	if id != "":
		party.bolsa.append(id)
	_rebuild_equip()


func _equipar(h, indice: int) -> void:
	var id: String = party.bolsa[indice]
	party.bolsa.remove_at(indice)
	for saiu in h.equipar(id):
		if saiu != "":
			party.bolsa.append(saiu)
	_rebuild_equip()
