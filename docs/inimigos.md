# Feras da Floresta Inicial — ficha de design

Primeiro lote de inimigos da floresta inicial: 6 feras comuns, 2 chefes secundários e 2 chefes principais com fases. Os números ficam em `scripts/game_data.gd` (`INIMIGOS` e `MATERIAIS`); esta ficha explica a intenção de cada um.

## Efeitos novos de combate

| Efeito | O que faz | Quem aplica | Marca no herói |
| --- | --- | --- | --- |
| Veneno | dano por segundo que ignora armadura e escudo | Aranha Venenosa, filhotes, Mãe-Teia, poça de veneno, Lobo Corrompido | anel verde, pisca verde a cada tique |
| Lentidão / teia | velocidade multiplicada (0,4–0,5) | Aranha Tecelã (golpe e teia em área), Mãe-Teia | anel branco nos pés |
| Preso | não anda, mas ainda ataca | raízes do Cervo Corrompido | raízes em volta das pernas |
| Derrubado | não faz nada; o corpo tomba e levanta | investida (javali, cervo), golpe do urso (chance), pisão | anel amarelo sobre a cabeça |
| Bônus | multiplica velocidade, dano e recarga | uivo do Alfa (na matilha), fúria dos chefes | — |

Regras: renovar um efeito fica com o mais forte/longo; derrubado não "recomeça" enquanto o herói está no chão.

## Feras comuns

| Fera | Vida | Dano | Papel | Habilidade | Materiais |
| --- | --- | --- | --- | --- | --- |
| Lobo Cinzento | 70 | 8 | rápido, anda em matilha (chama vizinhos num raio maior) | — | Couro de Lobo 60%, Presa de Lobo 30% |
| Aranha Venenosa | 85 | 6 | corpo a corpo | golpe envenena (4/s por 5 s) | Glândula de Veneno 45%, Quitina 40% |
| Aranha Tecelã | 65 | 5 | à distância (11 m) | golpe deixa lento; teia em área a cada 9 s | Seda de Aranha 60%, Quitina 30% |
| Filhote de Aranha | 22 | 3 | enxame fraco | golpe envenena de leve | — |
| Javali Selvagem | 120 | 12 | brigão | investida em linha reta (4–13 m): 1,6× dano e derruba | Couro de Javali 55%, Presa de Javali 40% |
| Urso Pardo | 340 | 24 | tanque lento | 25% de chance de derrubar no golpe | Pele de Urso 60%, Garra de Urso 45% |

## Chefes secundários

**Uivo-Cinzento, o Alfa** — lobo enorme, cinza-escuro, olhos dourados. 700 de vida.
- Uivo (16 s): chama 2 lobos (máx. 4) e dá à matilha +30% de velocidade e +25% de dano por 8 s.
- Abaixo de 50%: fica furioso (+15% velocidade, +20% dano) para sempre.
- Deixa: Pele do Alfa, 2–3 Presas de Lobo.

**Garra-Velha, o Urso Ancião** — urso grisalho, 1,45× maior. 1100 de vida. Mora numa toca de pedras.
- Pisão (11 s): empina e bate no chão; aviso em círculo de 4,5 m, depois 18 de dano e derruba.
- Abaixo de 50%: fúria (+20% velocidade e dano, recarga 20% menor).
- Deixa: Pele do Urso Ancião, 2–3 Garras de Urso.

## Chefes principais (com fases)

**Mãe-Teia** — aranha gigante (2,4×) no ninho do canto sudoeste, com teias e ovos. 1900 de vida. Golpe envenena.

| Fase | Vida | O que muda |
| --- | --- | --- |
| 1 | 100–66% | Teia em área (8 s): lança uma bola de seda; 3,5 m de lentidão por 6 s |
| 2 | 66–33% | "Os ovos eclodem!": invoca 3 filhotes a cada 12 s (máx. 6) |
| 3 | < 33% | "Enlouquece": poça de veneno (7 s, 7/s por 6 s) e +20% de velocidade |

Deixa: Seda da Mãe-Teia, 2–3 Glândulas de Veneno, 3–4 Quitinas.

**Galhadura, o Cervo Corrompido** — cervo alto com galhada de espinhos, manchas de podridão e olhos verdes brilhando. Clareira de árvores mortas no canto sudeste. 2000 de vida.

| Fase | Vida | O que muda |
| --- | --- | --- |
| 1 | 100–66% | Investida com a galhada (9 s, 5–16 m): 1,5× dano e derruba |
| 2 | 66–33% | Raízes (10 s): círculo que prende por 2,5 s · cura as feras em volta em 25% (não a si mesmo) · chama 2 Lobos Corrompidos |
| 3 | < 33% | Espinhos brotam do corpo (8 s): 5 m, 24 de dano · +15% velocidade |

Deixa: Galhada Corrompida, Coração Corrompido.

## Materiais e profissões

| Material | Profissão sugerida |
| --- | --- |
| Couro de Lobo / Javali, Pele de Urso | Curtidor: armaduras leves e médias |
| Pele do Alfa, Pele do Urso Ancião | Curtidor: peças raras (velocidade / defesa) |
| Presa de Lobo / Javali, Garra de Urso, Quitina | Ferreiro: flechas, guarnições, manoplas, placas leves |
| Seda de Aranha, Seda da Mãe-Teia | Alfaiate: roupas de mago (a da Mãe-Teia é rara) |
| Glândula de Veneno, Coração Corrompido | Alquimista: venenos, antídotos, essência de corrupção |
| Galhada Corrompida | Ferreiro + Alquimista: cajado raro |

Os materiais caem no chão brilhando; o grupo pega passando perto. `M` abre a lista.

## Onde ficam no mapa

O mapa cresceu de 90 m para 150 m. Os goblins continuam no centro; a floresta fica em volta:

- perto do início (sul): lobos e javalis;
- oeste: dois grupos de aranhas; canto noroeste: o Alfa com a matilha; canto sudoeste: o ninho da Mãe-Teia;
- leste: Urso Pardo e um grupo misto de lobos e javali; toca do Urso Ancião; canto sudeste: a clareira do Cervo Corrompido.

## Balanceamento (teste automático)

`tools/testes/teste_feras.gd` leva o grupo a cada acampamento. Sem cura extra e sem comandos do jogador, a IA do grupo vence tudo até o Urso Ancião e perde por pouco para os chefes principais: a Mãe-Teia morre, mas os filhotes acabam com o grupo; o Cervo fica com cerca de 10% de vida. A ideia é que os chefes principais exijam tática: pausar, matar os filhotes e os lobos primeiro, sair das áreas de teia e de raízes.

## Modelos

Os modelos são gerados por código (`tools/feras/gerar_feras.py`, com Blender como módulo Python): formas em campos de distância, cores por vértice (barriga mais clara, focinho, listras, marca vermelha da aranha, podridão do cervo) e esqueleto. Lobo, javali, urso e cervo compartilham o mesmo esqueleto de quadrúpede; a aranha tem 8 pernas de 3 ossos. A animação é procedural (`scripts/corpo_fera.gd`): trote, respiração, olhar em volta, cauda, mordida, chifrada, patada, pisão, uivo, teia, invocar, investida e morte. Variantes (Alfa, Urso Ancião, filhotes) reaproveitam o modelo com escala, tom e cor dos olhos.
