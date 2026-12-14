"""Renderiza uma prévia dos .glb: pose T e uma pose de teste para checar os pesos."""
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

AQUI = os.path.dirname(os.path.abspath(__file__))
PASTA = os.path.join(AQUI, "..", "..", "assets", "modelos", "humanos")
SAIDA = sys.argv[1] if len(sys.argv) > 1 else "/tmp/previa.png"
FOCO = "--rosto" in sys.argv or "--quadril" in sys.argv
QUADRIL = "--quadril" in sys.argv

bpy.ops.wm.read_factory_settings(use_empty=True)
cena = bpy.context.scene


def importar(nome, x, posar):
    antes = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(PASTA, nome + ".glb"))
    novos = [o for o in bpy.data.objects if o not in antes]
    raiz = [o for o in novos if o.parent is None]
    for o in raiz:
        o.location.x += x
    arm = next(o for o in novos if o.type == "ARMATURE")
    bpy.context.view_layer.update()
    if posar:
        pose(arm)
    return arm


def girar(arm, osso, eixo, graus):
    pb = arm.pose.bones[osso]
    mw = arm.matrix_world @ pb.matrix
    cabeca = mw.translation.copy()
    R = Matrix.Translation(cabeca) @ Matrix.Rotation(math.radians(graus), 4, eixo) @ Matrix.Translation(-cabeca)
    pb.matrix = arm.matrix_world.inverted() @ (R @ mw)
    bpy.context.view_layer.update()


def pose(arm):
    # importado do glTF: Y do Blender volta a ser o eixo da frente (-Y)
    girar(arm, "LeftUpperArm", Vector((0, 1, 0)), 68)
    girar(arm, "RightUpperArm", Vector((0, 1, 0)), -55)
    girar(arm, "RightLowerArm", Vector((1, 0, 0)), 0)
    girar(arm, "RightLowerArm", Vector((0, 0, 1)), 70)
    girar(arm, "LeftUpperLeg", Vector((1, 0, 0)), 35)
    girar(arm, "LeftLowerLeg", Vector((1, 0, 0)), -50)
    girar(arm, "Spine", Vector((0, 0, 1)), 12)
    girar(arm, "Head", Vector((0, 0, 1)), -20)


if FOCO:
    afast = 0.24 if QUADRIL else 0.13
    importar("humano_masculino", -afast, False)
    importar("humano_feminino", afast, False)
else:
    importar("humano_masculino", -2.1, False)
    importar("humano_feminino", -0.7, False)
    importar("humano_masculino", 0.7, True)
    importar("humano_feminino", 2.1, True)

# chão
bpy.ops.mesh.primitive_plane_add(size=30)
chao = bpy.context.active_object
mc = bpy.data.materials.new("chao")
mc.diffuse_color = (0.3, 0.3, 0.32, 1)
mc.use_nodes = True
mc.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.32, 0.33, 0.35, 1)
chao.data.materials.append(mc)

# luz
bpy.ops.object.light_add(type="SUN", rotation=(math.radians(50), 0, math.radians(-35)))
bpy.context.active_object.data.energy = 3.0
bpy.context.active_object.data.angle = math.radians(8)
mundo = bpy.data.worlds.new("w")
cena.world = mundo
mundo.use_nodes = True
mundo.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.6, 0.68, 1)
mundo.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.6

# câmera
cam_d = bpy.data.cameras.new("cam")
cam = bpy.data.objects.new("cam", cam_d)
cena.collection.objects.link(cam)
cena.camera = cam
if FOCO:
    alvo = Vector((0, 0, 1.0 if QUADRIL else 1.58))
    cam.location = Vector((0.45, -1.8, 1.1)) if QUADRIL else Vector((0.35, -1.3, 1.68))
    cam_d.lens = 85
else:
    alvo = Vector((0, 0, 0.9))
    cam.location = Vector((1.6, -9.0, 2.4))
    cam_d.lens = 50
d = alvo - cam.location
cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()

cena.render.engine = "CYCLES"
cena.cycles.device = "CPU"
cena.cycles.samples = 24
cena.cycles.use_denoising = True
cena.render.resolution_x = 1100 if FOCO else 1600
cena.render.resolution_y = 800
cena.render.filepath = SAIDA
cena.view_settings.view_transform = "Standard"
bpy.ops.render.render(write_still=True)
print("ok", SAIDA)
