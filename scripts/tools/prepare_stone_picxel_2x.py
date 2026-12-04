"""Prepare the 2x Picxel inputs for the fifteen stone / rubble props.

Same chain as the tree pass, with the stone palette locked to the nine colours the
shipped 1x finals use:

    hires painting -> resize to 3x the 2x target grid -> snap to the 9-colour palette
    -> pad to a 384x384 canvas -> Picxel build --sizes 128 --preserve-canvas -> crop

The 128 grid (block 3) is enough for the largest stone (rock_boulder 108x72 at 2x) and
gives every output pixel a 3x3 vote.

Usage: python scripts/tools/prepare_stone_picxel_2x.py
"""

import json
import shutil
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
TASK = ROOT / "artifacts" / "previews" / "battle_nature_scatter_stones_2x" / "r01"
SIZE = 128
BLOCK = 3
CANVAS = SIZE * BLOCK
R04 = ROOT / "artifacts" / "generated" / "battle_nature_scatter" / "r04" / "stones"
R03 = ROOT / "artifacts" / "generated" / "battle_nature_scatter" / "r03"
ONE_X = ROOT / "artifacts" / "incoming" / "desktop_pending_trees" / "assets"

PALETTE = ["#15111c", "#2e2131", "#382340", "#3d3e44", "#465d5b", "#47464c", "#4d3133",
           "#537a73", "#693d3a"]

ASSETS = {
    "boulder_round": R04,
    "chunk_angular": R04,
    "pebbles_handful": R04,
    "pebble_cluster": R03,
    "rock_boulder": R03,
    "rock_cluster_three": R04,
    "rock_medium": R03,
    "rock_small": R03,
    "rock_split": R04,
    "rock_stacked_pair": R04,
    "rubble_brick_pile": R03,
    "rubble_brick_scatter": R03,
    "rubble_heap_low": R04,
    "slab_flat": R04,
    "stone_single": R04,
}

SINGLE = {
    "keep": ["single stone silhouette", "three tone planes: lit top, mid body, dark base",
             "flat ground contact edge"],
    "drop": ["surface speckle", "chisel marks", "painted gradients"],
    "regions": [{"name": "stone", "box": [0.0, 0.0, 1.0, 1.0], "detail": "fine"}],
    "colors": ["near black outline", "grey mid tone", "teal lit top"],
}
CLUSTER = {
    "keep": ["several stones as separate silhouettes", "one larger anchored stone",
             "gaps between the stones"],
    "drop": ["surface speckle", "soft shadows", "painted gradients"],
    "regions": [{"name": "stones", "box": [0.0, 0.0, 1.0, 1.0], "detail": "fine"}],
    "colors": ["near black outline", "grey mid tone", "teal lit top"],
}
FLAT = {
    "keep": ["low flat slab or rubble pile silhouette", "top face plane",
             "visible broken edges"],
    "drop": ["brick texture detail", "grit noise", "painted gradients"],
    "regions": [{"name": "slab", "box": [0.0, 0.0, 1.0, 1.0], "detail": "fine"}],
    "colors": ["near black outline", "grey mid tone", "brown brick tone"],
}
ANCHORS = {
    "boulder_round": SINGLE, "chunk_angular": SINGLE, "rock_medium": SINGLE,
    "rock_small": SINGLE, "stone_single": SINGLE, "boulder_round": SINGLE,
    "rock_boulder": SINGLE,
    "rock_cluster_three": CLUSTER, "rock_stacked_pair": CLUSTER, "pebbles_handful": CLUSTER,
    "pebble_cluster": CLUSTER, "rock_split": CLUSTER,
    "rubble_brick_pile": FLAT, "rubble_brick_scatter": FLAT, "rubble_heap_low": FLAT,
    "slab_flat": FLAT,
}


def snap(image):
    palette = [tuple(int(c[i:i + 2], 16) for i in (1, 3, 5)) for c in PALETTE]
    out = Image.new("RGBA", image.size, (0, 0, 0, 0))
    src = image.load()
    dst = out.load()
    for y in range(image.height):
        for x in range(image.width):
            r, g, b, a = src[x, y]
            if a < 128:
                continue
            best = min(palette, key=lambda p: (p[0] - r) ** 2 + (p[1] - g) ** 2 + (p[2] - b) ** 2)
            dst[x, y] = (best[0], best[1], best[2], 255)
    return out


def main():
    refs, prepared = TASK / "refs", TASK / "prepared"
    refs.mkdir(parents=True, exist_ok=True)
    prepared.mkdir(parents=True, exist_ok=True)
    targets = {}
    for name, folder in ASSETS.items():
        one = Image.open(ONE_X / f"{name}.png").convert("RGBA").size
        two_w, two_h = one[0] * 2, one[1] * 2
        hires_path = folder / "hires" / f"{name}.png"
        hires = Image.open(hires_path).convert("RGBA")
        content = snap(hires.resize((two_w * BLOCK, two_h * BLOCK), Image.LANCZOS))
        if content.width > CANVAS or content.height > CANVAS:
            raise SystemExit(f"{name}: content {content.size} exceeds canvas {CANVAS}")
        canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
        x = ((CANVAS - content.width) // 2) // BLOCK * BLOCK
        canvas.alpha_composite(content, (x, CANVAS - content.height))
        canvas.save(prepared / f"{name}.png")
        shutil.copy2(hires_path, refs / f"{name}.png")
        anchor = {"subject": name.replace("_", " "), "kind": "item", "size": SIZE,
                  "palette": PALETTE, "hires_size": list(hires.size),
                  "one_x_size": list(one), "target_2x": [two_w, two_h],
                  "canvas": [CANVAS, CANVAS], "block": BLOCK,
                  "crop": [x // BLOCK, (CANVAS - content.height) // BLOCK,
                           x // BLOCK + two_w, SIZE]}
        anchor.update(ANCHORS[name])
        (refs / f"{name}.anchor.json").write_text(
            json.dumps(anchor, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        targets[name] = {"one_x": list(one), "target": [two_w, two_h], "hires": list(hires.size),
                         "prepared_content": [content.width, content.height],
                         "crop": anchor["crop"]}
        print(f"{name:22s} 1x={one[0]}x{one[1]} -> 2x={two_w}x{two_h} "
              f"hires={hires.size[0]}x{hires.size[1]} crop={anchor['crop']}")
    (TASK / "targets.json").write_text(json.dumps(targets, indent=2) + "\n", encoding="utf-8")
    print("TASK", TASK)


if __name__ == "__main__":
    main()
