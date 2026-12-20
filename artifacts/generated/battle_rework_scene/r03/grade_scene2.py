"""Second pass: Lab tone transfer of raw r03 toward r02 statistics, then palette map (ASCII-only)."""
import os
import numpy as np
from PIL import Image
import cv2

SRC = r"artifacts/generated/battle_rework_scene/r03/raw/scene_concept_raw.jpg"
R02 = r"artifacts/generated/battle_rework_scene/r02/raw/scene_concept_raw.jpg"
OUT = r"artifacts/generated/battle_rework_scene/r03/graded"
os.makedirs(OUT, exist_ok=True)

# target palette (already built)
cols = []
with open(os.path.join(OUT, "target_palette.pal"), encoding="utf-8") as f:
    for line in f:
        s = line.strip()
        if s.startswith("#") and len(s) == 7:
            cols.append(tuple(int(s[i:i + 2], 16) for i in (1, 3, 5)))
pal = np.array(cols, dtype=np.uint8)
pal_lab = cv2.cvtColor(pal.reshape(1, -1, 3), cv2.COLOR_RGB2LAB).reshape(-1, 3).astype(np.float32)
keep = []
for i in range(len(pal)):
    ok = True
    for j in keep:
        d = pal_lab[i] - pal_lab[j]
        if float(np.sqrt((d * d).sum())) < 6.0:
            ok = False
            break
    if ok:
        keep.append(i)
pal = pal[keep]
pal_lab = pal_lab[keep]
print("palette entries:", len(pal))

# r02 Lab statistics
r02 = Image.open(R02).convert("RGB").crop((181, 0, 6154, 2688)).resize((600, 270), Image.LANCZOS)
r02_lab = cv2.cvtColor(np.asarray(r02).astype(np.float32) / 255.0, cv2.COLOR_RGB2Lab).reshape(-1, 3)
m_r = r02_lab.mean(0)
s_r = r02_lab.std(0)
print("r02 mean", m_r.round(2), "std", s_r.round(2))

im = Image.open(SRC).convert("RGB")
arr = np.asarray(im).astype(np.float32) / 255.0
lab = cv2.cvtColor(arr, cv2.COLOR_RGB2Lab)
flat = lab.reshape(-1, 3)
m_g = flat.mean(0)
s_g = flat.std(0)
print("r03 mean", m_g.round(2), "std", s_g.round(2))

# apply tone transfer (L fully, chroma 0.85)
strength = 0.9
n = flat.shape[0]
for c in range(3):
    k = (s_r[c] / max(s_g[c], 1e-4)) if c == 0 else 0.85 * (s_r[c] / max(s_g[c], 1e-4)) + 0.15
    flat[:, c] = (flat[:, c] - m_g[c]) * k + m_g[c] + strength * (m_r[c] - m_g[c])
# keep L within [0,100]
np.clip(flat[:, 0], 0.0, 100.0, out=flat[:, 0])
rgb = cv2.cvtColor(lab, cv2.COLOR_Lab2RGB)
rgb8 = (np.clip(rgb, 0, 1) * 255.0 + 0.5).astype(np.uint8)

# palette mapping via 5-bit LUT
vals = (np.arange(32, dtype=np.float32) * 8 + 4).astype(np.uint8)
grid = np.stack(np.meshgrid(vals, vals, vals, indexing="ij"), axis=-1).reshape(-1, 3)
grid_lab = cv2.cvtColor(grid.reshape(1, -1, 3), cv2.COLOR_RGB2LAB).reshape(-1, 3).astype(np.float32)
d2 = ((grid_lab[:, None, :] - pal_lab[None, :, :]) ** 2).sum(axis=2)
lut = pal[d2.argmin(axis=1)]
q = ((rgb8[..., 0].astype(np.uint16) >> 3) << 10) | ((rgb8[..., 1].astype(np.uint16) >> 3) << 5) | (rgb8[..., 2].astype(np.uint16) >> 3)
out = lut[q.reshape(-1)].reshape(rgb8.shape)
out_im = Image.fromarray(out, "RGB")
out_im.save(os.path.join(OUT, "scene_concept_graded.png"))
crop = out_im.crop((181, 0, 6154, 2688)).resize((2400, 1080), Image.LANCZOS)
crop.save(os.path.join(OUT, "scene_review_2400x1080.png"))
r02_view = Image.open(R02).convert("RGB").crop((181, 0, 6154, 2688)).resize((2400, 1080), Image.LANCZOS)
cmp = Image.new("RGB", (2400, 2160))
cmp.paste(r02_view, (0, 0))
cmp.paste(crop, (0, 1080))
cmp.save(os.path.join(OUT, "compare_r02_vs_r03_graded.jpg"), quality=92)
before = Image.open(SRC).convert("RGB").crop((181, 0, 6154, 2688)).resize((2400, 1080), Image.LANCZOS)
cmp2 = Image.new("RGB", (2400, 2160))
cmp2.paste(before, (0, 0))
cmp2.paste(crop, (0, 1080))
cmp2.save(os.path.join(OUT, "compare_before_after.jpg"), quality=92)
used = np.unique(out.reshape(-1, 3), axis=0)
la = cv2.cvtColor(np.asarray(crop).astype(np.float32) / 255.0, cv2.COLOR_RGB2Lab).reshape(-1, 3)
with open(os.path.join(OUT, "grade_report.txt"), "w", encoding="utf-8") as f:
    f.write(f"palette entries after dedupe: {len(pal)}\n")
    f.write(f"used colors in graded image: {len(used)}\n")
    f.write(f"r03 graded Lab mean: {la.mean(0).round(2)} std: {la.std(0).round(2)}\n")
    f.write(f"r02 Lab mean: {m_r.round(2)} std: {s_r.round(2)}\n")
    f.write("used: " + " ".join("#%02x%02x%02x" % c for c in sorted(tuple(int(v) for v in c) for c in used)) + "\n")
print("done")
