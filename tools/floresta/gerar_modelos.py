"""Gera os modelos da floresta em assets/modelos/floresta/*.glb.

Uso:
    pip install bpy scikit-image
    python gerar_modelos.py [--so pinheiro_a,ponte]
"""
import os
import sys

import bpy
import numpy as np

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
sys.path.insert(0, os.path.join(AQUI, "..", "feras"))
import gerar_feras as G  # noqa: E402  (malha, objeto, decimar, suavizar, ativar)
import modelos_floresta as M  # noqa: E402

SAIDA = os.path.normpath(os.path.join(AQUI, "..", "..", "assets", "modelos", "floresta"))


def material(nome):
    m = bpy.data.materials.get(nome) or bpy.data.materials.new(nome)
    m.use_nodes = True
    return m


def pintar(ob, fn):
    me = ob.data
    co = np.array([v.co for v in me.vertices], dtype=np.float32)
    try:
        nz = np.array([v.normal.z for v in me.vertices], dtype=np.float32)
        c = fn(co[:, 0], co[:, 1], co[:, 2], nz)
    except TypeError:
        c = fn(co[:, 0], co[:, 1], co[:, 2])
    # guardada em sRGB (8 bits por canal no Godot): o shader converte para linear
    c = np.clip(np.asarray(c, dtype=np.float32), 0, 1)
    attr = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    rgba = np.concatenate([c, np.ones((len(c), 1), dtype=np.float32)], axis=1)
    attr.data.foreach_set("color", rgba.ravel())
    me.color_attributes.active_color = attr


def construir_sdf(nome, d):
    col = bpy.context.scene.collection
    obs = []
    for mat, prims in d["partes"].items():
        v, t = G.malha(prims, d["passo"][mat])
        ob = G.objeto(nome + "_" + mat, v, t, col)
        if d.get("suave", {}).get(mat):
            G.suavizar(ob, d["suave"][mat])
        G.decimar(ob, d["tris"][mat])
        if "chao" in d:
            for vv in ob.data.vertices:
                vv.co.z += d["chao"]
        ob.data.update()
        for p in ob.data.polygons:
            p.use_smooth = True
        ob.data.materials.append(material(mat))
        pintar(ob, d["cores"][mat])
        obs.append(ob)
        print("  %-8s %5d triângulos" % (mat, len(ob.data.polygons)))
    return obs


def construir_direto(nome, partes):
    col = bpy.context.scene.collection
    obs = []
    for mat, (V, T, C) in partes.items():
        ob = G.objeto(nome + "_" + mat, np.array(V, dtype=np.float32), np.array(T, dtype=np.int32), col)
        ob.data.materials.append(material(mat))
        cores = np.array(C, dtype=np.float32)
        pintar(ob, lambda x, y, z: cores)
        obs.append(ob)
        print("  %-8s %5d triângulos" % (mat, len(ob.data.polygons)))
    return obs


def exportar(obs, caminho):
    G.ativar(obs[0])
    for o in obs[1:]:
        o.select_set(True)
    if len(obs) > 1:
        bpy.ops.object.join()
    kw = dict(filepath=caminho, export_format="GLB", use_selection=True, export_yup=True,
              export_apply=True, export_materials="EXPORT")
    try:
        bpy.ops.export_scene.gltf(export_vertex_color="ACTIVE", **kw)
    except TypeError:
        bpy.ops.export_scene.gltf(export_colors=True, **kw)


def main():
    so = None
    if "--so" in sys.argv:
        so = sys.argv[sys.argv.index("--so") + 1].split(",")
    os.makedirs(SAIDA, exist_ok=True)
    for nome, fn in M.MODELOS.items():
        if so and nome not in so:
            continue
        print(nome)
        bpy.ops.wm.read_factory_settings(use_empty=True)
        d = fn()
        obs = construir_sdf(nome, d) if "cores" in d else construir_direto(nome, d)
        exportar(obs, os.path.join(SAIDA, nome + ".glb"))
    print("Exportado em", SAIDA)


if __name__ == "__main__":
    main()
