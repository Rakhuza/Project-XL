"""Gera os itens equipáveis como .glb para o Godot.

Uso:
    python gerar_itens.py [--so ID[,ID...]]

Armaduras e roupas saem em duas versões, uma para cada corpo
(assets/modelos/itens/<id>_masculino.glb e <id>_feminino.glb). Elas trazem o
mesmo esqueleto dos humanos (mesmos ossos, mesma ordem), com os pesos copiados
do corpo, então o jogo coloca a malha direto no esqueleto do personagem.

Armas saem uma vez só (assets/modelos/itens/<id>.glb): são rígidas, com a
empunhadura na origem e o eixo principal em +Y.
"""
import os
import sys

import bpy
import bmesh
import numpy as np

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
import formas  # noqa: E402
import gerar_humanos as G  # noqa: E402
import itens  # noqa: E402
import malhas  # noqa: E402

SAIDA = os.path.normpath(os.path.join(AQUI, "..", "..", "assets", "modelos", "itens"))

# nome do material: (cor em sRGB, como num seletor de cores; rugosidade; metálico; emissão)
MATERIAIS = {
    "Couro": ((0.40, 0.25, 0.14), 0.75, 0.0, None),
    "Couro escuro": ((0.17, 0.11, 0.07), 0.7, 0.0, None),
    "Metal": ((0.55, 0.50, 0.42), 0.35, 0.9, None),
    "Placa": ((0.60, 0.62, 0.66), 0.32, 0.9, None),
    "Aço": ((0.75, 0.77, 0.80), 0.22, 1.0, None),
    "Pano": ((0.55, 0.50, 0.42), 0.95, 0.0, None),
    "Faixa": ((0.72, 0.55, 0.18), 0.6, 0.3, None),
    "Madeira": ((0.36, 0.23, 0.12), 0.8, 0.0, None),
    "Madeira escura": ((0.16, 0.09, 0.06), 0.7, 0.0, None),
    "Corda": ((0.80, 0.76, 0.62), 0.9, 0.0, None),
    "Folha": ((0.20, 0.48, 0.16), 0.7, 0.0, None),
    "Cristal fogo": ((1.0, 0.45, 0.10), 0.2, 0.0, (1.0, 0.40, 0.08)),
    "Cristal natureza": ((0.35, 1.0, 0.45), 0.2, 0.0, (0.25, 0.9, 0.35)),
}


def material(nome, dois_lados=False):
    cor, rug, met, emis = MATERIAIS[nome]
    # o glTF guarda a cor base em valores lineares; converte do sRGB da tabela
    cor = tuple(c ** 2.2 for c in cor)
    if emis:
        emis = tuple(c ** 2.2 for c in emis)
    m = bpy.data.materials.new(nome)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*cor, 1.0)
    b.inputs["Roughness"].default_value = rug
    b.inputs["Metallic"].default_value = met
    if emis:
        b.inputs["Emission Color"].default_value = (*emis, 1.0)
        b.inputs["Emission Strength"].default_value = 2.0
    m.use_backface_culling = not dois_lados
    m.diffuse_color = (*cor, 1.0)
    return m


def _filtrar_enterradas(v, t, dentro):
    """Tira faces cujo centro está dentro do corpo (as "tampas" internas)."""
    c = v[t].mean(axis=1)
    keep = dentro(c[:, 0], c[:, 1], c[:, 2]) > -0.0015
    t = t[keep]
    usados = np.unique(t)
    mapa = -np.ones(len(v), np.int64)
    mapa[usados] = np.arange(len(usados))
    return v[usados], mapa[t]


def montar_item(nome, pecas, alvo_tris, s, colecao, dentro=None, dois_lados=False, espaco_arma=False):
    obs = []
    mats = {}
    for i, p in enumerate(pecas):
        caixa = p.caixa or itens.CAIXA_CORPO
        v, t = malhas.malha(p.campo, caixa=caixa, passo=p.passo)
        if dentro is not None and p.filtro:
            v, t = _filtrar_enterradas(v, t, dentro)
        if len(t) == 0:
            continue
        if espaco_arma:
            # o exportador troca os eixos (Blender Z-up -> glTF Y-up): (x, y, z) -> (x, z, -y).
            # Para o eixo +Y da arma chegar como +Y no Godot, guarda (x, -z, y).
            v = np.stack([v[:, 0], -v[:, 2], v[:, 1]], axis=1)
        ob = G.objeto_malha(f"{nome}_{i}", v * s, t, colecao)
        if p.material not in mats:
            mats[p.material] = material(p.material, dois_lados)
        ob.data.materials.append(mats[p.material])
        obs.append(ob)
    G.ativar(obs[0])
    for o in obs[1:]:
        o.select_set(True)
    bpy.ops.object.join()
    ob = obs[0]
    ob.name = nome
    ob.data.name = nome
    # limpa e reduz
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0002)
    bm.to_mesh(ob.data)
    bm.free()
    G.decimar(ob, alvo_tris)
    for p in ob.data.polygons:
        p.use_smooth = True
    return ob


def pesos_do_corpo(item, corpo):
    """Copia os pesos dos ossos do corpo para o item (vértice mais próximo)."""
    G.ativar(item)
    dt = item.modifiers.new("dt", "DATA_TRANSFER")
    dt.object = corpo
    dt.use_vert_data = True
    dt.data_types_verts = {"VGROUP_WEIGHTS"}
    dt.vert_mapping = "POLYINTERP_NEAREST"
    dt.layers_vgroup_select_src = "ALL"
    dt.layers_vgroup_select_dst = "NAME"
    bpy.ops.object.datalayout_transfer(modifier=dt.name)
    bpy.ops.object.modifier_apply(modifier=dt.name)


def pesos_rigidos(item, osso):
    g = item.vertex_groups.new(name=osso)
    g.add(list(range(len(item.data.vertices))), 1.0, "REPLACE")


def pesos_saia(item, corpo_campo, s, zt, zb):
    """Saia da túnica: longe do corpo, mistura quadril e coxas suavemente (o pano
    acompanha um pouco as pernas sem rasgar entre elas)."""
    nomes = {g.name: g.index for g in item.vertex_groups}
    for n in ("Hips", "LeftUpperLeg", "RightUpperLeg"):
        if n not in nomes:
            nomes[n] = item.vertex_groups.new(name=n).index
    co = np.array([v.co for v in item.data.vertices]) / s
    d = corpo_campo(co[:, 0], co[:, 1], co[:, 2])
    longe = np.clip((d - 0.012) / 0.025, 0, 1) * np.clip((zt - 0.05 - co[:, 2]) / 0.08, 0, 1)
    perna = 0.75 * np.clip((zt - co[:, 2]) / (zt - 0.55), 0, 1)
    lado = np.clip((co[:, 0] + 0.06) / 0.12, 0, 1)
    for i in np.nonzero(longe > 0)[0].tolist():
        v = item.data.vertices[i]
        k = longe[i]
        alvo = {"Hips": 1 - perna[i], "LeftUpperLeg": perna[i] * lado[i],
                "RightUpperLeg": perna[i] * (1 - lado[i])}
        atuais = {item.vertex_groups[g.group].name: g.weight for g in v.groups}
        todos = set(atuais) | set(alvo)
        for n in todos:
            w = (1 - k) * atuais.get(n, 0.0) + k * alvo.get(n, 0.0)
            if n not in nomes:
                nomes[n] = item.vertex_groups.new(name=n).index
            if w > 1e-4:
                item.vertex_groups[nomes[n]].add([i], w, "REPLACE")
            elif n in atuais:
                item.vertex_groups[nomes[n]].remove([i])


def finalizar_pesos(item):
    G.ativar(item)
    bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
    bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)


def exportar(objs, caminho):
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(
        filepath=caminho, export_format="GLB", use_selection=True, export_yup=True,
        export_apply=False, export_skins=True, export_animations=False, export_materials="EXPORT")


def gerar_armaduras(P, so=None):
    sexo = "feminino" if P["feminino"] else "masculino"
    s = P["escala"]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    arm, corpo = G.construir(P)
    lista, body = itens.armaduras(P)
    _, _, maos = itens._contexto(P)
    dentro = itens.uniao(body, maos["E"][0], maos["D"][0])
    col = bpy.data.collections.new("itens")
    bpy.context.scene.collection.children.link(col)
    for nome, (pecas, alvo, opc) in lista.items():
        if so and nome not in so:
            continue
        ob = montar_item(nome, pecas, alvo, s, col, dentro=dentro, dois_lados=opc.get("dois_lados", False))
        if "rigido" in opc:
            pesos_rigidos(ob, opc["rigido"])
        else:
            pesos_do_corpo(ob, corpo)
            if "saia" in opc:
                pesos_saia(ob, body, s, *opc["saia"])
        finalizar_pesos(ob)
        G.normais_ponderadas(ob)
        ob.parent = arm
        mod = ob.modifiers.new("Armature", "ARMATURE")
        mod.object = arm
        caminho = os.path.join(SAIDA, f"{nome}_{sexo}.glb")
        exportar([arm, ob], caminho)
        print(f"  {nome}_{sexo}: {len(ob.data.polygons)} triângulos")


def gerar_armas(so=None):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    col = bpy.context.scene.collection
    for nome, (pecas, alvo, caixa) in itens.armas().items():
        if so and nome not in so:
            continue
        for p in pecas:
            p.caixa = p.caixa or caixa
        ob = montar_item(nome, pecas, alvo, 1.0, col, espaco_arma=True)
        G.normais_ponderadas(ob)
        exportar([ob], os.path.join(SAIDA, f"{nome}.glb"))
        print(f"  {nome}: {len(ob.data.polygons)} triângulos")


def main():
    os.makedirs(SAIDA, exist_ok=True)
    so = None
    if "--so" in sys.argv:
        so = set(sys.argv[sys.argv.index("--so") + 1].split(","))
    gerar_armas(so)
    for P in (formas.HOMEM, formas.MULHER):
        gerar_armaduras(P, so)
    print("Itens em", SAIDA)


if __name__ == "__main__":
    main()
