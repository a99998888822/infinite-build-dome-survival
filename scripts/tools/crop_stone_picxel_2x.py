"""Crop the finished 128 stone grids to their 2x targets and record the anchors."""

import json
from pathlib import Path

from PIL import Image

ROOT = Path(r"E:\project\godot-project\infinite-build-dome-survival")
TASK = ROOT / "artifacts" / "previews" / "battle_nature_scatter_stones_2x" / "r01"
FINISHED = TASK / "work" / "成品图"
DELIVERY = TASK / "delivery"
ORDER = ["boulder_round", "chunk_angular", "pebbles_handful", "pebble_cluster", "rock_boulder",
         "rock_cluster_three", "rock_medium", "rock_small", "rock_split", "rock_stacked_pair",
         "rubble_brick_pile", "rubble_brick_scatter", "rubble_heap_low", "slab_flat",
         "stone_single"]


def main():
    targets = json.loads((TASK / "targets.json").read_text(encoding="utf-8"))
    out = DELIVERY / "2x"
    out.mkdir(parents=True, exist_ok=True)
    crops = {}
    for name in ORDER:
        info = targets[name]
        grid = Image.open(FINISHED / f"{name}-128.png").convert("RGBA")
        box = tuple(info["crop"])
        cropped = grid.crop(box)
        used = cropped.getchannel("A").getbbox()
        colors = {c for _, c in (cropped.getcolors(4096) or []) if c[3] > 0}
        cropped.save(out / f"{name}.png")
        grid.save(DELIVERY / f"{name}-128-grid.png")
        crops[name] = {"crop": list(box), "size": list(cropped.size),
                       "used": list(used) if used else None, "colors": len(colors),
                       "one_x": info["one_x"], "hires": info["hires"]}
        print(f"{name:22s} crop={box} -> {cropped.size} used={used} colors={len(colors)}")
    (DELIVERY / "crop-record.json").write_text(json.dumps(crops, indent=2) + "\n", encoding="utf-8")
    print("DELIVERY", out, len(list(out.glob('*.png'))))


if __name__ == "__main__":
    main()
