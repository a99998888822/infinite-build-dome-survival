import os, json
from PIL import Image, ImageDraw, ImageFont
import numpy as np
from collections import deque

root = r"artifacts/generated/battle_rework_props/r01"
board_path = os.path.join(root, "raw", "board.png")
out_dir = os.path.join(root, "processed")
os.makedirs(out_dir, exist_ok=True)
im = Image.open(board_path).convert("RGB")
arr = np.asarray(im).astype(np.int16)
h, w = arr.shape[:2]
white = (arr[..., 0] >= 232) & (arr[..., 1] >= 232) & (arr[..., 2] >= 232)
# flood from border
reached = np.zeros((h, w), dtype=bool)
q = deque()
for x in range(w):
    for y in (0, h - 1):
        if white[y, x] and not reached[y, x]:
            reached[y, x] = True; q.append((x, y))
for y in range(h):
    for x in (0, w - 1):
        if white[y, x] and not reached[y, x]:
            reached[y, x] = True; q.append((x, y))
while q:
    x, y = q.popleft()
    for nx, ny in ((x-1,y),(x+1,y),(x,y-1),(x,y+1)):
        if 0 <= nx < w and 0 <= ny < h and white[ny, nx] and not reached[ny, nx]:
            reached[ny, nx] = True; q.append((nx, ny))
alpha = np.where(reached, 0, 255).astype(np.uint8)
# connected components of opaque
opaque = alpha > 0
lab = np.zeros((h, w), dtype=np.int32); cur = 0; comps = []
for y in range(h):
    for x in range(w):
        if opaque[y, x] and lab[y, x] == 0:
            cur += 1; dq = deque([(x, y)]); lab[y, x] = cur; n = 0
            x0=x1=x; y0=y1=y
            while dq:
                cx, cy = dq.popleft(); n += 1
                x0=min(x0,cx); x1=max(x1,cx); y0=min(y0,cy); y1=max(y1,cy)
                for nx, ny in ((cx-1,cy),(cx+1,cy),(cx,cy-1),(cx,cy+1)):
                    if 0 <= nx < w and 0 <= ny < h and opaque[ny, nx] and lab[ny, nx] == 0:
                        lab[ny, nx] = cur; dq.append((nx, ny))
            if n > 400:
                comps.append({"label": cur, "area": n, "bbox": (x0, y0, x1+1, y1+1)})
print("components:", len(comps))
# sort into 3 rows by centroid y, then x
for c in comps:
    x0,y0,x1,y1 = c["bbox"]; c["cx"]=(x0+x1)/2; c["cy"]=(y0+y1)/2
comps.sort(key=lambda c: (round(c["cy"]/340), c["cx"]))
names = ["01_mine_entrance","02_sealed_door","03_brazier_altar","04_chest_closed","05_chest_open","06_crystal_vein","07_wall_straight","08_wall_corner","09_chained_boulder"]
rgba = np.dstack([np.asarray(im), alpha])
meta = []
for i, c in enumerate(comps[:9]):
    x0,y0,x1,y1 = c["bbox"]; pad = 8
    x0=max(0,x0-pad); y0=max(0,y0-pad); x1=min(w,x1+pad); y1=min(h,y1+pad)
    crop = Image.fromarray(rgba[y0:y1, x0:x1], "RGBA")
    name = names[i] if i < len(names) else f"prop_{i+1:02d}"
    crop.save(os.path.join(out_dir, name + ".png"))
    meta.append({"name": name, "raw_bbox": [int(x0), int(y0), int(x1), int(y1)], "size": list(crop.size)})
    print(i+1, name, c["bbox"], crop.size, c["area"])
json.dump(meta, open(os.path.join(root, "board_cells.json"), "w", encoding="utf-8"), indent=1)
# review sheet on checker
font = ImageFont.truetype(r"C:\Windows\Fonts\msyh.ttc", 22)
cell = 420
cols, rows = 3, 3
sheet = Image.new("RGB", (cols*cell, rows*(cell+34)), (28,30,34))
def checker(cw, ch, c1=(52,56,62), c2=(64,68,75), s=16):
    bg = Image.new("RGB", (cw, ch), c1); d = ImageDraw.Draw(bg)
    for yy in range(0, ch, s):
        for xx in range(0, cw, s):
            if ((xx//s)+(yy//s)) % 2: d.rectangle([xx,yy,xx+s-1,yy+s-1], fill=c2)
    return bg
d = ImageDraw.Draw(sheet)
for i, m in enumerate(meta):
    col, row = i % 3, i // 3
    x, y = col*cell, row*(cell+34)
    d.text((x+8, y+2), m["name"] + "  %dx%d" % (m["size"][0], m["size"][1]), font=font, fill=(230,226,214))
    bg = checker(cell, cell)
    asset = Image.open(os.path.join(out_dir, m["name"] + ".png")).convert("RGBA")
    k = max(1, min((cell-16)//asset.width, (cell-16)//asset.height))
    disp = asset.resize((asset.width*k, asset.height*k), Image.LANCZOS)
    bg.paste(disp, ((cell-disp.width)//2, (cell-disp.height)//2), disp)
    sheet.paste(bg, (x, y+34))
sheet.save(os.path.join(root, "review_board.png"))
print("sheet", sheet.size)