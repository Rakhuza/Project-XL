"""Formas das feras (lobo, javali, urso, cervo corrompido e aranha gigante),
descritas como campos de distância (SDF), mais o esqueleto de cada uma.

Para facilitar a leitura, tudo é escrito em (frente, lado, cima), em metros:
frente > 0 é o focinho, lado > 0 é o lado esquerdo do bicho.
`gerar_feras.py` converte para o Blender (frente = -Y, esquerda = +X, Z para cima).

Cada primitiva leva o nome do osso que a move; os pesos do esqueleto saem
dessa ligação (perto de onde duas partes se fundem, o peso se mistura).

Grupos de material:
  Pelo     corpo (cor por vértice: barriga mais clara, focinho, listras...)
  Detalhe  garras, presas, chifres, espinhos, ferrões
  Olhos    olhos (brilham no jogo)
"""
import math

import numpy as np


def _len(x, y, z):
    return np.sqrt(x * x + y * y + z * z)


def P(f, l, c):
    """(frente, lado, cima) -> coordenadas do Blender."""
    return (l, -f, c)


class Prim:
    def __init__(self, fn, lo, hi, osso, k):
        self.fn = fn
        self.lo = np.array(lo, dtype=np.float32)
        self.hi = np.array(hi, dtype=np.float32)
        self.osso = osso
        self.k = k

    def __call__(self, x, y, z):
        return self.fn(x, y, z)


def elipsoide(c, r, osso, k=0.04):
    """c em (frente, lado, cima); r = raios (frente, lado, cima)."""
    cx, cy, cz = P(*c)
    rx, ry, rz = r[1], r[0], r[2]

    def f(x, y, z):
        px, py, pz = x - cx, y - cy, z - cz
        k0 = _len(px / rx, py / ry, pz / rz)
        k1 = _len(px / (rx * rx), py / (ry * ry), pz / (rz * rz))
        return k0 * (k0 - 1.0) / np.maximum(k1, 1e-6)
    cc = np.array((cx, cy, cz))
    rr = np.array((rx, ry, rz))
    return Prim(f, cc - rr, cc + rr, osso, k)


def cone(a, b, ra, rb, osso, k=0.03):
    """Cápsula afinada entre a e b (frente, lado, cima)."""
    a = np.array(P(*a), dtype=np.float32)
    b = np.array(P(*b), dtype=np.float32)
    ab = b - a
    L2 = max(float(ab @ ab), 1e-9)

    def f(x, y, z):
        px, py, pz = x - a[0], y - a[1], z - a[2]
        t = np.clip((px * ab[0] + py * ab[1] + pz * ab[2]) / L2, 0.0, 1.0)
        dx, dy, dz = px - ab[0] * t, py - ab[1] * t, pz - ab[2] * t
        return _len(dx, dy, dz) - (ra + (rb - ra) * t)
    r = max(ra, rb)
    return Prim(f, np.minimum(a, b) - r, np.maximum(a, b) + r, osso, k)


def curva(pontos, raios, osso, k=0.01):
    """Chifre/presa curvo: cones encadeados."""
    return [cone(pontos[i], pontos[i + 1], raios[i], raios[i + 1], osso, k)
            for i in range(len(pontos) - 1)]


def espelho(fn):
    """Chama fn(s) para s = +1 (esquerda) e -1 (direita)."""
    return fn(1.0) + fn(-1.0)


def lado(s):
    return "Left" if s > 0 else "Right"


# --------------------------------------------------------------------------
# Quadrúpedes
# --------------------------------------------------------------------------
def _perna(nome, pts, raios, pata, k_tronco=0.06):
    """pts: ombro/quadril, cotovelo/joelho, pulso/jarrete, pata (f, l, c)."""
    a, b, c, d = pts
    ps = [
        cone(a, b, raios[0], raios[1], nome + "Upper", k_tronco),
        cone(b, c, raios[1] * 0.85, raios[2], nome + "Lower", 0.03),
        cone(c, d, raios[2], raios[3], nome + "Foot", 0.02),
        elipsoide((d[0] + pata[0] * 0.35, d[1], pata[2]), pata, nome + "Foot", 0.03),
    ]
    return ps


def _ossos_quadrupede(J):
    """J: juntas nomeadas. Devolve [(osso, cabeça, ponta, pai)]."""
    o = [
        ("Hips", J["quadril"], J["meio"], "Root"),
        ("Spine", J["meio"], J["peito"], "Hips"),
        ("Chest", J["peito"], J["base_pescoco"], "Spine"),
        ("Neck", J["base_pescoco"], J["cabeca"], "Chest"),
        ("Head", J["cabeca"], J["focinho"], "Neck"),
        ("Jaw", J["mandibula"], J["queixo"], "Head"),
        ("Tail1", J["cauda0"], J["cauda1"], "Hips"),
        ("Tail2", J["cauda1"], J["cauda2"], "Tail1"),
    ]
    for s in (1.0, -1.0):
        L = lado(s)
        for parte, pai in (("Front", "Chest"), ("Hind", "Hips")):
            p = J[parte.lower()]
            m = lambda v: (v[0], v[1] * s, v[2])  # noqa: E731
            o += [
                (parte + L + "Upper", m(p[0]), m(p[1]), pai),
                (parte + L + "Lower", m(p[1]), m(p[2]), parte + L + "Upper"),
                (parte + L + "Foot", m(p[2]), m(p[3]), parte + L + "Lower"),
            ]
    return o


def _pernas(J, raios_f, raios_h, pata_f, pata_h, k_tronco=0.06):
    ps = []
    for s in (1.0, -1.0):
        L = lado(s)
        for parte, raios, pata in (("Front", raios_f, pata_f), ("Hind", raios_h, pata_h)):
            pts = [(v[0], v[1] * s, v[2]) for v in J[parte.lower()]]
            ps += _perna(parte + L, pts, raios, pata, k_tronco)
    return ps


def lobo():
    J = {
        "quadril": (-0.38, 0, 0.64), "meio": (-0.06, 0, 0.66), "peito": (0.24, 0, 0.64),
        "base_pescoco": (0.38, 0, 0.74), "cabeca": (0.55, 0, 0.88), "focinho": (0.83, 0, 0.84),
        "mandibula": (0.58, 0, 0.83), "queixo": (0.79, 0, 0.80),
        "cauda0": (-0.52, 0, 0.66), "cauda1": (-0.72, 0, 0.48), "cauda2": (-0.80, 0, 0.30),
        "front": [(0.26, 0.11, 0.56), (0.21, 0.115, 0.37), (0.24, 0.11, 0.10), (0.27, 0.11, 0.03)],
        "hind": [(-0.40, 0.11, 0.58), (-0.27, 0.12, 0.40), (-0.45, 0.11, 0.17), (-0.42, 0.11, 0.03)],
    }
    pelo = [
        elipsoide((0.20, 0, 0.60), (0.30, 0.165, 0.23), "Chest", 0.08),
        elipsoide((-0.05, 0, 0.63), (0.30, 0.145, 0.16), "Spine", 0.08),
        elipsoide((-0.36, 0, 0.64), (0.20, 0.135, 0.15), "Hips", 0.08),
        elipsoide((0.38, 0, 0.75), (0.16, 0.16, 0.19), "Neck", 0.08),   # juba
        cone((0.36, 0, 0.72), (0.53, 0, 0.88), 0.12, 0.09, "Neck", 0.06),
        elipsoide((0.58, 0, 0.90), (0.13, 0.10, 0.095), "Head", 0.05),
        cone((0.64, 0, 0.875), (0.82, 0, 0.845), 0.065, 0.038, "Head", 0.04),
        elipsoide((0.825, 0, 0.848), (0.028, 0.03, 0.025), "Head", 0.015),
        cone((0.62, 0, 0.82), (0.785, 0, 0.805), 0.042, 0.024, "Jaw", 0.02),
    ]
    pelo += espelho(lambda s: [
        cone((0.555, 0.06 * s, 0.97), (0.545, 0.085 * s, 1.09), 0.042, 0.006, "Head", 0.025),
        elipsoide((0.62, 0.085 * s, 0.87), (0.07, 0.04, 0.05), "Head", 0.04),  # bochechas
    ])
    pelo += [
        cone((-0.52, 0, 0.67), (-0.72, 0, 0.48), 0.055, 0.075, "Tail1", 0.05),
        cone((-0.72, 0, 0.48), (-0.81, 0, 0.29), 0.075, 0.03, "Tail2", 0.03),
    ]
    pelo += _pernas(J, (0.08, 0.052, 0.036, 0.03), (0.10, 0.058, 0.034, 0.03),
                    (0.055, 0.04, 0.032), (0.055, 0.04, 0.032))
    detalhe = espelho(lambda s: [
        cone((0.70, 0.03 * s, 0.815), (0.70, 0.03 * s, 0.775), 0.008, 0.002, "Jaw", 0.0),  # caninos
    ])
    for s in (1.0, -1.0):
        for parte, pf in (("Front", 0.27), ("Hind", -0.42)):
            for dl in (-0.025, 0.0, 0.025):
                detalhe.append(cone((pf + 0.05, (0.11 + dl) * s, 0.025), (pf + 0.085, (0.11 + dl) * s, 0.004),
                                    0.008, 0.002, parte + lado(s) + "Foot", 0.0))
    olhos = espelho(lambda s: [elipsoide((0.665, 0.058 * s, 0.925), (0.018, 0.016, 0.016), "Head", 0.0)])

    def cor(f, l, c):
        base = np.array([0.42, 0.40, 0.38])
        costas = np.array([0.20, 0.19, 0.18])
        barriga = np.array([0.78, 0.74, 0.66])
        # mais escuro em cima, claro embaixo (contra-sombreamento)
        t = np.clip((c - 0.52) / 0.2, 0.0, 1.0)[:, None]
        col = barriga * (1 - t) + base * t
        dorso = np.clip((c - 0.70) / 0.08, 0, 1)[:, None] * (f < 0.45)[:, None]
        col = col * (1 - dorso) + costas * dorso
        # focinho e bochechas claros, ponta do nariz preta
        rosto = ((f > 0.62) & (c < 0.87))[:, None]
        col = np.where(rosto, barriga, col)
        nariz = (f > 0.80)[:, None] & (c > 0.825)[:, None]
        col = np.where(nariz, np.array([0.05, 0.05, 0.05]), col)
        orelha = (c > 1.0)[:, None]
        col = np.where(orelha, costas, col)
        ponta_cauda = (f < -0.76)[:, None]
        col = np.where(ponta_cauda, costas * 0.6, col)
        patas = (c < 0.12)[:, None]
        col = np.where(patas, base * 0.7, col)
        return col

    return dict(nome="lobo", J=J, ossos=_ossos_quadrupede(J), pelo=pelo, detalhe=detalhe, olhos=olhos,
                cor=cor, cor_detalhe=(0.85, 0.82, 0.72), passo=0.010, tris=7500, tau=0.025)


def javali():
    J = {
        "quadril": (-0.42, 0, 0.66), "meio": (-0.05, 0, 0.72), "peito": (0.30, 0, 0.72),
        "base_pescoco": (0.42, 0, 0.74), "cabeca": (0.56, 0, 0.70), "focinho": (0.92, 0, 0.42),
        "mandibula": (0.62, 0, 0.50), "queixo": (0.86, 0, 0.38),
        "cauda0": (-0.62, 0, 0.70), "cauda1": (-0.70, 0, 0.58), "cauda2": (-0.72, 0, 0.45),
        "front": [(0.32, 0.14, 0.50), (0.30, 0.15, 0.30), (0.32, 0.14, 0.09), (0.34, 0.14, 0.03)],
        "hind": [(-0.44, 0.13, 0.56), (-0.33, 0.14, 0.36), (-0.47, 0.13, 0.15), (-0.45, 0.13, 0.03)],
    }
    pelo = [
        elipsoide((0.22, 0, 0.66), (0.40, 0.25, 0.32), "Chest", 0.10),   # dianteira pesada
        elipsoide((-0.10, 0, 0.66), (0.36, 0.22, 0.25), "Spine", 0.10),
        elipsoide((-0.42, 0, 0.64), (0.24, 0.19, 0.20), "Hips", 0.10),
        elipsoide((0.20, 0, 0.92), (0.34, 0.08, 0.12), "Chest", 0.08),   # crina
        elipsoide((0.48, 0, 0.66), (0.20, 0.20, 0.22), "Neck", 0.10),
        cone((0.55, 0, 0.66), (0.86, 0, 0.44), 0.19, 0.075, "Head", 0.08),
        elipsoide((0.92, 0, 0.425), (0.03, 0.075, 0.065), "Head", 0.02),   # disco do focinho
        cone((0.60, 0, 0.52), (0.84, 0, 0.37), 0.08, 0.04, "Jaw", 0.03),
    ]
    pelo += espelho(lambda s: [
        cone((0.52, 0.11 * s, 0.80), (0.44, 0.17 * s, 0.92), 0.05, 0.01, "Head", 0.03),
    ])
    pelo += [
        cone((-0.62, 0, 0.70), (-0.70, 0, 0.58), 0.025, 0.02, "Tail1", 0.02),
        cone((-0.70, 0, 0.58), (-0.72, 0, 0.45), 0.02, 0.03, "Tail2", 0.01),
    ]
    pelo += _pernas(J, (0.10, 0.06, 0.04, 0.035), (0.12, 0.065, 0.038, 0.035),
                    (0.045, 0.045, 0.035), (0.045, 0.045, 0.035), k_tronco=0.08)
    detalhe = espelho(lambda s: curva(
        [(0.80, 0.07 * s, 0.42), (0.86, 0.10 * s, 0.47), (0.86, 0.12 * s, 0.56), (0.82, 0.12 * s, 0.61)],
        [0.022, 0.018, 0.012, 0.003], "Jaw"))
    for s in (1.0, -1.0):  # cascos
        for parte, pf in (("Front", 0.34), ("Hind", -0.45)):
            detalhe.append(elipsoide((pf + 0.025, 0.14 * s, 0.03), (0.045, 0.045, 0.032), parte + lado(s) + "Foot", 0.0))
    olhos = espelho(lambda s: [elipsoide((0.66, 0.11 * s, 0.66), (0.016, 0.014, 0.014), "Head", 0.0)])

    def cor(f, l, c):
        base = np.array([0.42, 0.32, 0.24])
        escuro = np.array([0.20, 0.15, 0.11])
        t = np.clip((c - 0.40) / 0.4, 0, 1)[:, None]
        col = escuro * (1 - t) + base * t
        crina = (c > 0.92)[:, None]
        col = np.where(crina, escuro, col)
        focinho = (f > 0.88)[:, None]
        col = np.where(focinho, np.array([0.35, 0.22, 0.22]), col)
        return col

    return dict(nome="javali", J=J, ossos=_ossos_quadrupede(J), pelo=pelo, detalhe=detalhe, olhos=olhos,
                cor=cor, cor_detalhe=(0.88, 0.84, 0.70), passo=0.011, tris=7000, tau=0.03)


def urso():
    J = {
        "quadril": (-0.62, 0, 0.95), "meio": (-0.15, 0, 1.05), "peito": (0.35, 0, 1.08),
        "base_pescoco": (0.55, 0, 1.08), "cabeca": (0.80, 0, 1.10), "focinho": (1.15, 0, 1.00),
        "mandibula": (0.86, 0, 0.98), "queixo": (1.08, 0, 0.92),
        "cauda0": (-0.88, 0, 0.98), "cauda1": (-0.93, 0, 0.92), "cauda2": (-0.95, 0, 0.86),
        "front": [(0.40, 0.22, 0.78), (0.36, 0.24, 0.45), (0.40, 0.23, 0.12), (0.48, 0.23, 0.05)],
        "hind": [(-0.62, 0.21, 0.80), (-0.48, 0.23, 0.50), (-0.66, 0.22, 0.16), (-0.56, 0.22, 0.05)],
    }
    pelo = [
        elipsoide((0.28, 0, 0.95), (0.50, 0.36, 0.40), "Chest", 0.14),
        elipsoide((0.30, 0, 1.25), (0.28, 0.22, 0.16), "Chest", 0.12),   # corcova
        elipsoide((-0.20, 0, 0.95), (0.48, 0.36, 0.38), "Spine", 0.14),
        elipsoide((-0.58, 0, 0.92), (0.32, 0.31, 0.33), "Hips", 0.14),
        cone((0.52, 0, 1.06), (0.80, 0, 1.08), 0.27, 0.20, "Neck", 0.10),
        elipsoide((0.84, 0, 1.11), (0.20, 0.19, 0.17), "Head", 0.08),
        cone((0.92, 0, 1.06), (1.14, 0, 1.00), 0.10, 0.06, "Head", 0.06),
        elipsoide((1.155, 0, 1.005), (0.03, 0.045, 0.035), "Head", 0.02),
        cone((0.90, 0, 0.97), (1.09, 0, 0.93), 0.065, 0.04, "Jaw", 0.03),
        cone((-0.88, 0, 0.98), (-0.95, 0, 0.88), 0.06, 0.04, "Tail1", 0.03),
    ]
    pelo += espelho(lambda s: [
        elipsoide((0.80, 0.14 * s, 1.27), (0.045, 0.03, 0.05), "Head", 0.04),
    ])
    pelo += _pernas(J, (0.18, 0.13, 0.10, 0.09), (0.20, 0.13, 0.09, 0.09),
                    (0.11, 0.10, 0.055), (0.13, 0.10, 0.055), k_tronco=0.12)
    detalhe = []
    for s in (1.0, -1.0):  # garras
        for parte, pf, comp in (("Front", 0.48, 0.07), ("Hind", -0.56, 0.04)):
            for dl in (-0.06, -0.03, 0.0, 0.03, 0.06):
                detalhe.append(cone((pf + 0.09, (0.23 + dl) * s, 0.05), (pf + 0.09 + comp, (0.23 + dl) * s, 0.01),
                                    0.014, 0.003, parte + lado(s) + "Foot", 0.0))
    detalhe += espelho(lambda s: [
        cone((1.03, 0.04 * s, 0.98), (1.03, 0.04 * s, 0.93), 0.012, 0.003, "Jaw", 0.0)])
    olhos = espelho(lambda s: [elipsoide((0.97, 0.09 * s, 1.14), (0.02, 0.018, 0.018), "Head", 0.0)])

    def cor(f, l, c):
        base = np.array([0.44, 0.30, 0.18])
        escuro = np.array([0.24, 0.16, 0.10])
        t = np.clip((c - 0.25) / 0.6, 0, 1)[:, None]
        col = escuro * (1 - t) + base * t
        focinho = (f > 1.0)[:, None]
        col = np.where(focinho, np.array([0.45, 0.35, 0.25]), col)
        nariz = ((f > 1.13) & (c > 0.98))[:, None]
        col = np.where(nariz, np.array([0.05, 0.04, 0.04]), col)
        return col

    return dict(nome="urso", J=J, ossos=_ossos_quadrupede(J), pelo=pelo, detalhe=detalhe, olhos=olhos,
                cor=cor, cor_detalhe=(0.20, 0.18, 0.16), passo=0.014, tris=8000, tau=0.045)


def cervo():
    """Cervo corrompido: galhada com espinhos e espinhos nas costas."""
    J = {
        "quadril": (-0.55, 0, 1.15), "meio": (-0.10, 0, 1.15), "peito": (0.38, 0, 1.18),
        "base_pescoco": (0.52, 0, 1.30), "cabeca": (0.78, 0, 1.78), "focinho": (1.08, 0, 1.62),
        "mandibula": (0.84, 0, 1.66), "queixo": (1.04, 0, 1.57),
        "cauda0": (-0.76, 0, 1.20), "cauda1": (-0.84, 0, 1.10), "cauda2": (-0.86, 0, 1.00),
        "front": [(0.40, 0.14, 1.00), (0.38, 0.15, 0.66), (0.42, 0.14, 0.22), (0.45, 0.14, 0.04)],
        "hind": [(-0.58, 0.14, 1.02), (-0.42, 0.15, 0.70), (-0.66, 0.14, 0.30), (-0.62, 0.14, 0.04)],
    }
    pelo = [
        elipsoide((0.28, 0, 1.12), (0.34, 0.20, 0.26), "Chest", 0.10),
        elipsoide((-0.12, 0, 1.12), (0.36, 0.18, 0.21), "Spine", 0.10),
        elipsoide((-0.52, 0, 1.13), (0.24, 0.17, 0.21), "Hips", 0.10),
        cone((0.42, 0, 1.22), (0.76, 0, 1.74), 0.15, 0.085, "Neck", 0.08),
        elipsoide((0.50, 0, 1.25), (0.14, 0.15, 0.20), "Neck", 0.08),
        elipsoide((0.81, 0, 1.78), (0.12, 0.085, 0.09), "Head", 0.05),
        cone((0.86, 0, 1.75), (1.07, 0, 1.63), 0.07, 0.04, "Head", 0.05),
        cone((0.86, 0, 1.69), (1.03, 0, 1.585), 0.04, 0.025, "Jaw", 0.02),
        cone((-0.76, 0, 1.20), (-0.84, 0, 1.10), 0.05, 0.04, "Tail1", 0.03),
        cone((-0.84, 0, 1.10), (-0.86, 0, 1.02), 0.04, 0.02, "Tail2", 0.02),
    ]
    pelo += espelho(lambda s: [
        cone((0.74, 0.07 * s, 1.84), (0.70, 0.19 * s, 1.92), 0.04, 0.012, "Head", 0.02),
    ])
    pelo += _pernas(J, (0.09, 0.048, 0.03, 0.028), (0.11, 0.055, 0.03, 0.028),
                    (0.04, 0.03, 0.035), (0.04, 0.03, 0.035), k_tronco=0.08)
    # galhada: tronco principal com pontas, mais espinhos tortos
    detalhe = []
    for s in (1.0, -1.0):
        base = [(0.76, 0.05 * s, 1.88), (0.72, 0.14 * s, 2.10), (0.62, 0.26 * s, 2.30),
                (0.50, 0.34 * s, 2.46), (0.42, 0.36 * s, 2.62)]
        detalhe += curva(base, [0.035, 0.03, 0.024, 0.018, 0.006], "Head")
        for (a, b) in [((0.72, 0.14 * s, 2.10), (0.88, 0.22 * s, 2.30)),
                       ((0.62, 0.26 * s, 2.30), (0.70, 0.40 * s, 2.52)),
                       ((0.50, 0.34 * s, 2.46), (0.40, 0.50 * s, 2.58)),
                       ((0.70, 0.17 * s, 2.18), (0.60, 0.12 * s, 2.40))]:
            detalhe.append(cone(a, b, 0.018, 0.004, "Head", 0.008))
        for (a, b) in [((0.66, 0.22 * s, 2.24), (0.70, 0.30 * s, 2.28)),
                       ((0.55, 0.31 * s, 2.40), (0.52, 0.40 * s, 2.40)),
                       ((0.80, 0.19 * s, 2.22), (0.86, 0.17 * s, 2.32))]:
            detalhe.append(cone(a, b, 0.010, 0.002, "Head", 0.005))
        for parte, pf in (("Front", 0.45), ("Hind", -0.62)):  # cascos
            detalhe.append(elipsoide((pf + 0.03, 0.14 * s, 0.035), (0.045, 0.035, 0.04), parte + lado(s) + "Foot", 0.0))
    # espinhos tortos saindo do dorso (a corrupção)
    for i, (f, inc) in enumerate([(0.36, 0.10), (0.22, -0.06), (0.08, 0.12), (-0.08, -0.08),
                                  (-0.24, 0.10), (-0.40, -0.05), (-0.55, 0.08)]):
        osso = "Chest" if f > 0.15 else ("Spine" if f > -0.35 else "Hips")
        alto = 1.36 if f > 0.15 else 1.30
        detalhe.append(cone((f, 0.0, alto - 0.04), (f - 0.06, inc, alto + 0.16 + 0.03 * (i % 2)),
                            0.022, 0.003, osso, 0.01))
    olhos = espelho(lambda s: [elipsoide((0.90, 0.068 * s, 1.80), (0.02, 0.016, 0.018), "Head", 0.0)])

    def cor(f, l, c):
        base = np.array([0.48, 0.35, 0.24])
        escuro = np.array([0.16, 0.15, 0.13])
        barriga = np.array([0.70, 0.64, 0.54])
        t = np.clip((c - 0.95) / 0.2, 0, 1)[:, None]
        col = barriga * (1 - t) + base * t
        pernas = (c < 0.85)[:, None]
        col = np.where(pernas, base * 0.8, col)
        # manchas de podridão escura subindo pelo dorso e pescoço
        ruido = (np.sin(f * 23.0 + l * 7.0) * np.sin(c * 19.0 + f * 5.0) + np.sin(l * 31.0) * 0.4)
        podre = ((ruido > 0.25) & (c > 1.05))[:, None]
        col = np.where(podre, escuro, col)
        dorso = (c > 1.32)[:, None] & (f < 0.5)[:, None]
        col = np.where(dorso, escuro, col)
        cauda = (f < -0.78)[:, None]
        col = np.where(cauda, barriga, col)
        nariz = ((f > 1.05) & (c > 1.6))[:, None]
        col = np.where(nariz, np.array([0.05, 0.05, 0.05]), col)
        return col

    return dict(nome="cervo", J=J, ossos=_ossos_quadrupede(J), pelo=pelo, detalhe=detalhe, olhos=olhos,
                cor=cor, cor_detalhe=(0.20, 0.17, 0.14), passo=0.012, tris=9000, tau=0.03)


# --------------------------------------------------------------------------
# Aranha gigante
# --------------------------------------------------------------------------
## Pernas da aranha: (ângulo de saída em graus, 0 = frente), comprimento relativo
PERNAS_ARANHA = [(38, 1.00), (72, 0.92), (110, 0.88), (145, 1.05)]


def _pernas_aranha():
    """Juntas de cada perna: base no cefalotórax, joelho alto, tornozelo, ponta."""
    out = {}
    for s in (1.0, -1.0):
        for i, (ang, comp) in enumerate(PERNAS_ARANHA):
            a = math.radians(ang)
            d = (math.cos(a), math.sin(a) * s)
            base = (0.12 + 0.10 * d[0], 0.09 * d[1], 0.42)
            joelho = (base[0] + d[0] * 0.38 * comp, base[1] + d[1] * 0.38 * comp, 0.78)
            tornoz = (base[0] + d[0] * 0.80 * comp, base[1] + d[1] * 0.80 * comp, 0.32)
            ponta = (base[0] + d[0] * 0.98 * comp, base[1] + d[1] * 0.98 * comp, 0.01)
            out[(s, i)] = [base, joelho, tornoz, ponta]
    return out


def aranha():
    pernas = _pernas_aranha()
    J = {"corpo": (0.10, 0, 0.44), "frente": (0.36, 0, 0.46), "abdomen": (-0.08, 0, 0.48),
         "abdomen_ponta": (-0.80, 0, 0.55)}
    ossos = [
        ("Body", J["corpo"], J["frente"], "Root"),
        ("Abdomen", J["abdomen"], J["abdomen_ponta"], "Body"),
        ("FangLeft", (0.33, 0.05, 0.40), (0.38, 0.05, 0.24), "Body"),
        ("FangRight", (0.33, -0.05, 0.40), (0.38, -0.05, 0.24), "Body"),
    ]
    pelo = [
        elipsoide((0.13, 0, 0.45), (0.24, 0.19, 0.13), "Body", 0.06),          # cefalotórax
        elipsoide((0.30, 0, 0.47), (0.09, 0.12, 0.09), "Body", 0.05),          # "cabeça"
        elipsoide((-0.42, 0, 0.58), (0.40, 0.31, 0.27), "Abdomen", 0.06),      # abdômen
        cone((-0.06, 0, 0.47), (-0.14, 0, 0.50), 0.06, 0.09, "Abdomen", 0.04),  # pedicelo
        elipsoide((-0.80, 0, 0.52), (0.04, 0.05, 0.04), "Abdomen", 0.03),      # fiandeiras
    ]
    for s in (1.0, -1.0):
        L = lado(s)
        pelo.append(cone((0.32, 0.05 * s, 0.42), (0.37, 0.05 * s, 0.30), 0.045, 0.035, "Fang" + L, 0.02))
        # palpos
        pelo += [cone((0.34, 0.09 * s, 0.42), (0.46, 0.13 * s, 0.46), 0.022, 0.018, "Body", 0.015),
                 cone((0.46, 0.13 * s, 0.46), (0.52, 0.12 * s, 0.30), 0.018, 0.015, "Body", 0.01)]
        for i in range(4):
            b, j, t, p = pernas[(s, i)]
            nome = "Leg%s%d" % (L, i + 1)
            pelo += [
                cone(b, j, 0.045, 0.034, nome + "A", 0.03),
                cone(j, t, 0.032, 0.022, nome + "B", 0.012),
                cone(t, p, 0.022, 0.008, nome + "C", 0.008),
            ]
            ossos += [(nome + "A", b, j, "Body"), (nome + "B", j, t, nome + "A"), (nome + "C", t, p, nome + "B")]
    detalhe = espelho(lambda s: [
        cone((0.37, 0.05 * s, 0.31), (0.36, 0.035 * s, 0.20), 0.02, 0.003, "Fang" + lado(s), 0.0)])
    olhos = []
    for s in (1.0, -1.0):
        for (f, l, c, r) in [(0.385, 0.035, 0.515, 0.028), (0.39, 0.075, 0.49, 0.020),
                             (0.355, 0.055, 0.55, 0.016), (0.33, 0.085, 0.535, 0.013)]:
            olhos.append(elipsoide((f, l * s, c), (r, r, r), "Body", 0.0))

    def cor(f, l, c):
        base = np.array([0.30, 0.23, 0.16])
        escuro = np.array([0.13, 0.11, 0.09])
        claro = np.array([0.55, 0.42, 0.25])
        col = np.tile(base, (len(f), 1))
        # faixas nas pernas (perto das juntas)
        dist = np.sqrt(f * f + l * l)
        faixa = ((np.sin(dist * 26.0) > 0.6) & (dist > 0.4) & (c < 0.7))[:, None]
        col = np.where(faixa, claro * 0.8, col)
        # abdômen: listras e marca em ampulheta no dorso
        abd = (f < -0.1)[:, None]
        listras = (np.sin((f + 0.1) * 30.0) > 0.4)[:, None] & abd & (c > 0.55)[:, None]
        col = np.where(abd, escuro, col)
        col = np.where(listras, base * 1.3, col)
        u = np.abs(l) / 0.12
        v = np.abs(f + 0.42) / 0.22
        marca = ((u < 1.0 - 0.6 * v) & (v < 1.0) & (c > 0.75))[:, None]
        col = np.where(marca, np.array([0.70, 0.12, 0.06]), col)
        return col

    return dict(nome="aranha", J=J, ossos=ossos, pelo=pelo, detalhe=detalhe, olhos=olhos,
                cor=cor, cor_detalhe=(0.08, 0.06, 0.05), passo=0.008, tris=9000, tau=0.02)


FERAS = [lobo, javali, urso, cervo, aranha]
