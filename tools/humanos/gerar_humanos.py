"""Gera os humanos base (masculino e feminino) como .glb para o Godot.

Uso:
    pip install bpy scikit-image
    python gerar_humanos.py [pasta_de_saida] [--refazer]

Cada .glb tem uma malha com três materiais (Pele, Roupa, Olhos) e um
esqueleto com os nomes do perfil humanoide do Godot (Hips, Spine, LeftUpperArm...),
então o retarget de animações no Godot reconhece os ossos sozinho.
O personagem fica em pose T, com 1,80 m (homem) e 1,68 m (mulher).
"""
import os
import sys

import bpy
import bmesh
import numpy as np
from mathutils import Vector

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
import formas  # noqa: E402
import malhas  # noqa: E402

TMP = os.environ.get("HUMANOS_TMP", "/tmp/humanos")
QUADS_CORPO = 6000
TRIS_MAO = 2400

CORES = {
    "humano_masculino": dict(pele=(0.78, 0.56, 0.42), roupa=(0.70, 0.64, 0.52)),
    "humano_feminino": dict(pele=(0.84, 0.63, 0.50), roupa=(0.70, 0.64, 0.52)),
}

# osso: (junta inicial, junta final, pai)
OSSOS = [
    ("Hips", "quadril", "coluna", "Root"),
    ("Spine", "coluna", "peito", "Hips"),
    ("Chest", "peito", "peito_sup", "Spine"),
    ("UpperChest", "peito_sup", "pescoco", "Chest"),
    ("Neck", "pescoco", "cabeca", "UpperChest"),
    ("Head", "cabeca", "topo", "Neck"),
]
for _lado, _s in (("Left", "E"), ("Right", "D")):
    OSSOS += [
        (_lado + "Shoulder", "clavicula" + _s, "ombro" + _s, "UpperChest"),
        (_lado + "UpperArm", "ombro" + _s, "cotovelo" + _s, _lado + "Shoulder"),
        (_lado + "LowerArm", "cotovelo" + _s, "pulso" + _s, _lado + "UpperArm"),
        (_lado + "Hand", "pulso" + _s, "mao_fim" + _s, _lado + "LowerArm"),
        (_lado + "UpperLeg", "coxa" + _s, "joelho" + _s, "Hips"),
        (_lado + "LowerLeg", "joelho" + _s, "tornozelo" + _s, _lado + "UpperLeg"),
        (_lado + "Foot", "tornozelo" + _s, "pe" + _s, _lado + "LowerLeg"),
        (_lado + "Toes", "pe" + _s, "dedos" + _s, _lado + "Foot"),
    ]


SEGMENTOS = {"Thumb": ("Metacarpal", "Proximal", "Distal")}
for _d in ("Index", "Middle", "Ring", "Little"):
    SEGMENTOS[_d] = ("Proximal", "Intermediate", "Distal")


def ossos_dedos(P, s):
    """[(nome, cabeça, ponta, pai, lado, dedo)] já na escala do personagem."""
    lista = []
    for lado, nome_lado in (("E", "Left"), ("D", "Right")):
        for dedo, (pts, _) in formas.dedos(P, lado).items():
            pai = nome_lado + "Hand"
            for i, seg in enumerate(SEGMENTOS[dedo]):
                nome = nome_lado + dedo + seg
                lista.append((nome, tuple(c * s for c in pts[i]), tuple(c * s for c in pts[i + 1]),
                              pai, nome_lado, dedo))
                pai = nome
    return lista


# --------------------------------------------------------------------------
# Utilidades do Blender
# --------------------------------------------------------------------------
def material(nome, cor, rugosidade):
    m = bpy.data.materials.new(nome)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*cor, 1.0)
    bsdf.inputs["Roughness"].default_value = rugosidade
    m.diffuse_color = (*cor, 1.0)
    return m


def objeto_malha(nome, v, t, colecao):
    me = bpy.data.meshes.new(nome)
    me.from_pydata(v.tolist(), [], t.tolist())
    me.validate()
    ob = bpy.data.objects.new(nome, me)
    colecao.objects.link(ob)
    return ob


def ativar(ob):
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)


def decimar(ob, alvo, proteger_acima=None, proteger_maos=9.0):
    """Reduz para ~alvo triângulos. Com proteger_acima (altura em metros), a
    cabeça perde bem menos detalhe que o resto do corpo."""
    n = len(ob.data.polygons)
    if n <= alvo:
        return
    ativar(ob)
    mod = ob.modifiers.new("dec", "DECIMATE")
    mod.use_collapse_triangulate = True
    if proteger_acima is not None:
        g = ob.vertex_groups.new(name="_decimar")
        co = np.array([v.co for v in ob.data.vertices])
        cabeca = np.clip((co[:, 2] - proteger_acima) / 0.06 + 0.5, 0.0, 1.0)
        maos = np.clip((np.abs(co[:, 0]) - proteger_maos) / 0.06 + 0.5, 0.0, 1.0)
        pesos = np.round(1.0 - 0.6 * np.maximum(cabeca, maos), 2)
        for peso in np.unique(pesos):
            g.add(np.nonzero(pesos == peso)[0].tolist(), float(peso), "REPLACE")
        mod.vertex_group = g.name
        mod.vertex_group_factor = 10.0
    # o grupo de vértices muda quanto sobra; ajusta a razão até chegar perto do alvo
    lo, hi = 0.0, 1.0
    for _ in range(14):
        mod.ratio = (lo + hi) / 2
        dg = bpy.context.evaluated_depsgraph_get()
        tris = len(ob.evaluated_get(dg).data.polygons)
        if tris > alvo:
            hi = mod.ratio
        else:
            lo = mod.ratio
    mod.ratio = lo
    bpy.ops.object.modifier_apply(modifier=mod.name)
    g = ob.vertex_groups.get("_decimar")
    if g:
        ob.vertex_groups.remove(g)


def retopologia(ob, quads, rosto=(), escala=1.0, alvo_cabeca=None, z_cabeca=1.475):
    """Malha em quads uniforme (QuadriFlow), boa para deformar com o esqueleto."""
    alvo = ob.copy()
    alvo.data = ob.data.copy()
    bpy.context.scene.collection.objects.link(alvo)
    ativar(ob)
    # A checagem de entrada do QuadriFlow recusa algumas malhas por detalhes
    # mínimos; tenta alguns pré-processamentos até um passar.
    for tipo, valor in (("DECIMATE", 0.3), ("VOXEL", 0.006), ("VOXEL", 0.008),
                        ("DECIMATE", 0.2), ("VOXEL", 0.01)):
        ob.data = alvo.data.copy()
        if tipo == "DECIMATE":
            mod = ob.modifiers.new("pre", "DECIMATE")
            mod.ratio = valor
        else:
            mod = ob.modifiers.new("pre", "REMESH")
            mod.mode = "VOXEL"
            mod.voxel_size = valor
        bpy.ops.object.modifier_apply(modifier=mod.name)
        # o QuadriFlow recusa arestas com menos de 0,1 mm
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0003)
        bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=0.0003)
        bm.to_mesh(ob.data)
        bm.free()
        r = bpy.ops.object.quadriflow_remesh(
            target_faces=quads, use_mesh_symmetry=False, use_preserve_sharp=False,
            use_preserve_boundary=False, smooth_normals=False, mode="FACES", seed=0)
        if "FINISHED" in r:
            print("  retopologia:", tipo, valor)
            break
    else:
        raise RuntimeError("QuadriFlow falhou em " + ob.name)
    # mais densidade na cabeça e no rosto, onde ficam os detalhes pequenos
    for filtro in rosto:
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        faces = [f for f in bm.faces if filtro(f.calc_center_median())]
        edges = list({e for f in faces for e in f.edges})
        bmesh.ops.subdivide_edges(bm, edges=edges, cuts=1, use_grid_fill=True,
                                  quad_corner_type="INNER_VERT")
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
        bm.to_mesh(ob.data)
        bm.free()
    # devolve os detalhes da superfície original
    sw = ob.modifiers.new("sw", "SHRINKWRAP")
    sw.target = alvo
    sw.wrap_method = "NEAREST_SURFACEPOINT"
    bpy.ops.object.modifier_apply(modifier=sw.name)
    bpy.data.objects.remove(alvo)
    if alvo_cabeca is not None:
        # a cabeça projeta numa malha bem mais fina (detalhes de milímetros do rosto)
        co = np.array([v.co for v in ob.data.vertices]) / escala
        z, ax = co[:, 2], np.abs(co[:, 0])
        # só pescoço e cabeça (os ombros ficam fora, mesmo na mesma altura)
        peso = np.clip((z - z_cabeca) / 0.04, 0.0, 1.0) * np.clip((0.10 - ax) / 0.02, 0.0, 1.0)
        g = ob.vertex_groups.new(name="_cabeca")
        for p in np.unique(np.round(peso[peso > 0], 2)):
            g.add(np.nonzero(np.abs(np.round(peso, 2) - p) < 1e-9)[0].tolist(), float(p), "REPLACE")
        # relaxar e reprojetar: alisa a malha da cabeça e projeta de novo, algumas
        # vezes, para os vértices não se amontoarem nas concavidades (boca, narinas)
        cab = np.nonzero(peso > 0)[0]
        for i in range(6):
            if i > 0:
                bm = bmesh.new()
                bm.from_mesh(ob.data)
                bm.verts.ensure_lookup_table()
                bmesh.ops.smooth_vert(bm, verts=[bm.verts[j] for j in cab], factor=0.6,
                                      use_axis_x=True, use_axis_y=True, use_axis_z=True)
                bm.to_mesh(ob.data)
                bm.free()
            sw = ob.modifiers.new("swc", "SHRINKWRAP")
            sw.target = alvo_cabeca
            sw.wrap_method = "NEAREST_SURFACEPOINT"
            sw.vertex_group = "_cabeca"
            bpy.ops.object.modifier_apply(modifier=sw.name)
        ob.vertex_groups.remove(ob.vertex_groups["_cabeca"])
    desfazer_dobras(ob, ignorar=lambda c: c.z > 1.50 * escala and abs(c.x) < 0.09 * escala)
    alisar_zona(ob, lambda c: abs(c.x) < 0.075 * escala and 0.71 * escala < c.z < 0.93 * escala)


def alisar_zona(ob, dentro, passadas=8):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    verts = [v for v in bm.verts if dentro(v.co)]
    for _ in range(passadas):
        bmesh.ops.smooth_vert(bm, verts=verts, factor=0.5,
                              use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bm.to_mesh(ob.data)
    bm.free()


def desfazer_dobras(ob, max_iter=20, ignorar=None):
    """Alisa vértices onde faces vizinhas viraram uma contra a outra (projeção em cantos côncavos)."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    for i in range(max_iter):
        bm.normal_update()
        ruins = set()
        for e in bm.edges:
            if len(e.link_faces) == 2 and e.link_faces[0].normal.dot(e.link_faces[1].normal) < 0.2:
                if ignorar is not None and ignorar(e.verts[0].co):
                    continue
                for v in e.verts:
                    ruins.add(v)
                    ruins.update(o for le in v.link_edges for o in le.verts)
        if not ruins:
            break
        bmesh.ops.smooth_vert(bm, verts=list(ruins), factor=0.6,
                              use_axis_x=True, use_axis_y=True, use_axis_z=True)
    print("  dobras alisadas em", i, "passadas")
    bm.to_mesh(ob.data)
    bm.free()


def cortar_bordas_roupa(ob, P, s):
    """Corta laços de arestas exatamente nas bordas da roupa de baixo."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)

    def corte(co, no, filtro):
        geom = [f for f in bm.faces if filtro(f.calc_center_median() / s)]
        if not geom:
            return
        verts = {v for f in geom for v in f.verts}
        edges = {e for f in geom for e in f.edges}
        bmesh.ops.bisect_plane(bm, geom=list(verts) + list(edges) + geom,
                               plane_co=Vector(co) * s, plane_no=Vector(no), dist=1e-5)

    tudo = lambda c: True  # noqa: E731
    for co, no, filtro in formas.cortes_roupa(P):
        corte(co, no, filtro or tudo)
    # bisect cria n-gons; triangula só os que passaram de 4 lados
    ngons = [f for f in bm.faces if len(f.verts) > 4]
    bmesh.ops.triangulate(bm, faces=ngons)
    bm.to_mesh(ob.data)
    bm.free()


def relevo_roupa(ob, mm=2.5):
    """Empurra o tecido um pouco para fora; a borda fica no lugar (vira bainha)."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    roupa = {v for f in bm.faces if f.material_index == 1 for v in f.verts}
    pele = {v for f in bm.faces if f.material_index != 1 for v in f.verts}
    for v in roupa - pele:
        v.co += v.normal * (mm / 1000.0)
    bm.to_mesh(ob.data)
    bm.free()


def classificar_roupa(ob, regiao, s):
    """Material 1 (Roupa) nas faces com todos os vértices dentro da região.
    Os cortes deixam vértices exatamente na borda, então a borda fica limpa."""
    me = ob.data
    co = np.array([v.co for v in me.vertices], dtype=np.float32) / s
    dentro = regiao(co[:, 0], co[:, 1], co[:, 2]) <= 2e-4
    roupa = np.array([all(dentro[i] for i in p.vertices) for p in me.polygons])
    me.polygons.foreach_set("material_index", roupa.astype(np.int32))


def J_mao(P, s):
    J = formas.juntas(P)
    return {l: (np.array(J["cotovelo" + l]) * s, np.array(J["pulso" + l]) * s) for l in "ED"}


def soldar_maos(ob, juntas_mao):
    """Corta o antebraço do corpo e o "cabo" da malha da mão perto do pulso e
    liga as duas bordas com uma faixa de faces: a mão vira parte da mesma malha."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    parte = bm.verts.layers.int.get("parte")
    for codigo, l in ((1, "E"), (2, "D")):
        cot, pul = juntas_mao[l]
        u = (pul - cot) / np.linalg.norm(pul - cot)
        U = Vector(u)
        comp = float(np.linalg.norm(pul - cot))
        corte_corpo = Vector(pul - u * 0.030 * comp / 0.26)
        corte_mao = Vector(pul - u * 0.017 * comp / 0.26)

        def da(f, c):
            return all(v[parte] == c for v in f.verts)

        def cortar(c, ponto, manter_antes):
            perto = [f for f in bm.faces if da(f, c) and abs((f.calc_center_median() - ponto).dot(U)) < 0.05]
            geom = list({v for f in perto for v in f.verts}) + list({e for f in perto for e in f.edges}) + perto
            bmesh.ops.bisect_plane(bm, geom=geom, plane_co=ponto, plane_no=U, dist=1e-6)
            fora = [f for f in bm.faces if da(f, c) and
                    ((f.calc_center_median() - ponto).dot(U) > 0) == manter_antes]
            # só o que está do lado do braço certo (o outro braço fica longe no eixo do braço)
            fora = [f for f in fora if (f.calc_center_median() - ponto).length < 0.30]
            bmesh.ops.delete(bm, geom=fora, context="FACES")

        cortar(0, corte_corpo, True)
        cortar(codigo, corte_mao, False)
        bordas = [e for e in bm.edges if e.is_boundary and
                  min(abs((v.co - corte_corpo).dot(U)) for v in e.verts) < 0.003 or
                  (e.is_boundary and min(abs((v.co - corte_mao).dot(U)) for v in e.verts) < 0.003
                   and (e.verts[0].co - corte_mao).length < 0.08)]
        bordas = [e for e in bordas if (e.verts[0].co - corte_corpo).length < 0.08]
        bmesh.ops.bridge_loops(bm, edges=bordas)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    bm.to_mesh(ob.data)
    bm.free()


def normais_para_fora(ob):
    """Garante as faces viradas para fora (volume positivo). Com faces invertidas,
    o motor do jogo esconde a superfície da frente e mostra o lado de dentro."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    vol = sum(f.verts[0].co.dot(f.verts[1].co.cross(f.verts[2].co)) for f in bm.faces) / 6.0
    bm.free()
    if vol < 0:
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
        bm.to_mesh(ob.data)
        bm.free()
        print("  faces invertidas para fora (volume era negativo)")


def normais_ponderadas(ob):
    """Normais ponderadas pela área: triângulos finos (dos cortes) não sujam o sombreamento."""
    ativar(ob)
    mod = ob.modifiers.new("wn", "WEIGHTED_NORMAL")
    mod.mode = "FACE_AREA"
    mod.weight = 50
    bpy.ops.object.modifier_apply(modifier=mod.name)


# --------------------------------------------------------------------------
# Esqueleto e pesos
# --------------------------------------------------------------------------
def criar_esqueleto(nome, J, colecao, dedos=()):
    arm = bpy.data.armatures.new(nome + "_esqueleto")
    ob = bpy.data.objects.new(nome, arm)
    colecao.objects.link(ob)
    ativar(ob)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.edit_bones
    root = eb.new("Root")
    root.head = (0, 0, 0)
    root.tail = (0, 0.15, 0)
    for osso, a, b, pai in OSSOS:
        e = eb.new(osso)
        e.head = J[a]
        e.tail = J[b]
        e.parent = eb[pai]
        if pai != "Root" and (Vector(eb[pai].tail) - Vector(J[a])).length < 1e-4:
            e.use_connect = True
    for osso, cab, ponta, pai, _, _ in dedos:
        e = eb.new(osso)
        e.head = cab
        e.tail = ponta
        e.parent = eb[pai]
        if not pai.endswith("Hand"):
            e.use_connect = True
    nomes_dedos = {d[0] for d in dedos}
    for e in eb:
        if e.name in nomes_dedos and "Thumb" in e.name:
            # polegar: dobra na direção da palma
            e.align_roll(Vector((0, 0.6, 1)))
        elif any(k in e.name for k in ("Arm", "Hand", "Shoulder")) or e.name in nomes_dedos:
            e.align_roll(Vector((0, 0, 1)))
        elif e.name != "Root":
            e.align_roll(Vector((0, -1, 0)))
    bpy.ops.object.mode_set(mode="OBJECT")
    return ob


def _ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def _dist_segmento(v, A, B):
    AB = B - A
    t = np.clip(((v - A) @ AB) / (AB @ AB), 0, 1)
    return np.linalg.norm(v - (A + t[:, None] * AB), axis=1)


def pesos_mao(v, J, s, lado, dedos):
    """Pesos da malha da mão: cada vértice só ouve o dedo mais próximo,
    para um dedo não puxar o vizinho."""
    sufixo = "E" if lado == "Left" else "D"
    nomes = [lado + "LowerArm", lado + "Hand"]
    segs = [(J["cotovelo" + sufixo], J["pulso" + sufixo]), (J["pulso" + sufixo], J["mao_fim" + sufixo])]
    dono = [None, None]
    for nome, cab, ponta, _, l, dedo in dedos:
        if l == lado:
            nomes.append(nome)
            segs.append((cab, ponta))
            dono.append(dedo)
    D = np.stack([_dist_segmento(v, np.array(a) / s, np.array(b) / s) for a, b in segs], axis=1)
    lista_dedos = sorted({d for d in dono if d})
    dmin = np.stack([D[:, [i for i, d in enumerate(dono) if d == dd]].min(axis=1) for dd in lista_dedos], axis=1)
    perto = np.array(lista_dedos)[dmin.argmin(axis=1)]
    W = 1.0 / (D + 0.002) ** 6
    for i, d in enumerate(dono):
        if d:
            W[:, i] *= (perto == d)
    return nomes, W


def calcular_pesos(ob, J, s, olhos_idx, partes=None, dedos=()):
    """Pesos por distância aos ossos, com máscaras por região do corpo.

    Funciona bem para um boneco em pose T e é previsível (o bone heat do
    Blender falha em malhas decimadas).
    """
    v = np.array([p.co for p in ob.data.vertices], dtype=np.float64) / s
    x, z = v[:, 0], v[:, 2]
    ax = np.abs(x)
    Js = {k: np.array(p) / s for k, p in J.items()}

    lado_esq = _ss(-0.015, 0.015, x)
    lado_dir = 1.0 - lado_esq
    braco = _ss(1.25, 1.32, z)              # altura dos braços
    pernas = 1.0 - _ss(0.93, 1.03, z)       # abaixo do quadril
    # transição tronco→braço: no alto do ombro começa cedo; na axila, mais para fora
    az = Js["ombroE"][2]
    alto = _ss(az - 0.07, az - 0.01, z)
    x0 = 0.17 - 0.05 * alto
    fora_tronco = np.clip((ax - x0) / 0.07, 0, 1) ** 2 * (3 - 2 * np.clip((ax - x0) / 0.07, 0, 1)) * braco

    nomes, W = [], []
    for osso, a, b, _ in OSSOS:
        A, B = Js[a], Js[b]
        AB = B - A
        t = np.clip(((v - A) @ AB) / (AB @ AB), 0, 1)
        d = np.linalg.norm(v - (A + t[:, None] * AB), axis=1)
        w = 1.0 / (d + 0.012) ** 4

        lado = lado_esq if osso.startswith("Left") else lado_dir if osso.startswith("Right") else 1.0
        w = w * lado
        if "Shoulder" in osso:
            w *= braco * _ss(0.03, 0.10, ax)
        elif "UpperArm" in osso:
            t = np.clip((ax - (x0 - 0.03)) / 0.07, 0, 1)
            w *= braco * t * t * (3 - 2 * t)
        elif "LowerArm" in osso or "Hand" in osso:
            w *= braco * _ss(0.30, 0.40, ax)
        elif any(k in osso for k in ("Leg", "Foot", "Toes")):
            w *= pernas
        else:  # tronco, pescoço e cabeça
            w *= 1.0 - fora_tronco
            if osso in ("Spine", "Chest", "UpperChest"):
                w *= _ss(0.82, 0.95, z)
            if osso == "Neck":
                w *= _ss(1.36, 1.44, z)
            if osso == "Head":
                w *= _ss(1.50, 1.58, z)
        nomes.append(osso)
        W.append(w)
    W = np.stack(W, axis=1)
    # mãos: pesos próprios, por dedo
    if partes is not None and dedos:
        W[partes > 0] *= np.array([("Hand" in n) or ("LowerArm" in n) for n in nomes], float)
        extras = [d[0] for d in dedos]
        W = np.concatenate([W, np.zeros((len(W), len(extras)))], axis=1)
        todos = nomes + extras
        for codigo, lado in ((1, "Left"), (2, "Right")):
            idx = np.nonzero(partes == codigo)[0]
            if len(idx) == 0:
                continue
            nm, Wm = pesos_mao(v[idx], J, s, lado, dedos)
            W[idx] = 0.0
            for j, n in enumerate(nm):
                W[idx, todos.index(n)] = Wm[:, j]
        nomes = todos
    # 4 ossos por vértice, normalizado
    corte = np.sort(W, axis=1)[:, -4][:, None]
    W = np.where(W >= corte, W, 0.0)
    W[olhos_idx] = 0.0
    W[olhos_idx, nomes.index("Head")] = 1.0
    W /= W.sum(axis=1, keepdims=True)

    for j, osso in enumerate(nomes):
        g = ob.vertex_groups.new(name=osso)
        col = W[:, j]
        for peso in np.unique(np.round(col[col > 0.002], 3)):
            idx = np.nonzero(np.abs(np.round(col, 3) - peso) < 1e-9)[0]
            g.add(idx.tolist(), float(peso), "REPLACE")


# --------------------------------------------------------------------------
# Montagem
# --------------------------------------------------------------------------
def gerar_malhas(P):
    cam = os.path.join(TMP, P["nome"] + ".npz")
    if os.path.exists(cam) and "--refazer" not in sys.argv:
        return cam
    vestido, body = formas.corpo_vestido(P)
    v, t = malhas.malha(vestido)
    ev, et = malhas.malha(formas.olhos(P), filtro=lambda x, y, z: vestido(x, y, z) + 0.0005,
                          caixa=((-0.06, -0.14, 1.64), (0.06, -0.06, 1.72)), passo=0.001)
    cv, ct = malhas.malha(vestido, caixa=((-0.115, -0.16, 1.46), (0.115, 0.15, 1.81)), passo=0.0015)
    maos = {}
    for lado in ("E", "D"):
        w = np.array(formas.juntas(P)["pulso" + lado])
        sx = 1.0 if lado == "E" else -1.0
        xa, xb = sorted((w[0] - sx * 0.08, w[0] + sx * 0.24))
        caixa = ((xa, -0.11, w[2] - 0.06), (xb, 0.08, w[2] + 0.05))
        maos["m%sv" % lado], maos["m%st" % lado] = malhas.malha(formas.mao(P, lado), caixa=caixa, passo=0.0012)
    np.savez(cam, v=v, t=t, ev=ev, et=et, cv=cv, ct=ct, **maos)
    return cam


def construir(P):
    nome = P["nome"]
    s = P["escala"]
    dados = np.load(gerar_malhas(P))
    col = bpy.data.collections.new(nome)
    bpy.context.scene.collection.children.link(col)

    corpo = objeto_malha(nome + "_malha", dados["v"] * s, dados["t"], col)
    olhos = objeto_malha(nome + "_olhos", dados["ev"] * s, dados["et"], col)
    maos = [objeto_malha(nome + "_mao" + l, dados["m%sv" % l] * s, dados["m%st" % l], col) for l in "ED"]
    alvo_cab = objeto_malha(nome + "_cabeca_fina", dados["cv"] * s, dados["ct"], col)
    retopologia(corpo, QUADS_CORPO, escala=s, alvo_cabeca=alvo_cab, rosto=(
        lambda c: c.z > 1.55 * s,
        lambda c: c.z > 1.585 * s and c.z < 1.73 * s and c.y < -0.06 * s,
        # boca, nariz e olhos
        lambda c: 1.585 * s < c.z < 1.712 * s and abs(c.x) < 0.056 * s and c.y < -0.074 * s,
        lambda c: c.z < 0.13 * s,   # pés
        # frente do tronco (abdômen e peitoral)
        lambda c: 1.02 * s < c.z < 1.38 * s and c.y < -0.03 * s and abs(c.x) < 0.15 * s,
    ))
    bpy.data.objects.remove(alvo_cab)
    cortar_bordas_roupa(corpo, P, s)
    decimar(olhos, 300)
    for m in maos:
        decimar(m, TRIS_MAO)

    cores = CORES[nome]
    m_pele = material("Pele", cores["pele"], 0.6)
    m_roupa = material("Roupa", cores["roupa"], 0.9)
    m_olhos = material("Olhos", (0.05, 0.04, 0.035), 0.3)
    for m in (m_pele, m_roupa, m_olhos):
        for ob in [corpo, olhos] + maos:
            ob.data.materials.append(m)
    classificar_roupa(corpo, formas.regiao_roupa(P), s)
    relevo_roupa(corpo)
    olhos.data.polygons.foreach_set("material_index", np.full(len(olhos.data.polygons), 2, np.int32))

    # marca de onde veio cada vértice antes de juntar tudo
    for ob, codigo in ((corpo, 0), (maos[0], 1), (maos[1], 2), (olhos, 3)):
        at = ob.data.attributes.new("parte", "INT", "POINT")
        at.data.foreach_set("value", np.full(len(ob.data.vertices), codigo, np.int32))
    ativar(corpo)
    for ob in [olhos] + maos:
        ob.select_set(True)
    bpy.ops.object.join()
    soldar_maos(corpo, J_mao(P, s))
    partes = np.zeros(len(corpo.data.vertices), np.int32)
    corpo.data.attributes["parte"].data.foreach_get("value", partes)
    corpo.data.attributes.remove(corpo.data.attributes["parte"])
    olhos_idx = np.nonzero(partes == 3)[0]
    for p in corpo.data.polygons:
        p.use_smooth = True

    J = {k: tuple(c * s for c in v) for k, v in formas.juntas(P).items()}
    dedos = ossos_dedos(P, s)
    arm = criar_esqueleto(nome, J, col, dedos)
    calcular_pesos(corpo, J, s, olhos_idx, partes, dedos)
    normais_para_fora(corpo)
    normais_ponderadas(corpo)
    corpo.parent = arm
    mod = corpo.modifiers.new("Armature", "ARMATURE")
    mod.object = arm

    ativar(corpo)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.01)
    bpy.ops.object.mode_set(mode="OBJECT")

    print(nome, "triângulos:", len(corpo.data.polygons), "vértices:", len(corpo.data.vertices))
    return arm, corpo


def exportar(arm, corpo, caminho):
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    arm.select_set(True)
    corpo.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.export_scene.gltf(
        filepath=caminho, export_format="GLB", use_selection=True,
        export_yup=True, export_apply=False, export_skins=True,
        export_animations=False, export_materials="EXPORT",
    )


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    saida = os.path.abspath(args[0]) if args else os.path.normpath(
        os.path.join(AQUI, "..", "..", "assets", "modelos", "humanos"))
    os.makedirs(saida, exist_ok=True)
    os.makedirs(TMP, exist_ok=True)

    for P in (formas.HOMEM, formas.MULHER):
        bpy.ops.wm.read_factory_settings(use_empty=True)  # cena limpa: materiais sem ".001"
        arm, corpo = construir(P)
        exportar(arm, corpo, os.path.join(saida, P["nome"] + ".glb"))
    print("Exportado em", saida)


if __name__ == "__main__":
    main()
