from PIL import Image
import os
out_dir = r"artifacts/generated/battle_rework_scene/r02"
os.makedirs(os.path.join(out_dir, "raw"), exist_ok=True)
items = [
    r"assets/sprites/battle_rework/exploration/processed/exploration_courtyard_372.png",
    r"assets/sprites/battle_rework/exploration/processed/exploration_obelisk_192.png",
    r"assets/sprites/battle_rework/exploration/processed/exploration_grove_372.png",
    r"assets/sprites/battle_rework/exploration/processed/exploration_pillar_128.png",
    r"artifacts/generated/battle_rework_props/r01/processed/01_mine_entrance.png",
    r"artifacts/generated/battle_rework_props/r01/processed/02_sealed_door.png",
    r"artifacts/generated/battle_rework_props/r01/processed/03_brazier_altar.png",
    r"artifacts/generated/battle_rework_props/r01/processed/06_crystal_vein.png",
    r"artifacts/generated/battle_rework_props/r01/processed/09_chained_boulder.png",
    r"artifacts/generated/battle_rework_props/r01/processed/04_chest_closed.png",
    r"artifacts/generated/battle_rework_props/r01/processed/05_chest_open.png",
    r"artifacts/generated/battle_rework_props/r01/processed/07_wall_straight.png",
    r"artifacts/generated/battle_rework_props/r01/processed/08_wall_corner.png",
]
cols, rows = 5, 3
cell = 300
pad = 16
bg_color = (196, 200, 204)
sheet = Image.new("RGB", (cols * cell + pad, rows * cell + pad), bg_color)
for i, p in enumerate(items):
    col, row = i % cols, i // cols
    x0 = pad + col * cell
    y0 = pad + row * cell
    im = Image.open(p).convert("RGBA")
    k = min(1.0, (cell - 20) / max(im.width, im.height))
    disp = im.resize((max(1, int(im.width * k)), max(1, int(im.height * k))), Image.LANCZOS)
    sheet.paste(disp, (x0 + (cell - disp.width) // 2, y0 + (cell - disp.height) // 2), disp)
sheet.save(os.path.join(out_dir, "assets_sheet.png"))
print("sheet", sheet.size, "items", len(items))