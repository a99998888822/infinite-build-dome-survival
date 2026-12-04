"""Crop the finished 372 grids to their exact 2x targets and record the anchors.

Only transparent padding is removed (no resampling). Also builds the density strip:
the shipped 1x art at 4x and the new 2x art at 2x, i.e. the same on-screen height at
4 and 2 screen pixels per source pixel, plus the new art at its real 1:1 size.
"""

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(r"E:\project\godot-project\infinite-build-dome-survival")
TASK = ROOT / "artifacts" / "previews" / "battle_nature_scatter_trees_2x" / "r01"
FINISHED = TASK / "work" / "成品图"
DELIVERY = TASK / "delivery"
OLD_1X = ROOT / "artifacts" / "incoming" / "desktop_pending_trees" / "assets"
HALF_1P5X = ROOT / "artifacts" / "previews" / "battle_nature_scatter_trees_1p5x" / "r01" / "delivery" / "1p5x"

ORDER = ["conifer_tall", "conifer_broad", "conifer_young", "tree_sapling",
         "sapling_twin", "shrub_round", "shrub_spiky", "tree_dead_large",
         "tree_dead_medium", "tree_bare_forked", "tree_bare_gnarled", "stump_dead"]


def font(name, size):
    for candidate in (f"C:/Windows/Fonts/{name}", "C:/Windows/Fonts/segoeui.ttf"):
        if Path(candidate).is_file():
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


def main():
    targets = json.loads((TASK / "targets.json").read_text(encoding="utf-8"))
    out = DELIVERY / "2x"
    out.mkdir(parents=True, exist_ok=True)
    crops = {}
    for name in ORDER:
        info = targets[name]
        grid = Image.open(FINISHED / f"{name}-372.png").convert("RGBA")
        box = tuple(info["crop"])
        cropped = grid.crop(box)
        used = cropped.getchannel("A").getbbox()
        cropped.save(out / f"{name}.png")
        grid.save(DELIVERY / f"{name}-372-grid.png")
        crops[name] = {"crop": list(box), "size": list(cropped.size),
                       "used": list(used) if used else None,
                       "one_x": info["one_x"], "hires": info["hires"],
                       "scale": [round(cropped.width / info["one_x"][0], 2),
                                 round(cropped.height / info["one_x"][1], 2)]}
        print(f"{name:16s} crop={box} -> {cropped.size} used={used} 1x={info['one_x']} "
              f"scale={crops[name]['scale']}")
    (DELIVERY / "crop-record.json").write_text(json.dumps(crops, indent=2) + "\n", encoding="utf-8")

    f_head = font("segoeuib.ttf", 16)
    f_lab = font("segoeui.ttf", 14)
    cell = 190
    row_h = 300
    sheet = Image.new("RGB", (90 + cell * len(ORDER), 40 + row_h * 3), (24, 26, 31))
    d = ImageDraw.Draw(sheet)
    for i, name in enumerate(ORDER):
        x = 90 + i * cell
        d.text((x + 4, 8), name, font=f_head, fill=(226, 228, 232))
        rows = [(OLD_1X / f"{name}.png", 4, "1x art @ 4x"),
                (HALF_1P5X / f"{name}.png", 8 / 3.0, "1.5x art @ 2.67x"),
                (out / f"{name}.png", 2, "2x art @ 2x")]
        for r, (path, k, label) in enumerate(rows):
            if not Path(path).is_file():
                continue
            img = Image.open(path).convert("RGBA")
            big = img.resize((max(1, round(img.width * k)), max(1, round(img.height * k))), Image.NEAREST)
            baseline = 40 + r * row_h + row_h - 44
            if big.height > row_h - 60:
                shrink = (row_h - 70) / big.height
                big = big.resize((max(1, round(big.width * shrink)), row_h - 70), Image.NEAREST)
            sheet.paste(big, (x + (cell - big.width) // 2, baseline - big.height), big)
            d.text((x + 4, 40 + r * row_h + 6), label, font=f_lab, fill=(158, 164, 174))
            d.text((x + 4, 40 + r * row_h + 22), f"{img.width}x{img.height}", font=f_lab,
                   fill=(116, 122, 132))
    strip = DELIVERY / "density-compare-2x.png"
    sheet.save(strip)
    print("STRIP", strip, sheet.size)


if __name__ == "__main__":
    main()
