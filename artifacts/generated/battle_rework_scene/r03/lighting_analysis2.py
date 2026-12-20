import numpy as np
from PIL import Image
import cv2
att_path = r"C:\Users\octopus\.dsh\attachments\v1\objects\a4\a430105d6d4b224661bc45aa9612faf8060776f4984d7279e5596bb838b0d604"
def km(px, k, seed=3):
    crit=(cv2.TERM_CRITERIA_EPS+cv2.TERM_CRITERIA_MAX_ITER,40,0.3); cv2.setRNGSeed(seed)
    _,lab,cen=cv2.kmeans(px.astype(np.float32),k,None,crit,5,cv2.KMEANS_PP_CENTERS)
    cnt=np.bincount(lab.ravel(),minlength=k); return cen,cnt
att = Image.open(att_path).convert("RGB")
a = np.asarray(att.resize((600,254), Image.LANCZOS)).reshape(-1,3)
cen,cnt = km(a,16); o=np.argsort(-cnt)
print("== attached kmeans16")
print(" ".join("#%02x%02x%02x(%.0f%%)" % (tuple(c.round().astype(int))+(cnt[i]/len(a)*100,)) for i,c in ((i,cen[i]) for i in o)))
# coarse brightness map (normalized blur over green pixels), 10x5 grid
g = Image.open(r"artifacts/generated/battle_rework_scene/r03/graded/scene_concept_graded.png").convert("RGB")
for nm, im in (("attached", att), ("r03graded", g.crop((181,0,6154,2688)).resize((960,432), Image.LANCZOS))):
    im = im.resize((960,432), Image.LANCZOS)
    arr = np.asarray(im).astype(np.float32)/255.0
    lab = cv2.cvtColor(arr, cv2.COLOR_RGB2Lab); L,A,B = lab[...,0],lab[...,1],lab[...,2]
    H,W = L.shape
    field = np.zeros((H,W),bool); field[int(0.20*H):int(0.96*H), int(0.05*W):int(0.95*W)] = True
    green = field & (A < 0.5) & (B > 6) & (L > 8) & (L < 55)
    num = cv2.GaussianBlur((L*green).astype(np.float32),(0,0),30); den = cv2.GaussianBlur(green.astype(np.float32),(0,0),30)
    sm = num/np.maximum(den,1e-4)
    print("==", nm, "coarse grass-L map (rows top->bottom, 10 cols)")
    for r in range(5):
        row=[]
        for c in range(10):
            y=int((0.20+0.152*r)*H); x=int((0.05+0.09*c)*W); x2=int((0.05+0.09*(c+1))*W); y2=int((0.20+0.152*(r+1))*H)
            m = green[y:y2, x:x2]
            row.append(round(float(L[y:y2, x:x2][m].mean()),1) if m.sum()>50 else None)
        print("  ", row)