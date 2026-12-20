import numpy as np
from PIL import Image
att_path = r"C:\Users\octopus\.dsh\attachments\v1\objects\a4\a430105d6d4b224661bc45aa9612faf8060776f4984d7279e5596bb838b0d604"
att = Image.open(att_path).convert("RGB")
a = np.asarray(att.resize((640, 271), Image.LANCZOS)).astype(np.float32)
for nm, p in (("r01", r"artifacts/generated/exploration_scene_concept/r01/scene_concept_raw.jpg"),):
    im = Image.open(p).convert("RGB").resize((640, 271), Image.LANCZOS)
    print(nm, "mean abs diff full-frame:", round(float(np.abs(a - np.asarray(im).astype(np.float32)).mean()), 2))