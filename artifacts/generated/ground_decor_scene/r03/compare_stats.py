import numpy as np
from PIL import Image
import cv2
def load(p, size=(600,254)): return Image.open(p).convert("RGB").resize(size, Image.LANCZOS)
r1 = load(r"artifacts/generated/ground_decor_scene/r01/raw/scene_concept_raw.jpg")
r2 = load(r"artifacts/generated/ground_decor_scene/r02/raw/scene_concept_raw.jpg")
r3 = load(r"artifacts/generated/ground_decor_scene/r03/raw/scene_concept_raw.jpg")
def ssim(a,b):
    g1=cv2.cvtColor(np.asarray(a),cv2.COLOR_RGB2GRAY).astype(np.float32); g2=cv2.cvtColor(np.asarray(b),cv2.COLOR_RGB2GRAY).astype(np.float32)
    C1,C2=6.5025,58.5225; m1=cv2.GaussianBlur(g1,(11,11),1.5); m2=cv2.GaussianBlur(g2,(11,11),1.5)
    s1=cv2.GaussianBlur(g1*g1,(11,11),1.5)-m1*m1; s2=cv2.GaussianBlur(g2*g2,(11,11),1.5)-m2*m2; s12=cv2.GaussianBlur(g1*g2,(11,11),1.5)-m1*m2
    return float((((2*m1*m2+C1)*(2*s12+C2))/((m1*m1+m2*m2+C1)*(s1+s2+C2))).mean())
for n,a,b in (("r01-r02",r1,r2),("r01-r03",r1,r3),("r02-r03",r2,r3)):
    print(n, "meanabs", round(float(np.abs(np.asarray(a).astype(np.float32)-np.asarray(b).astype(np.float32)).mean()),2), "ssim", round(ssim(a,b),3))
for nm, im in (("r01",r1),("r02",r2),("r03",r3)):
    a=np.asarray(im).astype(np.float32)/255.0; lab=cv2.cvtColor(a,cv2.COLOR_RGB2Lab)
    px=np.asarray(im.resize((800,338),Image.LANCZOS)).reshape(-1,3)
    crit=(cv2.TERM_CRITERIA_EPS+cv2.TERM_CRITERIA_MAX_ITER,40,0.3); cv2.setRNGSeed(3)
    _,l,cen=cv2.kmeans(px.astype(np.float32),6,None,crit,5,cv2.KMEANS_PP_CENTERS); cnt=np.bincount(l.ravel(),minlength=6); o=np.argsort(-cnt)
    print(nm, "RGB", np.asarray(im).reshape(-1,3).mean(0).round(1), "L", round(float(lab[...,0].mean()),1), "dom", " ".join("#%02x%02x%02x(%.0f%%)" % (tuple(c.round().astype(int))+(cnt[i]/len(px)*100,)) for i,c in ((i,cen[i]) for i in o)))