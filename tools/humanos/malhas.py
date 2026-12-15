"""Transforma as formas (SDF) em malhas de triângulos com marching cubes."""
import numpy as np
from skimage.measure import marching_cubes

CAIXA_CORPO = ((-0.93, -0.23, -0.01), (0.93, 0.17, 1.81))
BLOCO = 40


def _grade(f, lo, hi, passo):
    xs = np.arange(lo[0], hi[0], passo, dtype=np.float32)
    ys = np.arange(lo[1], hi[1], passo, dtype=np.float32)
    zs = np.arange(lo[2], hi[2], passo, dtype=np.float32)
    vol = np.full((len(xs), len(ys), len(zs)), 1.0, dtype=np.float32)
    por_bloco = hasattr(f, "bloco")
    B = BLOCO if por_bloco else max(len(xs), len(ys), len(zs))
    for i in range(0, len(xs), B):
        for j in range(0, len(ys), B):
            for k in range(0, len(zs), B):
                X = xs[i:i + B, None, None]
                Y = ys[None, j:j + B, None]
                Z = zs[None, None, k:k + B]
                if por_bloco:
                    blo = np.array([X[0, 0, 0], Y[0, 0, 0], Z[0, 0, 0]])
                    bhi = np.array([X[-1, 0, 0], Y[0, -1, 0], Z[0, 0, -1]])
                    v = f.bloco(X, Y, Z, blo, bhi)
                    if v is None:
                        continue
                else:
                    v = f(X, Y, Z)
                vol[i:i + B, j:j + B, k:k + B] = np.broadcast_to(v, (len(X), Y.shape[1], Z.shape[2]))
    return vol, np.array([xs[0], ys[0], zs[0]])


def malha(f, filtro=None, caixa=CAIXA_CORPO, passo=0.005):
    vol, origem = _grade(f, caixa[0], caixa[1], passo)
    v, t, _, _ = marching_cubes(vol, 0.0, spacing=(passo, passo, passo))
    v = v + origem
    # o marching cubes do skimage gera triângulos com a normal para dentro
    t = t[:, ::-1]
    if filtro is not None:
        c = v[t].mean(axis=1)
        keep = filtro(c[:, 0], c[:, 1], c[:, 2]) > 0
        t = t[keep]
        used = np.unique(t)
        remap = -np.ones(len(v), dtype=np.int64)
        remap[used] = np.arange(len(used))
        v = v[used]
        t = remap[t]
    return v.astype(np.float32), t.astype(np.int32)
