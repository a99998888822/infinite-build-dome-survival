import numpy as np
from PIL import Image
import cv2
att_path = r"C:\Users\octopus\.dsh\attachments\v1\objects\a4\a430105d6d4b224661bc45aa9612faf8060776f4984d7279e5596bb838b0d604"
att = Image.open(att_path).convert("RGB")
print("attached", att.size)
cands = {
  "r01": r"artifacts/generated/exploration_scene_concept/r01/scene_concept_raw.jpg",
  "r02": r"artifacts/generated/battle_rework_scene/r02/raw/scene_concept_raw.jpg",
  "r03graded": r"artifacts/generated/battle_rework_scene/r03/graded/scene_concept_graded.png",
}
a = np.asarray(att.resize((640, 270), Image.LANCZOS)).astype(np.float32)
for nm, p in cands.items():
    im = Image.open(p).convert("RGB")
    if im.size[0] > 4000:
        im = im.crop((181, 0, 6154, 2688))
    b = np.asarray(im.resize((640, 270), Image.LANCZOS)).astype(np.float32)
    print(nm, "mean abs diff to attached:", round(float(np.abs(a - b).mean()), 2))