"""Assemble the "one populated scene" board for every pending prop.

Frames come from res://scenes/tests/world_prop_full_scene_review.tscn in
%TEMP%/full-scene-qa:

    $env:APPDATA = "$env:TEMP\\godot-userdata"
    python scripts/tools/run_godot_background.py --godot <godot_console.exe> `
      --log "$env:TEMP\\full-scene-bg.log" --timeout 300 -- --path . `
      --scene res://scenes/tests/world_prop_full_scene_review.tscn `
      --rendering-method gl_compatibility --rendering-driver opengl3_angle `
      --resolution 1920x1080 --fixed-fps 30 --quit-after 4000 -- `
      --capture-dir="$env:TEMP\\full-scene-qa" `<absolute 1x asset dir>` ...
"""

import json
import os
import shutil
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "artifacts" / "previews" / "full_scene_props" / "r01"
QA = Path(os.environ.get("TEMP", ".")) / "full-scene-qa"

W = 1600
PAD = 48
BG = (18, 20, 24)
FG = (238, 240, 244)
DIM = (150, 156, 166)
ACCENT = (216, 180, 112)
LINE = (52, 57, 64)

GROUPS = [
    ("针叶树 / 树苗 / 灌木（本次已有 1.5× 新版本）",
     ["conifer_tall", "conifer_broad", "conifer_young", "tree_sapling",
      "sapling_twin", "shrub_round", "shrub_spiky"]),
    ("枯树 / 树桩（仍是 1× 素材）",
     ["tree_dead_large", "tree_dead_medium", "tree_bare_gnarled", "tree_bare_forked", "stump_dead"]),
    ("大石 / 石块（1× 素材）",
     ["rock_boulder", "rock_medium", "boulder_round", "rock_cluster_three", "rock_split",
      "rock_stacked_pair", "rock_small", "stone_single", "chunk_angular", "slab_flat"]),
    ("碎石 / 砖砾 / 卵石（1× 素材）",
     ["rubble_heap_low", "rubble_brick_pile", "rubble_brick_scatter", "pebble_cluster",
      "pebbles_handful"]),
]


def font(name, size):
    for candidate in (f"C:/Windows/Fonts/{name}", "C:/Windows/Fonts/segoeui.ttf"):
        if Path(candidate).is_file():
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


F_TITLE = font("msyhbd.ttc", 32)
F_SUB = font("msyh.ttc", 18)
F_HEAD = font("msyhbd.ttc", 22)
F_CAP = font("msyh.ttc", 16)
F_LEG = font("msyh.ttc", 15)
F_TABB = font("msyhbd.ttc", 15)


def main():
    data = json.loads((QA / "verification.json").read_text(encoding="utf-8"))
    sizes = {}
    for prop in data["props"]:
        sizes.setdefault(prop["name"], []).append(prop["frame"])

    frames = {p.stem: Image.open(p).convert("RGB") for p in QA.glob("*.png")}

    title = "全部待处理素材 · 一个大场景（27 件道具 + 角色第 1 帧 @2×）"
    sub = ("桌面「待处理素材」全部 12 件树木植被 + 15 件石头碎石，一次性摆进主战斗场景；"
           "所有道具 2× 显示，角色第 1 帧 2×")
    note = ("A = 全部沿用现有 1× 素材；B = 7 件树木植被换成新做的 1.5× 版本（同一机位、同一摆放）；"
            "C = B 的 1.6× 放大细节。地面、光照、投影、深度排序都是正式流程。")

    shots = []
    for key, caption in (
        ("scene_all_1x_clean", "A｜全部 1× 素材 @2×（现有素材集的整体观感）"),
        ("scene_new_trees_clean", "B｜树木植被换成 1.5× 新素材 @2×（候选方案）"),
        ("scene_new_trees_zoom", "C｜B 的 1.6× 放大：看角色、树、石头之间的颗粒是否统一"),
    ):
        img = frames[key].crop((0, 120, 1920, 1080))
        scale = (W - PAD * 2) / img.width
        shots.append((caption, img.resize(((W - PAD * 2), int(img.height * scale)), Image.LANCZOS)))

    head = 158
    sec = 44
    legend_lines = []
    for title_text, names in GROUPS:
        cells = []
        for name in names:
            frame = sizes.get(name, [[0, 0]])[0]
            cells.append(f"{name} {frame[0]}×{frame[1]}")
        legend_lines.append((title_text, " · ".join(cells)))

    total = head + sum(sec + img.height + 22 for _, img in shots)
    total += 46 + 26 + len(legend_lines) * 46 + 70

    canvas = Image.new("RGB", (W, total), BG)
    d = ImageDraw.Draw(canvas)
    y = 30
    d.text((PAD, y), title, font=F_TITLE, fill=FG)
    y += 46
    d.text((PAD, y), sub, font=F_SUB, fill=DIM)
    y += 30
    d.text((PAD, y), note, font=F_CAP, fill=(126, 133, 144))
    y = head
    for caption, img in shots:
        d.text((PAD, y), caption, font=F_HEAD, fill=ACCENT)
        y += sec
        canvas.paste(img, (PAD, y))
        d.rectangle([PAD - 1, y - 1, PAD + img.width, y + img.height], outline=LINE)
        y += img.height + 22

    y += 8
    d.line([(PAD, y), (W - PAD, y)], fill=LINE)
    y += 18
    d.text((PAD, y), "场景里摆了哪些（原始像素尺寸）", font=F_HEAD, fill=ACCENT)
    y += 34
    max_w = W - PAD * 2
    for title_text, text in legend_lines:
        d.text((PAD, y), title_text, font=F_TABB, fill=(226, 190, 120))
        y += 22
        line = ""
        for cell in text.split(" · "):
            candidate = f"{line} · {cell}" if line else cell
            if line and d.textlength(candidate, font=F_LEG) > max_w:
                d.text((PAD, y), line, font=F_LEG, fill=(148, 154, 164))
                y += 21
                line = cell
            else:
                line = candidate
        if line:
            d.text((PAD, y), line, font=F_LEG, fill=(148, 154, 164))
            y += 26

    y += 10
    passed = int(data.get("checks", 0)) - len(data.get("failures", []))
    d.text((PAD, y), ("渲染：scripts/tests/world_prop_full_scene_review.tscn，私有后台桌面 GPU 实拍，"
                      f"校验 {passed}/{data.get('checks', 0)} 通过；所有素材仍在 previews，未接入场景配置。"),
           font=F_CAP, fill=(112, 118, 128))

    board = OUT / "full_scene_props_preview.png"
    board.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(board)
    raw = OUT / "frames"
    raw.mkdir(exist_ok=True)
    for name in ("scene_all_1x", "scene_all_1x_clean", "scene_new_trees",
                 "scene_new_trees_clean", "scene_new_trees_zoom"):
        if name in frames:
            shutil.copy2(QA / f"{name}.png", raw / f"{name}.png")
    shutil.copy2(QA / "verification.json", OUT / "verification.json")
    print("BOARD", board, canvas.size)
    print("FRAMES", raw)


if __name__ == "__main__":
    main()
