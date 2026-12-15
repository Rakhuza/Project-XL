extends RefCounted
## Itens equipáveis: slots, bônus e modelo 3D de cada um.
##
## Campos de um item:
##   nome     nome mostrado na interface
##   slot     um de SLOTS
##   modelo   arquivo em assets/modelos/itens (sem .glb). Armaduras têm uma
##            versão por corpo: <modelo>_masculino.glb / <modelo>_feminino.glb
##   arma     para armas: "espada", "escudo", "arco" ou "cajado" (muda a pose)
##   duas_maos  true: ocupa as duas mãos (libera a outra ao equipar)
##   dano     bônus de dano do ataque
##   defesa   reduz o dano recebido: dano × 60 / (60 + defesa total)
##   classes  só essas classes podem usar (vazio = todas)
##   cores    recolore materiais do modelo: {"Pano": Color(...)}

const SLOTS := ["mao_direita", "mao_esquerda", "cabeca", "ombros", "peito", "maos", "pernas", "pes"]

const NOMES_SLOT := {
	"mao_direita": "Mão direita",
	"mao_esquerda": "Mão esquerda",
	"cabeca": "Cabeça",
	"ombros": "Ombros",
	"peito": "Peito",
	"maos": "Mãos",
	"pernas": "Pernas",
	"pes": "Pés",
}

const LISTA := {
	# ---- armas
	"espada_longa": {
		"nome": "Espada longa", "slot": "mao_direita", "modelo": "espada_longa", "arma": "espada",
		"dano": 6.0, "classes": ["guerreiro"],
	},
	"escudo_redondo": {
		"nome": "Escudo redondo", "slot": "mao_esquerda", "modelo": "escudo_redondo", "arma": "escudo",
		"defesa": 8.0, "bloqueio": 0.25, "classes": ["guerreiro"],
	},
	"arco_longo": {
		"nome": "Arco longo", "slot": "mao_esquerda", "modelo": "arco_longo", "arma": "arco",
		"duas_maos": true, "dano": 5.0, "classes": ["arqueiro"],
	},
	"cajado_fogo": {
		"nome": "Cajado de fogo", "slot": "mao_direita", "modelo": "cajado_fogo", "arma": "cajado",
		"duas_maos": true, "dano": 7.0, "classes": ["mago_combate", "mago_natureza"],
	},
	"cajado_natureza": {
		"nome": "Cajado da natureza", "slot": "mao_direita", "modelo": "cajado_natureza", "arma": "cajado",
		"duas_maos": true, "dano": 4.0, "classes": ["mago_combate", "mago_natureza"],
	},
	# ---- couro
	"gibao_couro": {"nome": "Gibão de couro", "slot": "peito", "modelo": "gibao_couro", "defesa": 4.0},
	"calca_couro": {"nome": "Calça de couro", "slot": "pernas", "modelo": "calca_couro", "defesa": 3.0},
	"botas_couro": {"nome": "Botas de couro", "slot": "pes", "modelo": "botas_couro", "defesa": 1.0},
	"luvas_couro": {"nome": "Luvas de couro", "slot": "maos", "modelo": "luvas_couro", "defesa": 1.0},
	# ---- placas
	"peitoral_placas": {"nome": "Peitoral de placas", "slot": "peito", "modelo": "peitoral_placas", "defesa": 10.0,
		"cores": {"Pano": Color(0.55, 0.16, 0.14)}},
	"ombreiras_placas": {"nome": "Ombreiras de placas", "slot": "ombros", "modelo": "ombreiras_placas", "defesa": 3.0},
	"elmo": {"nome": "Elmo", "slot": "cabeca", "modelo": "elmo", "defesa": 4.0},
	"grevas_placas": {"nome": "Grevas de placas", "slot": "pernas", "modelo": "grevas_placas", "defesa": 6.0,
		"cores": {"Pano": Color(0.30, 0.27, 0.24)}},
	"botas_placas": {"nome": "Botas de placas", "slot": "pes", "modelo": "botas_placas", "defesa": 3.0},
	"manoplas_placas": {"nome": "Manoplas de placas", "slot": "maos", "modelo": "manoplas_placas", "defesa": 2.0},
	# ---- mago
	"tunica_fogo": {"nome": "Túnica do fogo", "slot": "peito", "modelo": "tunica_mago", "defesa": 2.0, "dano": 2.0,
		"cores": {"Pano": Color(0.55, 0.13, 0.09)}},
	"tunica_natureza": {"nome": "Túnica da natureza", "slot": "peito", "modelo": "tunica_mago", "defesa": 2.0,
		"cores": {"Pano": Color(0.22, 0.38, 0.20), "Faixa": Color(0.62, 0.50, 0.25)}},
	"capuz": {"nome": "Capuz", "slot": "cabeca", "modelo": "capuz", "defesa": 1.0,
		"cores": {"Pano": Color(0.32, 0.30, 0.34)}},
	"capuz_fogo": {"nome": "Capuz do fogo", "slot": "cabeca", "modelo": "capuz", "defesa": 1.0,
		"cores": {"Pano": Color(0.48, 0.11, 0.08)}},
}


static func dados(id: String) -> Dictionary:
	return LISTA.get(id, {})


static func pode_usar(id: String, classe: String) -> bool:
	var cl: Array = dados(id).get("classes", [])
	return cl.is_empty() or classe in cl


static func caminho_modelo(id: String, tipo_corpo: String) -> String:
	var d := dados(id)
	if d.has("arma"):
		return "res://assets/modelos/itens/%s.glb" % d["modelo"]
	return "res://assets/modelos/itens/%s_%s.glb" % [d["modelo"], tipo_corpo]
