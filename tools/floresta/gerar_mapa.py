"""Gera o mapa "Floresta" (300 m x 300 m) para o Godot.

Saída em assets/mapas/floresta/:
  terreno.glb   chão com o leito do riacho; a cor por vértice é uma máscara
                (R = trilha de terra, G = lama da margem, B = folhas no chão,
                A = pedra da caverna), misturada pelo shader do chão
  agua.glb      fita de água do riacho (UV.x corre ao longo do rio)
  caverna.glb   morro de pedra com túnel e câmara escavados
  mapa.json     trilhas, rio, pontes, clareiras, locais nomeados, bloqueios
                do rio e a lista de objetos [tipo, x, z, giro, escala]

Coordenadas do layout = coordenadas do Godot (x para leste, z para o sul).

Uso:  python gerar_mapa.py
"""
import json
import math
import os
import sys

import bpy
import numpy as np

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
sys.path.insert(0, os.path.join(AQUI, "..", "feras"))
import gerar_feras as G  # noqa: E402
from formas_feras import Prim  # noqa: E402
from modelos_floresta import Ruido  # noqa: E402

SAIDA = os.path.normpath(os.path.join(AQUI, "..", "..", "assets", "mapas", "floresta"))
TAM = 300.0
MEIO = TAM / 2
rng = np.random.default_rng(42)

# --------------------------------------------------------------------------
# Layout (x, z do Godot)
# --------------------------------------------------------------------------
INICIO = (0.0, 132.0)

TRILHAS = {
    "principal": [(0, 146), (0, 132), (3, 118), (-7, 100), (-4, 80), (9, 60), (12, 40), (5, 22), (8, 8),
                  (9, -8), (6, -30), (-2, -50), (0, -70), (5, -90), (8, -104)],
    "alfa": [(-7, 100), (-30, 97), (-55, 93), (-80, 93)],
    "aranhas": [(5, 22), (-20, 30), (-45, 38), (-60, 40)],
    "urso": [(9, 60), (35, 56), (60, 49)],
    "javalis": [(3, 118), (22, 108), (35, 102)],
    "volta_oeste": [(-45, 38), (-70, 22), (-88, 6), (-94, -12), (-100, -30), (-88, -55), (-70, -70)],
    "ninho": [(-2, -50), (-30, -60), (-60, -72), (-82, -84)],
    "cervo": [(6, -30), (35, -40), (62, -58), (84, -80)],
    "leste": [(12, 40), (40, 25), (70, 12), (95, 18)],
}
LARG_TRILHA = {"principal": 4.2}

RIO = [(-150, -6), (-125, 2), (-95, -3), (-62, 8), (-30, 2), (0, -4), (32, 7), (62, -2), (92, 8), (122, 0), (150, 4)]
LARG_AGUA = 4.5      # meia largura da água
LARG_LEITO = 7.5     # meia largura até onde o chão volta ao nível 0

# nome: (x, z, raio, tipo de chão)
CLAREIRAS = {
    "inicio": (0, 132, 11, "terra"),
    "lobos": (-30, 70, 10, "folhas"),
    "javalis": (40, 100, 10, "folhas"),
    "alfa": (-95, 92, 16, "folhas"),
    "aranhas": (-70, 40, 12, "folhas"),
    "aranhas_oeste": (-108, -32, 11, "folhas"),
    "urso": (72, 48, 11, "folhas"),
    "leste": (102, 20, 11, "folhas"),
    "ninho": (-100, -90, 22, "folhas"),
    "cervo": (100, -95, 22, "terra"),
}
# Caverna: morro ao norte, boca virada para o sul no fim da trilha principal
CAVERNA = {"centro": (8.0, -134.0), "raios": (46.0, 24.0), "altura": 15.0,
           "camara": (8.0, -134.0), "camara_raios": (15.0, 12.0), "boca": (8.0, -108.0), "tunel_raio": 4.2}


# --------------------------------------------------------------------------
# Utilidades de geometria
# --------------------------------------------------------------------------
def suavizar_linha(pts, passo=1.0):
    """Catmull-Rom pelos pontos, amostrado a cada `passo` metros."""
    p = [np.array(pts[0], float)] + [np.array(q, float) for q in pts] + [np.array(pts[-1], float)]
    out = []
    for i in range(1, len(p) - 2):
        p0, p1, p2, p3 = p[i - 1], p[i], p[i + 1], p[i + 2]
        n = max(2, int(np.linalg.norm(p2 - p1) / passo))
        for k in range(n):
            t = k / n
            t2, t3 = t * t, t * t * t
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    out.append(p[-2])
    return np.array(out)


def dist_linha(P, L):
    """Distância de cada ponto P (N,2) até a polilinha L (M,2)."""
    best = np.full(len(P), 1e9)
    for i in range(len(L) - 1):
        a, b = L[i], L[i + 1]
        ab = b - a
        t = np.clip(((P - a) @ ab) / max(ab @ ab, 1e-9), 0, 1)
        d = np.linalg.norm(P - (a + t[:, None] * ab), axis=1)
        best = np.minimum(best, d)
    return best


TRILHA_PTS = {k: suavizar_linha(v) for k, v in TRILHAS.items()}
RIO_PTS = suavizar_linha(RIO, 1.0)


def dist_trilha(P):
    d = np.full(len(P), 1e9)
    for k, L in TRILHA_PTS.items():
        d = np.minimum(d, dist_linha(P, L) - (LARG_TRILHA.get(k, 3.0) - 3.0))
    return d


def dentro_caverna(P, folga=0.0):
    cx, cz = CAVERNA["centro"]
    rx, rz = CAVERNA["raios"]
    return ((P[:, 0] - cx) / (rx + folga)) ** 2 + ((P[:, 1] - cz) / (rz + folga)) ** 2 < 1.0


def cruzamentos():
    """Pontes: onde cada trilha cruza o rio."""
    pontes = []
    for nome, L in TRILHA_PTS.items():
        d = dist_linha(L, RIO_PTS)
        i = int(np.argmin(d))
        if d[i] < 1.5:
            # direção da ponte = perpendicular ao rio naquele ponto
            j = int(np.argmin(np.linalg.norm(RIO_PTS - L[i], axis=1)))
            t = RIO_PTS[min(j + 1, len(RIO_PTS) - 1)] - RIO_PTS[max(j - 1, 0)]
            t /= np.linalg.norm(t)
            pos = RIO_PTS[j]
            pontes.append({"trilha": nome, "x": float(pos[0]), "z": float(pos[1]),
                           "giro": float(math.atan2(-t[0], -t[1]))})   # eixo da ponte ⟂ ao rio
    return pontes


PONTES = cruzamentos()


# --------------------------------------------------------------------------
# Terreno
# --------------------------------------------------------------------------
def terreno():
    n = int(TAM) + 1
    xs = np.linspace(-MEIO, MEIO, n)
    X, Z = np.meshgrid(xs, xs, indexing="xy")
    P = np.stack([X.ravel(), Z.ravel()], axis=1)

    d_rio = dist_linha(P, RIO_PTS)
    d_tr = dist_trilha(P)
    rui = Ruido(3, 3, 0.08)
    rui_f = Ruido(9, 2, 0.35)
    nf = rui(P[:, 0], P[:, 1], 0 * P[:, 0])

    # altura: leito do rio e morros nas bordas (fora da área andável)
    h = np.zeros(len(P))
    s = np.clip((LARG_LEITO - d_rio) / (LARG_LEITO - 2.0), 0, 1)
    h -= 1.4 * (s * s * (3 - 2 * s))
    borda = np.maximum(np.abs(P[:, 0]), np.abs(P[:, 1]))
    h += np.clip((borda - 142.0) / 8.0, 0, 1) ** 2 * (5.0 + 2.0 * nf)
    # quase plano no resto (o jogo anda em y = 0): só um ondulado mínimo
    h += 0.03 * rui_f(P[:, 0], P[:, 1], 0 * P[:, 0]) * (d_rio > LARG_LEITO)

    R = np.clip((3.2 - d_tr) / 1.4, 0, 1)                      # trilha
    Gm = np.clip((LARG_LEITO + 1.5 - d_rio) / 3.0, 0, 1)       # lama/margem
    B = np.clip(0.45 + 0.6 * nf, 0, 1)                        # folhas no chão da mata
    A = np.zeros(len(P))
    for nome, (cx, cz, r, tipo) in CLAREIRAS.items():
        dc = np.hypot(P[:, 0] - cx, P[:, 1] - cz)
        k = np.clip((r - dc) / 4.0, 0, 1)
        if tipo == "terra":
            R = np.maximum(R, k * 0.8)
        B = B * (1 - k * 0.6)
    # chão de pedra dentro da caverna
    cx, cz = CAVERNA["camara"]
    rx, rz = CAVERNA["camara_raios"]
    dc = np.sqrt(((P[:, 0] - cx) / (rx + 3)) ** 2 + ((P[:, 1] - cz) / (rz + 3)) ** 2)
    A = np.maximum(A, np.clip((1.15 - dc) / 0.3, 0, 1))
    bx, bz = CAVERNA["boca"]
    tun = (np.abs(P[:, 0] - bx) < CAVERNA["tunel_raio"] + 1.5) & (P[:, 1] < bz + 2) & (P[:, 1] > cz)
    A = np.maximum(A, tun * 1.0)
    B = B * (1 - A)

    V = np.stack([P[:, 0], -P[:, 1], h], axis=1)    # Godot (x, z) -> Blender (x, -z, cima)
    tris = []
    idx = np.arange(n * n).reshape(n, n)
    a = idx[:-1, :-1].ravel()
    b = idx[:-1, 1:].ravel()
    c = idx[1:, :-1].ravel()
    d = idx[1:, 1:].ravel()
    tris = np.concatenate([np.stack([a, c, b], 1), np.stack([b, c, d], 1)])
    mascara = np.stack([R, Gm, B, A], axis=1).astype(np.float32)
    return V.astype(np.float32), tris.astype(np.int32), mascara


def agua():
    L = RIO_PTS
    V, T, UV = [], [], []
    acum = 0.0
    for i, p in enumerate(L):
        t = L[min(i + 1, len(L) - 1)] - L[max(i - 1, 0)]
        t /= np.linalg.norm(t)
        nrm = np.array([-t[1], t[0]])
        if i > 0:
            acum += float(np.linalg.norm(L[i] - L[i - 1]))
        for s in (-1, 1):
            q = p + nrm * s * (LARG_AGUA + 1.5)
            V.append((q[0], -q[1], -0.38))
            UV.append((acum / 8.0, 0.5 + 0.5 * s))
        if i > 0:
            k = 2 * i
            T += [(k - 2, k - 1, k + 1), (k - 2, k + 1, k)]
    return np.array(V, np.float32), np.array(T, np.int32), np.array(UV, np.float32)


def caverna():
    cx, cz = CAVERNA["centro"]
    rx, rz = CAVERNA["raios"]
    H = CAVERNA["altura"]
    kx, kz = CAVERNA["camara"]
    crx, crz = CAVERNA["camara_raios"]
    bx, bz = CAVERNA["boca"]
    tr = CAVERNA["tunel_raio"]
    rui = Ruido(5, 4, 0.12)
    rui_d = Ruido(8, 3, 0.5)

    def f(x, y, z):   # coordenadas do Blender: Godot z = -y
        gz = -y
        # morro: elipsoide achatado com ruído forte, base larga
        e = np.sqrt(((x - cx) / rx) ** 2 + ((gz - cz) / rz) ** 2 + (z / H) ** 2)
        d = (e - 1.0) * min(rx, rz) * 0.6 + 2.6 * rui(x, y, z) + 0.6 * rui_d(x, y, z)
        # câmara: cúpula
        c = np.sqrt(((x - kx) / crx) ** 2 + ((gz - kz) / crz) ** 2 + ((z - 0.5) / 7.0) ** 2)
        camara = (c - 1.0) * 7.0 + 0.9 * rui_d(x, y, z)
        # túnel da boca até a câmara
        t = np.clip((gz - bz) / ((kz + crz * 0.6) - bz), 0, 1)
        dx = x - bx
        dz = gz - (bz + t * ((kz + crz * 0.6) - bz))
        tunel = np.sqrt(dx * dx + dz * dz * 0 + (z - 1.6) ** 2 * 0.8) - tr
        tunel = np.where((gz < bz + 6.0) & (gz > kz), tunel, 10.0) + 0.5 * rui_d(x, y, z)
        d = np.maximum(d, -camara)
        d = np.maximum(d, -tunel)
        return np.maximum(d, -z - 0.6)        # nada abaixo do chão
    lo = (cx - rx - 8, -(cz + rz + 8), -1.0)
    hi = (cx + rx + 8, -(cz - rz - 8), H + 6)
    return Prim(f, lo, hi, "", 0.0)


# --------------------------------------------------------------------------
# Objetos
# --------------------------------------------------------------------------
def espalhar(n_max, dist_min, livre, aceitar, tentativas=60000):
    """Dardos com distância mínima (grade de hash). aceitar(p) -> bool."""
    cel = dist_min
    grade = {}
    out = []
    for _ in range(tentativas):
        if len(out) >= n_max:
            break
        p = rng.uniform(-MEIO + 3, MEIO - 3, 2)
        if not livre(p) or not aceitar(p):
            continue
        dm = dist_min(p) if callable(dist_min) else dist_min
        gx, gz = int(p[0] // 3), int(p[1] // 3)
        ok = True
        alc = int(math.ceil(dm / 3)) + 1
        for i in range(gx - alc, gx + alc + 1):
            for j in range(gz - alc, gz + alc + 1):
                for q in grade.get((i, j), []):
                    if (q[0] - p[0]) ** 2 + (q[1] - p[1]) ** 2 < dm * dm:
                        ok = False
                        break
                if not ok:
                    break
            if not ok:
                break
        if ok:
            grade.setdefault((gx, gz), []).append(p)
            out.append(p)
    return out


class Grade:
    """Distâncias pré-calculadas numa grade de 0,5 m (consulta instantânea)."""

    def __init__(self):
        n = int(TAM / 0.5) + 1
        xs = np.linspace(-MEIO, MEIO, n)
        X, Z = np.meshgrid(xs, xs, indexing="xy")
        P = np.stack([X.ravel(), Z.ravel()], axis=1)
        self.n = n
        self.trilha = dist_trilha(P).reshape(n, n)
        self.rio = dist_linha(P, RIO_PTS).reshape(n, n)
        clar = np.full(len(P), 1e9)
        for nome, (cx, cz, r, _) in CLAREIRAS.items():
            clar = np.minimum(clar, np.hypot(P[:, 0] - cx, P[:, 1] - cz) - r)
        self.clareira = clar.reshape(n, n)
        cx, cz = CAVERNA["centro"]
        rx, rz = CAVERNA["raios"]
        self.caverna = (np.sqrt(((P[:, 0] - cx) / rx) ** 2 + ((P[:, 1] - cz) / rz) ** 2) - 1.0).reshape(n, n) * min(rx, rz)
        pt = np.full(len(P), 1e9)
        for q in PONTES:
            pt = np.minimum(pt, np.hypot(P[:, 0] - q["x"], P[:, 1] - q["z"]))
        self.ponte = pt.reshape(n, n)

    def __call__(self, campo, p):
        i = int(round((p[1] + MEIO) / 0.5))
        j = int(round((p[0] + MEIO) / 0.5))
        return getattr(self, campo)[min(max(i, 0), self.n - 1), min(max(j, 0), self.n - 1)]


def objetos():
    obj = []
    g = Grade()
    pontes = np.array([[p["x"], p["z"]] for p in PONTES])

    def folga(p):
        return (g("trilha", p) >= 4.5 and g("rio", p) >= LARG_LEITO + 1.0 and g("caverna", p) >= 4.0
                and g("clareira", p) >= 2.0 and g("ponte", p) >= 12)

    rui = Ruido(11, 2, 0.05)

    def densidade_arvore(p):
        borda = max(abs(p[0]), abs(p[1]))
        if borda > 132:
            return 3.4
        clareirinha = rui(np.array([p[0]]), np.array([p[1]]), np.array([0.0]))[0]
        return 5.5 + 5.0 * max(0.0, clareirinha)

    arvores = espalhar(4000, densidade_arvore, folga, lambda p: True, 120000)
    cervo = np.array(CLAREIRAS["cervo"][:2])
    ninho = np.array(CLAREIRAS["ninho"][:2])
    for p in arvores:
        perto_cervo = np.linalg.norm(p - cervo) < 45
        if perto_cervo and rng.random() < 0.75:
            tipo = "arvore_morta"
        else:
            norte = (p[1] < 0)
            pinho = rng.random() < (0.7 if norte else 0.35)
            if np.linalg.norm(p - ninho) < 40:
                pinho = True
            tipo = ("pinheiro_a" if rng.random() < 0.6 else "pinheiro_b") if pinho else \
                   ("carvalho_a" if rng.random() < 0.5 else "carvalho_b")
        obj.append([tipo, float(p[0]), float(p[1]), float(rng.uniform(0, math.tau)), float(rng.uniform(0.8, 1.25))])

    # anel de árvores mortas em volta da clareira do cervo e do ninho
    for centro, r, n in ((cervo, CLAREIRAS["cervo"][2] + 3, 16), (ninho, CLAREIRAS["ninho"][2] + 3, 10)):
        for i in range(n):
            a = math.tau * i / n + rng.uniform(-0.1, 0.1)
            q = centro + np.array([math.cos(a), math.sin(a)]) * (r + rng.uniform(-1, 2))
            if g("trilha", q) > 4.5:
                obj.append(["arvore_morta", float(q[0]), float(q[1]), float(rng.uniform(0, math.tau)), float(rng.uniform(0.9, 1.3))])

    def livre_peq(p):
        return (g("trilha", p) > 3.2 and g("rio", p) > LARG_LEITO - 0.5 and g("caverna", p) > 1.0
                and max(abs(p[0]), abs(p[1])) < 140)

    for p in espalhar(170, 6.0, livre_peq, lambda p: True):
        obj.append(["pedra_a" if rng.random() < 0.6 else "pedra_b", float(p[0]), float(p[1]),
                    float(rng.uniform(0, math.tau)), float(rng.uniform(0.7, 1.6))])
    for p in espalhar(40, 9.0, folga, lambda p: True):
        obj.append(["tronco_caido", float(p[0]), float(p[1]), float(rng.uniform(0, math.tau)), float(rng.uniform(0.8, 1.2))])
    for p in espalhar(50, 6.0, folga, lambda p: True):
        obj.append(["toco", float(p[0]), float(p[1]), float(rng.uniform(0, math.tau)), float(rng.uniform(0.8, 1.3))])
    for p in espalhar(30, 14.0, folga, lambda p: True):
        obj.append(["rocha_grande", float(p[0]), float(p[1]), float(rng.uniform(0, math.tau)), float(rng.uniform(0.7, 1.2))])
    # rochas grandes em volta do morro da caverna e na beira do rio
    cx, cz = CAVERNA["centro"]
    rx, rz = CAVERNA["raios"]
    for i in range(26):
        a = math.pi * (0.05 + 0.9 * i / 25)    # só a metade sul (a norte é borda do mapa)
        q = np.array([cx + math.cos(a) * (rx + 2), cz + math.sin(a) * (rz + 2)])
        if abs(q[0] - CAVERNA["boca"][0]) < 9:
            continue
        obj.append(["rocha_grande", float(q[0]), float(q[1]), float(rng.uniform(0, math.tau)), float(rng.uniform(0.9, 1.5))])
    for k in range(0, len(RIO_PTS), 9):
        p = RIO_PTS[k]
        t = RIO_PTS[min(k + 1, len(RIO_PTS) - 1)] - RIO_PTS[max(k - 1, 0)]
        t /= np.linalg.norm(t)
        lado = rng.choice([-1, 1])
        q = p + np.array([-t[1], t[0]]) * lado * (LARG_AGUA + rng.uniform(0.5, 2.5))
        if len(pontes) and np.min(np.linalg.norm(pontes - q, axis=1)) < 10:
            continue
        obj.append(["pedra_a", float(q[0]), float(q[1]), float(rng.uniform(0, math.tau)), float(rng.uniform(0.8, 1.6))])

    # vegetação baixa (sem colisão)
    def livre_veg(p):
        return g("trilha", p) > 2.4 and g("rio", p) > LARG_AGUA + 0.8 and g("caverna", p) > 0.5
    for p in espalhar(900, 3.5, livre_veg, lambda p: True):
        obj.append(["arbusto_a" if rng.random() < 0.5 else "arbusto_b", float(p[0]), float(p[1]),
                    float(rng.uniform(0, math.tau)), float(rng.uniform(0.7, 1.4))])
    for p in espalhar(1800, 2.2, livre_veg, lambda p: True):
        obj.append(["samambaia", float(p[0]), float(p[1]), float(rng.uniform(0, math.tau)), float(rng.uniform(0.8, 1.5))])
    for p in espalhar(9000, 1.3, livre_veg, lambda p: True, 200000):
        obj.append(["capim", float(p[0]), float(p[1]), float(rng.uniform(0, math.tau)), float(rng.uniform(0.8, 1.6))])
    # cogumelos que brilham dentro da caverna e perto do ninho
    kx, kz = CAVERNA["camara"]
    for i in range(14):
        a = rng.uniform(0, math.tau)
        r = rng.uniform(0.75, 0.95)
        obj.append(["cogumelos", float(kx + math.cos(a) * CAVERNA["camara_raios"][0] * r),
                    float(kz + math.sin(a) * CAVERNA["camara_raios"][1] * r), float(rng.uniform(0, math.tau)),
                    float(rng.uniform(1.0, 2.0))])
    for i in range(6):
        q = CAVERNA["boca"]
        obj.append(["cogumelos", float(q[0] + rng.choice([-1, 1]) * rng.uniform(3.5, 4.5)), float(q[1] - rng.uniform(2, 12)),
                    float(rng.uniform(0, math.tau)), float(rng.uniform(0.8, 1.4))])
    # pontes
    for p in PONTES:
        obj.append(["ponte", p["x"], p["z"], p["giro"], 1.0])
    return obj


def bloqueios_rio():
    """Caixas invisíveis ao longo do rio, menos onde passam as pontes."""
    caixas = []
    L = RIO_PTS
    for i in range(0, len(L) - 2, 2):
        a, b = L[i], L[i + 2]
        c = (a + b) / 2
        perto_ponte = False
        for p in PONTES:
            eixo = np.array([math.sin(p["giro"]), math.cos(p["giro"])])
            rel = c - np.array([p["x"], p["z"]])
            lateral = abs(rel[0] * eixo[1] - rel[1] * eixo[0])
            if lateral < 2.6 and np.linalg.norm(rel) < 10:
                perto_ponte = True
        if perto_ponte:
            continue
        d = b - a
        caixas.append([float(c[0]), float(c[1]), float(np.linalg.norm(d) + 0.3), float(2 * LARG_AGUA + 1.0),
                       float(math.atan2(d[0], d[1]))])
    return caixas


# --------------------------------------------------------------------------
# Exportar
# --------------------------------------------------------------------------
def exportar_malha(nome, V, T, caminho, mat, cores=None, uv=None, gama=True):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ob = G.objeto(nome, V, T, bpy.context.scene.collection)
    m = bpy.data.materials.new(mat)
    m.use_nodes = True
    ob.data.materials.append(m)
    for p in ob.data.polygons:
        p.use_smooth = True
    if cores is not None:
        c = cores if not gama else np.clip(cores, 0, 1) ** 2.2
        if c.shape[1] == 3:
            c = np.concatenate([c, np.ones((len(c), 1))], axis=1)
        attr = ob.data.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
        attr.data.foreach_set("color", c.astype(np.float32).ravel())
        ob.data.color_attributes.active_color = attr
    if uv is not None:
        lay = ob.data.uv_layers.new(name="UV")
        loops = np.zeros(len(ob.data.loops) * 2, dtype=np.float32)
        vi = np.zeros(len(ob.data.loops), dtype=np.int32)
        ob.data.loops.foreach_get("vertex_index", vi)
        loops = uv[vi].ravel()
        lay.data.foreach_set("uv", loops)
    G.ativar(ob)
    kw = dict(filepath=caminho, export_format="GLB", use_selection=True, export_yup=True, export_materials="EXPORT")
    try:
        bpy.ops.export_scene.gltf(export_vertex_color="ACTIVE", **kw)
    except TypeError:
        bpy.ops.export_scene.gltf(export_colors=True, **kw)
    return ob


def main():
    os.makedirs(SAIDA, exist_ok=True)
    print("terreno")
    V, T, M = terreno()
    exportar_malha("terreno", V, T, os.path.join(SAIDA, "terreno.glb"), "Chao", M, gama=False)
    print("água")
    V, T, UV = agua()
    exportar_malha("agua", V, T, os.path.join(SAIDA, "agua.glb"), "Agua", uv=UV)

    print("caverna")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    v, t = G.malha([caverna()], 0.4)
    ob = G.objeto("caverna", v, t, bpy.context.scene.collection)
    G.suavizar(ob, 1)
    G.decimar(ob, 26000)
    co = np.array([vv.co for vv in ob.data.vertices], dtype=np.float32)
    nz = np.array([vv.normal.z for vv in ob.data.vertices], dtype=np.float32)
    rui = Ruido(2, 3, 0.6)
    n = (0.5 + 0.5 * rui(co[:, 0], co[:, 1], co[:, 2]))[:, None]
    cor = np.array([0.30, 0.29, 0.27]) * (1 - n) + np.array([0.48, 0.46, 0.42]) * n
    musgo = (np.clip((nz - 0.5) / 0.3, 0, 1) * np.clip((co[:, 2] - 1.0) / 2.0, 0, 1))[:, None]
    cor = cor * (1 - musgo) + np.array([0.24, 0.33, 0.14]) * musgo
    escuro = np.clip(1.0 - co[:, 2] / 8.0, 0, 1)[:, None] * 0.0
    cor = cor * (1 - escuro)
    exportar = np.clip(cor, 0, 1)   # sRGB; o shader converte
    attr = ob.data.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    attr.data.foreach_set("color", np.concatenate([exportar, np.ones((len(cor), 1))], axis=1).astype(np.float32).ravel())
    ob.data.color_attributes.active_color = attr
    for p in ob.data.polygons:
        p.use_smooth = True
    m = bpy.data.materials.new("Pedra")
    m.use_nodes = True
    ob.data.materials.append(m)
    G.ativar(ob)
    try:
        bpy.ops.export_scene.gltf(filepath=os.path.join(SAIDA, "caverna.glb"), export_format="GLB", use_selection=True,
                                  export_yup=True, export_materials="EXPORT", export_vertex_color="ACTIVE")
    except TypeError:
        bpy.ops.export_scene.gltf(filepath=os.path.join(SAIDA, "caverna.glb"), export_format="GLB", use_selection=True,
                                  export_yup=True, export_materials="EXPORT", export_colors=True)
    print("  caverna:", len(ob.data.polygons), "triângulos")

    print("objetos")
    obj = objetos()
    locais = {k: [v[0], v[1], v[2]] for k, v in CLAREIRAS.items()}
    locais["caverna"] = [CAVERNA["camara"][0], CAVERNA["camara"][1], CAVERNA["camara_raios"][0]]
    locais["boca_caverna"] = [CAVERNA["boca"][0], CAVERNA["boca"][1], 4.0]
    dados = {
        "tamanho": TAM,
        "inicio": INICIO,
        "trilhas": {k: [[round(float(x), 2), round(float(z), 2)] for x, z in v[::3]] for k, v in TRILHA_PTS.items()},
        "rio": [[round(float(x), 2), round(float(z), 2)] for x, z in RIO_PTS[::2]],
        "pontes": PONTES,
        "locais": locais,
        "caverna": {"camara": CAVERNA["camara"], "camara_raios": CAVERNA["camara_raios"], "boca": CAVERNA["boca"]},
        "bloqueios_rio": bloqueios_rio(),
        "objetos": [[o[0], round(o[1], 2), round(o[2], 2), round(o[3], 3), round(o[4], 3)] for o in obj],
    }
    with open(os.path.join(SAIDA, "mapa.json"), "w") as f:
        json.dump(dados, f, ensure_ascii=False, separators=(",", ":"))
    from collections import Counter
    print("  ", dict(Counter(o[0] for o in obj)))
    print("  pontes:", [(p["trilha"], round(p["x"]), round(p["z"])) for p in PONTES])


if __name__ == "__main__":
    main()
