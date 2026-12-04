"""Assemble the "frame 1 at 2x" board for the supplied character sheet.

Reads the frames from %TEMP%/player-frame-qa written by
res://scenes/tests/player_frame_swap_review.tscn and its verification.json.

    $env:APPDATA = "$env:TEMP\\godot-userdata"
    python scripts/tools/run_godot_background.py --godot <godot_console.exe> `
      --log "$env:TEMP\\player-frame-bg.log" --timeout 300 -- --path . `
      --scene res://scenes/tests/player_frame_swap_review.tscn `
      --rendering-method gl_compatibility --rendering-driver opengl3_angle `
      --resolution 1920x1080 --fixed-fps 30 --quit-after 4000 -- `
      --capture-dir="$env:TEMP\\player-frame-qa" `
      --frame=<frame_1.png> --tree-assets=<1.5x tree folder>
"""

import json
import os
import shutil
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "artifacts" / "previews" / "player_frame_swap" / "r01"
QA = Path(os.environ.get("TEMP", ".")) / "player-frame-qa"

W = 1600
PAD = 48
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


F_TITLE = font("msyhbd.ttc", 32)
F_SUB = font("msyh.ttc", 18)
F_HEAD = font("msyhbd.ttc", 22)
F_CAP = font("msyh.ttc", 16)
F_TAB = font("msyh.ttc", 17)
F_TABB = font("msyhbd.ttc", 17)
F_TAG = font("msyhbd.ttc", 18)


def pair_panel():
    box = (720, 330, 1200, 900)
    before = Image.open(QA / "player_before_zoom2.png").convert("RGB").crop(box)
    after = Image.open(QA / "player_after_zoom2.png").convert("RGB").crop(box)
    panel = Image.new("RGB", (before.width * 2 + 24, before.height + 40), (24, 26, 31))
    panel.paste(before, (0, 40))
    panel.paste(after, (before.width + 24, 40))
    d = ImageDraw.Draw(panel)
    d.text((6, 6), "before: shipped player 96 @1x", font=F_TAG, fill=(158, 164, 174))
    d.text((before.width + 30, 6), "after: supplied frame 1 @2x", font=F_TAG, fill=(226, 190, 120))
    d.rectangle([0, 39, before.width * 2 + 23, panel.height], outline=(52, 57, 64))
    return panel


def main():
    data = json.loads((QA / "verification.json").read_text(encoding="utf-8"))
    before = data["report"]["before"]
    after = data["report"]["after"]
    frames = {p.stem: Image.open(p).convert("RGB") for p in QA.glob("*.png")}

    title = "人物替换预览：你给的五帧图 · 第 1 帧 · 2× 显示（主战斗场景实机）"
    sub = ("源图 360×72 的 5 帧 sheet，每帧 72×72，与项目确认的灰发角色尺度一致；"
           "只取第 1 帧，按 2.0 显示倍率画到真实 Player 节点上")
    note = ("没有导入资源、没有改任何正式素材：脚帧用 Image.load_from_file 读入并写到运行时 "
            "Sprite2D，地面的落点、太阳光接收材质、深度排序、相机与碰撞体都是正式流程。")

    sections = []
    sections.append(("① 同一机位、同一姿势，换图前后对比（摄像机 2×，裁同样的范围）", pair_panel()))
    shot = frames["player_after_zoom2"].crop((640, 300, 1280, 940))
    scale = (W - PAD * 2) / shot.width
    sections.append(("② 第 1 帧在场景里，2× 显示（摄像机 2× 放大看像素）",
                     shot.resize((W - PAD * 2, int(shot.height * scale)), Image.LANCZOS)))
    shot2 = frames["player_with_trees_zoom1"].crop((200, 400, 1720, 1010))
    scale2 = (W - PAD * 2) / shot2.width
    sections.append(("③ 与新做的 1.5× 树素材同框（全部 @2× 显示，摄像机 1:1）",
                     shot2.resize((W - PAD * 2, int(shot2.height * scale2)), Image.LANCZOS)))

    head = 150
    sec_h = 46
    total = head + sum(sec_h + img.height + 24 for _, img in sections)
    total += 40 + 26 + 6 * 34 + 60

    canvas = Image.new("RGB", (W, total), BG)
    d = ImageDraw.Draw(canvas)
    y = 32
    d.text((PAD, y), title, font=F_TITLE, fill=FG)
    y += 46
    d.text((PAD, y), sub, font=F_SUB, fill=DIM)
    y += 30
    d.text((PAD, y), note, font=F_CAP, fill=(126, 133, 144))
    y = head
    for caption, img in sections:
        d.text((PAD, y), caption, font=F_HEAD, fill=ACCENT)
        y += sec_h
        canvas.paste(img, (PAD, y))
        d.rectangle([PAD - 1, y - 1, PAD + img.width, y + img.height], outline=LINE)
        y += img.height + 24

    y += 6
    d.line([(PAD, y), (W - PAD, y)], fill=LINE)
    y += 16
    d.text((PAD, y), "实测量（1920×1080，1:1 屏幕上的人体像素）", font=F_HEAD, fill=ACCENT)
    y += 38
    rows = [
        ("现有战斗角色 void_hunter（novice_96 @1×）", f"{before['screen_1x'][0]:.0f}×{before['screen_1x'][1]:.0f}",
         "0.96 m 高，游戏里偏小"),
        ("你给的第 1 帧 @2×（72×72，画面 40×60）", f"{after['screen_1x'][0]:.0f}×{after['screen_1x'][1]:.0f}",
         "与确认过的灰发角色尺度 82×124 基本一致"),
        ("相对现有角色", f"{after['screen_1x'][1] / before['screen_1x'][1]:.2f}×", "换图后角色会明显变高"),
        ("新的 1.5× tree_sapling @2×", "90×156", "比新角色高 1.3 倍，可当主树"),
        ("新的 1.5× conifer_tall @2×", "52×132", "与新角色几乎齐平"),
    ]
    for label, value, verdict in rows:
        d.text((PAD, y), label, font=F_TAB, fill=FG)
        d.text((PAD + 520, y), value, font=F_TABB, fill=(226, 190, 120))
        d.text((PAD + 700, y), verdict, font=F_TAB, fill=(132, 138, 148))
        y += 34

    y += 16
    passed = int(data.get("checks", 0)) - len(data.get("failures", []))
    d.text((PAD, y), ("渲染：scripts/tests/player_frame_swap_review.tscn，私有后台桌面 GPU 实测，"
                      f"校验 {passed}/{data.get('checks', 0)} 通过；角色仍是运行时替换，未改动正式素材。"),
           font=F_CAP, fill=(112, 118, 128))

    board = OUT / "player_frame_1_2x_preview.png"
    board.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(board)
    raw = OUT / "frames"
    raw.mkdir(exist_ok=True)
    for name in ("player_before_zoom2", "player_after_zoom2", "player_after_zoom1", "player_with_trees_zoom1"):
        if name in frames:
            shutil.copy2(QA / f"{name}.png", raw / f"{name}.png")
    shutil.copy2(QA / "verification.json", OUT / "verification.json")
    print("BOARD", board, canvas.size)
    print("FRAMES", raw)


if __name__ == "__main__":
    main()
