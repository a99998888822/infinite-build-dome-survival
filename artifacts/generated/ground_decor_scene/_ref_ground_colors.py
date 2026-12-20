import numpy as np
from PIL import Image
import cv2
im = Image.open(r"assets/sprites/battle_rework/source/battle_scene_reference.jpg").convert("RGB")
a = np.asarray(im)
# focus on the central battle area, excluding HUD-heavy top and edges
crop = a[180:1080, 200:2200]
hsv = cv2.cvtColor(crop, cv2.COLOR_RGB2HSV).reshape(-1, 3).astype(np.float32)
rgb = crop.reshape(-1, 3).astype(np.float32)
h, s, v = hsv[:,0], hsv[:,1], hsv[:,2]
grass = (h >= 35) & (h <= 75) & (s >= 40) & (v >= 25) & (v <= 130)
dirt = (h >= 8) & (h <= 30) & (s >= 50) & (v >= 40) & (v <= 140)
def km(px, k, seed=3):
    px = px.astype(np.float32)
    crit=(cv2.TERM_CRITERIA_EPS+cv2.TERM_CRITERIA_MAX_ITER,50,0.2); cv2.setRNGSeed(seed)
    _, lab, cen = cv2.kmeans(px, k, None, crit, 8, cv2.KMEANS_PP_CENTERS)
    cnt = np.bincount(lab.ravel(), minlength=k); return cen, cnt
print("crop", crop.shape, "grass frac", round(float(grass.mean()),3), "dirt frac", round(float(dirt.mean()),3))
for nm, sel in (("grass", grass), ("dirt", dirt)):
    cen, cnt = km(rgb[sel], 5)
    o = np.argsort(-cnt)
    print(nm, " ".join("#%02x%02x%02x(%.0f%%)" % (tuple(c.round().astype(int))+(cnt[i]/cnt.sum()*100,)) for i,c in ((i,cen[i]) for i in o)))
# overall ground region average (roughly where ground is visible)
print("crop mean RGB", rgb.mean(0).round(1))
# full screenshot grass/dirt cluster (for more samples)
hsv2 = cv2.cvtColor(a, cv2.COLOR_RGB2HSV).reshape(-1,3).astype(np.float32); rgb2 = a.reshape(-1,3).astype(np.float32)
g2 = (hsv2[:,0] >= 35) & (hsv2[:,0] <= 75) & (hsv2[:,1] >= 40) & (hsv2[:,2] >= 20) & (hsv2[:,2] <= 130)
d2 = (hsv2[:,0] >= 8) & (hsv2[:,0] <= 30) & (hsv2[:,1] >= 50) & (hsv2[:,2] >= 40) & (hsv2[:,2] <= 140)
for nm, sel in (("grass_full", g2), ("dirt_full", d2)):
    cen, cnt = km(rgb2[sel], 6)
    o = np.argsort(-cnt)
    print(nm, " ".join("#%02x%02x%02x(%.0f%%)" % (tuple(c.round().astype(int))+(cnt[i]/cnt.sum()*100,)) for i,c in ((i,cen[i]) for i in o)))