"""Prévia dos itens: armas lado a lado, ou um corpo vestido com um conjunto.

    python previa_itens.py saida.png --armas
    python previa_itens.py saida.png --kit masculino peitoral_placas,elmo,... [--pose]
"""
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

AQUI = os.path.dirname(os.path.abspath(__file__))
ITENS = os.path.join(AQUI, "..", "..", "assets", "modelos", "itens")
HUMANOS = os.path.join(AQUI, "..", "..", "assets", "modelos", "humanos")
SAIDA = sys.argv[1]

bpy.ops.wm.read_factory_settings(use_empty=True)
cena = bpy.context.scene


def importar(caminho):
    antes = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=caminho)
    return [o for o in bpy.data.objects if o not in antes]


def girar(arm, osso, eixo, graus):
    pb = arm.pose.bones[osso]
    mw = arm.matrix_world @ pb.matrix
    c = mw.translation.copy()
    R = Matrix.Translation(c) @ Matrix.Rotation(math.radians(graus), 4, eixo) @ Matrix.Translation(-c)
    pb.matrix = arm.matrix_world.inverted() @ (R @ mw)
    bpy.context.view_layer.update()


def pose_a(arm):
    girar(arm, "LeftUpperArm", Vector((0, 1, 0)), 60)
    girar(arm, "RightUpperArm", Vector((0, 1, 0)), -60)


if "--armas" in sys.argv:
    nomes = ["espada_longa", "escudo_redondo", "arco_longo", "cajado_fogo", "cajado_natureza"]
    for i, n in enumerate(nomes):
        for o in importar(os.path.join(ITENS, n + ".glb")):
            if o.parent is None:
                o.location = (-1.2 + i * 0.6, 0, 1.0)
                if n == "escudo_redondo":
                    o.rotation_euler = (math.radians(90), 0, 0)  # frente (+Y do jogo) para a câmera
    alvo, local, lente = Vector((0, 0, 1.0)), Vector((0.3, -4.2, 1.4)), 50
else:
    i = sys.argv.index("--kit")
    sexo, lista = sys.argv[i + 1], [n for n in sys.argv[i + 2].split(",") if n]
    vistas = (0, 90, 180) if "--vistas" in sys.argv else (35,)
    for k, rot in enumerate(vistas):
        arms = []
        grupo = importar(os.path.join(HUMANOS, f"humano_{sexo}.glb"))
        for n in lista:
            grupo += importar(os.path.join(ITENS, f"{n}_{sexo}.glb"))
        arms = [o for o in grupo if o.type == "ARMATURE"]
        for a in arms:
            if "--pose" in sys.argv:
                pose_a(a)
            a.location.x = (k - (len(vistas) - 1) / 2) * 1.0
            a.rotation_mode = "XYZ"
            a.rotation_euler.z = math.radians(rot)
    if "--zoom" in sys.argv:
        zz = float(sys.argv[sys.argv.index("--zoom") + 1])
        zx = float(sys.argv[sys.argv.index("--zx") + 1]) if "--zx" in sys.argv else 0.0
        alvo, local, lente = Vector((zx, 0, zz)), Vector((zx, -2.6, zz + 0.1)), 70
    elif len(vistas) > 1:
        alvo, local, lente = Vector((0, 0, 0.9)), Vector((0, -6.5, 1.0)), 50
    else:
        alvo, local, lente = Vector((0, 0, 0.95)), Vector((0, -4.6, 1.2)), 50

bpy.ops.mesh.primitive_plane_add(size=30)
chao = bpy.context.active_object
mc = bpy.data.materials.new("chao")
mc.use_nodes = True
mc.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.32, 0.33, 0.35, 1)
chao.data.materials.append(mc)
bpy.ops.object.light_add(type="SUN", rotation=(math.radians(50), 0, math.radians(-35)))
bpy.context.active_object.data.energy = 3.0
mundo = bpy.data.worlds.new("w")
cena.world = mundo
mundo.use_nodes = True
mundo.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.6, 0.68, 1)
mundo.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.7
cam_d = bpy.data.cameras.new("cam")
cam = bpy.data.objects.new("cam", cam_d)
cena.collection.objects.link(cam)
cena.camera = cam
cam.location = local
cam_d.lens = lente
cam.rotation_euler = (alvo - local).to_track_quat("-Z", "Y").to_euler()
cena.render.engine = "CYCLES"
cena.cycles.device = "CPU"
cena.cycles.samples = 24
cena.cycles.use_denoising = True
cena.render.resolution_x = 1400
cena.render.resolution_y = 800
cena.render.filepath = SAIDA
cena.view_settings.view_transform = "Standard"
bpy.ops.render.render(write_still=True)
print("ok", SAIDA)
