import numpy as np
from PIL import Image
import cv2
def ground_stats(p):
    a = np.asarray(Image.open(p).convert("RGB").resize((800,338), Image.LANCZOS))
    hsv = cv2.cvtColor(a, cv2.COLOR_RGB2HSV).reshape(-1,3).astype(np.float32); rgb = a.reshape(-1,3).astype(np.float32)
    h,s,v = hsv[:,0],hsv[:,1],hsv[:,2]
    grass = (h>=35)&(h<=75)&(s>=40)&(v>=20)&(v<=130)
    dirt = (h>=8)&(h<=30)&(s>=50)&(v>=35)&(v<=140)
    def km(px,k):
        crit=(cv2.TERM_CRITERIA_EPS+cv2.TERM_CRITERIA_MAX_ITER,50,0.2); cv2.setRNGSeed(3)
        _,l,c = cv2.kmeans(px.astype(np.float32),k,None,crit,8,cv2.KMEANS_PP_CENTERS)
        n=np.bincount(l.ravel(),minlength=k); o=np.argsort(-n)
        return " ".join("#%02x%02x%02x(%.0f%%)" % (tuple(x.round().astype(int))+(n[i]/n.sum()*100,)) for i,x in ((i,c[i]) for i in o))
    print(p.split("/")[-1], "grass", km(rgb[grass],3), "| dirt", km(rgb[dirt],3), "| mean RGB", rgb.mean(0).round(1))
ground_stats(r"assets/sprites/battle_rework/source/battle_scene_reference.jpg")
ground_stats(r"artifacts/generated/ground_decor_scene/r04/raw/scene_concept_raw.jpg")