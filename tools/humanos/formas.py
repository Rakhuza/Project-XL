"""Formas dos humanos base, descritas como campos de distância (SDF).

Coordenadas em metros, eixo Z para cima, personagem olhando para -Y
(frente padrão do Blender), lado esquerdo do personagem em +X.
Tudo é desenhado na escala do homem (1,80 m); a mulher é reduzida no final.
"""
import numpy as np


# --------------------------------------------------------------------------
# Primitivas
# --------------------------------------------------------------------------
def _len(x, y, z):
    return np.sqrt(x * x + y * y + z * z)


def ellipsoid(c, r):
    cx, cy, cz = c
    rx, ry, rz = r

    def f(x, y, z):
        px, py, pz = x - cx, y - cy, z - cz
        k0 = _len(px / rx, py / ry, pz / rz)
        k1 = _len(px / (rx * rx), py / (ry * ry), pz / (rz * rz))
        return k0 * (k0 - 1.0) / np.maximum(k1, 1e-6)
    return f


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
    return f


def smax(a, b, k):
    return -smin(-a, -b, k)


def smin(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
    return b + (a - b) * h - k * h * (1.0 - h)


# --------------------------------------------------------------------------
# Parâmetros por tipo de corpo
# --------------------------------------------------------------------------
HOMEM = dict(
    nome="humano_masculino", escala=1.0, feminino=False,
    ombro_x=0.200, braco_z=1.420, quadril_x=0.095,
    pelve=(0.160, 0.105, 0.115), cintura=(0.140, 0.098, 0.120),
    peito=(0.180, 0.112, 0.150), pescoco_r=0.056,
    braco_r=(0.056, 0.044), antebraco_r=(0.046, 0.032),
    coxa_r=(0.088, 0.056), canela_r=(0.052, 0.034),
)

MULHER = dict(
    nome="humano_feminino", escala=0.935, feminino=True,
    ombro_x=0.178, braco_z=1.410, quadril_x=0.100,
    pelve=(0.166, 0.110, 0.116), cintura=(0.130, 0.090, 0.115),
    peito=(0.158, 0.100, 0.140), pescoco_r=0.046,
    braco_r=(0.047, 0.037), antebraco_r=(0.039, 0.028),
    coxa_r=(0.092, 0.054), canela_r=(0.048, 0.031),
)


def juntas(P):
    """Posições das articulações (usadas pela forma e pelo esqueleto)."""
    sx, az, hx = P["ombro_x"], P["braco_z"], P["quadril_x"]
    J = {
        "quadril": (0.0, 0.0, 0.95),
        "coluna": (0.0, 0.0, 1.06),
        "peito": (0.0, 0.0, 1.19),
        "peito_sup": (0.0, 0.0, 1.31),
        "pescoco": (0.0, 0.005, 1.45),
        "cabeca": (0.0, 0.0, 1.565),
        "topo": (0.0, 0.0, 1.785),
    }
    for lado, s in (("E", 1.0), ("D", -1.0)):
        J["clavicula" + lado] = (s * 0.030, 0.0, az - 0.03)
        J["ombro" + lado] = (s * sx, 0.0, az)
        J["cotovelo" + lado] = (s * (sx + 0.270), 0.006, az)
        J["pulso" + lado] = (s * (sx + 0.515), 0.0, az)
        J["mao_fim" + lado] = (s * (sx + 0.680), 0.0, az - 0.005)
        J["coxa" + lado] = (s * hx, 0.0, 0.925)
        J["joelho" + lado] = (s * (hx + 0.010), -0.008, 0.505)
        J["tornozelo" + lado] = (s * (hx + 0.015), 0.012, 0.090)
        J["pe" + lado] = (s * (hx + 0.020), -0.085, 0.030)
        J["dedos" + lado] = (s * (hx + 0.022), -0.165, 0.025)
    return J


def corpo(P):
    J = juntas(P)
    fem = P["feminino"]
    parts = []  # (funcao, k de suavizacao)

    # Tronco
    parts += [
        (ellipsoid((0, 0.004, 0.975), P["pelve"]), 0.0),
        (ellipsoid((0, -0.002, 1.115), P["cintura"]), 0.07),
        (ellipsoid((0, 0.004, 1.285), P["peito"]), 0.07),
    ]
    if fem:
        parts += [
            (ellipsoid((0.068, -0.058, 1.265), (0.064, 0.058, 0.062)), 0.03),
            (ellipsoid((-0.068, -0.058, 1.265), (0.064, 0.058, 0.062)), 0.03),
            (ellipsoid((0.078, 0.062, 0.915), (0.098, 0.078, 0.098)), 0.05),
            (ellipsoid((-0.078, 0.062, 0.915), (0.098, 0.078, 0.098)), 0.05),
        ]
    else:
        parts += [
            (ellipsoid((0.078, -0.050, 1.320), (0.085, 0.060, 0.065)), 0.04),
            (ellipsoid((-0.078, -0.050, 1.320), (0.085, 0.060, 0.065)), 0.04),
            (ellipsoid((0.072, 0.058, 0.925), (0.088, 0.066, 0.088)), 0.05),
            (ellipsoid((-0.072, 0.058, 0.925), (0.088, 0.066, 0.088)), 0.05),
            # Volume na frente da pelve (a roupa de baixo cobre)
            (ellipsoid((0.0, -0.080, 0.890), (0.034, 0.026, 0.042)), 0.035),
        ]
    # Ombros / trapézio
    sx, az = P["ombro_x"], P["braco_z"]
    parts += [
        (cone((-sx + 0.03, 0.012, az + 0.005), (sx - 0.03, 0.012, az + 0.005), 0.058, 0.058), 0.06),
        (cone((0, 0.02, 1.36), (0, 0.025, 1.47), 0.075 if not fem else 0.06, 0.05), 0.05),
    ]
    # Pescoço e cabeça
    pr = P["pescoco_r"]
    parts += [
        (cone(J["pescoco"], (0, 0.0, 1.575), pr, pr * 0.92), 0.04),
        (ellipsoid((0, -0.005, 1.672), (0.081, 0.100, 0.112)), 0.04),
        (ellipsoid((0, -0.042, 1.600), (0.068 if not fem else 0.060, 0.066, 0.058)), 0.035),
        # crânio (arredonda a nuca e o topo)
        (ellipsoid((0, 0.018, 1.700), (0.080, 0.088, 0.088)), 0.03),
        # sobrancelha, nariz, orelhas
        (ellipsoid((0, -0.083, 1.702), (0.060, 0.022, 0.014)), 0.025),
        (ellipsoid((0, -0.106, 1.652), (0.014 if fem else 0.016, 0.017, 0.024 if fem else 0.026)), 0.015),
        (ellipsoid((0.081, 0.004, 1.665), (0.012, 0.024, 0.033)), 0.012),
        (ellipsoid((-0.081, 0.004, 1.665), (0.012, 0.024, 0.033)), 0.012),
    ]

    for lado, s in (("E", 1.0), ("D", -1.0)):
        ombro, cot, pul = J["ombro" + lado], J["cotovelo" + lado], J["pulso" + lado]
        br, ar = P["braco_r"], P["antebraco_r"]
        parts += [
            # deltoide
            (ellipsoid((ombro[0] + s * 0.005, 0.0, az + 0.005), (0.075, br[0] * 1.2, br[0] * 1.25)), 0.04),
            (cone(ombro, cot, br[0], br[1]), 0.04),
            (cone(cot, pul, ar[0], ar[1]), 0.03),
            # massa do antebraço
            (ellipsoid((cot[0] + s * 0.07, 0.0, az + 0.004), (0.075, ar[0] * 1.1, ar[0] * 1.1)), 0.03),
        ]
        # Mão (palma para baixo, polegar para a frente)
        hx = pul[0]
        parts += [
            (ellipsoid((hx + s * 0.050, 0.0, az - 0.004), (0.055, 0.042, 0.017)), 0.02),
            (ellipsoid((hx + s * 0.118, 0.0, az - 0.008), (0.048, 0.039, 0.0125)), 0.015),
            (cone((hx + s * 0.025, -0.030, az - 0.010), (hx + s * 0.075, -0.068, az - 0.016), 0.014, 0.011), 0.012),
        ]
        # Perna
        coxa, joe, tor = J["coxa" + lado], J["joelho" + lado], J["tornozelo" + lado]
        cr, kr = P["coxa_r"], P["canela_r"]
        parts += [
            (cone(coxa, joe, cr[0], cr[1]), 0.05),
            (ellipsoid((coxa[0] + s * 0.012, -0.01, 0.80), (cr[0] * 0.95, cr[0] * 0.95, 0.16)), 0.05),
            (cone(joe, tor, kr[0], kr[1]), 0.03),
            (ellipsoid((joe[0], 0.020, 0.37), (kr[0] * 0.95, kr[0] * 1.05, 0.11)), 0.04),
            # pé
            (ellipsoid((tor[0] + s * 0.004, -0.060, 0.040), (0.043, 0.115, 0.040)), 0.03),
            (ellipsoid((tor[0], 0.028, 0.045), (0.036, 0.040, 0.045)), 0.03),
        ]

    def f(x, y, z):
        d = None
        for fn, k in parts:
            v = fn(x, y, z)
            d = v if d is None else smin(d, v, k) if k > 0 else np.minimum(d, v)
        # órbitas dos olhos
        for ox in (0.033, -0.033):
            o = ellipsoid((ox, -0.108, 1.677), (0.021, 0.014, 0.013))(x, y, z)
            d = smax(d, -o, 0.008)
        # sola reta
        return np.maximum(d, 0.004 - z)
    return f


def olhos(P):
    a = ellipsoid((0.033, -0.097, 1.677), (0.0125, 0.009, 0.0085))
    b = ellipsoid((-0.033, -0.097, 1.677), (0.0125, 0.009, 0.0085))
    return lambda x, y, z: np.minimum(a(x, y, z), b(x, y, z))


def regiao_roupa(P):
    """SDF negativo dentro da região coberta pela roupa de baixo."""
    if not P["feminino"]:
        # cueca boxer: da cintura até o meio da coxa
        return lambda x, y, z: np.maximum(z - 1.035, 0.80 - z)

    def calcinha(x, y, z):
        s = np.where(x >= 0, 1.0, -1.0)
        # linha da perna sobe da virilha (x 0,03 / z 0,86) até o quadril (x 0,18 / z 0,95)
        nx, nz = -0.09, 0.15
        L = np.hypot(nx, nz)
        dist = ((np.abs(x) - 0.03) * nx + (z - 0.865) * nz) / L
        frente = np.maximum(z - 0.985, -dist)
        return frente

    def top(x, y, z):
        return np.maximum(np.maximum(z - 1.345, 1.165 - z), np.abs(x) - 0.25)

    return lambda x, y, z: np.minimum(calcinha(x, y, z), top(x, y, z))


ESPESSURA_ROUPA = 0.004


def corpo_vestido(P):
    """Corpo com a roupa de baixo fundida na superfície (um degrau de tecido)."""
    body = corpo(P)
    reg = regiao_roupa(P)

    def f(x, y, z):
        # rampa de ~5 mm na borda do tecido, para a bainha não virar um degrau duro
        w = np.clip(-reg(x, y, z) / 0.005, 0.0, 1.0)
        return body(x, y, z) - ESPESSURA_ROUPA * w * w * (3 - 2 * w)
    return f, body


def cortes_roupa(P):
    """Planos (ponto, normal, filtro) das bordas da roupa, iguais a regiao_roupa."""
    if not P["feminino"]:
        return [((0, 0, 1.035), (0, 0, 1), None), ((0, 0, 0.80), (0, 0, 1), None)]
    nx, nz = -0.09, 0.15
    L = float(np.hypot(nx, nz))
    cortes = [((0, 0, 0.985), (0, 0, 1), lambda c: c.z < 1.1)]
    for s in (1.0, -1.0):
        cortes.append((
            (s * 0.03, 0, 0.865), (s * nx / L, 0, nz / L),
            (lambda s: lambda c: s * c.x > -0.005 and 0.70 < c.z < 1.02)(s)))
    for zc in (1.165, 1.345):
        cortes.append(((0, 0, zc), (0, 0, 1), lambda c: abs(c.x) < 0.27 and 1.08 < c.z < 1.40))
    cortes.append(((0.25, 0, 1.25), (1, 0, 0), lambda c: 0.18 < c.x < 0.32 and 1.12 < c.z < 1.38))
    cortes.append(((-0.25, 0, 1.25), (1, 0, 0), lambda c: -0.32 < c.x < -0.18 and 1.12 < c.z < 1.38))
    return cortes
