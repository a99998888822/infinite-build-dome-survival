import numpy as np
from PIL import Image
import cv2
def samp(path, crop=True):
    im = Image.open(path).convert("RGB")
    if crop:
        im = im.crop((181, 0, 6154, 2688))
    im = im.resize((600, 270), Image.LANCZOS)
    return np.asarray(im).reshape(-1, 3).astype(np.float32)
imgs = {
  "r02": r"artifacts/generated/battle_rework_scene/r02/raw/scene_concept_raw.jpg",
  "r03": r"artifacts/generated/battle_rework_scene/r03/raw/scene_concept_raw.jpg",
  "ref": r"assets/sprites/battle_rework/source/battle_scene_reference.jpg",
  "r01": r"artifacts/generated/exploration_scene_concept/r01/scene_concept_raw.jpg",
}
for name, p in imgs.items():
    px = samp(p)
    lab = cv2.cvtColor(px.reshape(1, -1, 3).astype(np.uint8), cv2.COLOR_RGB2LAB).reshape(-1, 3).astype(np.float32)
    print(name, "n", len(px), "meanRGB", px.mean(0).round(1), "meanLab", lab.mean(0).round(1))
# dominant colors via kmeans (k=14) for r02, r03, ref
for name in ("ref", "r02", "r03"):
    px = samp(imgs[name])
    crit = (cv2.TERM_CRITERIA_EPS + cv2.TERM_CRITERIA_MAX_ITER, 30, 0.5)
    _, labels, centers = cv2.kmeans(px, 14, None, crit, 6, cv2.KMEANS_PP_CENTERS)
    counts = np.bincount(labels.ravel(), minlength=14)
    order = np.argsort(-counts)
    print("==", name)
    for i in order:
        c = centers[i].round().astype(int)
        print("  #%02x%02x%02x" % tuple(c), round(counts[i] / len(px) * 100, 1), "%")