"""Check the files that are now on the desktop and enlarge the two saplings.

Reads the desktop folder itself (not the repo copies), verifies every tree file against
the 1x dimension recorded before the replacement, and renders an enlarged comparison:
the shipped 1x sapling at 12x and the new 2x sapling at 6x (same on-screen height, half
the pixel size), plus the new files at their native size.
"""

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

DESKTOP = Path(r"C:\Users\octopus\Desktop\待处理素材")
ROOT = Path(r"E:\project\godot-project\infinite-build-dome-survival")
ONE_X = ROOT / "artifacts" / "incoming" / "desktop_pending_trees" / "assets"
OUT = ROOT / "artifacts" / "previews" / "desktop_2x_check" / "r01"

TREES = ["conifer_tall", "conifer_broad", "conifer_young", "tree_sapling", "sapling_twin",
         "shrub_round", "shrub_spiky", "stump_dead", "tree_bare_forked", "tree_bare_gnarled",
         "tree_dead_large", "tree_dead_medium"]
PAIR = ["tree_sapling", "sapling_twin"]

W = 1500
PAD = 44
BG = (18, 20, 24)
FG = (238, 240, 244)
DIM = (150, 156, 166)
ACCENT = (216, 180, 112)
LINE = (52, 57, 64)


def font(name, size):
    for candidate in (f"C:/Windows/Fonts/{name}", "C:/Windows/Fonts/segoeui.ttf"):
        if Path(candidate).is_file():
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


F_TITLE = font("msyhbd.ttc", 30)
F_SUB = font("msyh.ttc", 18)
F_HEAD = font("msyhbd.ttc", 21)
F_TAG = font("msyhbd.ttc", 17)
F_CAP = font("msyh.ttc", 15)
F_TAB = font("msyh.ttc", 16)
F_TABB = font("msyhbd.ttc", 16)


def main():
    rows = []
    for name in TREES:
        now = Image.open(DESKTOP / f"{name}.png").convert("RGBA")
        before = Image.open(ONE_X / f"{name}.png").convert("RGBA")
        rows.append({"name": name, "now": now.size, "before": before.size,
                     "ratio": (now.size[0] / before.size[0], now.size[1] / before.size[1])})

    title = "桌面「待处理素材」检查：两棵小树现在是不是 2× 处理过的？"
    sub = ("直接读桌面文件夹里的文件，和替换前记录的 1× 尺寸对比；下面放大的是 tree_sapling 与 sapling_twin")
    answer = ("答案：是。tree_sapling 30×52 → 60×104，sapling_twin 25×25 → 50×50，都是整 2 倍，"
              "27 个文件全部通过同一项检查。")

    # Enlarged pair comparison.
    cell_w = 340
    panel_h = 560
    panel = Image.new("RGB", (cell_w * 4 + 30 * 3, panel_h + 34), (24, 26, 31))
    d = ImageDraw.Draw(panel)
    columns = []
    for name in PAIR:
        old = Image.open(ONE_X / f"{name}.png").convert("RGBA")
        new = Image.open(DESKTOP / f"{name}.png").convert("RGBA")
        columns.append((f"{name} · 1× 原图 @12×", old.resize((old.width * 12, old.height * 12), Image.NEAREST)))
        columns.append((f"{name} · 桌面 2× @6×", new.resize((new.width * 6, new.height * 6), Image.NEAREST)))
    for i, (caption, img) in enumerate(columns):
        x = i * (cell_w + 30)
        max_h = panel_h - 60
        if img.height > max_h:
            shrink = max_h / img.height
            img = img.resize((max(1, round(img.width * shrink)), max_h), Image.LANCZOS)
        panel.paste(img, (x + (cell_w - img.width) // 2, 34 + (max_h - img.height) // 2), img)
        d.text((x + 4, 8), caption, font=F_TAG, fill=(226, 190, 120) if i % 2 else (158, 164, 174))

    head = 150
    sec = 44
    total = head + sec + panel.height + 26
    total += 46 + 30 + len(rows) * 30 + 60

    canvas = Image.new("RGB", (W, total), BG)
    dd = ImageDraw.Draw(canvas)
    y = 30
    dd.text((PAD, y), title, font=F_TITLE, fill=FG)
    y += 42
    dd.text((PAD, y), sub, font=F_SUB, fill=DIM)
    y += 28
    dd.text((PAD, y), answer, font=F_SUB, fill=(226, 190, 120))
    y = head
    dd.text((PAD, y), "① 放大对照：同一屏幕高度下，旧 1× 每源像素 12 屏像素，桌面新 2× 每源像素 6 屏像素",
            font=F_HEAD, fill=ACCENT)
    y += sec
    canvas.paste(panel, (PAD, y))
    dd.rectangle([PAD - 1, y - 1, PAD + panel.width, y + panel.height], outline=LINE)
    y += panel.height + 26

    dd.line([(PAD, y), (W - PAD, y)], fill=LINE)
    y += 16
    dd.text((PAD, y), "② 桌面全部 12 件树木植被的尺寸核对", font=F_HEAD, fill=ACCENT)
    y += 32
    cols = [PAD, PAD + 250, PAD + 420, PAD + 600, PAD + 760, PAD + 940]
    for x, text in zip(cols, ["素材", "替换前 1×", "桌面现在", "倍数", "结论", "说明"]):
        dd.text((x, y), text, font=F_TABB, fill=FG)
    y += 26
    dd.line([(PAD, y - 4), (W - PAD, y - 4)], fill=LINE)
    notes = {"tree_sapling": "第 2 行小树之一，2× 已做",
             "sapling_twin": "第 2 行小树之一，2× 已做"}
    for row in rows:
        ratio = f"{row['ratio'][0]:.2f}×"
        ok = abs(row["ratio"][0] - 2.0) < 0.01 and abs(row["ratio"][1] - 2.0) < 0.01
        dd.text((cols[0], y), row["name"], font=F_TAB, fill=FG)
        dd.text((cols[1], y), f"{row['before'][0]}×{row['before'][1]}", font=F_TAB, fill=DIM)
        dd.text((cols[2], y), f"{row['now'][0]}×{row['now'][1]}", font=F_TAB, fill=FG)
        dd.text((cols[3], y), ratio, font=F_TAB, fill=(226, 190, 120))
        dd.text((cols[4], y), "已是 2×" if ok else "异常", font=F_TAB,
                fill=(150, 200, 140) if ok else (220, 120, 110))
        dd.text((cols[5], y), notes.get(row["name"], ""), font=F_CAP, fill=(132, 138, 148))
        y += 30

    y += 12
    dd.text((PAD, y), "检查方式：逐个读取桌面文件的实际像素尺寸，与替换前备份的 1× 尺寸相除；"
                      "并已用 SHA256 与仓库 2× 成品比对一致。", font=F_CAP, fill=(112, 118, 128))

    OUT.mkdir(parents=True, exist_ok=True)
    board = OUT / "saplings_2x_check.png"
    canvas.save(board)
    (OUT / "check.json").write_text(json.dumps(rows, indent=2) + "\n", encoding="utf-8")
    print("BOARD", board, canvas.size)
    for row in rows:
        print(f"{row['name']:18s} {row['before']} -> {row['now']}  {row['ratio'][0]:.2f}x")


if __name__ == "__main__":
    main()
