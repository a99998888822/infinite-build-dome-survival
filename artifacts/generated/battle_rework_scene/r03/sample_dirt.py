import numpy as np
from PIL import Image
a = np.asarray(Image.open(r"artifacts/generated/battle_rework_scene/r03/graded/scene_concept_graded.png").convert("RGB"))
for (x, y) in [(700, 700), (760, 650), (900, 700), (2600, 1500), (2800, 900), (500, 500)]:
    reg = a[y-40:y+40, x-40:x+40].reshape(-1, 3)
    cols, cnt = np.unique(reg, axis=0, return_counts=True)
    top = np.argsort(-cnt)[:3]
    print((x, y), ["#%02x%02x%02x x%d" % (tuple(int(v) for v in cols[i]) + (int(cnt[i]),)) for i in top])
r02 = np.asarray(Image.open(r"artifacts/generated/battle_rework_scene/r02/raw/scene_concept_raw.jpg").convert("RGB"))
for (x, y) in [(1400, 1300), (1500, 1200)]:
    reg = r02[y-40:y+40, x-40:x+40].reshape(-1, 3)
    print("r02", (x, y), "#%02x%02x%02x" % tuple(int(v) for v in reg.mean(0)))