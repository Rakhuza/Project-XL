"""Prévia renderizada dos modelos da floresta lado a lado.

Uso: python previa_modelos.py [saida.png] [--so pinheiro_a,carvalho_a]
"""
import math
import os
import sys

import bpy
from mathutils import Vector

AQUI = os.path.dirname(os.path.abspath(__file__))
PASTA = os.path.join(AQUI, "..", "..", "assets", "modelos", "floresta")
args = [a for a in sys.argv[1:] if not a.startswith("--")]
SO = None
if "--so" in sys.argv:
    SO = sys.argv[sys.argv.index("--so") + 1].split(",")
    args = [a for a in args if a != sys.argv[sys.argv.index("--so") + 1]]
SAIDA = args[0] if args else "/tmp/previa_floresta.png"

bpy.ops.wm.read_factory_settings(use_empty=True)
cena = bpy.context.scene
nomes = sorted(f[:-4] for f in os.listdir(PASTA) if f.endswith(".glb"))
if SO:
    nomes = [n for n in nomes if n in SO]

x = 0.0
larguras = []
for n in nomes:
    antes = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(PASTA, n + ".glb"))
    novos = [o for o in bpy.data.objects if o not in antes]
    bpy.context.view_layer.update()
    xs = [(o.matrix_world @ Vector(c)).x for o in novos if o.type == "MESH" for c in o.bound_box]
    w = max(xs) - min(xs)
    for o in novos:
        if o.parent is None:
            o.location.x += x + w / 2 - (max(xs) + min(xs)) / 2
        if o.type == "MESH":
            for m in o.data.materials:
                nt = m.node_tree
                bsdf = next(nd for nd in nt.nodes if nd.type == "BSDF_PRINCIPLED")
                cn = nt.nodes.new("ShaderNodeVertexColor")
                cn.layer_name = "Color"
                nt.links.new(cn.outputs["Color"], bsdf.inputs["Base Color"])
                if m.name.startswith("Brilho"):
                    nt.links.new(cn.outputs["Color"], bsdf.inputs["Emission Color"])
                    bsdf.inputs["Emission Strength"].default_value = 2.0
    x += w + 1.0
    larguras.append(w)

bpy.ops.mesh.primitive_plane_add(size=400, location=(x / 2, 0, 0))
chao = bpy.context.active_object
mc = bpy.data.materials.new("chao")
mc.use_nodes = True
mc.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.25, 0.32, 0.15, 1)
chao.data.materials.append(mc)
bpy.ops.object.light_add(type="SUN", rotation=(math.radians(50), 0, math.radians(-35)))
bpy.context.active_object.data.energy = 3.5
mundo = bpy.data.worlds.new("w")
cena.world = mundo
mundo.use_nodes = True
mundo.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.6, 0.68, 1)
mundo.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.8

cam_d = bpy.data.cameras.new("cam")
cam = bpy.data.objects.new("cam", cam_d)
cena.collection.objects.link(cam)
cena.camera = cam
cam_d.type = "ORTHO"
cam_d.ortho_scale = x * 1.02
cam.location = Vector((x / 2, -60, 6.5 + x * 0.04))
cam.rotation_euler = (math.radians(84), 0, 0)
cena.render.engine = "CYCLES"
cena.cycles.samples = 24
cena.render.resolution_x = 1800
cena.render.resolution_y = int(1800 * 15 / max(x, 20))
cena.render.filepath = SAIDA
bpy.ops.render.render(write_still=True)
print("salvo", SAIDA)
