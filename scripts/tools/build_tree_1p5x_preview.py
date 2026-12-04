"""Assemble the 1.5x density preview board and the per-asset 5x previews.

Reads the frames written by res://scenes/tests/world_prop_tree_1p5x_review.tscn
(and its verification.json) from %TEMP%/tree-1p5x-qa, plus the cropped 1.5x PNGs and
the crop record from the Picxel task, and writes everything under the task's delivery
folder (git-ignored artifacts/previews tree).

Render the frames first, on the private desktop:

    $env:APPDATA = "$env:TEMP\\godot-userdata"
    python scripts/tools/run_godot_background.py --godot <godot_console.exe> `
      --log "$env:TEMP\\tree-1p5x-bg.log" --timeout 300 -- --path . `
      --scene res://scenes/tests/world_prop_tree_1p5x_review.tscn `
      --rendering-method gl_compatibility --rendering-driver opengl3_angle `
      --resolution 1920x1080 --fixed-fps 30 --quit-after 4000 -- `
      --capture-dir="$env:TEMP\\tree-1p5x-qa" --one-x-dir=<1x folder> `
      --one-five-x-dir=<1.5x folder>
"""

import json
import os
import shutil
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
TASK = ROOT / "artifacts" / "previews" / "battle_nature_scatter_trees_1p5x" / "r01"
DELIVERY = TASK / "delivery"
QA = Path(os.environ.get("TEMP", ".")) / "tree-1p5x-qa"

ORDER = ["conifer_tall", "conifer_broad", "conifer_young", "tree_sapling",
         "sapling_twin", "shrub_round", "shrub_spiky"]
W = 1600
PAD = 48
BG = (18, 20, 24)
FG = (238, 240, 244)
DIM = (150, 156, 166)
ACCENT = (216, 180, 112)
LINE = (52, 57, 64)
PLAYER_SCREEN_HEIGHT = 124.0


def font(name, size):
    for candidate in (f"C:/Windows/Fonts/{name}", "C:/Windows/Fonts/segoeui.ttf"):
        if Path(candidate).is_file():
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


F_TITLE = font("msyhbd.ttc", 33)
F_SUB = font("msyh.ttc", 18)
F_HEAD = font("msyhbd.ttc", 23)
F_CAP = font("msyh.ttc", 17)
F_TAB = font("msyh.ttc", 17)
F_TABB = font("msyhbd.ttc", 17)
F_SMALL = font("msyh.ttc", 15)


def build_previews():
    out = DELIVERY / "preview-5x"
    out.mkdir(parents=True, exist_ok=True)
    for name in ORDER:
        img = Image.open(DELIVERY / "1p5x" / f"{name}.png").convert("RGBA")
        img.resize((img.width * 5, img.height * 5), Image.NEAREST).save(out / f"{name}.png")
    return out


def main():
    data = json.loads((QA / "verification.json").read_text(encoding="utf-8"))
    rows = {}
    for row in data["placements"]:
        rows.setdefault(row["name"], {})[row["art"]] = row
    previews = build_previews()

    title = "待处理素材 · 树/植被：1.5× 像素密度 + 2× 显示（主战斗场景实机）"
    sub = ("源文件：桌面「待处理素材」第 1/2/4 行共 7 张 · 从各自的高清绘制稿重新降采样到 "
           "1.5× 网格（不是把 1× 放大），色板锁定为现有 10 色")
    note = ("方法：高清原图 → 4× 目标像素的中间图（4 采样/像素）→ Picxel 4×4 块投票 → 96 网格 → "
            "仅裁掉透明留白 → 26×66 等 1.5× 成品。场景内两种素材都以 2× 显示。")

    shots = []
    for key, caption in (
        ("pair_zoom2", "① conifer_tall 对照：左 = 现有 1× 素材 @2× 显示，右 = 1.5× 新素材 @2× 显示（摄像机 2×）"),
        ("rows_zoom2", "② 七件全部：上排现有 1× @2×，下排 1.5× @2×（摄像机 2×，像素颗粒可辨）"),
        ("scene_rows_clean", "③ 主战斗场景全画面 1:1：上排 1× @2×、下排 1.5× @2×，中间是玩家"),
    ):
        img = Image.open(QA / f"{key}.png").convert("RGB").crop((0, 170, 1920, 1060))
        scale = (W - PAD * 2) / img.width
        shots.append((caption, img.resize(((W - PAD * 2), int(img.height * scale)), Image.LANCZOS)))

    strip = Image.open(DELIVERY / "density-compare.png").convert("RGB")
    strip_scale = (W - PAD * 2) / strip.width
    strip = strip.resize(((W - PAD * 2), int(strip.height * strip_scale)), Image.LANCZOS)

    head_h = 160
    sec = 46
    total = head_h + sum(sec + s[1].height + 24 for s in shots) + sec + strip.height + 24
    total += 40 + 30 + (len(ORDER) + 2) * 34 + 50 + 60

    canvas = Image.new("RGB", (W, total), BG)
    d = ImageDraw.Draw(canvas)
    y = 34
    d.text((PAD, y), title, font=F_TITLE, fill=FG)
    y += 48
    d.text((PAD, y), sub, font=F_SUB, fill=DIM)
    y += 30
    d.text((PAD, y), note, font=F_CAP, fill=(126, 133, 144))
    y = head_h

    for caption, img in shots:
        d.text((PAD, y), caption, font=F_HEAD, fill=ACCENT)
        y += sec
        canvas.paste(img, (PAD, y))
        d.rectangle([PAD - 1, y - 1, PAD + img.width, y + img.height], outline=LINE)
        y += img.height + 24

    d.text((PAD, y), "④ 像素密度对照：同一屏幕高度下，旧 3× 与 新 2×，以及新素材 1:1 原尺寸", font=F_HEAD, fill=ACCENT)
    y += sec
    canvas.paste(strip, (PAD, y))
    d.rectangle([PAD - 1, y - 1, PAD + strip.width, y + strip.height], outline=LINE)
    y += strip.height + 26

    y += 6
    d.line([(PAD, y), (W - PAD, y)], fill=LINE)
    y += 16
    d.text((PAD, y), "尺寸与判定（1920×1080 实机，玩家约 124 px 高）", font=F_HEAD, fill=ACCENT)
    y += 38
    cols = [PAD, PAD + 250, PAD + 420, PAD + 590, PAD + 760, PAD + 980, PAD + 1230]
    for x, text in zip(cols, ["素材", "现有 1×", "新 1.5×", "2× 显示·旧", "2× 显示·新",
                              "新/玩家高度", "判断"]):
        d.text((x, y), text, font=F_TABB, fill=FG)
    y += 30
    d.line([(PAD, y - 6), (W - PAD, y - 6)], fill=LINE)
    verdict = {
        "conifer_tall": "够一棵小树，轮廓站稳",
        "conifer_broad": "仍是矮宽冠，像灌木",
        "conifer_young": "偏小，只适合前景点缀",
        "tree_sapling": "已经高过玩家，可当主树",
        "sapling_twin": "双干清晰但只有 3 色",
        "shrub_round": "灌木尺寸正合适",
        "shrub_spiky": "尖叶读得清，适合贴地",
    }
    for name in ORDER:
        pair = rows.get(name, {})
        one, two = pair.get("1x"), pair.get("1.5x")
        if not one or not two:
            continue
        d.text((cols[0], y), name, font=F_TAB, fill=FG)
        d.text((cols[1], y), f"{one['texture'][0]}×{one['texture'][1]}", font=F_TAB, fill=DIM)
        d.text((cols[2], y), f"{two['texture'][0]}×{two['texture'][1]}", font=F_TAB, fill=FG)
        d.text((cols[3], y), f"{one['screen'][0]}×{one['screen'][1]}", font=F_TAB, fill=DIM)
        d.text((cols[4], y), f"{two['screen'][0]}×{two['screen'][1]}", font=F_TAB, fill=FG)
        d.text((cols[5], y), f"{two['screen'][1] / PLAYER_SCREEN_HEIGHT * 100:.0f}%",
               font=F_TAB, fill=DIM)
        d.text((cols[6], y), verdict.get(name, ""), font=F_SMALL, fill=(132, 138, 148))
        y += 34

    y += 14
    passed = int(data.get("checks", 0)) - len(data.get("failures", []))
    footer = (f"渲染：scripts/tests/world_prop_tree_1p5x_review.tscn，私有后台桌面 GPU 实测，"
              f"校验 {passed}/{data.get('checks', 0)} 通过；素材仍只在 previews 里，未接入场景配置。")
    d.text((PAD, y), footer, font=F_CAP, fill=(112, 118, 128))

    board = DELIVERY / "tree_1p5x_battle_preview.png"
    canvas.save(board)
    raw = DELIVERY / "frames"
    raw.mkdir(exist_ok=True)
    for key in ("pair_zoom2", "rows_zoom2", "scene_rows_clean", "scene_rows_hud"):
        shutil.copy2(QA / f"{key}.png", raw / f"{key}.png")
    shutil.copy2(QA / "verification.json", DELIVERY / "verification.json")
    print("BOARD", board, canvas.size)
    print("PREVIEWS", previews)
    print("FRAMES", raw)


if __name__ == "__main__":
    main()
