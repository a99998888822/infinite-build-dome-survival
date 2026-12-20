from PIL import Image
import os
src = r"assets/sprites/battle_rework/processed"
names = ["arch_ruin_372","column_drum_128","giant_mushrooms_96","stone_cairn_64","statue_head_192","spring_pool_372",
         "vine_wall_372","sword_slab_192","stone_lantern_64","cave_entrance_372","carved_block_48",
         "pebble_cluster","slab_flat","rubble_brick_scatter","rubble_0","rubble_1","decal_stacked_bricks",
         "boulder_rounder","chunk_angular","conifer_broad","conifer_tall","conifer_young","stump_dead",
         "exploration_courtyard_372","exploration_grove_372","exploration_obelisk_192","exploration_pillar_128",
         "sealed_gate_ravine_372","chest_wall_open_96","wall_corner_128","wall_straight_96","rock_grass_72"]
cols = 6
rows = (len(names)+cols-1)//cols
cell = 320
sheet = Image.new("RGB", (cols*cell, rows*cell), (43, 47, 40))
for i, n in enumerate(names):
    p = os.path.join(src, n + ".png")
    if not os.path.exists(p):
        print("missing", n); continue
    im = Image.open(p).convert("RGBA")
    k = min((cell-16)/im.width, (cell-16)/im.height)
    if k < 1:
        d = im.resize((max(1,int(im.width*k)), max(1,int(im.height*k))), Image.LANCZOS)
    else:
        d = im.resize((max(1,int(im.width*k)), max(1,int(im.height*k))), Image.NEAREST)
    col, row = i % cols, i // cols
    x = col*cell + (cell-d.width)//2; y = row*cell + (cell-d.height)//2
    sheet.paste(d, (x, y), d)
out = r"artifacts/generated/ground_decor_scene/r02"
os.makedirs(out, exist_ok=True)
sheet.save(os.path.join(out, "processed_theme_sheet.png"))
print("sheet", sheet.size, "items", len(names))