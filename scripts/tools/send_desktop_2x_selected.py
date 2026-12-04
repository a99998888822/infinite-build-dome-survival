"""Send-out check for the conifer*/tree* assets: verify the desktop files are the 2x
ones, write enlarged previews for chat, and pack the whole 2x set into a new zip.

The zip that already exists (desktop_pending_before_2x.zip) is the pre-replacement
backup, so it is 1x on purpose; the fresh archive below holds the 2x files.
"""

import hashlib
import json
import zipfile
from pathlib import Path

from PIL import Image

DESKTOP = Path(r"C:\Users\octopus\Desktop\待处理素材")
ROOT = Path(r"E:\project\godot-project\infinite-build-dome-survival")
TREES_2X = ROOT / "artifacts" / "previews" / "battle_nature_scatter_trees_2x" / "r01" / "delivery" / "2x"
STONES_2X = ROOT / "artifacts" / "previews" / "battle_nature_scatter_stones_2x" / "r01" / "delivery" / "2x"
OUT = ROOT / "artifacts" / "previews" / "desktop_2x_check" / "r01"
ZOOM = OUT / "delivery_2x_zoom"
ZIP = ROOT / "artifacts" / "incoming" / "desktop_pending_2x.zip"

SELECTED = ["conifer_tall", "conifer_broad", "conifer_young", "tree_sapling",
            "tree_dead_large", "tree_dead_medium", "tree_bare_forked", "tree_bare_gnarled"]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    ZOOM.mkdir(parents=True, exist_ok=True)
    report = []
    for name in SELECTED:
        desktop = DESKTOP / f"{name}.png"
        repo = TREES_2X / f"{name}.png"
        img = Image.open(desktop).convert("RGBA")
        same = sha(desktop) == sha(repo)
        scale = max(1, min(6, 480 // img.height, 360 // img.width))
        big = img.resize((img.width * scale, img.height * scale), Image.NEAREST)
        big.save(ZOOM / f"{name}.png")
        report.append({"name": name, "size": list(img.size), "zoom": scale,
                       "identical_to_repo_2x": same})
        print(f"{name:18s} {img.size[0]}x{img.size[1]}  zoom={scale}x  desktop==repo_2x:{same}")

    files = sorted(TREES_2X.glob("*.png")) + sorted(STONES_2X.glob("*.png"))
    if ZIP.exists():
        ZIP.unlink()
    with zipfile.ZipFile(ZIP, "w", zipfile.ZIP_DEFLATED) as z:
        for path in files:
            z.write(path, arcname=path.name)
    with zipfile.ZipFile(ZIP) as z:
        names = z.namelist()
        dims = {}
        for name in names:
            with z.open(name) as fh:
                im = Image.open(fh)
                dims[name] = im.size
    print("ZIP", ZIP, len(names), "entries")
    for name in names:
        print("  ", name, dims[name])
    (OUT / "delivery_2x_report.json").write_text(
        json.dumps({"selected": report, "zip": str(ZIP), "zip_entries": len(names),
                    "zip_dims": {k: list(v) for k, v in dims.items()}}, indent=2) + "\n",
        encoding="utf-8")


if __name__ == "__main__":
    main()
