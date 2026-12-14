"""Transforma as formas (SDF) em malhas de triângulos com marching cubes."""
import numpy as np
from skimage.measure import marching_cubes

PASSO = 0.005
X0, X1 = -0.93, 0.93
Y0, Y1 = -0.21, 0.17
Z0, Z1 = -0.01, 1.81


def _grade(f):
    xs = np.arange(X0, X1, PASSO, dtype=np.float32)
    ys = np.arange(Y0, Y1, PASSO, dtype=np.float32)
    zs = np.arange(Z0, Z1, PASSO, dtype=np.float32)
    vol = np.empty((len(xs), len(ys), len(zs)), dtype=np.float32)
    X, Y = np.meshgrid(xs, ys, indexing="ij")
    X = X[..., None]
    Y = Y[..., None]
    passo_z = 24
    for i in range(0, len(zs), passo_z):
        Z = zs[None, None, i:i + passo_z]
        vol[:, :, i:i + passo_z] = f(X, Y, Z)
    return vol


def malha(f, filtro=None):
    vol = _grade(f)
    v, t, _, _ = marching_cubes(vol, 0.0, spacing=(PASSO, PASSO, PASSO))
    v = v + np.array([X0, Y0, Z0])
    # marching cubes do skimage gera triângulos com a normal para dentro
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
