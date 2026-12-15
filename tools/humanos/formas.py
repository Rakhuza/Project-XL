"""Formas dos humanos base, descritas como campos de distância (SDF).

Coordenadas em metros, eixo Z para cima, personagem olhando para -Y
(frente padrão do Blender), lado esquerdo do personagem em +X.
Tudo é desenhado na escala do homem (1,80 m); a mulher é reduzida no final.

Estilo: semi-realista (proporções reais, musculatura marcada de leve).
"""
import math

import numpy as np


# --------------------------------------------------------------------------
# Primitivas (cada uma sabe sua caixa envolvente, para pular blocos vazios)
# --------------------------------------------------------------------------
def _len(x, y, z):
    return np.sqrt(x * x + y * y + z * z)


class Prim:
    def __init__(self, fn, lo, hi):
        self.fn = fn
        self.lo = np.array(lo, dtype=np.float32)
        self.hi = np.array(hi, dtype=np.float32)

    def __call__(self, x, y, z):
        return self.fn(x, y, z)


def ellipsoid(c, r):
    cx, cy, cz = c
    rx, ry, rz = r

    def f(x, y, z):
        px, py, pz = x - cx, y - cy, z - cz
        k0 = _len(px / rx, py / ry, pz / rz)
        k1 = _len(px / (rx * rx), py / (ry * ry), pz / (rz * rz))
        return k0 * (k0 - 1.0) / np.maximum(k1, 1e-6)
    return Prim(f, np.subtract(c, r), np.add(c, r))


def cone(a, b, ra, rb):
    """Cápsula afinada (raio ra em a, rb em b)."""
    a = np.array(a, dtype=np.float32)
    b = np.array(b, dtype=np.float32)
    ab = b - a
    L2 = float(ab @ ab)

    def f(x, y, z):
        px, py, pz = x - a[0], y - a[1], z - a[2]
        t = np.clip((px * ab[0] + py * ab[1] + pz * ab[2]) / L2, 0.0, 1.0)
        dx, dy, dz = px - ab[0] * t, py - ab[1] * t, pz - ab[2] * t
        return _len(dx, dy, dz) - (ra + (rb - ra) * t)
    r = max(ra, rb)
    return Prim(f, np.minimum(a, b) - r, np.maximum(a, b) + r)


def smin(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
    return b + (a - b) * h - k * h * (1.0 - h)


def smax(a, b, k):
    return -smin(-a, -b, k)


class Campo:
    """União suave de primitivas, com entalhes opcionais (subtrações suaves)."""

    def __init__(self, partes, entalhes=(), sola=True, depois=()):
        self.partes = partes          # [(Prim, k)]
        self.entalhes = entalhes      # [(Prim, k)]
        self.depois = depois          # [(Prim, k)] unidas depois dos entalhes
        self.sola = sola

    def _eval(self, x, y, z, partes, entalhes, depois=()):
        d = None
        for p, k in partes:
            v = p(x, y, z)
            if d is None:
                d = v
            elif k > 0:
                d = smin(d, v, k)
            else:
                d = np.minimum(d, v)
        if d is None:
            return None
        for p, k in entalhes:
            d = smax(d, -p(x, y, z), k)
        for p, k in depois:
            d = smin(d, p(x, y, z), k)
        if self.sola:
            d = np.maximum(d, 0.004 - z)
        return d

    def __call__(self, x, y, z):
        return self._eval(x, y, z, self.partes, self.entalhes, self.depois)

    def bloco(self, x, y, z, lo, hi, margem=0.08):
        """Avalia só as primitivas perto do bloco [lo, hi]."""
        def perto(p):
            return np.all(p.lo - margem <= hi) and np.all(p.hi + margem >= lo)
        partes = [(p, k) for p, k in self.partes if perto(p)]
        if not partes:
            return None
        entalhes = [(p, k) for p, k in self.entalhes if perto(p)]
        depois = [(p, k) for p, k in self.depois if perto(p)]
        return self._eval(x, y, z, partes, entalhes, depois)


# --------------------------------------------------------------------------
# Parâmetros por tipo de corpo
# --------------------------------------------------------------------------
HOMEM = dict(
    nome="humano_masculino", escala=1.0, feminino=False,
    ombro_x=0.188, braco_z=1.445, quadril_x=0.092,
    braco_len=0.300, antebraco_len=0.262, mao=1.0, musculo=1.0,
    caixa=(0.146, 0.104, 0.150), cintura=(0.128, 0.085, 0.120), pelve=(0.145, 0.100, 0.110),
    pescoco_r=0.056,
    braco_r=(0.047, 0.038), antebraco_r=(0.041, 0.027),
    coxa_r=(0.080, 0.046), canela_r=(0.044, 0.026),
)

MULHER = dict(
    nome="humano_feminino", escala=0.935, feminino=True,
    ombro_x=0.172, braco_z=1.440, quadril_x=0.098,
    braco_len=0.290, antebraco_len=0.250, mao=0.93, musculo=0.55,
    caixa=(0.134, 0.096, 0.145), cintura=(0.118, 0.080, 0.115), pelve=(0.152, 0.104, 0.128),
    pescoco_r=0.046,
    braco_r=(0.041, 0.033), antebraco_r=(0.035, 0.024),
    coxa_r=(0.084, 0.046), canela_r=(0.042, 0.024),
)


def juntas(P):
    """Posições das articulações (usadas pela forma e pelo esqueleto)."""
    sx, az, hx = P["ombro_x"], P["braco_z"], P["quadril_x"]
    bl, al = P["braco_len"], P["antebraco_len"]
    J = {
        "quadril": (0.0, 0.0, 0.95),
        "coluna": (0.0, 0.0, 1.06),
        "peito": (0.0, 0.0, 1.19),
        "peito_sup": (0.0, 0.0, 1.32),
        "pescoco": (0.0, 0.010, 1.465),
        "cabeca": (0.0, 0.0, 1.570),
        "topo": (0.0, 0.0, 1.785),
    }
    for lado, s in (("E", 1.0), ("D", -1.0)):
        J["clavicula" + lado] = (s * 0.025, -0.005, az - 0.020)
        J["ombro" + lado] = (s * sx, 0.0, az)
        J["cotovelo" + lado] = (s * (sx + bl), 0.008, az - 0.002)
        J["pulso" + lado] = (s * (sx + bl + al), 0.0, az - 0.004)
        J["mao_fim" + lado] = (s * (sx + bl + al + 0.090 * P["mao"]), 0.0, az - 0.006)
        J["coxa" + lado] = (s * hx, 0.0, 0.925)
        J["joelho" + lado] = (s * (hx + 0.008), -0.010, 0.500)
        J["tornozelo" + lado] = (s * (hx + 0.014), 0.018, 0.088)
        J["pe" + lado] = (s * (hx + 0.020), -0.118, 0.025)
        J["dedos" + lado] = (s * (hx + 0.024), -0.195, 0.020)
    return J


# --------------------------------------------------------------------------
# Mãos: palma para baixo, polegar para a frente (-Y), dedos ao longo de X
# --------------------------------------------------------------------------
CABECA_DY = 0.012
DEDOS = ("Thumb", "Index", "Middle", "Ring", "Little")


def dedos(P, lado):
    """Cadeias de pontos de cada dedo (4 pontos = 3 ossos) e raios, já na escala da mão."""
    s = 1.0 if lado == "E" else -1.0
    w = np.array(juntas(P)["pulso" + lado])
    m = P["mao"]

    def pt(dx, dy, dz):
        return (float(w[0] + s * dx * m), float(w[1] + dy * m), float(w[2] + dz * m))

    cadeias = {}
    # polegar: metacarpo sai da base da palma, aponta para a frente e para fora
    cadeias["Thumb"] = ([pt(0.018, -0.022, -0.010), pt(0.048, -0.050, -0.016),
                         pt(0.073, -0.066, -0.019), pt(0.096, -0.076, -0.020)],
                        tuple(r * m for r in (0.0150, 0.0118, 0.0105, 0.0090)))
    # (y na base, comprimentos das 3 falanges, abertura em graus, raio)
    tabela = {
        "Index": (-0.027, (0.042, 0.025, 0.021), -6.0, 0.0098),
        "Middle": (-0.0085, (0.046, 0.029, 0.023), -1.0, 0.0100),
        "Ring": (0.0095, (0.043, 0.027, 0.022), 4.0, 0.0094),
        "Little": (0.0265, (0.034, 0.021, 0.019), 9.0, 0.0084),
    }
    base_x = {"Index": 0.094, "Middle": 0.097, "Ring": 0.093, "Little": 0.084}
    for nome, (dy, comp, ang, r) in tabela.items():
        a = math.radians(ang)
        px, py, pz = base_x[nome], dy, -0.004
        pts = [pt(px, py, pz)]
        queda = 0.0
        for c in comp:
            queda += 0.08  # dedos levemente curvados, como numa mão relaxada
            px += c * math.cos(a) * math.cos(queda)
            py += c * math.sin(a)
            pz -= c * math.sin(queda)
            pts.append(pt(px, py, pz))
        cadeias[nome] = (pts, tuple(v * m for v in (r, r * 0.92, r * 0.85, r * 0.78)))
    return cadeias


def mao(P, lado):
    """Campo da mão. Inclui um trecho do antebraço que entra na malha do corpo,
    para a junção no pulso não deixar fresta."""
    s = 1.0 if lado == "E" else -1.0
    J = juntas(P)
    w = np.array(J["pulso" + lado])
    cot = np.array(J["cotovelo" + lado])
    m = P["mao"]
    az = w[2]
    ar = P["antebraco_r"]
    def no_antebraco(t):
        return cot + (w - cot) * t, ar[0] + (ar[1] - ar[0]) * t
    p0, r0 = no_antebraco(0.85)

    def E(dx, dy, dz, r):
        return ellipsoid((w[0] + s * dx * m, dy * m, az + dz * m), tuple(v * m for v in r))

    palma = Campo([
        # trecho do antebraço com o mesmo raio do corpo: a malha da mão é cortada
        # aqui e soldada ao antebraço
        (cone(tuple(p0), tuple(w), r0, ar[1]), 0.0),
        (E(0.010, 0.0, -0.002, (0.026, 0.032, 0.020)), 0.012),
        (E(0.052, -0.001, -0.004, (0.050, 0.044, 0.0165)), 0.012),
        (E(0.036, -0.030, -0.010, (0.030, 0.020, 0.015)), 0.012),   # eminência tenar
        (E(0.070, 0.030, -0.004, (0.030, 0.014, 0.013)), 0.010),    # borda do mindinho
        (cone((w[0] + s * 0.088 * m, -0.028 * m, az - 0.003 * m),   # nós dos dedos
              (w[0] + s * 0.080 * m, 0.027 * m, az - 0.003 * m), 0.0120 * m, 0.0100 * m), 0.010),
    ], sola=False)
    falanges = []
    for pts, raios in dedos(P, lado).values():
        for i in range(3):
            falanges.append((cone(pts[i], pts[i + 1], raios[i], raios[i + 1]), 0.0))
    dedos_c = Campo(falanges, sola=False)

    def f(x, y, z):
        return smin(palma(x, y, z), dedos_c(x, y, z), 0.005 * m)
    return f


# --------------------------------------------------------------------------
# Cabeça e rosto
# --------------------------------------------------------------------------
OLHO_X, OLHO_Y, OLHO_Z = 0.033, -0.097, 1.677


def _espelho(c, r, k):
    return [(ellipsoid((sx * c[0], c[1], c[2]), r), k) for sx in (1.0, -1.0)]


def cabeca(P):
    fem = P["feminino"]
    h = CABECA_DY
    m = 0.0 if fem else 1.0          # 1 = traços masculinos, 0 = femininos

    def L(a, b):
        return b + (a - b) * m        # valor do homem (a) ou da mulher (b)

    partes = [
        (ellipsoid((0, 0.012 + h, 1.692), (0.079, 0.097, 0.098)), 0.03),          # crânio
        (ellipsoid((0, -0.033 + h, 1.660), (0.072, 0.070, 0.078)), 0.045),        # massa do rosto
        (ellipsoid((0, -0.055 + h, 1.715), (0.066, 0.045, 0.050)), 0.03),         # testa
        (ellipsoid((0, -0.040 + h, 1.603), (L(0.050, 0.044), 0.058, 0.040)), 0.025),  # metade de baixo
        (ellipsoid((0, -0.080 + h, 1.607), (0.030, 0.024, 0.026)), 0.020),        # arcada da boca
        (ellipsoid((0, -0.088 + h, 1.568), (L(0.020, 0.015), 0.014, L(0.017, 0.015))), 0.015),  # queixo
        # lábios
        (ellipsoid((0, -0.1015 + h, 1.6085), (0.019, 0.0075, L(0.0052, 0.0060))), 0.006),
        (ellipsoid((0, -0.0995 + h, 1.5955), (0.0165, L(0.0075, 0.0090), L(0.0056, 0.0072))), 0.006),
        # nariz: ponte, ponta e asas
        (cone((0, -0.094 + h, 1.697), (0, -0.1125 + h, 1.643), L(0.0085, 0.0072), L(0.0110, 0.0092)), 0.012),
        (ellipsoid((0, -0.1115 + h, 1.638), (L(0.012, 0.010), L(0.012, 0.010), L(0.011, 0.0095))), 0.010),
    ]
    partes += _espelho((0.0125, -0.101 + h, 1.633), (L(0.009, 0.0078), 0.009, 0.007), 0.008)       # asas do nariz
    partes += _espelho((0.050, -0.068 + h, L(1.652, 1.656)), (0.024, 0.022, 0.020), 0.02)            # maçãs
    partes += [(cone((sx * L(0.054, 0.048), -0.008 + h, 1.608), (sx * 0.020, -0.080 + h, 1.566),
                     L(0.014, 0.010), L(0.014, 0.010)), 0.02) for sx in (1.0, -1.0)]               # mandíbula
    partes += _espelho((0.032, -0.091 + h, 1.701), (L(0.028, 0.026), L(0.013, 0.010), L(0.009, 0.007)),
                       L(0.020, 0.025))                                                             # sobrancelhas
    partes += _espelho((0.079, 0.010 + h, 1.662), (0.011, 0.022, 0.031), 0.010)                    # orelhas
    return partes


def cabeca_entalhes(P):
    h = CABECA_DY
    e = _espelho((OLHO_X, -0.106 + h, OLHO_Z), (0.020, 0.013, 0.012), 0.008)      # órbitas
    e += [(ellipsoid((0, -0.1075 + h, 1.6025), (0.020, 0.0065, 0.0030)), 0.004)]   # linha da boca
    e += _espelho((0.088, 0.008 + h, 1.662), (0.004, 0.011, 0.017), 0.004)         # concha da orelha
    return e


def palpebras(P):
    h = CABECA_DY
    # pálpebras cobrem só as bordas de cima e de baixo do olho
    d = _espelho((OLHO_X, OLHO_Y - 0.0010 + h, OLHO_Z + 0.0078), (0.0150, 0.0098, 0.0048), 0.004)
    d += _espelho((OLHO_X, OLHO_Y - 0.0010 + h, OLHO_Z - 0.0082), (0.0140, 0.0092, 0.0036), 0.004)
    return d


# --------------------------------------------------------------------------
# Corpo
# --------------------------------------------------------------------------
def corpo(P):
    """Corpo sem as mãos (elas são malhas à parte; o antebraço termina no pulso)."""
    J = juntas(P)
    fem = P["feminino"]
    mu = P["musculo"]
    sx, az = P["ombro_x"], P["braco_z"]
    partes = []

    def M(r):
        """Escala a saliência de um músculo (mulher: definição mais suave)."""
        return tuple(v * (0.75 + 0.25 * mu) for v in r)

    # ---- tronco
    gl = (0.084, 0.072, 0.090) if not fem else (0.092, 0.078, 0.096)
    il = (0.045, 0.065, 0.050) if not fem else (0.055, 0.074, 0.060)
    partes += [
        (ellipsoid((0, 0.006, 0.972), P["pelve"]), 0.0),
        (ellipsoid((0, -0.004, 1.105), P["cintura"]), 0.07),
        (ellipsoid((0, 0.008, 1.290), P["caixa"]), 0.07),
        # cintura escapular: liga o alto do peito aos ombros
        (ellipsoid((0, 0.012, 1.385 if not fem else 1.372), (sx + 0.005, 0.092 if not fem else 0.084, 0.072 if not fem else 0.064)), 0.05),
        (ellipsoid((0, -0.046, 1.130), M((0.072, 0.034, 0.110))), 0.04),   # abdômen
    ]
    for s in (1.0, -1.0):
        partes += [
            (ellipsoid((s * 0.088, 0.004, 1.050), M((0.045, 0.065, 0.075))), 0.035),  # oblíquos
            (ellipsoid((s * (0.076 if not fem else 0.066), 0.010, 1.165),
                       (0.074 if not fem else 0.060, 0.082, 0.135)), 0.05),             # flancos
            (ellipsoid((s * 0.104, 0.046, 1.290), (0.048 * (0.55 + 0.45 * mu), 0.052, 0.092)), 0.045),  # dorsais
            (ellipsoid((s * 0.080, 0.075, 1.350), M((0.072, 0.035, 0.075))), 0.04),  # escápulas
            (ellipsoid((s * 0.068, 0.064, 0.915), gl), 0.045),                        # glúteos
        ]
        if fem:
            partes.append((ellipsoid((s * 0.098, 0.014, 0.930), (0.078, 0.088, 0.135)), 0.07))  # quadril→coxa
        else:
            partes.append((ellipsoid((s * 0.108, 0.000, 0.975), il), 0.045))                     # crista ilíaca
            partes.append((ellipsoid((s * 0.092, 0.010, 0.905), (0.066, 0.080, 0.100)), 0.045))  # quadril→coxa
        if fem:
            partes.append((ellipsoid((s * 0.066, -0.060, 1.275), (0.064, 0.058, 0.060)), 0.03))
        else:
            partes.append((ellipsoid((s * 0.066, -0.066, 1.326), (0.080, 0.046, 0.058)), 0.030))  # peitorais
    if mu > 0.8:
        # reto abdominal em gomos, bem rasos
        for zc in (1.190, 1.132, 1.075):
            for s in (1.0, -1.0):
                partes.append((ellipsoid((s * 0.029, -0.078, zc), (0.027, 0.0175, 0.029)), 0.016))
    if not fem:
        # volume na frente da pelve (coberto pela roupa de baixo)
        partes.append((ellipsoid((0.0, -0.080, 0.890), (0.034, 0.026, 0.042)), 0.035))

    # ---- pescoço, trapézio e clavículas
    pr = P["pescoco_r"]
    partes += [
        (cone((0, 0.012, 1.40), J["pescoco"], pr * 1.15, pr), 0.04),
        (cone(J["pescoco"], (0, 0.012, 1.560), pr, pr * 0.90), 0.025),
    ]
    # base do pescoço: massa do trapézio de ombro a ombro (sem vão sob o trapézio)
    partes.append((ellipsoid((0, 0.030, 1.440 if not fem else 1.432),
                             (sx - 0.020, 0.068 if not fem else 0.060, 0.062 if not fem else 0.055)), 0.05))
    for s in (1.0, -1.0):
        partes += [
            # trapézio: da base do crânio até o ombro, em linha reta
            (cone((s * 0.018, 0.032 + CABECA_DY, 1.560), (s * (sx - 0.010), 0.020, az + 0.018),
                  0.026, 0.034 if not fem else 0.028), 0.05),
        ]
        if not fem:  # clavícula (na mulher fica sutil demais e só criava um vinco)
            partes.append((cone((s * 0.025, -0.058, 1.432), (s * (sx - 0.020), -0.030, az + 0.008),
                                0.009, 0.008), 0.030))

    # ---- cabeça (CABECA_DY recua a cabeça inteira em relação ao tronco)
    partes += cabeca(P)

    for lado, s in (("E", 1.0), ("D", -1.0)):
        ombro, cot, pul = (np.array(J[k + lado]) for k in ("ombro", "cotovelo", "pulso"))
        br, ar = P["braco_r"], P["antebraco_r"]
        # ---- braço
        partes += [
            (ellipsoid((ombro[0] + s * 0.030, 0.002, az + 0.004), M((0.082, 0.052, 0.054))), 0.05),  # deltoide
            (cone(tuple(ombro), tuple(cot), br[0], br[1]), 0.04),
            (ellipsoid((ombro[0] + s * 0.16, -0.016, az + 0.004), M((0.085, 0.036, 0.038))), 0.03),  # bíceps
            (ellipsoid((ombro[0] + s * 0.13, 0.018, az + 0.002), M((0.100, 0.036, 0.036))), 0.03),   # tríceps
            (ellipsoid((cot[0], 0.022, az - 0.002), (0.024, 0.020, 0.022)), 0.02),                   # cotovelo
            (cone(tuple(cot), tuple(pul), ar[0], ar[1]), 0.03),
            (ellipsoid((cot[0] + s * 0.075, -0.004, az + 0.004), M((0.085, ar[0] * 1.06, ar[0] * 1.02))), 0.03),
        ]

        # ---- perna
        coxa, joe, tor = (np.array(J[k + lado]) for k in ("coxa", "joelho", "tornozelo"))
        cr, kr = P["coxa_r"], P["canela_r"]
        partes += [
            (cone(tuple(coxa), tuple(joe), cr[0], cr[1]), 0.05),
            (ellipsoid((coxa[0] + s * 0.012, -0.022, 0.715), M((0.064, 0.060, 0.170))), 0.05),  # quadríceps
            (ellipsoid((coxa[0] + s * 0.002, 0.030, 0.720), M((0.060, 0.055, 0.155))), 0.05),  # posteriores
            (ellipsoid((coxa[0] - s * (0.040 if fem else 0.036), 0.004, 0.805), (0.052, 0.056, 0.125 if fem else 0.112)), 0.05),  # adutores
            (ellipsoid((joe[0] - s * 0.022, -0.016, 0.585), (0.034, 0.036, 0.065)), 0.04),     # vasto medial
            (ellipsoid((joe[0], -0.040, 0.505), (0.022, 0.014, 0.026)), 0.02),                 # patela
            (cone(tuple(joe), tuple(tor), kr[0], kr[1]), 0.03),
            (ellipsoid((joe[0] - s * 0.010, 0.026, 0.375), M((0.036, 0.044, 0.095))), 0.04),   # panturrilha
            (ellipsoid((joe[0] + s * 0.016, 0.022, 0.360), M((0.034, 0.040, 0.085))), 0.04),
            (ellipsoid((tor[0] - s * 0.024, 0.014, 0.090), (0.012, 0.016, 0.016)), 0.012),     # maléolos
            (ellipsoid((tor[0] + s * 0.026, 0.020, 0.080), (0.012, 0.016, 0.016)), 0.012),
        ]
        # ---- pé: calcanhar, peito do pé, metatarso, dedos e dedão
        fx = P["quadril_x"] + 0.016
        partes += [
            (ellipsoid((s * fx, 0.042, 0.040), (0.030, 0.038, 0.040)), 0.02),
            (ellipsoid((s * fx, -0.020, 0.055), (0.035, 0.062, 0.040)), 0.025),
            (ellipsoid((s * (fx + 0.004), -0.085, 0.034), (0.043, 0.052, 0.029)), 0.025),
            (ellipsoid((s * (fx + 0.006), -0.124, 0.021), (0.046, 0.032, 0.021)), 0.020),
            (ellipsoid((s * (fx + 0.010), -0.160, 0.0145), (0.039, 0.034, 0.0140)), 0.018),
            (ellipsoid((s * (fx - 0.021), -0.176, 0.016), (0.0145, 0.030, 0.0155)), 0.016),
        ]
        # o antebraço termina no pulso; a mão é uma malha à parte que encaixa aqui
        partes.append((ellipsoid(tuple(pul), (0.020, ar[1] * 0.95, ar[1] * 0.85)), 0.01))

    entalhes = cabeca_entalhes(P)
    frente = -0.095 if not fem else -0.093
    entalhes.append((ellipsoid((0, frente - 0.001, 1.062), (0.007, 0.011, 0.009)), 0.004))  # umbigo
    if not fem:
        entalhes.append((ellipsoid((0, -0.101, 1.150), (0.0035, 0.010, 0.090)), 0.009))  # linha alba
    if not fem:
        for s in (1.0, -1.0):
            entalhes.append((ellipsoid((s * 0.074, -0.104, 1.268), (0.060, 0.014, 0.008)), 0.014))  # sob o peitoral
    for s in (1.0, -1.0):
        # arco por dentro do pé
        entalhes.append((ellipsoid((s * (P["quadril_x"] - 0.012), -0.050, 0.004), (0.018, 0.050, 0.016)), 0.012))
    return Campo(partes, entalhes, depois=palpebras(P))


def olhos(P):
    a = ellipsoid((OLHO_X, OLHO_Y + CABECA_DY, OLHO_Z), (0.0125, 0.0095, 0.0095))
    b = ellipsoid((-OLHO_X, OLHO_Y + CABECA_DY, OLHO_Z), (0.0125, 0.0095, 0.0095))
    return lambda x, y, z: np.minimum(a(x, y, z), b(x, y, z))


# --------------------------------------------------------------------------
# Roupa de baixo
# --------------------------------------------------------------------------
def regiao_roupa(P):
    """SDF negativo dentro da região coberta pela roupa de baixo."""
    if not P["feminino"]:
        # cueca boxer: da cintura até o meio da coxa
        return lambda x, y, z: np.maximum(z - 1.035, 0.80 - z)

    def calcinha(x, y, z):
        # linha da perna sobe da virilha (x 0,03 / z 0,865) até o quadril
        # a linha da perna desce na parte de trás, cobrindo os glúteos
        nx, ny, nz = CALCINHA_N
        L = math.sqrt(nx * nx + ny * ny + nz * nz)
        dist = ((np.abs(x) - 0.03) * nx + (y - CALCINHA_Y0) * ny + (z - 0.865) * nz) / L
        return np.maximum(z - 0.985, -dist)

    def top(x, y, z):
        return np.maximum(np.maximum(z - 1.335, 1.165 - z), np.abs(x) - 0.20)

    return lambda x, y, z: np.minimum(calcinha(x, y, z), top(x, y, z))


ESPESSURA_ROUPA = 0.004
CALCINHA_N = (-0.09, 0.042, 0.15)
CALCINHA_Y0 = -0.09  # na frente do corpo o recorte fica como no plano de x/z


class _Vestido:
    def __init__(self, body, reg):
        self.body = body
        self.reg = reg

    def _f(self, b, x, y, z):
        # rampa de ~5 mm na borda do tecido, para a bainha não virar um degrau duro
        w = np.clip(-self.reg(x, y, z) / 0.005, 0.0, 1.0)
        return b - ESPESSURA_ROUPA * w * w * (3 - 2 * w)

    def __call__(self, x, y, z):
        return self._f(self.body(x, y, z), x, y, z)

    def bloco(self, x, y, z, lo, hi):
        b = self.body.bloco(x, y, z, lo, hi)
        return None if b is None else self._f(b, x, y, z)


def corpo_vestido(P):
    """Corpo (sem as mãos) com a roupa de baixo fundida na superfície."""
    body = corpo(P)
    return _Vestido(body, regiao_roupa(P)), body


def cortes_roupa(P):
    """Planos (ponto, normal, filtro) das bordas da roupa, iguais a regiao_roupa."""
    if not P["feminino"]:
        return [((0, 0, 1.035), (0, 0, 1), None), ((0, 0, 0.80), (0, 0, 1), None)]
    nx, ny, nz = CALCINHA_N
    L = math.sqrt(nx * nx + ny * ny + nz * nz)
    cortes = [((0, 0, 0.985), (0, 0, 1), lambda c: c.z < 1.1)]
    for s in (1.0, -1.0):
        cortes.append((
            (s * 0.03, CALCINHA_Y0, 0.865), (s * nx / L, ny / L, nz / L),
            (lambda s: lambda c: s * c.x > -0.005 and 0.70 < c.z < 1.02)(s)))
    for zc in (1.165, 1.335):
        cortes.append(((0, 0, zc), (0, 0, 1), lambda c: abs(c.x) < 0.30 and 1.08 < c.z < 1.40))
    return cortes
