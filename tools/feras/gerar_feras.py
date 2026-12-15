"""Gera as feras (lobo, javali, urso, cervo, aranha) como .glb para o Godot.

Uso:
    pip install bpy scikit-image
    python gerar_feras.py [pasta_de_saida] [--so lobo,urso]

Cada .glb tem uma malha com três materiais (Pelo, Detalhe, Olhos), cores por
vértice no Pelo e um esqueleto (veja formas_feras.py para os nomes dos ossos).
A fera fica de pé, olhando para -Y no Blender (+Z no Godot).
"""
import os
import sys

import bpy
import numpy as np
from skimage.measure import marching_cubes

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
import formas_feras as F  # noqa: E402


# --------------------------------------------------------------------------
# Campo -> malha
# --------------------------------------------------------------------------
def smin(a, b, k):
    if k <= 0.0:
        return np.minimum(a, b)
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
    return b + (a - b) * h - k * h * (1.0 - h)


def malha(prims, passo):
    """União suave das primitivas; cada uma só é avaliada na sua caixa."""
    lo = np.min([p.lo - p.k - 2 * passo for p in prims], axis=0)
    hi = np.max([p.hi + p.k + 2 * passo for p in prims], axis=0)
    xs = np.arange(lo[0], hi[0], passo, dtype=np.float32)
    ys = np.arange(lo[1], hi[1], passo, dtype=np.float32)
    zs = np.arange(lo[2], hi[2], passo, dtype=np.float32)
    vol = np.full((len(xs), len(ys), len(zs)), 10.0, dtype=np.float32)
    for p in prims:
        m = p.k + 2 * passo
        i0, i1 = [int(v) for v in np.clip(np.searchsorted(xs, [p.lo[0] - m, p.hi[0] + m]), 0, len(xs))]
        j0, j1 = [int(v) for v in np.clip(np.searchsorted(ys, [p.lo[1] - m, p.hi[1] + m]), 0, len(ys))]
        k0, k1 = [int(v) for v in np.clip(np.searchsorted(zs, [p.lo[2] - m, p.hi[2] + m]), 0, len(zs))]
        X = xs[i0:i1, None, None]
        Y = ys[None, j0:j1, None]
        Z = zs[None, None, k0:k1]
        v = p(X, Y, Z)
        vol[i0:i1, j0:j1, k0:k1] = smin(vol[i0:i1, j0:j1, k0:k1], v, p.k)
    # nada abaixo do chão: corta as patas em z = 0 (sola plana)
    vol = np.maximum(vol, (-zs)[None, None, :])
    v, t, _, _ = marching_cubes(vol, 0.0, spacing=(passo, passo, passo))
    return (v + lo).astype(np.float32), t.astype(np.int32)


def objeto(nome, v, t, colecao):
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


def decimar(ob, alvo):
    if len(ob.data.polygons) <= alvo:
        return
    ativar(ob)
    mod = ob.modifiers.new("dec", "DECIMATE")
    mod.use_collapse_triangulate = True
    mod.ratio = alvo / len(ob.data.polygons)
    bpy.ops.object.modifier_apply(modifier=mod.name)


def suavizar(ob, passadas=2):
    ativar(ob)
    mod = ob.modifiers.new("suave", "SMOOTH")
    mod.factor = 0.4
    mod.iterations = passadas
    bpy.ops.object.modifier_apply(modifier=mod.name)


def material(nome, cor, rug=0.8):
    m = bpy.data.materials.new(nome)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*cor, 1.0)
    bsdf.inputs["Roughness"].default_value = rug
    m.diffuse_color = (*cor, 1.0)
    return m


# --------------------------------------------------------------------------
# Esqueleto e pesos
# --------------------------------------------------------------------------
def esqueleto(nome, ossos, colecao):
    arm = bpy.data.armatures.new(nome + "_esqueleto")
    ob = bpy.data.objects.new(nome, arm)
    colecao.objects.link(ob)
    ativar(ob)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.edit_bones
    root = eb.new("Root")
    root.head = (0, 0, 0)
    root.tail = (0, 0, 0.15)
    for osso, a, b, pai in ossos:
        e = eb.new(osso)
        e.head = F.P(*a)
        e.tail = F.P(*b)
        e.parent = eb[pai]
    bpy.ops.object.mode_set(mode="OBJECT")
    return ob


def pesos(ob, prims, tau, rigido=False):
    """Cada vértice puxa os ossos das primitivas mais próximas da superfície."""
    co = np.array([v.co for v in ob.data.vertices], dtype=np.float32)
    x, y, z = co[:, 0], co[:, 1], co[:, 2]
    d = np.stack([p(x, y, z) for p in prims], axis=1)
    nomes = sorted({p.osso for p in prims})
    col = {n: i for i, n in enumerate(nomes)}
    if rigido:
        W = np.zeros((len(co), len(nomes)), dtype=np.float32)
        W[np.arange(len(co)), [col[prims[i].osso] for i in np.argmin(d, axis=1)]] = 1.0
    else:
        dm = d.min(axis=1, keepdims=True)
        e = np.exp(-(d - dm) / tau)
        W = np.zeros((len(co), len(nomes)), dtype=np.float32)
        for i, p in enumerate(prims):
            W[:, col[p.osso]] += e[:, i]
        # fica com os 4 maiores
        corte = -np.sort(-W, axis=1)[:, min(3, W.shape[1] - 1)][:, None]
        W = np.where(W >= corte, W, 0.0)
        W = np.where(W > 0.02 * W.max(axis=1, keepdims=True), W, 0.0)
        W /= W.sum(axis=1, keepdims=True)
    for n, j in col.items():
        g = ob.vertex_groups.get(n) or ob.vertex_groups.new(name=n)
        idx = np.nonzero(W[:, j] > 0)[0]
        for w in np.unique(np.round(W[idx, j], 3)):
            sel = idx[np.round(W[idx, j], 3) == w]
            g.add(sel.tolist(), float(w), "REPLACE")


def cores_vertice(ob, fn):
    me = ob.data
    co = np.array([v.co for v in me.vertices], dtype=np.float32)
    # Blender -> (frente, lado, cima)
    c = fn(-co[:, 1], co[:, 0], co[:, 2])
    c = np.clip(c, 0, 1) ** 2.2  # glTF guarda cor de vértice linear
    attr = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    rgba = np.concatenate([c, np.ones((len(c), 1))], axis=1).astype(np.float32)
    attr.data.foreach_set("color", rgba.ravel())
    me.color_attributes.active_color = attr


def construir(d):
    col = bpy.context.scene.collection
    partes = []
    for grupo, prims, passo, tris, mat in (
        ("Pelo", d["pelo"], d["passo"], d["tris"], material("Pelo", (0.5, 0.5, 0.5))),
        ("Detalhe", d["detalhe"], d["passo"] * 0.5, int(d["tris"] * 0.25), material("Detalhe", d["cor_detalhe"], 0.5)),
        ("Olhos", d["olhos"], 0.004, 400, material("Olhos", (0.05, 0.03, 0.02), 0.1)),
    ):
        if not prims:
            continue
        v, t = malha(prims, passo)
        ob = objeto(d["nome"] + "_" + grupo, v, t, col)
        if grupo == "Pelo":
            suavizar(ob, 3)
        decimar(ob, tris)
        for p in ob.data.polygons:
            p.use_smooth = True
        ob.data.materials.append(mat)
        pesos(ob, prims, d["tau"], rigido=(grupo != "Pelo"))
        if grupo == "Pelo":
            cores_vertice(ob, d["cor"])
        else:
            cores_vertice(ob, lambda f, l, c: np.tile(np.array([1.0, 1.0, 1.0]), (len(f), 1)))
        partes.append(ob)
        print(" ", grupo, len(ob.data.polygons), "triângulos")

    ativar(partes[0])
    for o in partes[1:]:
        o.select_set(True)
    bpy.ops.object.join()
    corpo = bpy.context.view_layer.objects.active
    corpo.name = d["nome"]
    arm = esqueleto(d["nome"] + "_armacao", d["ossos"], col)
    corpo.parent = arm
    mod = corpo.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    return arm, corpo


def exportar(arm, corpo, caminho):
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    arm.select_set(True)
    corpo.select_set(True)
    bpy.context.view_layer.objects.active = arm
    kw = dict(filepath=caminho, export_format="GLB", use_selection=True,
              export_yup=True, export_apply=False, export_skins=True,
              export_animations=False, export_materials="EXPORT")
    try:
        bpy.ops.export_scene.gltf(export_vertex_color="ACTIVE", **kw)
    except TypeError:
        bpy.ops.export_scene.gltf(export_colors=True, **kw)


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    so = None
    if "--so" in sys.argv:
        so = sys.argv[sys.argv.index("--so") + 1].split(",")
        args = [a for a in args if a != sys.argv[sys.argv.index("--so") + 1]]
    saida = os.path.abspath(args[0]) if args else os.path.normpath(
        os.path.join(AQUI, "..", "..", "assets", "modelos", "feras"))
    os.makedirs(saida, exist_ok=True)
    for fn in F.FERAS:
        d = fn()
        if so and d["nome"] not in so:
            continue
        print(d["nome"])
        bpy.ops.wm.read_factory_settings(use_empty=True)
        arm, corpo = construir(d)
        exportar(arm, corpo, os.path.join(saida, d["nome"] + ".glb"))
    print("Exportado em", saida)


if __name__ == "__main__":
    main()
