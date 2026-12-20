import numpy as np
from PIL import Image
import cv2

def load(p, crop=True):
    im = Image.open(p).convert("RGB")
    if crop and im.size[0] > 4000:
        im = im.crop((181, 0, 6154, 2688))
    return im.resize((960, 432), Image.LANCZOS)

imgs = {
 "attached": load(r"C:\Users\octopus\.dsh\attachments\v1\objects\a4\a430105d6d4b224661bc45aa9612faf8060776f4984d7279e5596bb838b0d604", crop=False),
 "r01": load(r"artifacts/generated/exploration_scene_concept/r01/scene_concept_raw.jpg"),
 "r02": load(r"artifacts/generated/battle_rework_scene/r02/raw/scene_concept_raw.jpg"),
 "r03raw": load(r"artifacts/generated/battle_rework_scene/r03/raw/scene_concept_raw.jpg"),
 "r03graded": load(r"artifacts/generated/battle_rework_scene/r03/graded/scene_concept_graded.png"),
}
for nm, im in imgs.items():
    a = np.asarray(im).astype(np.float32) / 255.0
    lab = cv2.cvtColor(a, cv2.COLOR_RGB2Lab)
    L, A, B = lab[...,0], lab[...,1], lab[...,2]
    H, W = L.shape
    field = np.zeros((H, W), bool); field[int(0.18*H):int(0.97*H), int(0.04*W):int(0.96*W)] = True
    green = field & (A < 0.5) & (B > 6) & (L > 12) & (L < 55)
    dirt = field & (A > 2) & (B > 6) & (L > 18) & (L < 55) & ~green
    stone = field & (np.abs(A) < 5) & (L > 20) & (L < 75) & ~green & ~dirt
    print("==", nm)
    print("  all   L mean %.2f  RGB %s" % (L.mean(), np.asarray(im).reshape(-1,3).mean(0).round(1)))
    for label, m in (("grass", green), ("dirt", dirt), ("stone-ish", stone)):
        if m.sum() > 500:
            lab_m = lab[m]
            print("  %-9s frac %.3f  L %.2f  a %.2f  b %.2f" % (label, m.mean(), lab_m[:,0].mean(), lab_m[:,1].mean(), lab_m[:,2].mean()))
    # large-scale ground luminance map (normalized blur over green pixels)
    wgt = green.astype(np.float32)
    for sigma, tag in ((40, "coarse"), (12, "fine")):
        num = cv2.GaussianBlur(L * wgt, (0, 0), sigma)
        den = cv2.GaussianBlur(wgt, (0, 0), sigma)
        sm = num / np.maximum(den, 1e-4)
        vals = sm[green]
        print(f"  ground {tag} L map: p10 {np.percentile(vals,10):.1f} p50 {np.percentile(vals,50):.1f} p90 {np.percentile(vals,90):.1f} std {vals.std():.2f}")
    # vertical profile of green L (field rows)
    rows = []
    for i in range(4):
        y0 = int((0.18 + 0.20*i)*H); y1 = int((0.18 + 0.20*(i+1))*H)
        m = green[y0:y1]
        rows.append(round(float(L[y0:y1][m].mean()), 1) if m.sum() else None)
    print("  grass L by row bands (top->bottom):", rows)