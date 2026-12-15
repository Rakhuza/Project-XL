extends RefCounted
## Dados do jogo: classes dos heróis e tipos de inimigos.
## Tudo que é balanceamento fica aqui, não espalhado pelo código.
##
## Regras de IA ("regras"): lista avaliada de cima para baixo.
## Cada regra tem uma condição ("se"), um valor opcional e uma ação ("entao").
##   se: "aliado_vida_abaixo" (valor = fração da vida, ex. 0.6)
##       "lider_tem_alvo"
##       "inimigo_a_menos_de" (valor = distância em metros)
##   entao: "curar" ou "atacar"
##
## Visual dos heróis: "modelo" ("masculino"/"feminino") usa o corpo humano
## animado; "pele" é o tom de pele e "cor" pinta a roupa. "anim_ataque" escolhe
## o gesto: "corpo", "arco" ou "magia". "equipamento" lista os itens com que o
## herói começa (ids de scripts/itens.gd).

const CLASSES := {
	"guerreiro": {
		"nome": "Brann",
		"equipamento": ["espada_longa", "escudo_redondo", "elmo", "ombreiras_placas", "peitoral_placas",
			"manoplas_placas", "grevas_placas", "botas_placas"],
		"modelo": "masculino",
		"pele": Color(0.74, 0.53, 0.40),
		"anim_ataque": "corpo",
		"classe": "Guerreiro",
		"vida": 220.0,
		"velocidade": 5.2,
		"dano": 16.0,
		"alcance": 1.9,
		"recarga": 1.0,
		"distancia": false,
		"cor": Color(0.72, 0.74, 0.82),
		"regras": [
			{"se": "lider_tem_alvo", "entao": "atacar"},
			{"se": "inimigo_a_menos_de", "valor": 8.0, "entao": "atacar"},
		],
	},
	"arqueiro": {
		"nome": "Lyra",
		"equipamento": ["arco_longo", "gibao_couro", "luvas_couro", "calca_couro", "botas_couro"],
		"modelo": "feminino",
		"pele": Color(0.76, 0.56, 0.44),
		"anim_ataque": "arco",
		"classe": "Arqueira",
		"vida": 140.0,
		"velocidade": 5.4,
		"dano": 12.0,
		"alcance": 11.0,
		"recarga": 1.1,
		"distancia": true,
		"cor": Color(0.3, 0.7, 0.35),
		"cor_projetil": Color(1.0, 0.9, 0.4),
		"regras": [
			{"se": "lider_tem_alvo", "entao": "atacar"},
			{"se": "inimigo_a_menos_de", "valor": 14.0, "entao": "atacar"},
		],
	},
	"mago_combate": {
		"nome": "Ignis",
		"equipamento": ["cajado_fogo", "capuz_fogo", "tunica_fogo", "botas_couro"],
		"modelo": "masculino",
		"pele": Color(0.46, 0.31, 0.22),
		"anim_ataque": "magia",
		"classe": "Mago de Combate",
		"vida": 110.0,
		"velocidade": 5.0,
		"dano": 20.0,
		"alcance": 10.0,
		"recarga": 1.6,
		"distancia": true,
		"cor": Color(0.85, 0.35, 0.2),
		"cor_projetil": Color(1.0, 0.45, 0.1),
		"regras": [
			{"se": "lider_tem_alvo", "entao": "atacar"},
			{"se": "inimigo_a_menos_de", "valor": 12.0, "entao": "atacar"},
		],
	},
	"mago_natureza": {
		"nome": "Sylva",
		"equipamento": ["cajado_natureza", "tunica_natureza", "botas_couro"],
		"modelo": "feminino",
		"pele": Color(0.62, 0.43, 0.30),
		"anim_ataque": "magia",
		"classe": "Maga da Natureza",
		"vida": 120.0,
		"velocidade": 5.0,
		"dano": 7.0,
		"alcance": 9.0,
		"recarga": 1.4,
		"distancia": true,
		"cor": Color(0.35, 0.55, 0.9),
		"cor_projetil": Color(0.5, 1.0, 0.6),
		"cura": 28.0,
		"recarga_cura": 3.0,
		"regras": [
			{"se": "aliado_vida_abaixo", "valor": 0.6, "entao": "curar"},
			{"se": "lider_tem_alvo", "entao": "atacar"},
			{"se": "inimigo_a_menos_de", "valor": 10.0, "entao": "atacar"},
		],
	},
}

const ORDEM_DO_GRUPO := ["guerreiro", "arqueiro", "mago_combate", "mago_natureza"]

## Itens que o grupo carrega sobrando, para trocar na janela de equipamento (I).
const BOLSA_INICIAL := ["capuz", "gibao_couro", "calca_couro", "luvas_couro"]

const INIMIGOS := {
	"goblin": {
		"nome": "Goblin",
		"vida": 60.0,
		"velocidade": 4.6,
		"dano": 7.0,
		"alcance": 1.7,
		"recarga": 1.1,
		"distancia": false,
		"cor": Color(0.6, 0.25, 0.2),
		"escala": 0.8,
		"ouro": 4,
	},
	"goblin_arqueiro": {
		"nome": "Goblin Arqueiro",
		"vida": 45.0,
		"velocidade": 4.6,
		"dano": 6.0,
		"alcance": 10.0,
		"recarga": 1.5,
		"distancia": true,
		"cor": Color(0.7, 0.4, 0.15),
		"cor_projetil": Color(0.9, 0.6, 0.3),
		"escala": 0.8,
		"ouro": 5,
	},
	"ogro": {
		"nome": "Ogro",
		"vida": 260.0,
		"velocidade": 3.6,
		"dano": 22.0,
		"alcance": 2.3,
		"recarga": 1.8,
		"distancia": false,
		"cor": Color(0.4, 0.22, 0.32),
		"escala": 1.4,
		"ouro": 15,
	},
	"chefe": {
		"nome": "Grakk, o Esmagador",
		"vida": 900.0,
		"velocidade": 3.8,
		"dano": 34.0,
		"alcance": 2.8,
		"recarga": 2.0,
		"distancia": false,
		"cor": Color(0.55, 0.1, 0.15),
		"escala": 1.9,
		"ouro": 100,
	},
}
