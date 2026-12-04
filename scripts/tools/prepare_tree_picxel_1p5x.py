"""Prepare the 1.5x Picxel inputs for the pending trees (rows 1/2/4).

The 1x PNGs on the desktop are already a Picxel reduction, so they can never be
enlarged into a "1.5x" version. This script goes back to the painted hires source of
each asset instead:

    hires painting -> resize to 4x the 1.5x target grid -> snap to the shared 10-colour
    palette -> pad to a 384x384 canvas -> (Picxel build --sizes 96) -> crop the content

Every output grid pixel is therefore a 4x4 vote taken from a source that is still
4.6-13 hires pixels per output pixel. The 384 canvas keeps all seven assets on one
96 grid so the batch stays comparable; the crop removes the transparent padding and
is recorded in targets.json together with the ground anchor.

Usage: python scripts/tools/prepare_tree_picxel_1p5x.py
Then run the Picxel build/select/finish commands printed at the end.
"""

import json
import shutil
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
TASK = ROOT / "artifacts" / "previews" / "battle_nature_scatter_trees_1p5x" / "r01"
CANVAS = 384
BLOCK = CANVAS // 96
R04 = ROOT / "artifacts" / "generated" / "battle_nature_scatter" / "r04" / "trees"
R03 = ROOT / "artifacts" / "generated" / "battle_nature_scatter" / "r03"

# Shared palette of the shipped 1x finals (union of all seven, 10 colours).
PALETTE = ["#15111c", "#2e2131", "#343f37", "#382340", "#3a453b",
           "#3d3e44", "#465d5b", "#47464c", "#4a5548", "#4d3133"]

# name: (hires dir, 1x final size)  ->  1.5x target, rounded half up.
ASSETS = {
    "conifer_tall": (R04, (17, 44)),
    "conifer_broad": (R04, (30, 23)),
    "conifer_young": (R04, (18, 28)),
    "tree_sapling": (R03, (30, 52)),
    "sapling_twin": (R04, (25, 25)),
    "shrub_round": (R04, (22, 17)),
    "shrub_spiky": (R04, (19, 15)),
}

ANCHORS = {
    "conifer_tall": {
        "keep": ["tall narrow conifer silhouette", "two to three stacked needle tiers",
                 "dark trunk column at the base", "purple needle clusters on the lit side"],
        "drop": ["needle stroke texture", "bark grain", "soft painted gradients"],
        "regions": [{"name": "canopy", "box": [0.0, 0.0, 1.0, 0.86], "detail": "coarse"},
                    {"name": "trunk", "box": [0.25, 0.8, 0.75, 1.0], "detail": "fine"}],
        "colors": ["near black outline", "dark purple shade", "olive lit needles"],
    },
    "conifer_broad": {
        "keep": ["wide low canopy", "three pointed tiers", "short trunk", "stepped left and right tips"],
        "drop": ["needle strokes", "inner foliage texture", "gradients"],
        "regions": [{"name": "canopy", "box": [0.0, 0.0, 1.0, 0.9], "detail": "coarse"},
                    {"name": "trunk", "box": [0.35, 0.82, 0.65, 1.0], "detail": "fine"}],
        "colors": ["near black outline", "dark purple shade", "olive lit needles"],
    },
    "conifer_young": {
        "keep": ["narrow young conifer", "stepped needle tiers", "thin trunk"],
        "drop": ["needle strokes", "painterly edges"],
        "regions": [{"name": "canopy", "box": [0.0, 0.0, 1.0, 0.88], "detail": "coarse"},
                    {"name": "trunk", "box": [0.3, 0.85, 0.7, 1.0], "detail": "fine"}],
        "colors": ["near black outline", "dark purple shade", "olive lit needles"],
    },
    "tree_sapling": {
        "keep": ["bare sapling crown", "two upward forking branches",
                 "leaning trunk with visible base flare", "sparse twig tips"],
        "drop": ["twig hatching", "bark texture", "soft shadows"],
        "regions": [{"name": "crown", "box": [0.0, 0.0, 1.0, 0.55], "detail": "fine"},
                    {"name": "trunk", "box": [0.2, 0.45, 0.8, 1.0], "detail": "fine"}],
        "colors": ["near black outline", "brown trunk", "purple shadow side"],
    },
    "sapling_twin": {
        "keep": ["two thin trunks splitting from one base", "short dead branch stubs",
                 "open gap between the trunks"],
        "drop": ["bark texture", "twig noise", "soft gradients"],
        "regions": [{"name": "branches", "box": [0.0, 0.0, 1.0, 1.0], "detail": "fine"}],
        "colors": ["near black outline", "purple trunk", "brown highlight"],
    },
    "shrub_round": {
        "keep": ["low dome silhouette", "three to four leaf clump planes",
                 "small trunk nub at the base"],
        "drop": ["leaf texture", "inner shading noise", "painted rim light"],
        "regions": [{"name": "dome", "box": [0.0, 0.0, 1.0, 1.0], "detail": "coarse"}],
        "colors": ["near black outline", "olive lit leaves", "dark purple shade"],
    },
    "shrub_spiky": {
        "keep": ["spiky leaf silhouette", "five to six separated leaf tips",
                 "dark base shadow"],
        "drop": ["leaf vein detail", "painted gradients"],
        "regions": [{"name": "leaves", "box": [0.0, 0.0, 1.0, 1.0], "detail": "fine"}],
        "colors": ["near black outline", "olive lit leaves", "dark purple shade"],
    },
}


def target(size):
    # Half up on purpose: 1.5 x 23 = 34.5 -> 35, not Python's round() half-even 34.
    return (int(size[0] * 1.5 + 0.5), int(size[1] * 1.5 + 0.5))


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
    for name, (folder, one) in ASSETS.items():
        two_w, two_h = target(one)
        hires_path = folder / "hires" / f"{name}.png"
        hires = Image.open(hires_path).convert("RGBA")
        content = hires.resize((two_w * BLOCK, two_h * BLOCK), Image.LANCZOS)
        content = snap(content)
        canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
        x = ((CANVAS - content.width) // 2) // BLOCK * BLOCK
        y = CANVAS - content.height
        canvas.alpha_composite(content, (x, y))
        canvas.save(prepared / f"{name}.png")
        shutil.copy2(hires_path, refs / f"{name}.png")
        anchor = {"subject": name.replace("_", " "), "kind": "item", "size": 96,
                  "palette": PALETTE, "hires_size": list(hires.size),
                  "one_x_size": list(one), "target_1p5x": [two_w, two_h],
                  "canvas": [CANVAS, CANVAS], "block": BLOCK,
                  "crop": [x // BLOCK, (CANVAS - content.height) // BLOCK,
                           x // BLOCK + two_w, 96]}
        anchor.update(ANCHORS[name])
        (refs / f"{name}.anchor.json").write_text(
            json.dumps(anchor, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        targets[name] = {"one_x": list(one), "target": [two_w, two_h],
                         "hires": list(hires.size), "prepared_content": [content.width, content.height],
                         "crop": anchor["crop"]}
        print(f"{name:15s} 1x={one[0]}x{one[1]} -> 1.5x={two_w}x{two_h}  hires={hires.size[0]}x{hires.size[1]}"
              f"  prepared={content.width}x{content.height} crop={anchor['crop']}")
    (TASK / "targets.json").write_text(json.dumps(targets, indent=2) + "\n", encoding="utf-8")
    print("TASK", TASK)


if __name__ == "__main__":
    main()
