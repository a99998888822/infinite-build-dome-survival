"""Third pass: re-grade r03 toward the darker earlier concept (attached reference), with material-aware darkening and subtle cloud shadow / vignette, then palette map (ASCII-only)."""
import os
import numpy as np
from PIL import Image
import cv2

SRC_GRADED = r"artifacts/generated/battle_rework_scene/r03/graded/scene_concept_graded.png"
OUT = r"artifacts/generated/battle_rework_scene/r03/graded"
ATT_PATH = r"C:\Users\octopus\.dsh\attachments\v1\objects\a4\a430105d6d4b224661bc45aa9612faf8060776f4984d7279e5596bb838b0d604"

# target palette v2: attached (earlier darker concept) palette first, then r02, locked 16, processed assets, accents
hexes = []


def read_pal(path):
    out = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            s = line.strip()
            if s.startswith("#") and len(s) == 7:
                out.append(s.lower())
    return out


def add(colors):
    for c in colors:
        if c != "#000000":
            hexes.append(c)


add(read_pal(r"artifacts/generated/battle_rework_scene/r03/attached_scene_palette.txt"))
add(read_pal(r"artifacts/generated/battle_rework_scene/r03/r02_scene_palette.txt"))
add(read_pal(r"artifacts/reference/dungeon_prop_style/palette_16.pal"))
for p in [
    r"artifacts/previews/exploration_scene_assets/r01/work/courtyard_372/courtyard.pal",
    r"artifacts/previews/exploration_scene_assets/r01/work/grove_372_r02/grove.pal",
    r"artifacts/previews/exploration_scene_assets/r01/work/obelisk_192/obelisk.pal",
    r"artifacts/previews/exploration_scene_assets/r01/work/pillar_128/pillar.pal",
    r"artifacts/previews/rework_assets_r03/work/chest_wall_open_96/chest_wall_open.pal",
    r"artifacts/previews/rework_assets_r03/work/rock_grass_72/rock_grass.pal",
    r"artifacts/previews/rework_assets_r03/work/sealed_gate_ravine_372/sealed_gate_ravine.pal",
    r"artifacts/previews/rework_assets_r03/work/wall_corner_128/wall_corner.pal",
    r"artifacts/previews/rework_assets_r03/work/wall_straight_96/wall_straight.pal",
]:
    add(read_pal(p))
add(read_pal(r"artifacts/generated/battle_rework_scene/r03/r03_accents.txt"))

pal = np.array([tuple(int(c[i:i + 2], 16) for i in (1, 3, 5)) for c in hexes], dtype=np.uint8)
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
open(os.path.join(OUT, "target_palette_v2.pal"), "w", encoding="utf-8").write("\n".join("#%02x%02x%02x" % tuple(int(v) for v in c) for c in pal) + "\n")
print("palette v2 entries:", len(pal))

im = Image.open(SRC_GRADED).convert("RGB")
arr = np.asarray(im).astype(np.float32) / 255.0
lab = cv2.cvtColor(arr, cv2.COLOR_RGB2Lab)
L, A, B = lab[..., 0], lab[..., 1], lab[..., 2]
H, W = L.shape

# material-aware scale factors: grass / dirt / stone-others toward the attached concept's class statistics
ground_w = np.clip((B - 3.0) / 4.0, 0.0, 1.0)
w_grass = np.clip((1.5 - A) / 3.0, 0.0, 1.0)
kL = 1.0 + ground_w * (w_grass * (0.623 - 1.0) + (1 - w_grass) * (0.727 - 1.0)) + (1 - ground_w) * (0.924 - 1.0)
ka = 1.0 + ground_w * (w_grass * (0.588 - 1.0) + (1 - w_grass) * (0.660 - 1.0)) + (1 - ground_w) * (0.34 - 1.0)
kb = 1.0 + ground_w * (w_grass * (0.533 - 1.0) + (1 - w_grass) * (0.739 - 1.0)) + (1 - ground_w) * (0.536 - 1.0)
L2 = L * kL
A2 = A * ka
B2 = B * kb

# subtle cloud shadow band + corner vignette (kept mild: the attached concept's ground is largely uniform)
yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
nx = xx / W
ny = yy / H
cloud = np.exp(-(((nx - 0.40) / 0.24) ** 2 + ((ny - 0.31) / 0.10) ** 2))
r = np.sqrt((nx - 0.5) ** 2 + ((ny - 0.55) * 1.15) ** 2)
vig = np.clip((r - 0.48) / 0.5, 0.0, 1.0)
f = 1.0 - 0.055 * cloud - 0.06 * vig
L2 = L2 * f

lab2 = np.dstack([np.clip(L2, 0, 100), A2, B2]).astype(np.float32)
rgb = cv2.cvtColor(lab2, cv2.COLOR_Lab2RGB)
rgb8 = (np.clip(rgb, 0, 1) * 255.0 + 0.5).astype(np.uint8)

# palette mapping (5-bit LUT)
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

# comparisons: attached (full 21:9) vs new graded full (21:9)
att = Image.open(ATT_PATH).convert("RGB").resize((2400, 1080), Image.LANCZOS)
newfull = out_im.resize((2400, 1080), Image.LANCZOS)
cmp = Image.new("RGB", (2400, 2160))
cmp.paste(att, (0, 0))
cmp.paste(newfull, (0, 1080))
cmp.save(os.path.join(OUT, "compare_attached_vs_new.jpg"), quality=92)
# before (old graded) vs after (new graded) at 2400x1080
old = Image.open(r"artifacts/generated/battle_rework_scene/r03/graded/scene_review_2400x1080.png") if False else None
r02view = Image.open(r"artifacts/generated/battle_rework_scene/r02/raw/scene_concept_raw.jpg").convert("RGB").crop((181, 0, 6154, 2688)).resize((2400, 1080), Image.LANCZOS)
cmp2 = Image.new("RGB", (2400, 2160))
cmp2.paste(r02view, (0, 0))
cmp2.paste(crop, (0, 1080))
cmp2.save(os.path.join(OUT, "compare_r02_vs_r03_graded.jpg"), quality=92)

# report
def class_stats(img, label):
    a = np.asarray(img.resize((960, 432), Image.LANCZOS)).astype(np.float32) / 255.0
    lb = cv2.cvtColor(a, cv2.COLOR_RGB2Lab)
    LL, AA, BB = lb[..., 0], lb[..., 1], lb[..., 2]
    h, w = LL.shape
    fld = np.zeros((h, w), bool); fld[int(0.18 * h):int(0.97 * h), int(0.04 * w):int(0.96 * w)] = True
    g = fld & (AA < 0.5) & (BB > 6) & (LL > 8) & (LL < 55)
    d = fld & (AA > 2) & (BB > 6) & (LL > 12) & (LL < 55) & ~g
    s = fld & (np.abs(AA) < 5) & (LL > 18) & (LL < 75) & ~g & ~d
    rows = [f"{label}: all L {LL.mean():.2f} RGB {np.asarray(img.resize((960, 432), Image.LANCZOS)).reshape(-1, 3).mean(0).round(1)}"]
    for nm, m in (("grass", g), ("dirt", d), ("stone", s)):
        rows.append(f"  {nm}: frac {m.mean():.3f} L {LL[m].mean():.2f} a {AA[m].mean():.2f} b {BB[m].mean():.2f}")
    return "\n".join(rows)

rep = "\n".join([
    class_stats(att, "attached(prev)"),
    class_stats(r02view, "r02 concept"),
    class_stats(crop, "r03 new graded"),
    f"palette v2 entries: {len(pal)}; used colors: {len(np.unique(out.reshape(-1, 3), axis=0))}",
])
open(os.path.join(OUT, "grade_report.txt"), "w", encoding="utf-8").write(rep + "\n")
print(rep)
