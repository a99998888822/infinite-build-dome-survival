"""Assemble the 1x/2x preview board for the pending tree sprites.

Input: the frames written by res://scenes/tests/world_prop_tree_scale_review.tscn
(next to verification.json). Output: a single review board plus the raw frames under
artifacts/previews/world_prop_tree_scale/r01/, which is git-ignored.

Render the input frames first (private desktop, never takes focus). Godot needs a
writable user:// directory, so point APPDATA somewhere writable before launching:

    $env:APPDATA = "$env:TEMP\\godot-userdata"
    python scripts/tools/run_godot_background.py --godot <godot_console.exe> `
      --log "$env:TEMP\\tree-scale-bg.log" --timeout 300 -- --path . `
      --scene res://scenes/tests/world_prop_tree_scale_review.tscn `
      --rendering-method gl_compatibility --rendering-driver opengl3_angle `
      --resolution 1920x1080 --fixed-fps 30 --quit-after 4000 -- `
      --capture-dir="$env:TEMP\\tree-scale-qa" `
      --tree-assets="<absolute folder with the source PNGs>"

Then: python scripts/tools/build_world_prop_tree_scale_preview.py
"""

import json
import os
import shutil
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
QA = Path(os.environ.get("TEMP", ".")) / "tree-scale-qa"
OUT = ROOT / "artifacts" / "previews" / "world_prop_tree_scale" / "r01"

W = 1600
PAD = 48
BG = (18, 20, 24)
FG = (238, 240, 244)
DIM = (150, 156, 166)
ACCENT = (216, 180, 112)
LINE = (52, 57, 64)
PLAYER_SCREEN_HEIGHT = 124.0

SHOTS = (
    ("scene_rows_clean", "① 主战斗场景全画面 1:1（1920×1080，裁去上方岩壁）：上排 1x、下排 2x，中间是玩家"),
    ("rows_zoom2", "② 同一场景，摄像机 2x 放大：1 世界像素 = 2 屏幕像素，像素颗粒可辨"),
    ("pair_zoom4", "③ conifer_tall 单株 1x / 2x，摄像机 4x 放大：检查像素与描边是否站得住"),
)

NOTES = {
    "conifer_tall": "高瘦针叶，2x 才够一棵小树",
    "conifer_broad": "矮宽冠，2x 更像灌木丛",
    "tree_sapling": "最高的一株，2x 接近玩家",
    "sapling_twin": "双干枯苗，1x 几乎糊掉",
    "shrub_round": "圆形灌木，2x 读得清",
    "shrub_spiky": "尖叶灌木，2x 对比最好",
}


def font(name, size):
    for candidate in (f"C:/Windows/Fonts/{name}", "C:/Windows/Fonts/segoeui.ttf"):
        if Path(candidate).is_file():
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


F_TITLE = font("msyhbd.ttc", 34)
F_SUB = font("msyh.ttc", 19)
F_HEAD = font("msyhbd.ttc", 23)
F_CAP = font("msyh.ttc", 17)
F_TAB = font("msyh.ttc", 17)
F_TABB = font("msyhbd.ttc", 17)


def main() -> None:
    data = json.loads((QA / "verification.json").read_text(encoding="utf-8"))
    rows = {}
    for row in data["placements"]:
        if row["layout"] != "scene":
            continue
        rows.setdefault(row["name"], {})[row["scale"]] = row

    frames = {name: Image.open(QA / f"{name}.png").convert("RGB") for name, _ in SHOTS}

    title = "待处理素材 · 树/植被 在 主战斗场景中的 1x / 2x 预览"
    sub = ("源文件：桌面「待处理素材」12 张中的 6 张（针叶树 ×2、树苗 ×2、灌木 ×2）· "
           "实机渲染，保留地形着色器与光照")
    note = ("口径：1x = 1 源像素对应 1 世界像素（1920×1080 下即 1 屏幕像素）；2x = 2 世界像素。"
            "游戏内地面美术像素为 4 世界像素，所以 1x 素材颗粒比地面细 4 倍，2x 仍细 2 倍。")

    inner = W - PAD * 2
    shots = []
    for key, caption in SHOTS:
        img = frames[key].crop((0, 200, 1920, 1040))
        scale = inner / img.width
        shots.append((caption, img.resize((inner, int(img.height * scale)), Image.LANCZOS)))

    head_h = 150
    sec_head_h = 46
    total = head_h + sum(sec_head_h + s[1].height + 26 for s in shots)
    total += 40 + 24 + 34 + (len(rows) + 2) * 34 + 40 + 60

    canvas = Image.new("RGB", (W, total), BG)
    d = ImageDraw.Draw(canvas)
    y = 34
    d.text((PAD, y), title, font=F_TITLE, fill=FG)
    y += 50
    d.text((PAD, y), sub, font=F_SUB, fill=DIM)
    y += 34
    d.text((PAD, y), note, font=F_CAP, fill=(126, 133, 144))
    y = head_h

    for caption, img in shots:
        d.text((PAD, y), caption, font=F_HEAD, fill=ACCENT)
        y += sec_head_h
        canvas.paste(img, (PAD, y))
        d.rectangle([PAD - 1, y - 1, PAD + img.width, y + img.height], outline=LINE)
        y += img.height + 26

    y += 8
    d.line([(PAD, y), (W - PAD, y)], fill=LINE)
    y += 16
    d.text((PAD, y), "实测尺寸（1920×1080 实机，玩家约 124 px 高）", font=F_HEAD, fill=ACCENT)
    y += 40
    cols = [PAD, PAD + 300, PAD + 470, PAD + 660, PAD + 850, PAD + 1120]
    for x, text in zip(cols, ["素材", "原始尺寸", "1x 屏幕尺寸", "2x 屏幕尺寸",
                             "2x 相对玩家高度", "备注"]):
        d.text((x, y), text, font=F_TABB, fill=FG)
    y += 30
    d.line([(PAD, y - 6), (W - PAD, y - 6)], fill=LINE)
    for name, pair in rows.items():
        one = pair.get(1.0) or pair.get(1)
        two = pair.get(2.0) or pair.get(2)
        if not one or not two:
            continue
        d.text((cols[0], y), name, font=F_TAB, fill=FG)
        d.text((cols[1], y), f"{one['texture'][0]}×{one['texture'][1]}", font=F_TAB, fill=DIM)
        d.text((cols[2], y), f"{one['screen_width']:.0f}×{one['screen_height']:.0f}", font=F_TAB, fill=DIM)
        d.text((cols[3], y), f"{two['screen_width']:.0f}×{two['screen_height']:.0f}", font=F_TAB, fill=DIM)
        d.text((cols[4], y), f"{two['screen_height'] / PLAYER_SCREEN_HEIGHT * 100:.0f}%",
               font=F_TAB, fill=DIM)
        d.text((cols[5], y), NOTES.get(name, ""), font=F_TAB, fill=(126, 133, 144))
        y += 34

    y += 14
    passed = int(data.get("checks", 0)) - len(data.get("failures", []))
    footer = ("渲染：scripts/tests/world_prop_tree_scale_review.tscn，私有后台桌面 GPU 实测，"
              f"校验 {passed}/{data.get('checks', 0)} 通过；素材未接入任何场景配置。")
    d.text((PAD, y), footer, font=F_CAP, fill=(112, 118, 128))

    OUT.mkdir(parents=True, exist_ok=True)
    board = OUT / "tree_scale_battle_preview.png"
    canvas.save(board)
    raw = OUT / "frames"
    raw.mkdir(exist_ok=True)
    for name, _ in SHOTS:
        shutil.copy2(QA / f"{name}.png", raw / f"{name}.png")
    shutil.copy2(QA / "verification.json", OUT / "verification.json")
    print("BOARD", board, canvas.size)
    print("FRAMES", raw, len(list(raw.glob('*.png'))))


if __name__ == "__main__":
    main()
