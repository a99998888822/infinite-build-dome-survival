"""Assemble the 64px @2x player review board.

Reads the three live battle captures plus the two 64px sheets built by
build_player_64_variants.py and writes one board comparing:
  A) current production: 72 source @1.5 display
  B) faithful 64 source @2 display (rebuild chain)
  C) faithful 64 source @2 display (direct area average)

No model, no repaint: every number on the board is measured from the sheets
or printed by the capture scene.
"""

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "artifacts" / "previews" / "player_64_2x_20261212"
VARIANTS = OUT / "variants"

W = 1680
PAD = 44
BG = (18, 20, 24)
PANEL = (26, 29, 34)
FG = (238, 240, 244)
DIM = (150, 156, 166)
ACCENT = (216, 180, 112)
GREEN = (140, 200, 150)
RED = (216, 130, 130)
LINE = (52, 57, 64)

ROWS = [
    ("current_72_x1_5", "当前正式：72 源 @1.5", "72×72", 1.5, "assets/sprites/player/actions/novice_72/idle.png", False),
    ("A_rebuild", "候选 A：64 源 @2（重述链）", "64×64", 2.0, "variants/A_rebuild_idle_64.png", True),
    ("B_direct", "候选 B：64 源 @2（直接缩）", "64×64", 2.0, "variants/B_direct_idle_64.png", True),
]


def font(name, size):
    for candidate in (f"C:/Windows/Fonts/{name}", "C:/Windows/Fonts/segoeui.ttf"):
        if Path(candidate).is_file():
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


F_TITLE = font("msyhbd.ttc", 34)
F_SUB = font("msyh.ttc", 18)
F_HEAD = font("msyhbd.ttc", 22)
F_CAP = font("msyh.ttc", 16)
F_TAB = font("msyh.ttc", 16)
F_TABB = font("msyhbd.ttc", 16)
F_SMALL = font("msyh.ttc", 14)


def checker(width, height, cell=6):
    board = Image.new("RGB", (width, height), (250, 250, 250))
    draw = ImageDraw.Draw(board)
    for y in range(0, height, cell):
        for x in range(0, width, cell):
            if (x // cell + y // cell) % 2:
                draw.rectangle([x, y, x + cell - 1, y + cell - 1], fill=(229, 230, 234))
    return board


def load_metrics():
    log = (OUT / "capture.log").read_text(encoding="utf-8", errors="replace")
    for line in log.splitlines():
        if line.startswith("PLAYER_64_CAPTURE "):
            return json.loads(line.split(" ", 1)[1])
    raise SystemExit("capture metadata missing - run the capture first")


def sheet_for(row):
    name, *_rest, is_variant = row
    if is_variant:
        return Image.open(VARIANTS / f"{name}_idle_64.png").convert("RGBA")
    return Image.open(ROOT / "assets/sprites/player/actions/novice_72/idle.png").convert("RGBA")


def frame0(sheet, size):
    return sheet.crop((0, 0, size, size))


def main():
    data = load_metrics()
    rows = {r["label"]: r for r in data["rows"]}
    px_src = {"current_72_x1_5": 72, "A_rebuild": 64, "B_direct": 64}

    head_h = 200
    shot_h = 420
    gap = 12
    shot_w = (W - PAD * 2 - gap * 2) // 3
    strip_h = 300
    total = head_h + shot_h + 70 + strip_h + 60 + 320
    canvas = Image.new("RGB", (W, total), BG)
    draw = ImageDraw.Draw(canvas)

    y = 26
    draw.text((PAD, y), "玩家素材 64×64 @2× 实机对比（战场真实场景，非合成）", font=F_TITLE, fill=FG)
    y += 48
    draw.text((PAD, y), "源图：assets/sprites/player/actions/novice_72（当前实机使用的 72px 战斗图）→ 忠实缩减到 64（锁原 16 色、二值 alpha）→ 场景内 2 倍放大",
              font=F_SUB, fill=DIM)
    y += 32
    draw.text((PAD, y), "同一帧、同一相机、同一批敌人（178 只）与同一片草地障碍；只有玩家精灵的尺寸/素材不同。像素风无插值，2× 就是每个源像素铺 2×2 屏幕像素。",
              font=F_CAP, fill=(126, 133, 144))
    y += 34
    draw.line([(PAD, y), (W - PAD, y)], fill=LINE)

    # --- Section 1: three live battle frames, side by side
    y = head_h
    draw.text((PAD, y), "① 实机战斗截图（1920×1080 原图，按比例缩放显示）", font=F_HEAD, fill=ACCENT)
    y += 34
    for index, row in enumerate(ROWS):
        name, label, _src, scale, _path, is_variant = row
        x = PAD + index * (shot_w + gap)
        shot = Image.open(OUT / f"{name}_full.png").convert("RGB")
        k = shot_w / shot.width
        thumb = shot.resize((shot_w, int(shot.height * k)), Image.LANCZOS)
        canvas.paste(thumb, (x, y))
        draw.rectangle([x - 1, y - 1, x + shot_w, y + thumb.height], outline=ACCENT if is_variant else LINE)
        draw.text((x, y + thumb.height + 6), label, font=F_TABB, fill=GREEN if is_variant else FG)
        draw.text((x, y + thumb.height + 30), f"屏显约 {rows[name]['screen_idle'][0]}×{rows[name]['screen_idle'][1]} px（周身）",
                  font=F_SMALL, fill=DIM)
    y += shot_h + 44

    # --- Section 2: source art at 1x / 4x and the in-scene crop
    draw.text((PAD, y), "② 素材本身：64 网格 1×（真实像素）/ 4× 放大 / 截图中玩家区域", font=F_HEAD, fill=ACCENT)
    y += 34
    cell = 232
    slot = (W - PAD * 2) // 3
    for index, row in enumerate(ROWS):
        name, label, _src, scale, _path, is_variant = row
        x = PAD + index * slot
        sheet = sheet_for(row)
        size = px_src[name]
        art = frame0(sheet, size)
        art4 = art.resize((size * 4, size * 4), Image.Resampling.NEAREST)
        tile = checker(size * 4 + 8, size * 4 + 8)
        tile.paste(art4, (4, 4), art4)
        canvas.paste(tile, (x, y))
        draw.rectangle([x - 1, y - 1, x + tile.width, y + tile.height], outline=LINE)
        draw.text((x, y + tile.height + 6), f"{label.split('：')[1]}", font=F_TABB, fill=FG)
        draw.text((x, y + tile.height + 30), f"源 {size}×{size} → 场景 ×{scale:g}", font=F_SMALL, fill=DIM)
        # in-scene crop of the hero, nearest magnified 2x2 to keep pixels honest
        zoom = Image.open(OUT / f"{name}_zoom.png").convert("RGB")
        hero = zoom.crop((300, 140, 300 + 200, 140 + 260))
        hero = hero.resize((hero.width, hero.height), Image.Resampling.NEAREST)
        hx = x + tile.width + 20
        canvas.paste(hero, (hx, y))
        draw.rectangle([hx - 1, y - 1, hx + hero.width, y + hero.height], outline=LINE)
        draw.text((hx, y + hero.height + 6), "截图玩家区域（1:1 像素）", font=F_SMALL, fill=DIM)
    y += strip_h

    # --- Section 3: facts table
    y += 18
    draw.line([(PAD, y), (W - PAD, y)], fill=LINE)
    y += 16
    draw.text((PAD, y), "③ 实测数值", font=F_HEAD, fill=ACCENT)
    y += 32
    cols = [PAD, PAD + 250, PAD + 360, PAD + 470, PAD + 640, PAD + 760, PAD + 980]
    for x, text in zip(cols, ["方案", "源帧", "显示倍率", "屏显·待机", "屏显·跑动", "相对当前", "内容包围盒(源)"]):
        draw.text((x, y), text, font=F_TABB, fill=FG)
    y += 26
    draw.line([(PAD, y - 4), (W - PAD, y - 4)], fill=LINE)
    current = rows["current_72_x1_5"]["screen_idle"][1]
    for row in ROWS:
        name, label, _src, scale, _path, is_variant = row
        entry = rows[name]
        screen = entry["screen_idle"]
        content = entry["idle_content"]
        ratio = screen[1] / current
        draw.text((cols[0], y), label, font=F_TAB, fill=GREEN if is_variant else FG)
        draw.text((cols[1], y), f"{px_src[name]}×{px_src[name]}", font=F_TAB, fill=DIM)
        draw.text((cols[2], y), f"×{scale:g}", font=F_TAB, fill=FG)
        draw.text((cols[3], y), f"{screen[0]}×{screen[1]}", font=F_TAB, fill=FG)
        draw.text((cols[4], y), f"{entry['screen_walk'][0]}×{entry['screen_walk'][1]}", font=F_TAB, fill=FG)
        colour = DIM if abs(ratio - 1) < 0.005 else (GREEN if ratio > 1 else RED)
        draw.text((cols[5], y), f"{ratio:+.0%}", font=F_TAB, fill=colour)
        draw.text((cols[6], y), f"{content[0]},{content[1]} – {content[2]}×{content[3]}", font=F_TAB, fill=DIM)
        y += 30

    y += 14
    notes = [
        "为什么 64 会有两种结果：72 = 9×8 的真实像素格，64 = 8×8，二者并不可整除（9:8）。直接重采样会把 72 上细到 1–2 px 的眼线/刘海切碎；",
        "A 版先把 72 按整数 6× 展开成 384 再落到 64，重新读取每 6×6 块里的主体色，所以脸部暗带连成整行、碎点少（合并 26 个边缘孤立点）；",
        "B 版直接做面积平均再锁色，边缘更薄（合并 90 个），但发顶/脸沿会出现单像素毛刺。两版都是「只缩不放」，都锁原 16 色、alpha 只有 0/255。",
    ]
    for note in notes:
        draw.text((PAD, y), note, font=F_CAP, fill=(150, 156, 166))
        y += 26

    y += 8
    draw.text((PAD, y), "注意：素材为预览稿，未写入 data_config / assets；AGENTS.md 当前决议为 72 源 @2.0、战斗内 1.5（327 行，见 docs/asset/character_grey_hair_72_20261127.md）。",
              font=F_SMALL, fill=(112, 118, 128))

    board = OUT / "board_player_64_2x.png"
    canvas.save(board)
    print("BOARD", board, canvas.size)


if __name__ == "__main__":
    main()
