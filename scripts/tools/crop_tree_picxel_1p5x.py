"""Crop the finished 96 grids down to the 1.5x content and record the anchor.

Picxel keeps every non-square asset on a padded square grid. The crop is the
sanctioned last step for that: no resampling, only the transparent padding is
removed, and the rect plus the ground anchor are written next to the result.

Also builds the density comparison strip: the shipped 1x art enlarged 3x and the new
1.5x art enlarged 2x, i.e. the same on-screen height at 3 and 2 screen pixels per
source pixel, plus both at their real 1:1 pixel size.
"""

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(r"E:\project\godot-project\infinite-build-dome-survival")
TASK = ROOT / "artifacts" / "previews" / "battle_nature_scatter_trees_1p5x" / "r01"
FINISHED = TASK / "work" / "成品图"
DELIVERY = TASK / "delivery"
OLD_1X = ROOT / "artifacts" / "incoming" / "desktop_pending_trees" / "assets"

ORDER = ["conifer_tall", "conifer_broad", "conifer_young", "tree_sapling",
         "sapling_twin", "shrub_round", "shrub_spiky"]


def font(name, size):
    for candidate in (f"C:/Windows/Fonts/{name}", "C:/Windows/Fonts/segoeui.ttf"):
        if Path(candidate).is_file():
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


def main():
    targets = json.loads((TASK / "targets.json").read_text(encoding="utf-8"))
    out = DELIVERY / "1p5x"
    out.mkdir(parents=True, exist_ok=True)
    crops = {}
    for name in ORDER:
        info = targets[name]
        grid = Image.open(FINISHED / f"{name}-96.png").convert("RGBA")
        box = tuple(info["crop"])
        cropped = grid.crop(box)
        used = cropped.getchannel("A").getbbox()
        cropped.save(out / f"{name}.png")
        grid.save(DELIVERY / f"{name}-96-grid.png")
        crops[name] = {"crop": list(box), "size": list(cropped.size),
                       "used": list(used) if used else None,
                       "anchor": [round((used[0] + used[2]) / 2, 1), used[3]] if used else None,
                       "one_x": info["one_x"], "hires": info["hires"],
                       "scale": [round(cropped.width / info["one_x"][0], 3),
                                 round(cropped.height / info["one_x"][1], 3)]}
        print(f"{name:15s} crop={box} -> {cropped.size} used={used} "
              f"1x={info['one_x']} scale={crops[name]['scale']}")
    (DELIVERY / "crop-record.json").write_text(json.dumps(crops, indent=2) + "\n", encoding="utf-8")

    # Density strip: same on-screen height, 3 px per 1x pixel vs 2 px per 1.5x pixel.
    f_lab = font("segoeui.ttf", 15)
    f_head = font("segoeuib.ttf", 17)
    cell = 190
    row_h = 260
    width = 90 + cell * len(ORDER)
    sheet = Image.new("RGB", (width, 40 + row_h * 3), (24, 26, 31))
    d = ImageDraw.Draw(sheet)
    for i, name in enumerate(ORDER):
        x = 90 + i * cell
        d.text((x + 4, 8), f"{name}", font=f_head, fill=(226, 228, 232))
        old = Image.open(OLD_1X / f"{name}.png").convert("RGBA")
        new = Image.open(out / f"{name}.png").convert("RGBA")
        rows = [(old, 3, "1x art @ 3x"), (new, 2, "1.5x art @ 2x"),
                (new, 1, "1.5x art @ 1x")]
        for r, (img, k, label) in enumerate(rows):
            big = img.resize((img.width * k, img.height * k), Image.NEAREST)
            baseline = 40 + r * row_h + row_h - 46
            bx = x + (cell - big.width) // 2
            by = baseline - big.height
            sheet.paste(big, (bx, by), big)
            d.text((x + 4, 40 + r * row_h + 6), label, font=f_lab, fill=(158, 164, 174))
            d.text((x + 4, 40 + r * row_h + 24), f"{img.width}x{img.height}", font=f_lab,
                   fill=(116, 122, 132))
    strip = DELIVERY / "density-compare.png"
    sheet.save(strip)
    print("STRIP", strip, sheet.size)


if __name__ == "__main__":
    main()
