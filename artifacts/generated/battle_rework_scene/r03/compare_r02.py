from PIL import Image
r02 = Image.open(r"artifacts/generated/battle_rework_scene/r02/raw/scene_concept_raw.jpg").convert("RGB").crop((181,0,6154,2688)).resize((2400,1080), Image.LANCZOS)
r03 = Image.open(r"artifacts/generated/battle_rework_scene/r03/graded/scene_review_2400x1080.png").convert("RGB")
cmp = Image.new("RGB", (2400, 2160))
cmp.paste(r02, (0,0)); cmp.paste(r03, (0,1080))
cmp.save(r"artifacts/generated/battle_rework_scene/r03/graded/compare_r02_vs_r03_graded.jpg", quality=92)
print("saved")