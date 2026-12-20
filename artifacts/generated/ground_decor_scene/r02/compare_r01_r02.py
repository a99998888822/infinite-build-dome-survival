import numpy as np
from PIL import Image
import cv2

def load(p, size=(600, 254)):
    return Image.open(p).convert("RGB").resize(size, Image.LANCZOS)

r1 = load(r"artifacts/generated/ground_decor_scene/r01/raw/scene_concept_raw.jpg")
r2 = load(r"artifacts/generated/ground_decor_scene/r02/raw/scene_concept_raw.jpg")
a1 = np.asarray(r1).astype(np.float32); a2 = np.asarray(r2).astype(np.float32)
print("r01 vs r02 mean abs diff:", round(float(np.abs(a1 - a2).mean()), 2))
g1 = cv2.cvtColor(a1.astype(np.uint8), cv2.COLOR_RGB2GRAY).astype(np.float32)
g2 = cv2.cvtColor(a2.astype(np.uint8), cv2.COLOR_RGB2GRAY).astype(np.float32)
# simple ssim
C1, C2 = 6.5025, 58.5225
mu1 = cv2.GaussianBlur(g1, (11,11), 1.5); mu2 = cv2.GaussianBlur(g2, (11,11), 1.5)
s1 = cv2.GaussianBlur(g1*g1,(11,11),1.5) - mu1*mu1; s2 = cv2.GaussianBlur(g2*g2,(11,11),1.5) - mu2*mu2
s12 = cv2.GaussianBlur(g1*g2,(11,11),1.5) - mu1*mu2
ssim = ((2*mu1*mu2 + C1)*(2*s12 + C2)) / ((mu1*mu1 + mu2*mu2 + C1)*(s1 + s2 + C2))
print("r01 vs r02 SSIM:", round(float(ssim.mean()), 3))

def stats(name, im):
    a = np.asarray(im).astype(np.float32)/255.0
    lab = cv2.cvtColor(a, cv2.COLOR_RGB2Lab)
    L = lab[...,0]; A = lab[...,1]; B = lab[...,2]
    h,w = L.shape
    print(f"== {name}: mean RGB {np.asarray(im).reshape(-1,3).mean(0).round(1)}  L {L.mean():.1f}")
    # dominant colors kmeans 10 on full-res-ish subset
    px = np.asarray(im.resize((800, 338), Image.LANCZOS)).reshape(-1,3)
    crit=(cv2.TERM_CRITERIA_EPS+cv2.TERM_CRITERIA_MAX_ITER,40,0.3); cv2.setRNGSeed(3)
    _, lab_, cen = cv2.kmeans(px.astype(np.float32), 10, None, crit, 5, cv2.KMEANS_PP_CENTERS)
    cnt = np.bincount(lab_.ravel(), minlength=10); o = np.argsort(-cnt)
    print("  " + " ".join("#%02x%02x%02x(%.0f%%)" % (tuple(c.round().astype(int))+(cnt[i]/len(px)*100,)) for i,c in ((i,cen[i]) for i in o)))

# theme sheet: flatten to its dominant asset palette (exclude bg color 2b2f28)
th = Image.open(r"artifacts/generated/ground_decor_scene/r02/processed_theme_sheet.png").convert("RGB")
tha = np.asarray(th).astype(np.int16)
bg = (np.abs(tha[...,0]-43)<=2)&(np.abs(tha[...,1]-47)<=2)&(np.abs(tha[...,2]-40)<=2)
print("theme sheet non-bg frac:", round(float((~bg).mean()),3))
stats("theme_sheet", th)
stats("r01", r1)
stats("r02", r2)
r03 = Image.open(r"artifacts/generated/battle_rework_scene/r03/graded/scene_review_2400x1080.png").convert("RGB").resize((600,270), Image.LANCZOS)
stats("r03_graded_scene", r03)