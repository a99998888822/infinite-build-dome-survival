import glob
for p in sorted(glob.glob(r"artifacts/previews/exploration_scene_assets/r01/work/*/*.pal")) + sorted(glob.glob(r"artifacts/previews/rework_assets_r03/work/*/*.pal")):
    print("==", p)
    print(open(p, encoding="utf-8").read().strip())