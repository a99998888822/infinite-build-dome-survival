import glob, os
from PIL import Image
files = glob.glob(r"artifacts/previews/exploration_scene_assets/r01/work/*/成品图/*.png") + glob.glob(r"artifacts/previews/rework_assets_r03/work/*/成品图/*.png")
print("n files", len(files))
for p in sorted(files):
    im = Image.open(p).convert("RGBA")
    cols = set(px[:3] for px in im.getdata() if px[3] > 0)
    print(os.path.basename(p), im.size, "colors", len(cols))