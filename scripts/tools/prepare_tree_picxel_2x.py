"""Prepare the 2x Picxel inputs for the twelve tree/plant props.

Same honest chain as the 1.5x pass, one step denser: the 1x PNGs on the desktop are
already a Picxel reduction, so a "2x final pixel size" is produced from each asset's
painted hires source, never by enlarging the 1x art.

    hires painting -> resize to 2x the 2x target grid (2x2 vote input) -> snap to the
    shared 10-colour palette -> pad to a 744x744 canvas -> Picxel build --sizes 372
    --preserve-canvas -> crop to the exact 2x target

Every output pixel is a 2x2 vote over an image that still holds ~2.5-5 hires pixels
per output pixel. The 744 canvas (372 grid, block 2) keeps all twelve assets in one
batch and lets tree_dead_large (176x258 target) fit.

Usage: python scripts/tools/prepare_tree_picxel_2x.py
"""

import json
import shutil
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
TASK = ROOT / "artifacts" / "previews" / "battle_nature_scatter_trees_2x" / "r01"
SIZE = 372
BLOCK = 2
CANVAS = SIZE * BLOCK
R04 = ROOT / "artifacts" / "generated" / "battle_nature_scatter" / "r04" / "trees"
R03 = ROOT / "artifacts" / "generated" / "battle_nature_scatter" / "r03"
ONE_X = ROOT / "artifacts" / "incoming" / "desktop_pending_trees" / "assets"

PALETTE = ["#15111c", "#2e2131", "#343f37", "#382340", "#3a453b",
           "#3d3e44", "#465d5b", "#47464c", "#4a5548", "#4d3133"]

ASSETS = {
    "conifer_tall": R04,
    "conifer_broad": R04,
    "conifer_young": R04,
    "tree_sapling": R03,
    "sapling_twin": R04,
    "shrub_round": R04,
    "shrub_spiky": R04,
    "tree_dead_large": R03,
    "tree_dead_medium": R03,
    "tree_bare_forked": R04,
    "tree_bare_gnarled": R04,
    "stump_dead": R04,
}

ANCHORS = {
    "conifer_tall": {
        "keep": ["tall narrow conifer silhouette", "stacked needle tiers",
                 "dark trunk column at the base", "purple needle clusters on the lit side"],
        "drop": ["needle stroke texture", "bark grain", "soft painted gradients"],
        "regions": [{"name": "canopy", "box": [0.0, 0.0, 1.0, 0.86], "detail": "coarse"},
                    {"name": "trunk", "box": [0.25, 0.8, 0.75, 1.0], "detail": "fine"}],
        "colors": ["near black outline", "dark purple shade", "olive lit needles"],
    },
    "conifer_broad": {
        "keep": ["wide low canopy", "three pointed tiers", "short trunk", "stepped side tips"],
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
        "keep": ["bare sapling crown", "upward forking branches",
                 "leaning trunk with base flare", "sparse twig tips"],
        "drop": ["twig hatching", "bark texture", "soft shadows"],
        "regions": [{"name": "crown", "box": [0.0, 0.0, 1.0, 0.55], "detail": "fine"},
                    {"name": "trunk", "box": [0.2, 0.45, 0.8, 1.0], "detail": "fine"}],
        "colors": ["near black outline", "brown trunk", "purple shadow side"],
    },
    "sapling_twin": {
        "keep": ["two thin trunks from one base", "short dead branch stubs",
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
        "keep": ["spiky leaf silhouette", "separated leaf tips", "dark base shadow"],
        "drop": ["leaf vein detail", "painted gradients"],
        "regions": [{"name": "leaves", "box": [0.0, 0.0, 1.0, 1.0], "detail": "fine"}],
        "colors": ["near black outline", "olive lit leaves", "dark purple shade"],
    },
    "tree_dead_large": {
        "keep": ["thick gnarled trunk with root spread", "high bare branch crown",
                 "one heavy side limb silhouette", "dark hollow at the base"],
        "drop": ["bark cracks", "moss speckle", "painted gradients"],
        "regions": [{"name": "crown", "box": [0.0, 0.0, 1.0, 0.5], "detail": "fine"},
                    {"name": "trunk", "box": [0.2, 0.4, 0.8, 1.0], "detail": "fine"}],
        "colors": ["near black outline", "purple bark", "warm brown lit side"],
    },
    "tree_dead_medium": {
        "keep": ["forked bare crown", "leaning trunk", "root flare"],
        "drop": ["bark cracks", "twig hatching"],
        "regions": [{"name": "crown", "box": [0.0, 0.0, 1.0, 0.55], "detail": "fine"},
                    {"name": "trunk", "box": [0.2, 0.45, 0.8, 1.0], "detail": "fine"}],
        "colors": ["near black outline", "purple bark", "warm brown lit side"],
    },
    "tree_bare_forked": {
        "keep": ["two-pronged bare crown", "thin trunk", "short branch stubs"],
        "drop": ["bark texture", "twig noise"],
        "regions": [{"name": "branches", "box": [0.0, 0.0, 1.0, 1.0], "detail": "fine"}],
        "colors": ["near black outline", "purple trunk", "brown highlight"],
    },
    "tree_bare_gnarled": {
        "keep": ["gnarled bent trunk", "sparse angular branches", "root flare"],
        "drop": ["bark cracks", "painted shading"],
        "regions": [{"name": "branches", "box": [0.0, 0.0, 1.0, 1.0], "detail": "fine"}],
        "colors": ["near black outline", "purple trunk", "brown highlight"],
    },
    "stump_dead": {
        "keep": ["cut stump with visible rim", "root nubs", "flat top surface"],
        "drop": ["ring detail", "bark texture"],
        "regions": [{"name": "stump", "box": [0.0, 0.0, 1.0, 1.0], "detail": "fine"}],
        "colors": ["near black outline", "purple bark", "warm brown cut face"],
    },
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
        content = hires.resize((two_w * BLOCK, two_h * BLOCK), Image.LANCZOS)
        content = snap(content)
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
        print(f"{name:16s} 1x={one[0]}x{one[1]} -> 2x={two_w}x{two_h}  hires={hires.size[0]}x{hires.size[1]}"
              f"  prepared={content.width}x{content.height}  crop={anchor['crop']}")
    (TASK / "targets.json").write_text(json.dumps(targets, indent=2) + "\n", encoding="utf-8")
    print("TASK", TASK)


if __name__ == "__main__":
    main()
