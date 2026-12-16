"""Modelos da floresta (árvores, arbustos, pedras, troncos, ponte, cogumelos),
gerados como campos de distância com ruído e exportados como .glb estáticos.

Coordenadas do Blender (Z para cima), em metros, com a base no chão (z = 0).

Materiais (o Godot troca cada um por um shader, pelo nome):
  Casca    tronco e galhos (cor por vértice)
  Folhas   copas, arbustos, capim, samambaia (cor por vértice, balança com o vento)
  Pedra    pedras e rochas (cor por vértice; musgo em cima)
  Madeira  ponte e troncos caídos
  Brilho   chapéu dos cogumelos (emite luz)
"""
import math
import os
import sys

import numpy as np

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(AQUI, "..", "feras"))
from formas_feras import Prim  # noqa: E402


# --------------------------------------------------------------------------
# Ruído e primitivas (coordenadas do Blender)
# --------------------------------------------------------------------------
class Ruido:
    """Soma de ondas em direções aleatórias: barato e orgânico."""

    def __init__(self, semente, oitavas=3, freq=1.0, ondas=7):
        r = np.random.default_rng(semente)
        self.termos = []
        for o in range(oitavas):
            f = freq * (2.1 ** o)
            a = 0.55 ** o
            for _ in range(ondas):
                d = r.normal(size=3)
                d /= np.linalg.norm(d)
                self.termos.append((d * f, r.uniform(0, math.tau), a / ondas))

    def __call__(self, x, y, z):
        v = 0.0
        for d, fase, a in self.termos:
            v = v + a * np.sin(x * d[0] + y * d[1] + z * d[2] + fase)
        return v


def _len(x, y, z):
    return np.sqrt(x * x + y * y + z * z)


def esfera(c, r, k=0.3, ruido=None, amp=0.0):
    cx, cy, cz = c

    def f(x, y, z):
        d = _len(x - cx, y - cy, z - cz) - r
        if ruido is not None:
            d = d + amp * ruido(x, y, z)
        return d
    m = r + abs(amp) * 1.5
    return Prim(f, (cx - m, cy - m, cz - m), (cx + m, cy + m, cz + m), "", k)


def elips(c, raios, k=0.3, ruido=None, amp=0.0):
    cx, cy, cz = c
    rx, ry, rz = raios

    def f(x, y, z):
        px, py, pz = x - cx, y - cy, z - cz
        k0 = _len(px / rx, py / ry, pz / rz)
        k1 = _len(px / (rx * rx), py / (ry * ry), pz / (rz * rz))
        d = k0 * (k0 - 1.0) / np.maximum(k1, 1e-6)
        if ruido is not None:
            d = d + amp * ruido(x, y, z)
        return d
    m = abs(amp) * 1.5
    return Prim(f, (cx - rx - m, cy - ry - m, cz - rz - m), (cx + rx + m, cy + ry + m, cz + rz + m), "", k)


def cone(a, b, ra, rb, k=0.1, ruido=None, amp=0.0):
    a = np.array(a, dtype=np.float32)
    b = np.array(b, dtype=np.float32)
    ab = b - a
    L2 = max(float(ab @ ab), 1e-9)

    def f(x, y, z):
        px, py, pz = x - a[0], y - a[1], z - a[2]
        t = np.clip((px * ab[0] + py * ab[1] + pz * ab[2]) / L2, 0.0, 1.0)
        dx, dy, dz = px - ab[0] * t, py - ab[1] * t, pz - ab[2] * t
        d = _len(dx, dy, dz) - (ra + (rb - ra) * t)
        if ruido is not None:
            d = d + amp * ruido(x, y, z)
        return d
    r = max(ra, rb) + abs(amp) * 1.5
    return Prim(f, np.minimum(a, b) - r, np.maximum(a, b) + r, "", k)


def saia_pinheiro(z0, z1, r, semente, k=0.15):
    """Camada de galhos do pinheiro: cone largo com pontas (franja) caídas."""
    rng = np.random.default_rng(semente)
    n = int(rng.integers(9, 13))
    fase = rng.uniform(0, math.tau)
    rui = Ruido(semente + 7, 2, 2.2)

    def f(x, y, z):
        ang = np.arctan2(y, x)
        rr = np.sqrt(x * x + y * y)
        t = np.clip((z - z0) / (z1 - z0), 0.0, 1.0)
        franja = 0.18 * r * (0.5 + 0.5 * np.cos(ang * n + fase))
        raio = (r + franja) * (1.0 - t) ** 1.15
        # cai nas pontas: a base desce com a distância ao tronco
        queda = 0.35 * (rr / max(r, 0.1)) ** 2
        dz_base = (z0 - queda) - z
        d_lado = (rr - raio) * 0.75
        d = np.maximum(np.maximum(d_lado, dz_base), z - z1)
        return d + 0.12 * rui(x, y, z)
    m = r * 1.3
    return Prim(f, (-m, -m, z0 - 0.5 * r), (m, m, z1 + 0.2), "", k)


# --------------------------------------------------------------------------
# Cores por vértice
# --------------------------------------------------------------------------
def cor_folhas(base, claro, escuro, semente, topo, baixo):
    rui = Ruido(semente, 2, 0.9)

    def fn(x, y, z):
        t = np.clip((z - baixo) / max(topo - baixo, 0.1), 0, 1)[:, None]
        n = (0.5 + 0.5 * rui(x, y, z))[:, None]
        c = np.array(escuro) * (1 - t) + np.array(base) * t
        c = c * (1 - 0.35 * n) + np.array(claro) * 0.35 * n
        return c
    return fn


def cor_casca(base, escuro, semente):
    rui = Ruido(semente, 2, 6.0)

    def fn(x, y, z):
        n = (0.5 + 0.5 * rui(x * 2.0, y * 2.0, z * 0.6))[:, None]
        musgo = np.clip(1.0 - z / 1.2, 0, 1)[:, None] * 0.35
        c = np.array(escuro) * (1 - n) + np.array(base) * n
        return c * (1 - musgo) + np.array([0.22, 0.30, 0.12]) * musgo
    return fn


def cor_pedra(semente, musgo=0.5):
    rui = Ruido(semente, 3, 1.6)

    def fn(x, y, z, nz=None):
        n = (0.5 + 0.5 * rui(x, y, z))[:, None]
        c = np.array([0.33, 0.32, 0.30]) * (1 - n) + np.array([0.52, 0.50, 0.46]) * n
        if nz is not None:
            m = np.clip((nz - 0.55) / 0.3, 0, 1)[:, None] * musgo * (0.6 + 0.4 * n)
            c = c * (1 - m) + np.array([0.25, 0.36, 0.14]) * m
        return c
    return fn


# --------------------------------------------------------------------------
# Modelos
# --------------------------------------------------------------------------
def pinheiro(semente, altura):
    rng = np.random.default_rng(semente)
    h = altura
    partes = {"Casca": [cone((0, 0, -0.2), (0, 0, h * 0.92), 0.32 * h / 12, 0.05, 0.05)]}
    partes["Casca"].append(cone((0, 0, -0.2), (0, 0, 0.6), 0.48 * h / 12, 0.33 * h / 12, 0.2))  # raiz
    saias = []
    camadas = int(rng.integers(6, 8))
    for i in range(camadas):
        t = i / (camadas - 1)
        z0 = h * (0.22 + 0.62 * t)
        z1 = z0 + h * (0.24 - 0.06 * t)
        r = h * (0.30 - 0.22 * t) * rng.uniform(0.9, 1.1)
        saias.append(saia_pinheiro(z0, z1, r, semente * 31 + i))
    saias.append(cone((0, 0, h * 0.82), (0, 0, h), h * 0.06, 0.02, 0.1))
    partes["Folhas"] = saias
    cores = {"Casca": cor_casca((0.36, 0.26, 0.18), (0.16, 0.11, 0.08), semente),
             "Folhas": cor_folhas((0.12, 0.26, 0.13), (0.22, 0.36, 0.18), (0.04, 0.10, 0.06), semente, h, h * 0.2)}
    return dict(partes=partes, cores=cores, passo={"Casca": 0.07, "Folhas": 0.11},
                tris={"Casca": 500, "Folhas": 2200}, suave={"Folhas": 1})


def carvalho(semente, altura):
    rng = np.random.default_rng(semente)
    h = altura
    rt = 0.42 * h / 11
    casca = [cone((0, 0, -0.3), (0, 0, h * 0.45), rt, rt * 0.75, 0.1),
             cone((0, 0, -0.3), (0, 0, 0.8), rt * 1.6, rt, 0.4)]
    pontas = [(0.0, 0.0, h * 0.78)]
    n = int(rng.integers(4, 6))
    a0 = rng.uniform(0, math.tau)
    for i in range(n):
        a = a0 + math.tau * i / n + rng.uniform(-0.3, 0.3)
        sai = h * rng.uniform(0.32, 0.45)
        b = (math.cos(a) * h * rng.uniform(0.22, 0.32), math.sin(a) * h * rng.uniform(0.22, 0.32),
             h * rng.uniform(0.6, 0.72))
        casca.append(cone((0, 0, sai), b, rt * 0.55, rt * 0.2, 0.12))
        pontas.append(b)
    rui = Ruido(semente + 3, 3, 1.9)
    folhas = []
    for p in pontas:
        r = h * rng.uniform(0.13, 0.17)
        folhas.append(esfera((p[0], p[1], p[2] + r * 0.4), r, 0.45, rui, 0.30))
        # tufos menores em volta: copa "couve-flor" em vez de bolha lisa
        for _ in range(4):
            d = rng.normal(size=3)
            d[2] = abs(d[2]) * 0.7
            d /= np.linalg.norm(d)
            q = (p[0] + d[0] * r * 0.85, p[1] + d[1] * r * 0.85, p[2] + r * 0.4 + d[2] * r * 0.8)
            folhas.append(esfera(q, r * rng.uniform(0.45, 0.65), 0.3, rui, 0.22))
    cores = {"Casca": cor_casca((0.38, 0.30, 0.22), (0.18, 0.14, 0.10), semente),
             "Folhas": cor_folhas((0.22, 0.38, 0.14), (0.42, 0.52, 0.20), (0.07, 0.15, 0.05), semente, h, h * 0.45)}
    return dict(partes={"Casca": casca, "Folhas": folhas}, cores=cores, passo={"Casca": 0.07, "Folhas": 0.12},
                tris={"Casca": 900, "Folhas": 3000}, suave={"Folhas": 1})


def arvore_morta(semente, altura):
    rng = np.random.default_rng(semente)
    h = altura
    rt = 0.45 * h / 9
    rui = Ruido(semente, 2, 3.0)
    casca = [cone((0, 0, -0.3), (0.2, 0.1, h * 0.85), rt, rt * 0.25, 0.1, rui, 0.03),
             cone((0, 0, -0.3), (0, 0, 0.9), rt * 1.7, rt, 0.4, rui, 0.04)]

    def galho(a, b, r, nivel):
        casca.append(cone(a, b, r, r * 0.35, 0.06))
        if nivel == 0:
            return
        for _ in range(int(rng.integers(1, 3))):
            t = rng.uniform(0.5, 0.9)
            p = tuple(np.array(a) + (np.array(b) - np.array(a)) * t)
            d = np.array(b) - np.array(a)
            d = d / np.linalg.norm(d) + rng.normal(size=3) * 0.8
            d[2] = abs(d[2]) * 0.6 + 0.2
            d = d / np.linalg.norm(d) * np.linalg.norm(np.array(b) - np.array(a)) * 0.55
            galho(p, tuple(np.array(p) + d), r * 0.5, nivel - 1)

    for i in range(int(rng.integers(4, 6))):
        z = h * rng.uniform(0.35, 0.8)
        a = rng.uniform(0, math.tau)
        L = h * rng.uniform(0.25, 0.4)
        b = (math.cos(a) * L, math.sin(a) * L, z + L * rng.uniform(0.2, 0.7))
        galho((0.1, 0.05, z), b, rt * 0.6, 2)
    cores = {"Casca": cor_casca((0.30, 0.28, 0.25), (0.12, 0.11, 0.10), semente)}
    return dict(partes={"Casca": casca}, cores=cores, passo={"Casca": 0.05}, tris={"Casca": 2200}, suave={})


def arbusto(semente, tam):
    rng = np.random.default_rng(semente)
    rui = Ruido(semente, 3, 2.5)
    folhas = []
    for _ in range(int(rng.integers(4, 7))):
        r = tam * rng.uniform(0.3, 0.45)
        c = (rng.normal() * tam * 0.3, rng.normal() * tam * 0.3, r * rng.uniform(0.6, 1.1))
        folhas.append(esfera(c, r, 0.25, rui, 0.12 * tam))
    cores = {"Folhas": cor_folhas((0.20, 0.36, 0.13), (0.40, 0.50, 0.18), (0.06, 0.14, 0.05), semente, tam, 0.0)}
    return dict(partes={"Folhas": folhas}, cores=cores, passo={"Folhas": 0.045 * tam},
                tris={"Folhas": 700}, suave={"Folhas": 1})


def facetas(prim, semente, n, tam):
    """Corta a forma com planos aleatórios: arestas de pedra quebrada."""
    rng = np.random.default_rng(semente)
    planos = []
    for _ in range(n):
        d = rng.normal(size=3)
        d[2] = abs(d[2]) * 0.8 + 0.1
        d /= np.linalg.norm(d)
        planos.append((d, tam * rng.uniform(0.32, 0.45)))
    fn0 = prim.fn

    def f(x, y, z):
        v = fn0(x, y, z)
        for d, off in planos:
            v = np.maximum(v, x * d[0] + y * d[1] + (z - tam * 0.3) * d[2] - off)
        return v
    prim.fn = f
    return prim


def pedra(semente, tam, achatada=0.7):
    rng = np.random.default_rng(semente)
    rui = Ruido(semente, 4, 2.6 / tam)
    corpo = elips((0, 0, tam * 0.3 * achatada), (tam * rng.uniform(0.5, 0.62), tam * rng.uniform(0.4, 0.52),
                                                 tam * 0.55 * achatada), 0.2 * tam, rui, 0.10 * tam)
    pr = [facetas(corpo, semente + 1, 7, tam)]
    for _ in range(int(rng.integers(1, 3))):
        c = (rng.normal() * tam * 0.3, rng.normal() * tam * 0.3, tam * 0.15)
        pr.append(facetas(elips(c, (tam * 0.3, tam * 0.3, tam * 0.3 * achatada), 0.08 * tam, rui, 0.08 * tam),
                          semente + 5, 4, tam * 0.6))
    return dict(partes={"Pedra": pr}, cores={"Pedra": cor_pedra(semente)}, passo={"Pedra": tam * 0.025},
                tris={"Pedra": 1000 if tam < 2 else 1800}, suave={}, chao=-0.08 * tam)


def tronco_caido(semente, comp):
    rng = np.random.default_rng(semente)
    rui = Ruido(semente, 2, 4.0)
    r = 0.42
    pr = [cone((-comp / 2, 0, r * 0.85), (comp / 2, 0.1, r * 0.75), r, r * 0.8, 0.05, rui, 0.02)]
    # raízes arrancadas numa ponta e tocos de galho
    for i in range(6):
        a = math.tau * i / 6 + rng.uniform(-0.3, 0.3)
        pr.append(cone((-comp / 2, 0, r * 0.85), (-comp / 2 - 0.7, math.cos(a) * 1.0, r * 0.85 + math.sin(a) * 1.0),
                       0.16, 0.03, 0.15))
    for i in range(3):
        x = rng.uniform(-comp * 0.3, comp * 0.4)
        a = rng.uniform(0.4, 2.7)
        pr.append(cone((x, 0, r), (x + 0.3, math.cos(a) * 0.9, r + math.sin(a) * 0.9), 0.11, 0.04, 0.08))
    rui2 = Ruido(semente + 1, 2, 1.0)

    def cor(x, y, z):
        base = cor_casca((0.36, 0.28, 0.20), (0.15, 0.11, 0.08), semente)(x, y, z)
        m = np.clip((z - r * 1.2) / 0.3, 0, 1)[:, None] * (0.5 + 0.5 * rui2(x, y, z))[:, None]
        return base * (1 - m) + np.array([0.24, 0.34, 0.13]) * m
    return dict(partes={"Madeira": pr}, cores={"Madeira": cor}, passo={"Madeira": 0.05},
                tris={"Madeira": 1500}, suave={})


def toco(semente):
    rui = Ruido(semente, 2, 5.0)
    pr = [cone((0, 0, -0.2), (0, 0, 0.55), 0.45, 0.38, 0.05, rui, 0.025),
          cone((0, 0, -0.2), (0, 0, 0.2), 0.65, 0.45, 0.25)]
    for i in range(4):
        a = math.tau * i / 4 + 0.4
        pr.append(cone((0, 0, 0.1), (math.cos(a) * 0.9, math.sin(a) * 0.9, -0.1), 0.18, 0.06, 0.2))

    def cor(x, y, z):
        c = cor_casca((0.36, 0.28, 0.20), (0.15, 0.11, 0.08), semente)(x, y, z)
        topo = (z > 0.5)[:, None] & (np.sqrt(x * x + y * y) < 0.33)[:, None]
        anel = (0.5 + 0.5 * np.sin(np.sqrt(x * x + y * y) * 60.0))[:, None]
        return np.where(topo, np.array([0.62, 0.48, 0.32]) * (0.85 + 0.15 * anel), c)
    return dict(partes={"Madeira": pr}, cores={"Madeira": cor}, passo={"Madeira": 0.03},
                tris={"Madeira": 900}, suave={})


def cogumelos(semente):
    rng = np.random.default_rng(semente)
    caule, chapeu = [], []
    for _ in range(int(rng.integers(5, 8))):
        x, y = rng.normal() * 0.35, rng.normal() * 0.35
        hh = rng.uniform(0.15, 0.45)
        r = rng.uniform(0.07, 0.16)
        caule.append(cone((x, y, 0), (x, y, hh), r * 0.35, r * 0.25, 0.02))
        chapeu.append(elips((x, y, hh), (r, r, r * 0.45), 0.01))

    def cor_c(x, y, z):
        return np.tile(np.array([0.85, 0.82, 0.72]), (len(x), 1))

    def cor_b(x, y, z):
        return np.tile(np.array([0.6, 0.85, 1.0]), (len(x), 1))
    return dict(partes={"Casca": caule, "Brilho": chapeu}, cores={"Casca": cor_c, "Brilho": cor_b},
                passo={"Casca": 0.012, "Brilho": 0.012}, tris={"Casca": 400, "Brilho": 500}, suave={})


# Malhas feitas direto (folhas finas, tábuas): devolvem (vértices, triângulos, cores) por material
def capim(semente):
    rng = np.random.default_rng(semente)
    V, T, C = [], [], []
    for _ in range(14):
        a = rng.uniform(0, math.tau)
        x0, y0 = rng.normal() * 0.12, rng.normal() * 0.12
        h = rng.uniform(0.3, 0.6)
        inc = rng.uniform(0.1, 0.35)
        w = 0.025
        dx, dy = -math.sin(a) * w, math.cos(a) * w
        ox, oy = math.cos(a) * inc, math.sin(a) * inc
        i = len(V)
        V += [(x0 - dx, y0 - dy, 0), (x0 + dx, y0 + dy, 0),
              (x0 + ox * 0.4 - dx * 0.6, y0 + oy * 0.4 - dy * 0.6, h * 0.55),
              (x0 + ox * 0.4 + dx * 0.6, y0 + oy * 0.4 + dy * 0.6, h * 0.55),
              (x0 + ox, y0 + oy, h)]
        T += [(i, i + 1, i + 3), (i, i + 3, i + 2), (i + 2, i + 3, i + 4)]
        tom = rng.uniform(0.85, 1.15)
        C += [(0.10 * tom, 0.20 * tom, 0.06)] * 2 + [(0.22 * tom, 0.38 * tom, 0.12)] * 2 + [(0.42 * tom, 0.52 * tom, 0.20)]
    return {"Folhas": (V, T, C)}


def samambaia(semente):
    rng = np.random.default_rng(semente)
    V, T, C = [], [], []
    for f in range(int(rng.integers(6, 9))):
        a = math.tau * f / 7 + rng.uniform(-0.2, 0.2)
        L = rng.uniform(0.7, 1.0)
        ux, uy = math.cos(a), math.sin(a)
        px, py = -uy, ux
        pts = []
        for s in range(8):
            t = s / 7
            d = L * t
            z = 0.55 * math.sin(t * 2.6) * L
            pts.append((ux * d, uy * d, z, 0.13 * math.sin(t * math.pi) * L + 0.01))
        for s in range(7):
            x0, y0, z0, w0 = pts[s]
            x1, y1, z1, w1 = pts[s + 1]
            i = len(V)
            V += [(x0 - px * w0, y0 - py * w0, z0), (x0 + px * w0, y0 + py * w0, z0),
                  (x1 - px * w1, y1 - py * w1, z1), (x1 + px * w1, y1 + py * w1, z1),
                  (x0, y0, z0 + 0.02)]
            T += [(i + 4, i, i + 2), (i + 4, i + 3, i + 1), (i + 4, i + 2, i + 3)]
            tom = rng.uniform(0.9, 1.1)
            C += [(0.12 * tom, 0.28 * tom, 0.08)] * 4 + [(0.20, 0.36, 0.12)]
    return {"Folhas": (V, T, C)}


def ponte(semente, comp=16.0, larg=4.2):
    """Ponte de tábuas: deque no nível do chão (z ~ 0.08), postes e corrimãos."""
    rng = np.random.default_rng(semente)
    V, T, C = [], [], []

    def caixa(c, s, rot=0.0, cor=(0.45, 0.33, 0.22)):
        i = len(V)
        hx, hy, hz = s[0] / 2, s[1] / 2, s[2] / 2
        cr, sr = math.cos(rot), math.sin(rot)
        for dx in (-hx, hx):
            for dy in (-hy, hy):
                for dz in (-hz, hz):
                    V.append((c[0] + dx * cr - dy * sr, c[1] + dx * sr + dy * cr, c[2] + dz))
        faces = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
        for a, b, cc, d in faces:
            T.append((i + a, i + b, i + cc))
            T.append((i + a, i + cc, i + d))
        tom = rng.uniform(0.8, 1.15)
        C.extend([(cor[0] * tom, cor[1] * tom, cor[2] * tom)] * 8)

    n = int(comp / 0.32)
    for k in range(n):
        x = -comp / 2 + (k + 0.5) * comp / n
        caixa((x, rng.uniform(-0.05, 0.05), -0.02), (0.29, larg + rng.uniform(-0.15, 0.15), 0.16), rng.uniform(-0.03, 0.03))
    for s in (-1, 1):
        caixa((0, s * (larg / 2 - 0.2), -0.25), (comp + 0.6, 0.28, 0.3), 0.0, (0.30, 0.22, 0.15))  # vigas
        for k in range(6):
            x = -comp / 2 + 0.3 + k * (comp - 0.6) / 5
            caixa((x, s * (larg / 2 + 0.05), 0.55), (0.22, 0.22, 1.3 if k in (0, 5) else 1.1), 0.0, (0.32, 0.24, 0.16))
        caixa((0, s * (larg / 2 + 0.05), 1.05), (comp - 0.2, 0.14, 0.14), 0.0, (0.40, 0.30, 0.20))
        for k in range(5):  # pilares dentro do rio
            x = -comp / 2 + 2.0 + k * (comp - 4.0) / 4
            caixa((x, s * (larg / 2 - 0.3), -0.9), (0.3, 0.3, 1.6), 0.0, (0.25, 0.19, 0.13))
    return {"Madeira": (V, T, C)}


MODELOS = {
    "pinheiro_a": lambda: pinheiro(11, 13.0),
    "pinheiro_b": lambda: pinheiro(23, 9.5),
    "carvalho_a": lambda: carvalho(5, 11.0),
    "carvalho_b": lambda: carvalho(17, 8.5),
    "arvore_morta": lambda: arvore_morta(9, 9.0),
    "arbusto_a": lambda: arbusto(3, 1.4),
    "arbusto_b": lambda: arbusto(8, 1.0),
    "pedra_a": lambda: pedra(4, 1.2),
    "pedra_b": lambda: pedra(12, 1.8, 0.55),
    "rocha_grande": lambda: pedra(21, 4.5, 0.8),
    "tronco_caido": lambda: tronco_caido(6, 7.5),
    "toco": lambda: toco(2),
    "cogumelos": lambda: cogumelos(7),
    "capim": lambda: capim(1),
    "samambaia": lambda: samambaia(2),
    "ponte": lambda: ponte(3),
}
