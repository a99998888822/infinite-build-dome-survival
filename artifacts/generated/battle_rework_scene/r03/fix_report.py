import os
import numpy as np
from PIL import Image
OUT = r"artifacts/generated/battle_rework_scene/r03/graded"
# fix the report used-color listing from the graded full-res PNG
im = Image.open(os.path.join(OUT, "scene_concept_graded.png")).convert("RGB")
arr = np.asarray(im).reshape(-1, 3)
used = np.unique(arr, axis=0)
crop = im.crop((181, 0, 6154, 2688)).resize((2400, 1080), Image.LANCZOS)
import cv2
la = cv2.cvtColor(np.asarray(crop).astype(np.float32) / 255.0, cv2.COLOR_RGB2Lab).reshape(-1, 3)
lines = [l.rstrip("\n") for l in open(os.path.join(OUT, "grade_report.txt"), encoding="utf-8")][:4]
lines.append("used: " + " ".join("#%02x%02x%02x" % tuple(int(v) for v in c) for c in used))
open(os.path.join(OUT, "grade_report.txt"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
print("full", im.size, "used", len(used))
print("\n".join(lines[:4]))
# zoom crops for inspection: arch + road, statue + cave
im.crop((400, 100, 1500, 900)).save(os.path.join(OUT, "zoom_arch.jpg"), quality=90)
im.crop((1500, 500, 2900, 1400)).save(os.path.join(OUT, "zoom_statue.jpg"), quality=90)
im.crop((3300, 1300, 4800, 2400)).save(os.path.join(OUT, "zoom_cave.jpg"), quality=90)