import numpy as np
from PIL import Image
import cv2
def lab_stats(im):
    a = np.asarray(im).astype(np.float32) / 255.0
    lab = cv2.cvtColor(a, cv2.COLOR_RGB2Lab)
    return lab.reshape(-1,3).mean(0), lab.reshape(-1,3).std(0)
r02 = Image.open(r"artifacts/generated/battle_rework_scene/r02/raw/scene_concept_raw.jpg").convert("RGB").crop((181,0,6154,2688)).resize((600,270), Image.LANCZOS)
r03 = Image.open(r"artifacts/generated/battle_rework_scene/r03/raw/scene_concept_raw.jpg").convert("RGB").crop((181,0,6154,2688)).resize((600,270), Image.LANCZOS)
gr = Image.open(r"artifacts/generated/battle_rework_scene/r03/graded/scene_review_2400x1080.png").convert("RGB").resize((600,270))
for nm, im in (("r02", r02), ("r03raw", r03), ("r03graded", gr)):
    m, s = lab_stats(im)
    print(nm, "mean Lab", m.round(2), "std", s.round(2))