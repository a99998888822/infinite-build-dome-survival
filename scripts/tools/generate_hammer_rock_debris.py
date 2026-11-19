"""Bake the earth-hammer rock-debris atlas and its GDScript frame table.

Each chunk is authored as a silhouette (horizontal spans per row), then lit and
shaded automatically: a small lit facet on the top-left, body through the
middle, a dark base and right edge, plus one short crease. This keeps the
palette and readability of the approved rock atlas at 1x.

Rotations are baked with nearest sampling into one atlas, so the runtime only
submits a single texture region per chunk and never creates images while
playing.

Usage: python scripts/tools/generate_hammer_rock_debris.py
"""
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
OUT_PNG = ROOT / "assets/effects/approved_weapons/rock_debris.png"
OUT_GD = ROOT / "scripts/effects/hammer_rock_debris_frames.gd"
CELL = 40
ROTATIONS = 4

LIT = (175, 155, 118)
BODY = (141, 120, 91)
BASE = (87, 74, 61)
CREASE = (41, 31, 25)

# Silhouettes as inclusive (left, right) spans per row, top to bottom.
CHUNKS = [
    [(3, 12), (1, 14), (0, 15), (0, 15), (0, 16), (0, 16), (0, 16), (1, 16), (2, 15), (4, 13)],
    [(3, 9), (1, 11), (0, 12), (0, 12), (0, 12), (1, 12), (2, 11), (3, 9)],
    [(2, 14), (0, 16), (0, 16), (0, 16), (1, 16), (2, 15), (4, 13)],
    [(2, 5), (0, 7), (0, 7), (1, 6), (2, 5)],
    [(4, 8), (2, 10), (1, 11), (0, 11), (0, 11), (0, 11), (1, 11), (2, 10), (4, 8)],
    [(3, 10), (1, 12), (0, 13), (0, 13), (0, 13), (1, 13), (2, 12), (4, 10)],
]


def painted(rows):
    height = len(rows)
    colors = {}
    for y, (left, right) in enumerate(rows):
        for x in range(left, right + 1):
            colors[(x, y)] = BODY
    # Lit facet: the top rows and the upper-left edge only.
    for y, (left, right) in enumerate(rows):
        if y <= 1:
            lit_right = left + max(1, int((right - left) * (0.45 if y == 0 else 0.18)))
            for x in range(left, lit_right + 1):
                colors[(x, y)] = LIT
        elif y <= height // 2:
            colors[(left, y)] = LIT
    # Dark base and right edge give the fragment weight.
    for (x, y) in list(colors.keys()):
        if y >= height - 2 or x == rows[y][1]:
            colors[(x, y)] = BASE
    # One short crease keeps the mass from reading as a smooth blob.
    if height >= 7:
        crease_y = height // 2
        left, right = rows[crease_y]
        crease_x = left + max(2, (right - left) // 3)
        for offset in range(2):
            if (crease_x + offset, crease_y) in colors and colors[(crease_x + offset, crease_y)] == BODY:
                colors[(crease_x + offset, crease_y)] = CREASE
    used_x = [x for (x, _y) in colors]
    image = Image.new("RGBA", (max(used_x) - min(used_x) + 1, height), (0, 0, 0, 0))
    pixels = image.load()
    for (x, y), color in colors.items():
        pixels[x - min(used_x), y] = (color[0], color[1], color[2], 255)
    return image


def centered(image):
    cell = Image.new("RGBA", (CELL, CELL), (0, 0, 0, 0))
    cell.alpha_composite(image, ((CELL - image.width) // 2, (CELL - image.height) // 2))
    return cell


def bake_rotation(cell, step):
    rotated = cell.rotate(-step * 360.0 / ROTATIONS, resample=Image.NEAREST,
                          center=(CELL / 2.0, CELL / 2.0))
    # Nearest sampling keeps the edge crisp; solidify so no soft alpha leaks in.
    pixels = rotated.load()
    for y in range(CELL):
        for x in range(CELL):
            r, g, b, a = pixels[x, y]
            pixels[x, y] = (r, g, b, 255) if a >= 128 else (r, g, b, 0)
    return rotated


def main():
    sizes = []
    cells = []
    for rows in CHUNKS:
        image = painted(rows)
        sizes.append([image.width, image.height])
        cells.append(centered(image))
    atlas = Image.new("RGBA", (CELL * ROTATIONS, CELL * len(cells)), (0, 0, 0, 0))
    for variant, cell in enumerate(cells):
        for step in range(ROTATIONS):
            atlas.paste(bake_rotation(cell, step), (step * CELL, variant * CELL))
    atlas.save(OUT_PNG, optimize=True)
    (OUT_PNG.with_suffix(".png.import")).write_text(
        '[remap]\nimporter="texture"\ntype="CompressedTexture2D"\n\n'
        '[params]\ncompress/mode=0\nmipmaps/generate=false\nprocess/fix_alpha_border=false\n',
        encoding="utf-8")
    source = "extends RefCounted\n"
    source += "## Generated offline by scripts/tools/generate_hammer_rock_debris.py; do not hand-edit.\n"
    source += "const TEXTURE := preload(\"res://assets/effects/approved_weapons/rock_debris.png\")\n"
    source += "const CELL := %d\n" % CELL
    source += "const VARIANTS := %d\n" % len(sizes)
    source += "const ROTATIONS := %d\n" % ROTATIONS
    source += "const SIZES := %s\n" % str([tuple(size) for size in sizes]).replace("(", "[").replace(")", "]")
    OUT_GD.write_text(source, encoding="utf-8")
    print("DEBRIS_ATLAS", atlas.size, "variants", len(sizes), "sizes", sizes,
          "MiB", round(atlas.width * atlas.height * 4 / 1048576.0, 2))


if __name__ == "__main__":
    main()
