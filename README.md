# Project XL

Protótipo de um RPG de ação com grupo, no estilo de **Dungeon Siege 2**, feito em **Godot 4**.

Esta versão cobre as **Fases 0 e 1** do roadmap do documento de planejamento:

- câmera isométrica que segue o líder, com rotação e zoom
- grupo de 4 heróis andando em formação
- combate em tempo real com **pausa ativa** (é possível dar ordens com o jogo pausado)
- IA dos companheiros por **regras** (SE condição ENTÃO ação)
- 3 tipos de inimigo + 1 chefe, com aggro em grupo e "coleira" para voltar ao acampamento
- **feras da floresta**: lobo, aranha venenosa, aranha tecelã, filhote de aranha, javali e urso, mais 2 chefes secundários (o Alfa e o Urso Ancião) e 2 chefes principais com fases (a Mãe-Teia e o Cervo Corrompido); veja [docs/inimigos.md](docs/inimigos.md)
- efeitos de combate: veneno, lentidão (teia), preso (raízes) e derrubado (investida, pisão)
- materiais que as feras deixam cair, para as profissões
- navegação (pathfinding) gerada automaticamente a partir do mapa

Os heróis usam os modelos humanos base (`assets/modelos/humanos`) com animação procedural: braços em repouso, caminhada, gesto de ataque (espada, arco ou magia) e queda ao morrer. As feras (`assets/modelos/feras`) também têm animação procedural: trote, mordida, chifrada, patada, uivo, teia, investida e morte. Goblins e cenário ainda são formas simples (cápsulas e caixas).

## Como rodar

1. Instale o [Godot 4.4](https://godotengine.org/download) ou mais novo (versão padrão, não a .NET).
2. No Godot, clique em **Importar** e escolha o arquivo `project.godot` desta pasta.
3. Aperte **F5** para jogar.

## Controles

| Tecla | Ação |
| --- | --- |
| Clique no chão | mover o líder (o grupo segue em formação) |
| Clique num inimigo | atacar (os companheiros entram junto) |
| Clique num herói, `1`–`4` ou `F1`–`F4` | trocar o líder |
| `F` | trocar formação (Cunha, Linha, Coluna, Caixa) |
| `Espaço` | pausa ativa |
| `I` | janela de equipamento do líder |
| `M` | materiais coletados |
| `T` | trocar entre o mapa de teste e a floresta |
| `Q` / `E` | girar a câmera |
| Roda do mouse | zoom |
| `R` | reiniciar |

Mover o líder faz os companheiros largarem a luta por 1,5 s, então dá para recuar.

## O grupo

| Herói | Classe | Papel |
| --- | --- | --- |
| Brann | Guerreiro | linha de frente, corpo a corpo |
| Lyra | Arqueira | dano à distância |
| Ignis | Mago de Combate | dano mágico alto, recarga lenta |
| Sylva | Maga da Natureza | cura aliados abaixo de 60% de vida |

Fora de combate, os heróis recuperam vida aos poucos.

## Estrutura

```
project.godot          configuração do projeto
scenes/main.tscn       cena principal (só aponta para scripts/main.gd)
scripts/
  game_data.gd         classes, inimigos e regras de IA (todo o balanceamento fica aqui)
  main.gd              monta o mapa, a navegação, os acampamentos e trata cliques e teclas
  unit.gd              base de heróis e inimigos: vida, movimento, ataque
  hero.gd              herói: formação e regras de IA
  enemy.gd             inimigo: aggro, alerta em grupo, volta para casa, habilidades, fases e saque
  corpo_fera.gd        corpo das feras com animação procedural
  zona.gd              áreas no chão (teia, veneno, raízes, espinhos, pisão)
  saque.gd             material caído no chão
  party.gd             grupo: líder, formações e ordens
  projectile.gd        flechas e magias
  corpo_humano.gd      corpo humano animado por código (sem clipes de animação)
  camera_rig.gd        câmera isométrica
  hud.gd               interface
```

### Mudar a IA de um companheiro

Edite a lista `"regras"` da classe em `scripts/game_data.gd`. As regras são lidas de cima para baixo, e vale a primeira que funcionar:

```gdscript
"regras": [
	{"se": "aliado_vida_abaixo", "valor": 0.6, "entao": "curar"},
	{"se": "lider_tem_alvo", "entao": "atacar"},
	{"se": "inimigo_a_menos_de", "valor": 10.0, "entao": "atacar"},
],
```

## Próximos passos (Fase 2: fatia vertical)

- [ ] Poderes de grupo e barra de Ímpeto
- [ ] Loot: itens que caem dos inimigos, inventário e equipamento
- [ ] Progressão: subir de nível na classe usada
- [ ] Animal de carga (mula)
- [ ] Profissões: Ferreiro e Alquimista, mais Mineração e Herbalismo
- [ ] Trocar cápsulas por modelos low-poly (KayKit, Quaternius etc.)
- [ ] Salvar e carregar

## Equipamento

Cada herói tem 8 slots (mão direita, mão esquerda, cabeça, ombros, peito, mãos, pernas, pés). Os itens dão bônus de dano e defesa (dano recebido × 60 / (60 + defesa)); armas só servem para as classes certas. Aperte **I** para abrir a janela de equipamento do líder: clicar num slot guarda o item na bolsa do grupo, clicar num item da bolsa equipa. Troque o líder (1-4) para equipar outro herói.

Itens desta leva:

| Grupo | Itens |
| --- | --- |
| Armas | espada longa, escudo redondo, arco longo, cajado de fogo, cajado da natureza |
| Couro | gibão (com cinto), calça, botas, luvas |
| Placas | peitoral (com saia de pano), ombreiras, elmo, grevas, botas, manoplas |
| Mago | túnica (vermelha ou verde), capuz |

Dados dos itens em `scripts/itens.gd`; equipamento inicial e bolsa em `scripts/game_data.gd`.

Os modelos ficam em `assets/modelos/itens/`. Armaduras e roupas têm uma versão por corpo (`<id>_masculino.glb`, `<id>_feminino.glb`) e trazem o mesmo esqueleto dos humanos, então a malha vai direto para o esqueleto do personagem e dobra junto. Armas são rígidas e ficam presas ao osso da mão (o escudo, ao antebraço). São gerados por script:

```
python tools/humanos/gerar_itens.py [--so id1,id2]          # gera os .glb
python tools/humanos/previa_itens.py armas.png --armas
python tools/humanos/previa_itens.py kit.png --kit masculino peitoral_placas,elmo --vistas --pose
```

As formas ficam em `tools/humanos/itens.py`.

## Modelos

`assets/modelos/humanos/` tem os humanos base, sem equipamento, só com roupa de baixo:

| Arquivo | Altura | Triângulos |
| --- | --- | --- |
| `humano_masculino.glb` | 1,79 m | ~17,4 mil |
| `humano_feminino.glb` | 1,67 m | ~16 mil |

- Estilo semi-realista: proporções reais (envergadura ≈ altura) e musculatura leve (peitoral, dorsais, deltoides, quadríceps, panturrilhas), mais suave na mulher. Rosto com boca, lábios, nariz, maçãs, queixo, sobrancelhas e pálpebras; traços mais delicados na mulher.
- Pose T, olhando para +Z (frente padrão do glTF). O esqueleto tem 53 ossos com os nomes do perfil humanoide do Godot (`Hips`, `Spine`, `LeftUpperArm`, `LeftIndexProximal`…), incluindo 3 ossos por dedo. O retarget de animações reconhece tudo sozinho; só olhos e mandíbula ficam de fora.
- Uma malha com três superfícies: `Pele`, `Roupa` e `Olhos`. Para variar tom de pele ou cor da roupa, troque o material da superfície (`set_surface_override_material`).
- Têm UV automático, prontos para receber textura.

Os modelos são gerados por script em `tools/humanos/` (precisa de `pip install bpy scikit-image`):

```
python tools/humanos/gerar_humanos.py --refazer   # gera os .glb
python tools/humanos/previa.py previa.png         # render de conferência
python tools/humanos/previa.py orto.png --orto    # frente e lado, câmera ortográfica
python tools/humanos/previa.py maos.png --maos    # testa os ossos dos dedos (punho fechado)
python tools/humanos/previa.py vistas.png --vistas [--mulher]   # frente, lado, costas e 3/4 em pose A
```

Proporções e formas ficam em `tools/humanos/formas.py`.

## Animações

As animações dos humanos são procedurais (`scripts/corpo_humano.gd`), sem arquivos de animação:

- **Locomoção com pés plantados**: o passo é calculado pela velocidade real, com IK de duas juntas nas pernas; caminhada e corrida se misturam conforme a velocidade (pé quase sem deslizar na corrida). Quadril gira e balança, tronco inclina nas curvas, braços oscilam opostos às pernas.
- **Ataques em fases** (preparação, golpe, recuperação) para espada, arco, magia e cura; o dano/projétil sai no instante do impacto da animação, não no início.
- **Sequência de espada**: corte diagonal → corte horizontal → estocada, encadeados enquanto o combate continua (recomeça após 2,5 s sem atacar). Na investida o pé de trás fica plantado.
- **Bloqueio com escudo**: o escudo redondo dá 25% de chance de aparar golpes vindos da frente (dano × 0,25); o herói ergue o escudo e pisca em azul-claro.
- **Repouso** com respiração e olhar, **reação a dano** (tranco para trás) e **queda** ao morrer, com a arma escapando da mão e caindo deitada no chão.

Bancada de teste (renderiza quadros e mede deslize dos pés e saltos do quadril):

```
godot --path . -s res://tools/bancada/bancada_animacao.gd -- correr --itens espada_longa,escudo_redondo
```

Modos: `correr`, `andar`, `arrancar`, `parado`, `espada` (`--variante 0/1/2`), `bloqueio`, `arco`, `magia`, `cura`, `golpe`, `morte`. Opções: `--corpo feminino`, `--vel`, `--quadros`, `--lado/--frente/--tres-quartos`, `--sem-fotos`, `--saida`.

## Feras: modelos e testes

```
tools/feras/gerar_feras.py    gera assets/modelos/feras/*.glb (pip install bpy scikit-image)
tools/feras/previa_feras.py   prévia renderizada no Blender
tools/testes/teste_feras.gd   leva o grupo a cada acampamento e confere mortes, fases e saque
tools/testes/foto_feras.gd    foto das feras em cada pose (parada, andando, ataque, especial, morte)
```

```
godot --headless --path . --script res://tools/testes/teste_feras.gd
godot --headless --path . --script res://tools/testes/teste_feras.gd -- --sem-cura --so "Mãe-Teia"
```

## Mapa da floresta

Cena `scenes/floresta.tscn` (tecla `T` no jogo): floresta de 300 m × 300 m com trilhas de terra, um riacho com duas pontes, clareiras para cada chefe, rochas, troncos caídos e uma caverna ao norte (morro com túnel e câmara, onde mora o Urso Ancião). As copas e o teto da caverna ficam transparentes no "tubo" entre a câmera e o líder, para não esconder o grupo.

```
tools/floresta/gerar_modelos.py      árvores, arbustos, capim, samambaia, pedras, troncos, ponte, cogumelos
                                     -> assets/modelos/floresta/*.glb
tools/floresta/gerar_mapa.py         layout (trilhas, rio, clareiras, caverna) e posições de tudo
                                     -> assets/mapas/floresta/ (terreno.glb, agua.glb, caverna.glb, mapa.json)
tools/floresta/previa_modelos.py     prévia dos modelos no Blender
scripts/floresta.gd                  monta a cena a partir desses arquivos (herda de main.gd)
shaders/                             vegetação (vento + tubo de visão), chão (trilha/lama/folhas/pedra), água
tools/testes/teste_caminhos_floresta.gd   confere se há caminho do início até cada local
tools/testes/foto_floresta.gd             fotos do mapa (vista de cima e pontos do jogo)
```

Teclas de diagnóstico na floresta: F5 SSAO, F6 glow, F7 neblina, F8 luzes dos cogumelos, F9 shaders simples. O SSAO fica desligado: na Radeon RX 580 (Vulkan) ele deixava a tela preta com blocos.

Para mudar o mapa, edite `TRILHAS`, `RIO`, `CLAREIRAS` e `CAVERNA` em `gerar_mapa.py` e rode de novo; os inimigos de cada local ficam em `ACAMPAMENTOS`, no `floresta.gd`.

