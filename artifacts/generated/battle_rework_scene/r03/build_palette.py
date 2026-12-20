"""Build the target palette from previously approved assets / scenes (ASCII-only helper)."""
import glob
import os
import re

OUT = r"artifacts/generated/battle_rework_scene/r03/graded"
os.makedirs(OUT, exist_ok=True)

hexes = []


def add(color):
    color = color.lower()
    if re.fullmatch(r"#[0-9a-f]{6}", color):
        hexes.append(color)


def add_pal(path, skip_black=True):
    with open(path, encoding="utf-8") as f:
        for line in f:
            s = line.strip()
            if s.startswith("#") and len(s) == 7:
                if skip_black and s.lower() == "#000000":
                    continue
                add(s)


# 1) r02 scene concept k-means palette first (priority tone = previous scene concept)
add_pal(r"artifacts/generated/battle_rework_scene/r03/r02_scene_palette.txt")

# 2) locked 16-color dungeon palette
add_pal(r"artifacts/reference/dungeon_prop_style/palette_16.pal")

# 3) palettes of the 9 approved processed assets (final sized PNGs derived them)
pal_files = [
    r"artifacts/previews/exploration_scene_assets/r01/work/courtyard_372/courtyard.pal",
    r"artifacts/previews/exploration_scene_assets/r01/work/grove_372_r02/grove.pal",
    r"artifacts/previews/exploration_scene_assets/r01/work/obelisk_192/obelisk.pal",
    r"artifacts/previews/exploration_scene_assets/r01/work/pillar_128/pillar.pal",
    r"artifacts/previews/rework_assets_r03/work/chest_wall_open_96/chest_wall_open.pal",
    r"artifacts/previews/rework_assets_r03/work/rock_grass_72/rock_grass.pal",
    r"artifacts/previews/rework_assets_r03/work/sealed_gate_ravine_372/sealed_gate_ravine.pal",
    r"artifacts/previews/rework_assets_r03/work/wall_corner_128/wall_corner.pal",
    r"artifacts/previews/rework_assets_r03/work/wall_straight_96/wall_straight.pal",
]
for p in pal_files:
    add_pal(p)

# 4) r03 special accent ramps (water / warm lantern / purple), sampled before grading
add_pal(r"artifacts/generated/battle_rework_scene/r03/r03_accents.txt")

# write deduped palette
seen = []
for c in hexes:
    if c not in seen:
        seen.append(c)
with open(os.path.join(OUT, "target_palette.pal"), "w", encoding="utf-8") as f:
    for c in seen:
        f.write(c + "\n")
print("palette entries before dedupe:", len(seen))
