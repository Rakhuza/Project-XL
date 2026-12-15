"""Formas dos itens (armaduras, roupas e armas), como campos de distância.

Armaduras e roupas são "cascas": a forma do corpo deslocada para fora alguns
milímetros e recortada na região da peça, mais formas próprias (elmo, ombreiras,
saia da túnica). Ficam nas coordenadas do corpo (escala do homem; a mulher é
reduzida no final) e depois recebem os pesos do esqueleto.

Espessuras seguem a ordem de vestir, para nada atravessar:
roupa de baixo 4 mm < calça 8 mm < botas 11 mm < gibão/túnica 12 mm < placas 16-22 mm.

Armas são rígidas e ficam no próprio espaço: empunhadura na origem, eixo
principal em +Y. O jogo encaixa a empunhadura na mão (o eixo +Y vira o eixo do
punho fechado).
"""
from functools import reduce

import numpy as np

import formas
from formas import Prim, cone, ellipsoid, smin, smax


# --------------------------------------------------------------------------
# Primitivas extras
# --------------------------------------------------------------------------
def caixa(c, h, r=0.0):
    """Caixa centrada em c com meias-medidas h, cantos arredondados em r."""
    c = np.array(c, np.float32)
    h = np.array(h, np.float32) - r

    def f(x, y, z):
        qx, qy, qz = np.abs(x - c[0]) - h[0], np.abs(y - c[1]) - h[1], np.abs(z - c[2]) - h[2]
        fora = np.sqrt(np.maximum(qx, 0) ** 2 + np.maximum(qy, 0) ** 2 + np.maximum(qz, 0) ** 2)
        dentro = np.minimum(np.maximum(qx, np.maximum(qy, qz)), 0)
        return fora + dentro - r
    return Prim(f, c - h - r, c + h + r)


def cilindro_y(c, raio, meia_altura):
    cx, cy, cz = c

    def f(x, y, z):
        d1 = np.sqrt((x - cx) ** 2 + (z - cz) ** 2) - raio
        d2 = np.abs(y - cy) - meia_altura
        return np.minimum(np.maximum(d1, d2), 0) + np.sqrt(np.maximum(d1, 0) ** 2 + np.maximum(d2, 0) ** 2)
    return Prim(f, (cx - raio, cy - meia_altura, cz - raio), (cx + raio, cy + meia_altura, cz + raio))


def toro_y(c, R, r):
    cx, cy, cz = c

    def f(x, y, z):
        q = np.sqrt((x - cx) ** 2 + (z - cz) ** 2) - R
        return np.sqrt(q * q + (y - cy) ** 2) - r
    return Prim(f, (cx - R - r, cy - r, cz - R - r), (cx + R + r, cy + r, cz + R + r))


def octaedro(c, s, alto=1.6):
    """Cristal: octaedro esticado em Y."""
    cx, cy, cz = c

    def f(x, y, z):
        return (np.abs(x - cx) + np.abs((y - cy) / alto) + np.abs(z - cz) - s) * 0.577
    return Prim(f, (cx - s, cy - s * alto, cz - s), (cx + s, cy + s * alto, cz + s))


# --------------------------------------------------------------------------
# Campos combináveis com avaliação por blocos
# --------------------------------------------------------------------------
class Campo:
    """Envolve uma função com caixa envolvente (para pular blocos longe)."""

    def __init__(self, fn, lo=None, hi=None, bloco=None):
        self.fn = fn
        self.lo = None if lo is None else np.array(lo, np.float32)
        self.hi = None if hi is None else np.array(hi, np.float32)
        self._bloco = bloco

    def __call__(self, x, y, z):
        return self.fn(x, y, z)

    def bloco(self, x, y, z, lo, hi, margem=0.06):
        if self._bloco is not None:
            return self._bloco(x, y, z, lo, hi)
        if self.lo is not None and (np.any(self.lo - margem > hi) or np.any(self.hi + margem < lo)):
            return None
        return self.fn(x, y, z)


def de_prims(partes, k=0.0):
    """Une primitivas (Prim) num Campo."""
    lo = np.min([p.lo for p, _ in partes], axis=0)
    hi = np.max([p.hi for p, _ in partes], axis=0)

    def f(x, y, z):
        d = None
        for p, kk in partes:
            v = p(x, y, z)
            d = v if d is None else (smin(d, v, kk or k) if (kk or k) > 0 else np.minimum(d, v))
        return d
    return Campo(f, lo, hi)


def uniao(*campos):
    def f(x, y, z):
        return reduce(np.minimum, [c(x, y, z) for c in campos])

    def b(x, y, z, lo, hi):
        vs = [c.bloco(x, y, z, lo, hi) for c in campos]
        vs = [v for v in vs if v is not None]
        return None if not vs else reduce(np.minimum, vs)
    return Campo(f, bloco=b)


def casca(base, espessura, regiao):
    """base deslocada para fora (espessura em metros ou função de x,y,z),
    só dentro da região (regiao < 0 dentro)."""
    def esp(x, y, z):
        return espessura(x, y, z) if callable(espessura) else espessura

    def f(x, y, z):
        return np.maximum(base(x, y, z) - esp(x, y, z), regiao(x, y, z))

    def b(x, y, z, lo, hi):
        v = base.bloco(x, y, z, lo, hi)
        return None if v is None else np.maximum(v - esp(x, y, z), regiao(x, y, z))
    return Campo(f, bloco=b)


def recorte(campo, regiao):
    """Mantém só a parte do campo dentro da região."""
    def f(x, y, z):
        return np.maximum(campo(x, y, z), regiao(x, y, z))

    def b(x, y, z, lo, hi):
        v = campo.bloco(x, y, z, lo, hi)
        return None if v is None else np.maximum(v, regiao(x, y, z))
    return Campo(f, bloco=b)


def oco(campo, espessura):
    """Só a "pele" de um sólido (para elmo e ombreiras)."""
    def f(x, y, z):
        d = campo(x, y, z)
        return np.maximum(d, -(d + espessura))

    def b(x, y, z, lo, hi):
        d = campo.bloco(x, y, z, lo, hi)
        return None if d is None else np.maximum(d, -(d + espessura))
    return Campo(f, bloco=b)


# regiões (negativo = dentro)
def faixa_z(z0, z1):
    return lambda x, y, z: np.maximum(z0 - z, z - z1)


def e_regioes(*rs):
    return lambda x, y, z: reduce(np.maximum, [r(x, y, z) for r in rs])


def ou_regioes(*rs):
    return lambda x, y, z: reduce(np.minimum, [r(x, y, z) for r in rs])


def fora_de(campo):
    return lambda x, y, z: -campo(x, y, z)


# --------------------------------------------------------------------------
# Peças
# --------------------------------------------------------------------------
class Peca:
    """Uma parte de um item com um material.
    caixa/passo: grade do marching cubes. filtro: descarta faces enterradas no corpo."""

    def __init__(self, campo, material, caixa=None, passo=0.004, filtro=True):
        self.campo = campo
        self.material = material
        self.caixa = caixa
        self.passo = passo
        self.filtro = filtro


CAIXA_CORPO = ((-0.95, -0.30, -0.02), (0.95, 0.30, 1.84))


def _contexto(P):
    J = formas.juntas(P)
    body = formas.corpo(P)
    maos = {}
    for l, s in (("E", 1.0), ("D", -1.0)):
        w = np.array(J["pulso" + l])
        lo = (min(w[0] - s * 0.10, w[0] + s * 0.24), -0.12, w[2] - 0.07)
        hi = (max(w[0] - s * 0.10, w[0] + s * 0.24), 0.09, w[2] + 0.06)
        maos[l] = (Campo(formas.mao(P, l), lo, hi), (lo, hi))
    return J, body, maos


def folga_virilha(esp):
    """Espessura com folga extra entre as coxas: no corpo final essa região foi
    alisada (preenchida), então a pele fica um pouco para fora da forma original."""
    def f(x, y, z):
        zona = np.clip((0.085 - np.abs(x)) / 0.04, 0, 1) * np.clip((z - 0.68) / 0.05, 0, 1) \
            * np.clip((0.97 - z) / 0.05, 0, 1)
        return esp + 0.012 * zona
    return f


def _gola(z0, rx, ry, y0=0.012):
    """Abertura do pescoço (região negativa = dentro da gola, para tirar)."""
    def r(x, y, z):
        d = np.sqrt((x / rx) ** 2 + ((y - y0) / ry) ** 2) - 1.0
        return np.maximum(d * min(rx, ry), z0 - z)
    return r


def armaduras(P):
    """Dicionário id -> (lista de Peca, triângulos alvo, opções)."""
    J, body, maos = _contexto(P)
    fem = P["feminino"]
    sx, az = P["ombro_x"], P["braco_z"]
    pulso_x = J["pulsoE"][0]
    h = formas.CABECA_DY
    itens = {}

    # ---------------- couro
    calca_reg = e_regioes(faixa_z(0.10, 1.05))
    itens["calca_couro"] = ([Peca(casca(body, folga_virilha(0.008), calca_reg), "Couro")], 2200, {})

    bota = casca(body, 0.011, faixa_z(-1.0, 0.30))
    punho_bota = casca(body, 0.016, faixa_z(0.265, 0.305))
    itens["botas_couro"] = ([Peca(uniao(bota, punho_bota), "Couro escuro")], 1600, {})

    gola = _gola(1.40, 0.078 if not fem else 0.070, 0.074)
    tronco = e_regioes(faixa_z(0.86, 1.52), lambda x, y, z: np.abs(x) - (sx + 0.10), fora_de(gola))
    cinto = e_regioes(faixa_z(0.965, 1.025), lambda x, y, z: np.abs(x) - 0.3)
    fivela = de_prims([(caixa((0, -0.104 if not fem else -0.100, 0.995), (0.022, 0.008, 0.018), 0.003), 0)])
    itens["gibao_couro"] = ([
        Peca(casca(body, folga_virilha(0.012), tronco), "Couro"),
        Peca(casca(body, 0.018, cinto), "Couro escuro"),
        Peca(fivela, "Metal", passo=0.0015),
    ], 2600, {})

    def luvas(esp_luva, material_luva, extras=()):
        pecas = []
        for l in ("E", "D"):
            campo_mao, (lo, hi) = maos[l]
            base = uniao(body, campo_mao)
            reg = lambda x, y, z: (pulso_x - 0.075) - np.abs(x)  # noqa: E731
            pecas.append(Peca(casca(base, esp_luva, reg), material_luva, caixa=(lo, hi), passo=0.0014))
            for e in extras:
                pecas.append(e(base, (lo, hi)))
        return pecas

    def punho_luva(base, cx):
        return Peca(casca(base, 0.0055, lambda x, y, z: np.maximum((pulso_x - 0.075) - np.abs(x),
                                                                    np.abs(x) - (pulso_x - 0.035))),
                    "Couro escuro", caixa=cx, passo=0.0014)
    itens["luvas_couro"] = (luvas(0.0018, "Couro", [punho_luva]), 2400, {"base_mao": True})

    # ---------------- placas
    cx_, cy_, cz_ = P["caixa"]
    wx, wy, wz = P["cintura"]
    peito_liso = de_prims([
        (ellipsoid((0, 0.008, 1.29), (cx_ + 0.030, cy_ + 0.036, 0.19)), 0),
        (ellipsoid((0, 0.002, 1.07), (wx + 0.028, wy + 0.034, 0.13)), 0.06),
    ])
    placa_peito = uniao(peito_liso, casca(body, 0.022, lambda x, y, z: z * 0 - 1))
    reg_peito = e_regioes(faixa_z(0.955, 1.47), lambda x, y, z: np.abs(x) - (sx + 0.005),
                          fora_de(_gola(1.38, 0.088, 0.084)))
    saia = e_regioes(faixa_z(0.74, 1.0))
    itens["peitoral_placas"] = ([
        Peca(recorte(placa_peito, reg_peito), "Placa"),
        Peca(casca(body, folga_virilha(0.013), saia), "Pano"),
    ], 2600, {})

    def ombreira(s):
        c = (s * (sx + 0.022), 0.0, az + 0.028)
        domo = de_prims([(ellipsoid(c, (0.090, 0.090, 0.078)), 0),
                         (ellipsoid((c[0] + s * 0.03, 0.0, c[2] - 0.035), (0.070, 0.080, 0.050)), 0.02)])
        return Peca(recorte(oco(domo, 0.006), faixa_z(az - 0.025, 9)), "Placa", passo=0.003)
    itens["ombreiras_placas"] = ([ombreira(1.0), ombreira(-1.0)], 1800, {})

    cabeca_c = (0, 0.012 + h, 1.700)
    domo = de_prims([(ellipsoid(cabeca_c, (0.100, 0.117, 0.110)), 0)])
    abertura = ou_regioes(
        lambda x, y, z: np.maximum(y - (-0.035 + h), z - 1.714),     # rosto
        lambda x, y, z: z - 1.615,                                   # embaixo
    )
    elmo = uniao(
        recorte(oco(domo, 0.006), fora_de(abertura)),
        de_prims([(cone((0, -0.115 + h, 1.716), (0, -0.124 + h, 1.652), 0.0065, 0.0055), 0)]),  # nasal
        de_prims([(cone((0, -0.085 + h, 1.800), (0, 0.10 + h, 1.795), 0.009, 0.009), 0)]),       # crista
        recorte(oco(de_prims([(ellipsoid(cabeca_c, (0.106, 0.123, 0.116)), 0)]), 0.005),
                faixa_z(1.700, 1.716)),                                                          # aro
    )
    itens["elmo"] = ([Peca(elmo, "Placa", caixa=((-0.14, -0.16, 1.55), (0.14, 0.17, 1.86)), passo=0.0022)],
                     1600, {"rigido": "Head"})

    pernas_pano = casca(body, folga_virilha(0.008), faixa_z(0.10, 1.05))
    canela = casca(body, 0.017, e_regioes(faixa_z(0.13, 0.465), lambda x, y, z: y - 0.035))
    coxa = casca(body, 0.017, e_regioes(faixa_z(0.565, 0.84), lambda x, y, z: y + 0.005))
    joelheiras = de_prims([(ellipsoid((s * (P["quadril_x"] + 0.008), -0.046, 0.508), (0.052, 0.036, 0.058)), 0)
                           for s in (1.0, -1.0)])
    itens["grevas_placas"] = ([
        Peca(pernas_pano, "Pano"),
        Peca(uniao(canela, coxa, joelheiras), "Placa"),
    ], 3200, {})

    bota_p = casca(body, 0.011, faixa_z(-1.0, 0.31))
    placa_pe = casca(body, 0.017, e_regioes(faixa_z(-1.0, 0.115), lambda x, y, z: y + 0.03))
    punho_p = casca(body, 0.020, faixa_z(0.27, 0.315))
    itens["botas_placas"] = ([Peca(bota_p, "Couro escuro"), Peca(uniao(placa_pe, punho_p), "Placa")], 2000, {})

    def placas_mao(base, cx):
        reg_pun = lambda x, y, z: np.maximum((pulso_x - 0.10) - np.abs(x), np.abs(x) - (pulso_x - 0.004))  # noqa
        reg_dorso = lambda x, y, z: reduce(np.maximum, [pulso_x + 0.004 - np.abs(x),  # noqa: E731
                                                         np.abs(x) - (pulso_x + 0.080), (az + 0.002) - z])
        return Peca(uniao(casca(base, 0.011, reg_pun), casca(base, 0.0065, reg_dorso)), "Placa",
                    caixa=cx, passo=0.0014)
    itens["manoplas_placas"] = (luvas(0.0018, "Couro escuro", [placas_mao]), 2800, {"base_mao": True})

    # ---------------- mago
    def esp_tunica(x, y, z):
        # manga larga: abre a partir do meio do braço
        return 0.012 + 0.032 * np.clip((np.abs(x) - (sx + 0.14)) / 0.40, 0.0, 1.0)
    reg_tunica = e_regioes(faixa_z(0.94, 1.52), lambda x, y, z: np.abs(x) - (pulso_x - 0.015),
                           fora_de(_gola(1.40, 0.080 if not fem else 0.072, 0.076)))
    rt, rb, zt, zb = (0.190 if not fem else 0.200), 0.285, 1.03, 0.115

    def sino(x, y, z):
        t = np.clip((zt - z) / (zt - zb), 0, 1)
        r = rt + (rb - rt) * t
        d = np.sqrt(x * x + ((y - 0.012) / 0.78) ** 2) - r
        return np.maximum(d * 0.85, np.maximum(z - zt, zb - z))
    saia_t = Campo(sino, (-0.3, -0.25, zb), (0.3, 0.25, zt))
    corpo_tunica = uniao(casca(body, esp_tunica, reg_tunica), saia_t)
    faixa = casca(corpo_tunica, 0.009, faixa_z(0.975, 1.045))
    itens["tunica_mago"] = ([Peca(corpo_tunica, "Pano"), Peca(faixa, "Faixa")], 3400,
                            {"saia": (zt, zb), "dois_lados": True})

    rosto = de_prims([(ellipsoid((0, -0.125 + h, 1.640), (0.064, 0.105, 0.098)), 0)])
    reg_capuz = e_regioes(lambda x, y, z: np.maximum(1.42 - z, np.abs(x) - 0.17), fora_de(rosto))
    pico = de_prims([(ellipsoid((0, 0.040 + h, 1.760), (0.060, 0.085, 0.060)), 0)])
    capuz = uniao(casca(body, 0.016, reg_capuz), recorte(casca(pico, 0.0, lambda x, y, z: z * 0 - 1),
                                                             fora_de(rosto)))
    itens["capuz"] = ([Peca(capuz, "Pano", caixa=((-0.25, -0.18, 1.35), (0.25, 0.18, 1.86)), passo=0.003)],
                      1500, {"dois_lados": True})
    return itens, body


# --------------------------------------------------------------------------
# Armas (espaço próprio: empunhadura na origem, eixo em +Y)
# --------------------------------------------------------------------------
def armas():
    """id -> (lista de Peca, triângulos alvo, caixa)."""
    A = {}

    # espada longa: lâmina com fio em ±Z, espessura em X
    def lamina(x, y, z):
        t = np.clip((y - 0.085) / 0.86, 0, 1)
        larg = 0.026 * (1 - t ** 3) + 0.002
        esp = 0.0055 * (1 - 0.6 * t) + 0.0015
        # seção em losango
        d = np.abs(z) / larg + np.abs(x) / esp - 1.0
        d = d * np.minimum(larg, esp)
        return np.maximum(d, np.maximum(0.085 - y, y - 0.95))
    A["espada_longa"] = ([
        Peca(Campo(lamina, (-0.01, 0.08, -0.03), (0.01, 0.96, 0.03)), "Aço", passo=0.0011),
        Peca(de_prims([(caixa((0, 0.075, 0), (0.012, 0.010, 0.085), 0.004), 0),
                       (ellipsoid((0, 0.075, 0.088), (0.012, 0.012, 0.012)), 0),
                       (ellipsoid((0, 0.075, -0.088), (0.012, 0.012, 0.012)), 0)]), "Metal", passo=0.0012),
        Peca(de_prims([(cone((0, -0.10, 0), (0, 0.065, 0), 0.0135, 0.0125), 0)]), "Couro escuro", passo=0.0012),
        Peca(de_prims([(ellipsoid((0, -0.115, 0), (0.020, 0.024, 0.020)), 0)]), "Metal", passo=0.0012),
    ], 900, ((-0.04, -0.15, -0.11), (0.04, 0.97, 0.11)))

    # escudo redondo: frente em +Y (o jogo prende no antebraço)
    def disco(x, y, z):
        r = np.sqrt(x * x + z * z)
        abaulado = 0.022 * (1 - (r / 0.29) ** 2)
        return np.maximum(r - 0.29, np.maximum(-y - 0.012, y - 0.008 - abaulado))
    A["escudo_redondo"] = ([
        Peca(Campo(disco, (-0.3, -0.02, -0.3), (0.3, 0.04, 0.3)), "Madeira", passo=0.003),
        Peca(de_prims([(toro_y((0, 0.0, 0), 0.29, 0.011), 0)]), "Metal", passo=0.002),
        Peca(de_prims([(ellipsoid((0, 0.030, 0), (0.060, 0.038, 0.060)), 0)]), "Metal", passo=0.002),
        Peca(de_prims([(caixa((0, -0.02, 0), (0.07, 0.01, 0.015), 0.004), 0)]), "Couro escuro", passo=0.002),
    ], 1100, ((-0.32, -0.04, -0.32), (0.32, 0.08, 0.32)))

    # arco longo: punho na origem, pontas curvam para -X (lado da corda)
    seg = []
    pts = []
    for i in range(23):
        t = -1 + 2 * i / 22
        y = 0.74 * t
        x = -0.15 * t * t
        pts.append((x, y, 0.0))
    for i in range(22):
        t = abs(-1 + 2 * (i + 0.5) / 22)
        r = 0.0115 * (1 - 0.55 * t) + 0.0035
        seg.append((cone(pts[i], pts[i + 1], r, r), 0))
    corda = cone(pts[0], pts[-1], 0.0016, 0.0016)
    A["arco_longo"] = ([
        Peca(de_prims(seg, 0.004), "Madeira", passo=0.0016),
        Peca(de_prims([(cone((0.0, -0.06, 0), (0.0, 0.06, 0), 0.016, 0.016), 0)]), "Couro escuro", passo=0.0016),
        Peca(de_prims([(corda, 0)]), "Corda", passo=0.0008,
             caixa=((-0.16, -0.76, -0.004), (-0.14, 0.76, 0.004))),
    ], 1000, ((-0.18, -0.78, -0.03), (0.04, 0.78, 0.03)))

    # cajado de fogo: haste reta, garras e cristal
    garras = []
    for i in range(4):
        a = i * np.pi / 2 + np.pi / 4
        garras.append((cone((0, 0.80, 0), (0.030 * np.cos(a), 0.90, 0.030 * np.sin(a)), 0.009, 0.004), 0))
    A["cajado_fogo"] = ([
        Peca(de_prims([(cone((0, -0.95, 0), (0, 0.80, 0), 0.015, 0.018), 0),
                       (ellipsoid((0, 0.80, 0), (0.026, 0.022, 0.026)), 0.01)] + garras), "Madeira escura",
             passo=0.002),
        Peca(de_prims([(cone((0, -0.06, 0), (0, 0.06, 0), 0.019, 0.019), 0)]), "Couro escuro", passo=0.002),
        Peca(de_prims([(octaedro((0, 0.885, 0), 0.034), 0)]), "Cristal fogo", passo=0.0015),
    ], 1000, ((-0.06, -0.97, -0.06), (0.06, 0.96, 0.06)))

    # cajado da natureza: galho torto, gancho no alto, folhas e cristal verde
    galho = []
    rng = np.random.default_rng(3)
    p0 = np.array([0.0, -0.95, 0.0])
    for i in range(14):
        p1 = p0 + np.array([rng.normal(0, 0.010), 0.13, rng.normal(0, 0.010)])
        galho.append((cone(tuple(p0), tuple(p1), 0.017 - 0.0004 * i, 0.017 - 0.0004 * (i + 1)), 0.006))
        p0 = p1
    topo = p0
    gancho = []
    for i in range(7):
        a0, a1 = i * 0.45, (i + 1) * 0.45
        c = topo + np.array([0.06, 0.0, 0.0])
        q0 = c + np.array([-0.06 * np.cos(a0), 0.06 * np.sin(a0), 0])
        q1 = c + np.array([-0.06 * np.cos(a1), 0.06 * np.sin(a1), 0])
        gancho.append((cone(tuple(q0), tuple(q1), 0.012, 0.011), 0.004))
    folhas = []
    for i, (dy, ang) in enumerate([(0.62, 0.3), (0.58, 2.3), (0.66, 4.2), (0.40, 1.2), (0.44, 3.6)]):
        c = (0.028 * np.cos(ang), dy, 0.028 * np.sin(ang))
        folhas.append((ellipsoid(c, (0.020, 0.032, 0.006) if i % 2 else (0.006, 0.032, 0.020)), 0))
    A["cajado_natureza"] = ([
        Peca(de_prims(galho + gancho), "Madeira", passo=0.002),
        Peca(de_prims(folhas), "Folha", passo=0.0015),
        Peca(de_prims([(octaedro(tuple(topo + np.array([0.06, -0.005, 0])), 0.024), 0)]), "Cristal natureza",
             passo=0.0015),
    ], 1100, ((-0.08, -0.97, -0.08), (0.16, 1.0, 0.08)))
    return A
