"""Grade the r03 scene concept locally onto the approved palette (ASCII-only helper)."""
import os
import numpy as np
from PIL import Image
import cv2

SRC = r"artifacts/generated/battle_rework_scene/r03/raw/scene_concept_raw.jpg"
OUT = r"artifacts/generated/battle_rework_scene/r03/graded"
os.makedirs(OUT, exist_ok=True)


def load_pal(path):
    cols = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            s = line.strip()
            if s.startswith("#") and len(s) == 7:
                cols.append(tuple(int(s[i:i + 2], 16) for i in (1, 3, 5)))
    return cols


raw_pal = load_pal(os.path.join(OUT, "target_palette.pal")) if os.path.exists(os.path.join(OUT, "target_palette.pal")) else None
if raw_pal is None:
    raise SystemExit("run build_palette.py first")

pal = np.array(raw_pal, dtype=np.uint8)
pal_lab = cv2.cvtColor(pal.reshape(1, -1, 3), cv2.COLOR_RGB2LAB).reshape(-1, 3).astype(np.float32)
# dedupe in Lab (keep first occurrence)
keep = []
for i in range(len(pal)):
    ok = True
    for j in keep:
        d = pal_lab[i] - pal_lab[j]
        if float(np.sqrt((d * d).sum())) < 5.0:
            ok = False
            break
    if ok:
        keep.append(i)
pal = pal[keep]
pal_lab = pal_lab[keep]
print("palette entries after Lab dedupe:", len(pal))

# 5-bit per channel LUT -> nearest palette entry
vals = (np.arange(32, dtype=np.float32) * 8 + 4).astype(np.uint8)
grid = np.stack(np.meshgrid(vals, vals, vals, indexing="ij"), axis=-1).reshape(-1, 3)
grid_lab = cv2.cvtColor(grid.reshape(1, -1, 3), cv2.COLOR_RGB2LAB).reshape(-1, 3).astype(np.float32)
d2 = ((grid_lab[:, None, :] - pal_lab[None, :, :]) ** 2).sum(axis=2)
lut = pal[d2.argmin(axis=1)]  # 32768 x 3
print("lut built")

im = Image.open(SRC).convert("RGB")
arr = np.asarray(im)
q = ((arr[..., 0].astype(np.uint16) >> 3) << 10) | ((arr[..., 1].astype(np.uint16) >> 3) << 5) | (arr[..., 2].astype(np.uint16) >> 3)
out = lut[q.reshape(-1)].reshape(arr.shape)
out_im = Image.fromarray(out, "RGB")
out_im.save(os.path.join(OUT, "scene_concept_graded.png"))

# 20:9 review crop (same framing as the previous reviews)
crop = out_im.crop((181, 0, 6154, 2688)).resize((2400, 1080), Image.LANCZOS)
crop.save(os.path.join(OUT, "scene_review_2400x1080.png"))
before = im.crop((181, 0, 6154, 2688)).resize((2400, 1080), Image.LANCZOS)
cmp = Image.new("RGB", (2400, 2160))
cmp.paste(before, (0, 0))
cmp.paste(crop, (0, 1080))
cmp.save(os.path.join(OUT, "compare_before_after.jpg"), quality=92)

a0 = np.asarray(before).reshape(-1, 3).astype(np.float32)
a1 = np.asarray(crop).reshape(-1, 3).astype(np.float32)
used = np.unique(out.reshape(-1, 3), axis=0)
with open(os.path.join(OUT, "grade_report.txt"), "w", encoding="utf-8") as f:
    f.write(f"palette entries after dedupe: {len(pal)}\n")
    f.write(f"used colors in graded image: {len(used)}\n")
    f.write(f"mean RGB before: {a0.mean(0).round(1)}\n")
    f.write(f"mean RGB after:  {a1.mean(0).round(1)}\n")
    rr = []
    for c in used:
        rr.append("#%02x%02x%02x" % tuple(c))
    f.write("used: " + " ".join(sorted(rr)) + "\n")
print("done")
