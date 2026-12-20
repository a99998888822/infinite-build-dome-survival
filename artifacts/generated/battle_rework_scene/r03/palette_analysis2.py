import numpy as np
from PIL import Image
import cv2, glob, os

def kmeans(px, k, seed=3):
    crit = (cv2.TERM_CRITERIA_EPS + cv2.TERM_CRITERIA_MAX_ITER, 40, 0.3)
    cv2.setRNGSeed(seed)
    _, labels, centers = cv2.kmeans(px.astype(np.float32), k, None, crit, 5, cv2.KMEANS_PP_CENTERS)
    counts = np.bincount(labels.ravel(), minlength=k)
    return centers, counts

out = []
r02 = Image.open(r"artifacts/generated/battle_rework_scene/r02/raw/scene_concept_raw.jpg").convert("RGB").crop((181,0,6154,2688)).resize((600,270), Image.LANCZOS)
px = np.asarray(r02).reshape(-1,3)
cent, cnt = kmeans(px, 28); order = np.argsort(-cnt)
out.append("== r02 kmeans28")
out.append(" ".join("#%02x%02x%02x" % tuple(c.round().astype(int)) for c in cent[order]))
ref = Image.open(r"assets/sprites/battle_rework/source/battle_scene_reference.jpg").convert("RGB")
band = ref.crop((360, 260, 2100, 1000)).resize((400, 170), Image.LANCZOS)
pxr = np.asarray(band).reshape(-1,3)
centr, cntr = kmeans(pxr, 14); orderr = np.argsort(-cntr)
out.append("== ref mid band kmeans14")
out.append(" ".join("#%02x%02x%02x" % tuple(c.round().astype(int)) for c in centr[orderr]))
r03 = Image.open(r"artifacts/generated/battle_rework_scene/r03/raw/scene_concept_raw.jpg").convert("RGB").crop((181,0,6154,2688)).resize((600,270), Image.LANCZOS)
p03 = np.asarray(r03).reshape(-1,3)
cent3, cnt3 = kmeans(p03, 28); order3 = np.argsort(-cnt3)
out.append("== r03 kmeans28")
out.append(" ".join("#%02x%02x%02x" % tuple(c.round().astype(int)) for c in cent3[order3]))
hsv = cv2.cvtColor(p03.reshape(1,-1,3).astype(np.uint8), cv2.COLOR_RGB2HSV).reshape(-1,3)
h, s, v = hsv[:,0].astype(int), hsv[:,1].astype(int), hsv[:,2].astype(int)
water = (h >= 85) & (h <= 115) & (s >= 35) & (v >= 120)
warm = ((h <= 25) | (h >= 175)) & (s >= 70) & (v >= 110)
purple = (h >= 125) & (h <= 165) & (s >= 50) & (v >= 80)
for nm, sel, k in (("water", water, 5), ("warm", warm, 4), ("purple", purple, 4)):
    out.append(f"{nm} frac {float(sel.mean()):.4f}")
    if sel.sum() > 50:
        cc, nn = kmeans(p03[sel], k); oo = np.argsort(-nn)
        out.append("  " + " ".join("#%02x%02x%02x" % tuple(c.round().astype(int)) for c in cc[oo]))
# processed assets: only the final sized PNGs
files = []
for p in glob.glob(r"artifacts/previews/exploration_scene_assets/r01/work/*/成品图/*.png") + glob.glob(r"artifacts/previews/rework_assets_r03/work/*/成品图/*.png"):
    base = os.path.basename(p)
    if base.endswith("-\u6210\u54c1\u56fe.png"):
        continue
    files.append(p)
cols = set()
for p in files:
    im = Image.open(p).convert("RGBA")
    for (r,g,b,a) in set(im.getdata()):
        if a > 0: cols.add((r,g,b))
out.append(f"previous asset final PNGs: {len(files)} files, {len(cols)} unique colors")
out.append(" ".join("#%02x%02x%02x" % c for c in sorted(cols)))
txt = "\n".join(out)
open(r"artifacts/generated/battle_rework_scene/r03/palette_analysis.txt", "w", encoding="utf-8").write(txt)
print(txt)