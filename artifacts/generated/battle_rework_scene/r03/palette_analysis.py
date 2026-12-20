import numpy as np
from PIL import Image
import cv2, glob, os

def kmeans(px, k, seed=3):
    crit = (cv2.TERM_CRITERIA_EPS + cv2.TERM_CRITERIA_MAX_ITER, 40, 0.3)
    cv2.setRNGSeed(seed)
    _, labels, centers = cv2.kmeans(px.astype(np.float32), k, None, crit, 5, cv2.KMEANS_PP_CENTERS)
    counts = np.bincount(labels.ravel(), minlength=k)
    return centers, counts

# 1) r02 scene palette (visual sampling at 600x270)
r02 = Image.open(r"artifacts/generated/battle_rework_scene/r02/raw/scene_concept_raw.jpg").convert("RGB").crop((181,0,6154,2688)).resize((600,270), Image.LANCZOS)
px = np.asarray(r02).reshape(-1,3)
cent, cnt = kmeans(px, 28)
order = np.argsort(-cnt)
print("== r02 kmeans28")
print(" ".join("#%02x%02x%02x" % tuple(c.round().astype(int)) for c in cent[order]))
# 2) reference screenshot ground (exclude HUD areas roughly: center band)
ref = Image.open(r"assets/sprites/battle_rework/source/battle_scene_reference.jpg").convert("RGB")
# sample a mid band that is mostly ground
band = ref.crop((360, 260, 2100, 1000))
band_small = band.resize((400, 170), Image.LANCZOS)
pxr = np.asarray(band_small).reshape(-1,3)
centr, cntr = kmeans(pxr, 14)
orderr = np.argsort(-cntr)
print("== ref mid band kmeans14")
print(" ".join("#%02x%02x%02x" % tuple(c.round().astype(int)) for c in centr[orderr]))
# 3) r03 palette & special hues
r03 = Image.open(r"artifacts/generated/battle_rework_scene/r03/raw/scene_concept_raw.jpg").convert("RGB").crop((181,0,6154,2688)).resize((600,270), Image.LANCZOS)
p03 = np.asarray(r03).reshape(-1,3)
cent3, cnt3 = kmeans(p03, 28)
order3 = np.argsort(-cnt3)
print("== r03 kmeans28")
print(" ".join("#%02x%02x%02x" % tuple(c.round().astype(int)) for c in cent3[order3]))
# water-ish pixels in r03: high blue, bright
hsv = cv2.cvtColor(p03.reshape(1,-1,3).astype(np.uint8), cv2.COLOR_RGB2HSV).reshape(-1,3)
h, s, v = hsv[:,0].astype(int), hsv[:,1].astype(int), hsv[:,2].astype(int)
water = (h >= 85) & (h <= 115) & (s >= 35) & (v >= 120)
warm = ((h <= 25) | (h >= 175)) & (s >= 70) & (v >= 110)
purple = (h >= 125) & (h <= 165) & (s >= 50) & (v >= 80)
for nm, sel, k in (("water", water, 5), ("warm", warm, 4), ("purple", purple, 4)):
    print(nm, "frac", round(float(sel.mean()), 4))
    if sel.sum() > 50:
        cc, nn = kmeans(p03[sel], k)
        oo = np.argsort(-nn)
        print("  ", " ".join("#%02x%02x%02x" % tuple(c.round().astype(int)) for c in cc[oo]))
# 4) exact colors of previous processed assets
cols = set()
for p in glob.glob(r"artifacts/previews/exploration_scene_assets/r01/work/*/成品图/*.png") + glob.glob(r"artifacts/previews/rework_assets_r03/work/*/成品图/*.png"):
    im = Image.open(p).convert("RGBA")
    for (r,g,b,a) in set(im.getdata()):
        if a > 0: cols.add((r,g,b))
print("previous asset unique colors:", len(cols))
print(" ".join("#%02x%02x%02x" % c for c in sorted(cols)))