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
ORTO = "--orto" in sys.argv
MAOS = "--maos" in sys.argv
PES = "--pes" in sys.argv

bpy.ops.wm.read_factory_settings(use_empty=True)
cena = bpy.context.scene


def importar(nome, x, posar, rotz=0.0):
    antes = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(PASTA, nome + ".glb"))
    novos = [o for o in bpy.data.objects if o not in antes]
    raiz = [o for o in novos if o.parent is None]
    for o in raiz:
        o.location.x += x
        o.rotation_mode = "XYZ"
        o.rotation_euler.z += math.radians(rotz)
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


VISTAS = "--vistas" in sys.argv
if VISTAS:
    # frente, lado, costas e 3/4 de um personagem só, de perto
    nome = "humano_feminino" if "--mulher" in sys.argv else "humano_masculino"
    for i, rot in enumerate((0, 90, 180, 35) if "--cabeca" not in sys.argv else (0, 90, 180)):
        a = importar(nome, 0.0, False)
        # pose A: braços abaixados para não esconder o tronco
        girar(a, "LeftUpperArm", Vector((0, 1, 0)), 60)
        girar(a, "RightUpperArm", Vector((0, 1, 0)), -60)
        for o in [o for o in bpy.data.objects if o.parent is None and o.type == "ARMATURE" and o is a]:
            o.location.x = (-1.65 + i * 1.1) if "--cabeca" not in sys.argv else (-1.65 + i * 0.55)
            o.rotation_mode = "XYZ"
            o.rotation_euler.z = math.radians(rot)
    FOCO = False
    ORTO = True
if VISTAS:
    pass
elif ORTO:
    FOCO = False
    importar("humano_masculino", -1.0, False)
    importar("humano_feminino", 0.75, False)
    importar("humano_masculino", -2.25, False, 90)
    importar("humano_feminino", 2.15, False, 90)
elif MAOS or PES:
    FOCO = False
    nome = "humano_feminino" if "--mulher" in sys.argv else "humano_masculino"
    a = importar(nome, 0.0, False)
    if MAOS:
        # mão esquerda fechada, direita aberta: testa os ossos dos dedos
        for dedo in ("Index", "Middle", "Ring", "Little"):
            for seg, ang in (("Proximal", 70), ("Intermediate", 80), ("Distal", 50)):
                girar(a, "Left" + dedo + seg, Vector((0, 1, 0)), ang)
        girar(a, "LeftThumbProximal", Vector((0, 1, 0)), 25)
        girar(a, "LeftThumbDistal", Vector((0, 1, 0)), 35)
elif FOCO:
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
if ORTO:
    cam_d.type = "ORTHO"
    cam_d.ortho_scale = 4.6 if VISTAS else 5.2
    cam.location = Vector((0, -6, 0.9))
    if "--cabeca" in sys.argv:
        cam_d.ortho_scale = 1.4
        cam.location = Vector((-1.1, -6, 1.50))
    if "--zoom" in sys.argv:
        zz = float(sys.argv[sys.argv.index("--zoom") + 1])
        cam_d.ortho_scale = float(sys.argv[sys.argv.index("--escala") + 1]) if "--escala" in sys.argv else 1.6
        cam.location = Vector((-1.1, -6, zz))

    cam.rotation_euler = (math.radians(90), 0, 0)
    alvo = None
elif MAOS:
    alvo = Vector((0.82, -0.02, 1.42))
    cam.location = Vector((0.95, -0.45, 1.80))
    cam_d.lens = 60
elif PES:
    alvo = Vector((0, -0.05, 0.08))
    cam.location = Vector((0.55, -1.2, 0.55))
    cam_d.lens = 70
elif FOCO:
    alvo = Vector((0, 0, 1.0 if QUADRIL else 1.58))
    cam.location = Vector((0.45, -1.8, 1.1)) if QUADRIL else Vector((0.35, -1.3, 1.68))
    cam_d.lens = 85
else:
    alvo = Vector((0, 0, 0.9))
    cam.location = Vector((1.6, -9.0, 2.4))
    cam_d.lens = 50
if alvo is not None:
    d = alvo - cam.location
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()

cena.render.engine = "CYCLES"
cena.cycles.device = "CPU"
cena.cycles.samples = 24
cena.cycles.use_denoising = True
cena.render.resolution_x = 1100 if (FOCO or MAOS or PES) else 1600
cena.render.resolution_y = 800
cena.render.filepath = SAIDA
cena.view_settings.view_transform = "Standard"
if "--grade" in sys.argv:
    # mesma região em frente, lado e costas, lado a lado num só PNG
    import numpy as _np
    cena.render.resolution_x = cena.render.resolution_y = 600
    quadros = []
    for i in range(3):
        cam.location.x = -1.65 + i * 0.55
        cena.render.filepath = SAIDA + f".{i}.png"
        bpy.ops.render.render(write_still=True)
        img = bpy.data.images.load(cena.render.filepath)
        px = _np.array(img.pixels[:]).reshape(600, 600, 4)[::-1]
        quadros.append(px)
    grade = _np.concatenate(quadros, axis=1)
    out = bpy.data.images.new("grade", 1800, 600, alpha=True)
    out.pixels = grade[::-1].ravel()
    out.filepath_raw = SAIDA
    out.file_format = "PNG"
    out.save()
else:
    bpy.ops.render.render(write_still=True)
print("ok", SAIDA)
