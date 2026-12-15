extends RefCounted
## Dados do jogo: classes dos heróis, tipos de inimigos e materiais.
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

	# ---- Feras da floresta inicial (veja docs/inimigos.md) ----------------
	"lobo": {
		"nome": "Lobo Cinzento",
		"fera": "lobo",
		"vida": 70.0, "velocidade": 6.2, "dano": 8.0, "alcance": 1.7, "recarga": 1.0,
		"distancia": false, "cor": Color(1, 1, 1), "cor_olhos": Color(1.0, 0.75, 0.2),
		"escala": 1.0, "altura": 1.0, "raio": 0.4,
		"aggro": 11.0, "alerta": 12.0, "ouro": 3,
		"materiais": [["couro_lobo", 0.6, 1, 1], ["presa_lobo", 0.3, 1, 1]],
	},
	"aranha_venenosa": {
		"nome": "Aranha Venenosa",
		"fera": "aranha",
		"vida": 85.0, "velocidade": 5.0, "dano": 6.0, "alcance": 1.9, "recarga": 1.2,
		"distancia": false, "cor": Color(1, 1, 1), "cor_olhos": Color(0.9, 0.1, 0.05),
		"escala": 1.0, "altura": 0.9, "raio": 0.7,
		"ao_acertar": {"veneno": [4.0, 5.0]},
		"ouro": 4,
		"materiais": [["glandula_veneno", 0.45, 1, 1], ["quitina", 0.4, 1, 2]],
	},
	"aranha_tecela": {
		"nome": "Aranha Tecelã",
		"fera": "aranha",
		"vida": 65.0, "velocidade": 4.4, "dano": 5.0, "alcance": 11.0, "recarga": 1.8,
		"distancia": true, "anim_ataque": "teia",
		"cor": Color(0.78, 0.8, 0.85), "cor_projetil": Color(0.95, 0.95, 1.0), "cor_olhos": Color(0.6, 0.2, 0.9),
		"escala": 0.9, "altura": 0.9, "raio": 0.7,
		"ao_acertar": {"lento": [0.5, 3.0]},
		"habilidades": [
			{"tipo": "teia", "recarga": 9.0, "alcance": 12.0, "raio": 2.8, "lento": 0.45, "duracao": 5.0},
		],
		"ouro": 4,
		"materiais": [["seda_aranha", 0.6, 1, 2], ["quitina", 0.3, 1, 1]],
	},
	"filhote_aranha": {
		"nome": "Filhote de Aranha",
		"fera": "aranha",
		"vida": 22.0, "velocidade": 6.5, "dano": 3.0, "alcance": 1.2, "recarga": 0.9,
		"distancia": false, "cor": Color(1.25, 1.1, 0.9), "cor_olhos": Color(0.9, 0.1, 0.05),
		"escala": 0.35, "altura": 1.0, "raio": 0.7,
		"ao_acertar": {"veneno": [2.0, 3.0]},
		"aggro": 12.0, "ouro": 0,
	},
	"javali": {
		"nome": "Javali Selvagem",
		"fera": "javali",
		"vida": 120.0, "velocidade": 5.4, "dano": 12.0, "alcance": 1.8, "recarga": 1.4,
		"distancia": false, "cor": Color(1, 1, 1), "cor_olhos": Color(0.9, 0.3, 0.1),
		"escala": 1.0, "altura": 1.0, "raio": 0.45,
		"habilidades": [
			{"tipo": "investida", "recarga": 7.0, "min": 4.0, "max": 13.0, "dano_mult": 1.6, "derrubar": 1.2},
		],
		"ouro": 5,
		"materiais": [["couro_javali", 0.55, 1, 1], ["presa_javali", 0.4, 1, 2]],
	},
	"urso": {
		"nome": "Urso Pardo",
		"fera": "urso",
		"vida": 340.0, "velocidade": 4.6, "dano": 24.0, "alcance": 2.4, "recarga": 1.9,
		"distancia": false, "cor": Color(1, 1, 1), "cor_olhos": Color(0.6, 0.35, 0.1), "brilho_olhos": 0.2,
		"escala": 1.0, "altura": 1.5, "raio": 0.7,
		"ao_acertar": {"derrubar": [0.25, 1.0]},
		"ouro": 12,
		"materiais": [["pele_urso", 0.6, 1, 1], ["garra_urso", 0.45, 1, 2]],
	},

	# ---- Chefes secundários ---------------------------------------------------
	"alfa": {
		"nome": "Uivo-Cinzento, o Alfa",
		"chefe": "secundario",
		"fera": "lobo",
		"vida": 700.0, "velocidade": 6.4, "dano": 20.0, "alcance": 2.4, "recarga": 1.1,
		"distancia": false, "cor": Color(0.55, 0.55, 0.6), "cor_olhos": Color(1.0, 0.85, 0.3), "brilho_olhos": 1.6,
		"escala": 1.6, "altura": 1.0, "raio": 0.4,
		"aggro": 12.0, "alerta": 14.0, "coleira": 28.0, "ouro": 60,
		"habilidades": [
			{"tipo": "uivo", "recarga": 16.0, "invocar": "lobo", "quantidade": 2, "max_vivos": 4, "raio": 14.0,
				"bonus": {"vel": 1.3, "dano": 1.25, "tempo": 8.0}},
		],
		"fases": [
			{"abaixo": 0.5, "aviso": "Uivo-Cinzento uiva, furioso!", "bonus": {"vel": 1.15, "dano": 1.2}},
		],
		"materiais": [["pele_alfa", 1.0, 1, 1], ["presa_lobo", 1.0, 2, 3]],
	},
	"urso_anciao": {
		"nome": "Garra-Velha, o Urso Ancião",
		"chefe": "secundario",
		"fera": "urso",
		"vida": 1100.0, "velocidade": 4.8, "dano": 26.0, "alcance": 2.9, "recarga": 2.1,
		"distancia": false, "cor": Color(0.82, 0.8, 0.78), "cor_olhos": Color(0.9, 0.4, 0.1), "brilho_olhos": 0.8,
		"escala": 1.45, "altura": 1.5, "raio": 0.7,
		"coleira": 26.0, "ouro": 80,
		"ao_acertar": {"derrubar": [0.2, 1.0]},
		"habilidades": [
			{"tipo": "pisao", "recarga": 11.0, "raio": 4.5, "dano": 18.0, "derrubar": 1.5},
		],
		"fases": [
			{"abaixo": 0.5, "aviso": "Garra-Velha entra em fúria!", "bonus": {"vel": 1.2, "dano": 1.2, "recarga": 0.8}},
		],
		"materiais": [["pele_urso_anciao", 1.0, 1, 1], ["garra_urso", 1.0, 2, 3]],
	},

	# ---- Chefes principais (com fases) ----------------------------------------
	"mae_teia": {
		"nome": "Mãe-Teia",
		"chefe": "principal",
		"fera": "aranha",
		"vida": 1900.0, "velocidade": 3.8, "dano": 22.0, "alcance": 3.3, "recarga": 1.9,
		"distancia": false, "cor": Color(0.85, 0.78, 0.9), "cor_olhos": Color(1.0, 0.1, 0.05), "brilho_olhos": 2.0,
		"escala": 2.4, "altura": 0.9, "raio": 0.7,
		"aggro": 13.0, "alerta": 16.0, "coleira": 30.0, "ouro": 200,
		"ao_acertar": {"veneno": [4.0, 5.0]},
		"habilidades": [
			{"tipo": "teia", "recarga": 8.0, "alcance": 14.0, "raio": 3.5, "lento": 0.4, "duracao": 6.0},
		],
		"fases": [
			{"abaixo": 0.66, "aviso": "Os ovos da Mãe-Teia eclodem!",
				"habilidades": [{"tipo": "invocar", "recarga": 12.0, "invocar": "filhote_aranha", "quantidade": 3, "max_vivos": 6}]},
			{"abaixo": 0.33, "aviso": "A Mãe-Teia enlouquece e cospe veneno!",
				"habilidades": [{"tipo": "poca_veneno", "recarga": 7.0, "alcance": 14.0, "raio": 3.0, "dps": 7.0, "duracao": 6.0}],
				"bonus": {"vel": 1.2, "recarga": 0.8}},
		],
		"materiais": [["seda_mae", 1.0, 1, 1], ["glandula_veneno", 1.0, 2, 3], ["quitina", 1.0, 3, 4]],
	},
	"cervo_corrompido": {
		"nome": "Galhadura, o Cervo Corrompido",
		"chefe": "principal",
		"fera": "cervo",
		"vida": 2000.0, "velocidade": 5.6, "dano": 20.0, "alcance": 3.0, "recarga": 1.8,
		"distancia": false, "cor": Color(0.9, 0.85, 0.85), "cor_olhos": Color(0.4, 1.0, 0.2), "brilho_olhos": 3.0,
		"escala": 1.35, "altura": 2.0, "raio": 0.6,
		"aggro": 13.0, "alerta": 16.0, "coleira": 32.0, "ouro": 220,
		"habilidades": [
			{"tipo": "investida", "recarga": 9.0, "min": 5.0, "max": 16.0, "dano_mult": 1.5, "derrubar": 1.4, "velocidade": 15.0},
		],
		"fases": [
			{"abaixo": 0.66, "aviso": "Galhadura chama a floresta: raízes rompem o chão!",
				"habilidades": [
					{"tipo": "raizes", "recarga": 10.0, "alcance": 14.0, "raio": 3.2, "preso": 2.5},
					{"tipo": "cura_feras", "recarga": 14.0, "raio": 12.0, "porcento": 0.25},
					{"tipo": "uivo", "anim": "grito", "recarga": 20.0, "invocar": "lobo_corrompido", "quantidade": 2, "max_vivos": 2, "raio": 12.0},
				]},
			{"abaixo": 0.33, "aviso": "Espinhos brotam do corpo de Galhadura!",
				"habilidades": [{"tipo": "espinhos", "recarga": 8.0, "raio": 5.0, "dano": 24.0}],
				"bonus": {"vel": 1.15, "recarga": 0.85}},
		],
		"materiais": [["galhada_corrompida", 1.0, 1, 1], ["coracao_corrompido", 1.0, 1, 1]],
	},
	"lobo_corrompido": {
		"nome": "Lobo Corrompido",
		"fera": "lobo",
		"vida": 90.0, "velocidade": 6.4, "dano": 10.0, "alcance": 1.7, "recarga": 1.0,
		"distancia": false, "cor": Color(0.55, 0.6, 0.45), "cor_olhos": Color(0.4, 1.0, 0.2), "brilho_olhos": 2.0,
		"escala": 1.1, "altura": 1.0, "raio": 0.4,
		"ao_acertar": {"veneno": [3.0, 4.0]},
		"ouro": 0,
	},
}

## Materiais que as feras deixam cair, para as profissões.
const MATERIAIS := {
	"couro_lobo": {"nome": "Couro de Lobo", "cor": Color(0.6, 0.58, 0.55), "uso": "Curtidor: armaduras leves"},
	"presa_lobo": {"nome": "Presa de Lobo", "cor": Color(0.92, 0.9, 0.8), "uso": "Ferreiro: pontas de flecha, amuletos"},
	"pele_alfa": {"nome": "Pele do Alfa", "cor": Color(0.75, 0.75, 0.8), "uso": "Curtidor: capa rara (velocidade)"},
	"glandula_veneno": {"nome": "Glândula de Veneno", "cor": Color(0.4, 0.9, 0.2), "uso": "Alquimista: venenos e antídotos"},
	"quitina": {"nome": "Quitina", "cor": Color(0.35, 0.28, 0.2), "uso": "Ferreiro: placas leves, escudos"},
	"seda_aranha": {"nome": "Seda de Aranha", "cor": Color(0.95, 0.95, 1.0), "uso": "Alfaiate: roupas de mago"},
	"seda_mae": {"nome": "Seda da Mãe-Teia", "cor": Color(0.85, 0.6, 1.0), "uso": "Alfaiate: túnica rara de mago"},
	"couro_javali": {"nome": "Couro de Javali", "cor": Color(0.45, 0.32, 0.22), "uso": "Curtidor: armaduras médias"},
	"presa_javali": {"nome": "Presa de Javali", "cor": Color(0.95, 0.9, 0.75), "uso": "Ferreiro: cabos e guarnições"},
	"pele_urso": {"nome": "Pele de Urso", "cor": Color(0.42, 0.28, 0.16), "uso": "Curtidor: armaduras resistentes"},
	"garra_urso": {"nome": "Garra de Urso", "cor": Color(0.25, 0.22, 0.2), "uso": "Ferreiro: manoplas, lâminas"},
	"pele_urso_anciao": {"nome": "Pele do Urso Ancião", "cor": Color(0.7, 0.66, 0.6), "uso": "Curtidor: armadura rara (defesa)"},
	"galhada_corrompida": {"nome": "Galhada Corrompida", "cor": Color(0.5, 0.9, 0.3), "uso": "Ferreiro/Alquimista: cajado raro"},
	"coracao_corrompido": {"nome": "Coração Corrompido", "cor": Color(0.3, 1.0, 0.4), "uso": "Alquimista: essência de corrupção"},
}

