"""Renderiza uma prévia das feras (.glb) para conferir forma, cores e pesos.

Uso:
    python previa_feras.py [saida.png] [--posar] [--so lobo,urso] [--lado]
"""
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

AQUI = os.path.dirname(os.path.abspath(__file__))
PASTA = os.path.join(AQUI, "..", "..", "assets", "modelos", "feras")
args = [a for a in sys.argv[1:] if not a.startswith("--")]
SO = None
if "--so" in sys.argv:
    SO = sys.argv[sys.argv.index("--so") + 1].split(",")
    args = [a for a in args if a != sys.argv[sys.argv.index("--so") + 1]]
SAIDA = args[0] if args else "/tmp/previa_feras.png"
POSAR = "--posar" in sys.argv
LADO = "--lado" in sys.argv

bpy.ops.wm.read_factory_settings(use_empty=True)
cena = bpy.context.scene


def importar(nome, x):
    antes = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(PASTA, nome + ".glb"))
    novos = [o for o in bpy.data.objects if o not in antes]
    for o in novos:
        if o.parent is None:
            o.location.x += x
            o.rotation_mode = "XYZ"
            o.rotation_euler.z += math.radians(90 if LADO else -35)
    for o in novos:
        if o.type == "MESH":
            for m in o.data.materials:
                usar_cor_vertice(m)
    bpy.context.view_layer.update()
    return next(o for o in novos if o.type == "ARMATURE")


def usar_cor_vertice(m):
    if not m.name.startswith("Pelo"):
        return
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    cn = nt.nodes.new("ShaderNodeVertexColor")
    cn.layer_name = "Color"
    nt.links.new(cn.outputs["Color"], bsdf.inputs["Base Color"])


def girar(arm, osso, eixo, graus):
    pb = arm.pose.bones.get(osso)
    if pb is None:
        return
    mw = arm.matrix_world @ pb.matrix
    cab = mw.translation.copy()
    R = Matrix.Translation(cab) @ Matrix.Rotation(math.radians(graus), 4, eixo) @ Matrix.Translation(-cab)
    pb.matrix = arm.matrix_world.inverted() @ (R @ mw)
    bpy.context.view_layer.update()


def pose(arm):
    # glTF importado: frente da fera = +Y do Blender (Godot +Z). Eixo lateral = X.
    X = Vector((1, 0, 0))
    girar(arm, "FrontLeftUpper", X, 35)
    girar(arm, "FrontLeftLower", X, -60)
    girar(arm, "HindRightUpper", X, -30)
    girar(arm, "Neck", X, -25)
    girar(arm, "Jaw", X, 25)
    girar(arm, "Tail1", Vector((0, 0, 1)), 30)
    girar(arm, "LegLeft1A", X, 30)
    girar(arm, "LegLeft1B", X, 30)
    girar(arm, "FangLeft", X, 30)


nomes = ["lobo", "javali", "urso", "cervo", "aranha"]
if SO:
    nomes = [n for n in nomes if n in SO]
x = -2.6 * (len(nomes) - 1) / 2
for n in nomes:
    a = importar(n, x)
    if POSAR:
        pose(a)
    x += 2.6

bpy.ops.mesh.primitive_plane_add(size=40)
chao = bpy.context.active_object
mc = bpy.data.materials.new("chao")
mc.use_nodes = True
mc.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.32, 0.36, 0.28, 1)
chao.data.materials.append(mc)

bpy.ops.object.light_add(type="SUN", rotation=(math.radians(50), 0, math.radians(-35)))
bpy.context.active_object.data.energy = 3.5
mundo = bpy.data.worlds.new("w")
cena.world = mundo
mundo.use_nodes = True
mundo.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.6, 0.68, 1)
mundo.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.7

cam_d = bpy.data.cameras.new("cam")
cam = bpy.data.objects.new("cam", cam_d)
cena.collection.objects.link(cam)
cena.camera = cam
cam_d.type = "ORTHO"
cam_d.ortho_scale = max(3.2, 2.7 * len(nomes))
cam.location = Vector((0, -12, 6.6 if not LADO else 1.0))
cam.rotation_euler = (math.radians(62 if not LADO else 90), 0, 0)

cena.render.engine = "CYCLES"
cena.cycles.samples = 24
cena.cycles.device = "CPU"
cena.render.resolution_x = 400 * max(len(nomes), 2)
cena.render.resolution_y = 520
cena.render.filepath = SAIDA
bpy.ops.render.render(write_still=True)
print("salvo", SAIDA)
