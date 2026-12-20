"""Grade r04 ground onto the exact flat colours sampled from the gameplay screenshot (rank-based quantise)."""
import os
import numpy as np
from PIL import Image
import cv2

SRC = r"artifacts/generated/ground_decor_scene/r04/raw/scene_concept_raw.jpg"
OUT = r"artifacts/generated/ground_decor_scene/r04/graded"
os.makedirs(OUT, exist_ok=True)

# exact ground colours + proportions sampled from battle_scene_reference.jpg (k=3 clusters)
GRASS = [((0x19, 0x23, 0x17), 0.08), ((0x1f, 0x30, 0x1a), 0.90), ((0x3e, 0x4c, 0x39), 0.02)]
DIRT = [((0x2e, 0x29, 0x1f), 0.12), ((0x3e, 0x37, 0x25), 0.69), ((0x4a, 0x42, 0x2f), 0.19)]

im = Image.open(SRC).convert("RGB")
arr = np.asarray(im)
hsv = cv2.cvtColor(arr, cv2.COLOR_RGB2HSV)
h, s, v = hsv[..., 0].astype(np.int16), hsv[..., 1].astype(np.int16), hsv[..., 2].astype(np.int16)
grass = (h >= 35) & (h <= 75) & (s >= 40) & (v >= 20) & (v <= 130)
dirt = (h >= 8) & (h <= 30) & (s >= 50) & (v >= 35) & (v <= 140)
out = arr.copy()

def quantise(mask, spec):
    idx = np.nonzero(mask.reshape(-1))[0]
    vv = arr.reshape(-1, 3)[idx].max(axis=1).astype(np.float32)
    order = np.argsort(vv, kind="stable")
    n = len(order)
    colors = [c for c, _ in spec]
    frac = [f for _, f in spec]
    cum = np.cumsum(frac)
    pos = 0
    assigned = np.zeros(n, dtype=np.int32)
    for ci, t in enumerate(cum):
        end = int(round(t * n))
        assigned[pos:end] = ci
        pos = end
    if pos < n:
        assigned[pos:] = len(spec) - 1
    flat_out = out.reshape(-1, 3)
    for ci, c in enumerate(colors):
        sel = idx[order[assigned == ci]]
        flat_out[sel] = c
    out[:] = flat_out.reshape(arr.shape)

quantise(grass, GRASS)
quantise(dirt, DIRT)
out_im = Image.fromarray(out, "RGB")
out_im.save(os.path.join(OUT, "scene_concept_graded.png"))
crop = out_im.crop((181, 0, 6154, 2688)).resize((2400, 1080), Image.LANCZOS)
crop.save(os.path.join(OUT, "scene_review_2400x1080.png"))

def stats(name, img):
    a = np.asarray(img.resize((800, 338), Image.LANCZOS))
    hh = cv2.cvtColor(a, cv2.COLOR_RGB2HSV).reshape(-1, 3).astype(np.float32)
    rgb = a.reshape(-1, 3).astype(np.float32)
    g = (hh[:, 0] >= 35) & (hh[:, 0] <= 75) & (hh[:, 1] >= 40) & (hh[:, 2] >= 20) & (hh[:, 2] <= 130)
    d = (hh[:, 0] >= 8) & (hh[:, 0] <= 30) & (hh[:, 1] >= 50) & (hh[:, 2] >= 35) & (hh[:, 2] <= 140)
    def km(px, k):
        crit = (cv2.TERM_CRITERIA_EPS + cv2.TERM_CRITERIA_MAX_ITER, 50, 0.2)
        cv2.setRNGSeed(3)
        _, l, c = cv2.kmeans(px.astype(np.float32), k, None, crit, 8, cv2.KMEANS_PP_CENTERS)
        n = np.bincount(l.ravel(), minlength=k); o = np.argsort(-n)
        return " ".join("#%02x%02x%02x(%.0f%%)" % (tuple(x.round().astype(int)) + (n[i] / n.sum() * 100,)) for i, x in ((i, c[i]) for i in o))
    print(name, "grass", km(rgb[g], 3), "| dirt", km(rgb[d], 3), "| mean RGB", rgb.mean(0).round(1))

stats("screenshot", Image.open(r"assets/sprites/battle_rework/source/battle_scene_reference.jpg").convert("RGB"))
stats("r04_graded", out_im)
print("grass px frac", round(float(grass.mean()), 3), "dirt px frac", round(float(dirt.mean()), 3))