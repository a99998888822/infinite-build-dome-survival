"""Assemble the "2x pixels + 2x display, actually running" board.

Frames come from res://scenes/tests/world_prop_full_scene_run_review.tscn in
%TEMP%/scene-2x-run-qa. The run_* frames are captured with the wave manager and player
physics switched back on, so they are real combat frames, not poses.
"""

import json
import os
import shutil
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "artifacts" / "previews" / "full_scene_props" / "r02_2x"
QA = Path(os.environ.get("TEMP", ".")) / "scene-2x-run-qa"
TREES_2X = ROOT / "artifacts" / "previews" / "battle_nature_scatter_trees_2x" / "r01" / "delivery"

W = 1600
PAD = 48
BG = (18, 20, 24)
FG = (238, 240, 244)
DIM = (150, 156, 166)
ACCENT = (216, 180, 112)
LINE = (52, 57, 64)
CHAR_HEIGHT = 120.0

TREES = ["tree_dead_large", "tree_dead_medium", "conifer_tall", "conifer_broad",
         "conifer_young", "tree_sapling", "sapling_twin", "tree_bare_gnarled",
         "tree_bare_forked", "shrub_round", "shrub_spiky", "stump_dead"]


def font(name, size):
    for candidate in (f"C:/Windows/Fonts/{name}", "C:/Windows/Fonts/segoeui.ttf"):
        if Path(candidate).is_file():
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


F_TITLE = font("msyhbd.ttc", 32)
F_SUB = font("msyh.ttc", 18)
F_HEAD = font("msyhbd.ttc", 22)
F_CAP = font("msyh.ttc", 16)
F_TAB = font("msyh.ttc", 16)
F_TABB = font("msyhbd.ttc", 16)


def main():
    data = json.loads((QA / "verification.json").read_text(encoding="utf-8"))
    props = {p["name"]: p for p in data["props"] if p["name"] in TREES}
    frames = {p.stem: Image.open(p).convert("RGB") for p in QA.glob("*.png")}

    title = "实机运行：树木按 2× 最终像素处理 + 2× 放大 · 角色第 1 帧 @2×"
    sub = ("12 件树木植被从各自高清稿降到 2× 目标网格（色板仍锁 10 色），场景内 2× 放大；"
           "15 件石头碎石仍是 1× 素材 @2×；角色第 1 帧 @2×")
    note = ("下面两帧是真实运行中抓的：波次与玩家物理全部打开，HUD/血条/怪物数量都是实机状态，"
            "没有任何美术覆盖。")

    sections = []
    shot = frames["scene_2x_clean"].crop((0, 90, 1920, 1080))
    k = (W - PAD * 2) / shot.width
    sections.append(("① 场景全貌（暂停时抓，HUD 在）", shot.resize((W - PAD * 2, int(shot.height * k)), Image.LANCZOS)))
    shot2 = frames["run_02"].crop((0, 90, 1920, 1080))
    sections.append(("② 实战中（第 1 波 17s，怪物 7，角色已被打掉 4 点血）",
                     shot2.resize((W - PAD * 2, int(shot2.height * k)), Image.LANCZOS)))
    strip = Image.open(TREES_2X / "density-compare-2x.png").convert("RGB")
    ks = (W - PAD * 2) / strip.width
    sections.append(("③ 密度对照：旧 1× 拉 4× / 1.5× 拉 2.67× / 新 2× 拉 2×",
                     strip.resize((W - PAD * 2, int(strip.height * ks)), Image.LANCZOS)))

    head = 156
    sec = 44
    total = head + sum(sec + img.height + 22 for _, img in sections)
    total += 46 + 26 + 13 * 30 + 60

    canvas = Image.new("RGB", (W, total), BG)
    d = ImageDraw.Draw(canvas)
    y = 30
    d.text((PAD, y), title, font=F_TITLE, fill=FG)
    y += 46
    d.text((PAD, y), sub, font=F_SUB, fill=DIM)
    y += 30
    d.text((PAD, y), note, font=F_CAP, fill=(126, 133, 144))
    y = head
    for caption, img in sections:
        d.text((PAD, y), caption, font=F_HEAD, fill=ACCENT)
        y += sec
        canvas.paste(img, (PAD, y))
        d.rectangle([PAD - 1, y - 1, PAD + img.width, y + img.height], outline=LINE)
        y += img.height + 22

    y += 8
    d.line([(PAD, y), (W - PAD, y)], fill=LINE)
    y += 18
    d.text((PAD, y), "树木：1× 原素材 → 2× 新像素 → 场景内 2× 放大的屏幕尺寸（角色 120 px 作参照）",
           font=F_HEAD, fill=ACCENT)
    y += 34
    cols = [PAD, PAD + 230, PAD + 390, PAD + 550, PAD + 760, PAD + 1000]
    for x, text in zip(cols, ["素材", "1× 像素", "2× 新像素", "2× 放大后屏幕", "相对角色高度", "判断"]):
        d.text((x, y), text, font=F_TABB, fill=FG)
    y += 28
    d.line([(PAD, y - 4), (W - PAD, y - 4)], fill=LINE)
    verdict = {
        "tree_dead_large": "过大，只能当画框/地标",
        "tree_dead_medium": "同上，略小一档",
        "conifer_tall": "一棵真正的小树，最好用",
        "conifer_broad": "矮宽冠，像灌木丛",
        "conifer_young": "前景点缀合适",
        "tree_sapling": "最高的一株，1.7 个角色",
        "sapling_twin": "双干枯苗，尺寸合适",
        "tree_bare_gnarled": "中景枯树，合适",
        "tree_bare_forked": "中景枯树，偏小",
        "shrub_round": "灌木，尺寸正合适",
        "shrub_spiky": "低矮灌木，合适",
        "stump_dead": "树桩，合适",
    }
    for name in TREES:
        prop = props.get(name)
        if not prop:
            continue
        one = (prop["frame"][0] // 2, prop["frame"][1] // 2)
        two = tuple(prop["frame"])
        screen = tuple(prop["screen"])
        d.text((cols[0], y), name, font=F_TAB, fill=FG)
        d.text((cols[1], y), f"{one[0]}×{one[1]}", font=F_TAB, fill=DIM)
        d.text((cols[2], y), f"{two[0]}×{two[1]}", font=F_TAB, fill=FG)
        d.text((cols[3], y), f"{screen[0]}×{screen[1]}", font=F_TAB, fill=FG)
        d.text((cols[4], y), f"{screen[1] / CHAR_HEIGHT:.2f}×", font=F_TAB, fill=(226, 190, 120))
        d.text((cols[5], y), verdict.get(name, ""), font=F_TAB, fill=(132, 138, 148))
        y += 30

    y += 10
    passed = int(data.get("checks", 0)) - len(data.get("failures", []))
    d.text((PAD, y), ("渲染：scripts/tests/world_prop_full_scene_run_review.tscn，私有后台桌面 GPU 实拍，"
                      f"校验 {passed}/{data.get('checks', 0)} 通过；素材仍在 previews，未接入场景配置。"),
           font=F_CAP, fill=(112, 118, 128))

    board = OUT / "run_2x_preview.png"
    board.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(board)
    raw = OUT / "frames"
    raw.mkdir(exist_ok=True)
    for name in ("scene_2x_clean", "run_00", "run_01", "run_02", "run_clean"):
        if name in frames:
            shutil.copy2(QA / f"{name}.png", raw / f"{name}.png")
    shutil.copy2(QA / "verification.json", OUT / "verification.json")
    print("BOARD", board, canvas.size)
    print("FRAMES", raw)


if __name__ == "__main__":
    main()
