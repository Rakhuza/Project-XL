# Project XL

Protótipo de um RPG de ação com grupo, no estilo de **Dungeon Siege 2**, feito em **Godot 4**.

Esta versão cobre as **Fases 0 e 1** do roadmap do documento de planejamento:

- câmera isométrica que segue o líder, com rotação e zoom
- grupo de 4 heróis andando em formação
- combate em tempo real com **pausa ativa** (é possível dar ordens com o jogo pausado)
- IA dos companheiros por **regras** (SE condição ENTÃO ação)
- 3 tipos de inimigo + 1 chefe, com aggro em grupo e "coleira" para voltar ao acampamento
- navegação (pathfinding) gerada automaticamente a partir do mapa

Por enquanto tudo é feito com formas simples (cápsulas e caixas). A ideia é validar se mover e lutar com o grupo é divertido antes de investir em arte.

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
  enemy.gd             inimigo: aggro, alerta em grupo, volta para casa
  party.gd             grupo: líder, formações e ordens
  projectile.gd        flechas e magias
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
