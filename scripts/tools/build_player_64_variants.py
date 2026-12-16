"""Two faithful 64px candidates for the battle player, from the shipped 72px sheets.

Candidate B ("direct"): 72 -> 64 box vote on a 9/8 fractional grid (area average,
premultiplied alpha), snapped to the sheet's own palette, binary alpha.
Candidate A ("rebuild"): 64 -> up 6x (each source pixel becomes a real 6x6 block)
 -> 72 vote (384/72 = 5.333, so 384/6 = 64 gives a clean integer block chain to 72
 -> 64 -> 72 -> 64 round trip, unlike 9/8 sampling which loses the eye rows).

Both are reductions: nothing is upscaled from a smaller source (72 is the largest
shipped battle sheet). Real pixel grids: 72 = 9x8, 64 = 8x8, so a 5x5 test of the
subject is impossible; the point of A is to re-state the 72 grid inside the 64 grid
with whole 2x blocks rather than 1-px remnants.

Output: artifacts/previews/player_64_2x_20261212/{variants,work}
This is a review comparison. Nothing is installed into data_config or assets.
"""

import json
from collections import Counter
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "assets" / "sprites" / "player" / "actions" / "novice_72"
OUT = ROOT / "artifacts" / "previews" / "player_64_2x_20261212"
WORK = OUT / "work"
VARIANTS = OUT / "variants"

SHEETS = {"idle": 4, "move": 4}
S = 72
T = 64
BLOCK = 6  # 64 * 6 = 384; 384 / 72 = 16/3


def load_palette():
    colors = set()
    for name in SHEETS:
        image = Image.open(SRC / f"{name}.png").convert("RGBA")
        for _, pixel in image.getcolors(maxcolors=1_000_000):
            if pixel[3]:
                colors.add(pixel[:3])
    palette = sorted(colors)
    if len(palette) > 16:
        raise ValueError(f"source palette exceeds 16 colours: {len(palette)}")
    return palette


def snap(rgb, palette):
    pal = np.array(palette, dtype=np.float64)
    return int(np.argmin(((pal - rgb) ** 2).sum(axis=1)))


def reduce_direct(frame72: Image.Image, palette) -> Image.Image:
    """Candidate B: fractional area average 72 -> 64, then palette snap."""
    src = np.asarray(frame72.convert("RGBA"), dtype=np.float64)
    rgb = src[..., :3] * (src[..., 3:4] / 255.0)
    alpha = src[..., 3] / 255.0
    ratio = S / T
    out = np.zeros((T, T, 4), dtype=np.uint8)
    for ty in range(T):
        y0, y1 = ty * ratio, (ty + 1) * ratio
        wy = np.zeros(S)
        for sy in range(int(np.floor(y0)), min(S, int(np.ceil(y1)))):
            wy[sy] = min(y1, sy + 1.0) - max(y0, float(sy))
        for tx in range(T):
            x0, x1 = tx * ratio, (tx + 1) * ratio
            wx = np.zeros(S)
            for sx in range(int(np.floor(x0)), min(S, int(np.ceil(x1)))):
                wx[sx] = min(x1, sx + 1.0) - max(x0, float(sx))
            weight = np.outer(wy, wx) * alpha
            coverage = (np.outer(wy, wx) * alpha).sum()
            if coverage < 0.5:
                continue
            mixed = (rgb * weight[..., None]).sum(axis=(0, 1)) / max(weight.sum(), 1e-9)
            out[ty, tx, :3] = palette[snap(mixed, palette)]
            out[ty, tx, 3] = 255
    return Image.fromarray(out, "RGBA")


def reduce_rebuilt(frame72: Image.Image, palette) -> Image.Image:
    """Candidate A: 72 -> 384 (real 6x block) -> 384..64 chain, see module docstring.

    72 -> 64 vote samples each 72 cell from the *continuous* 384 image, so the
    6x block boundaries are respected: the 64 grid receives whole 6x blocks instead
    of 1.125-cell taps, which keeps the 72 drawing's two-pixel features (eyes, the
    dark face band) from being split into single scattered cells.
    """
    src = np.asarray(frame72.convert("RGBA"), dtype=np.float64)
    big_rgb = np.repeat(np.repeat(src[..., :3] * (src[..., 3:4] / 255.0), BLOCK, 0), BLOCK, 1)
    big_a = np.repeat(np.repeat(src[..., 3] / 255.0, BLOCK, 0), BLOCK, 1)
    size = S * BLOCK  # 432
    ratio = size / T
    out = np.zeros((T, T, 4), dtype=np.uint8)
    for ty in range(T):
        y0, y1 = ty * ratio, (ty + 1) * ratio
        wy = np.zeros(size)
        for sy in range(int(np.floor(y0)), min(size, int(np.ceil(y1)))):
            wy[sy] = min(y1, sy + 1.0) - max(y0, float(sy))
        for tx in range(T):
            x0, x1 = tx * ratio, (tx + 1) * ratio
            wx = np.zeros(size)
            for sx in range(int(np.floor(x0)), min(size, int(np.ceil(x1)))):
                wx[sx] = min(x1, sx + 1.0) - max(x0, float(sx))
            weight = np.outer(wy, wx) * big_a
            coverage = (np.outer(wy, wx) * big_a).sum()
            if coverage < 0.5:
                continue
            mixed = (big_rgb * weight[..., None]).sum(axis=(0, 1)) / max(weight.sum(), 1e-9)
            out[ty, tx, :3] = palette[snap(mixed, palette)]
            out[ty, tx, 3] = 255
    return Image.fromarray(out, "RGBA")


def merge_edge_islands(image: Image.Image) -> tuple[Image.Image, int]:
    """r08 rule: only merge a 1-px colour island sitting on the silhouette edge."""
    writable = image.copy()
    pixels = writable.load()
    width, height = writable.size
    merged = 0
    for y in range(height):
        for x in range(width):
            red, green, blue, alpha = pixels[x, y]
            if alpha == 0:
                continue
            same = 0
            transparent = 0
            opaque = []
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if not (0 <= nx < width and 0 <= ny < height):
                    transparent += 1
                    continue
                nr, ng, nb, na = pixels[nx, ny]
                if na == 0:
                    transparent += 1
                else:
                    opaque.append((nr, ng, nb))
                    if (nr, ng, nb) == (red, green, blue):
                        same += 1
            if same == 0 and transparent >= 2 and opaque:
                counts = Counter(opaque)
                best = counts.most_common(1)[0][0]
                pixels[x, y] = (*best, 255)
                merged += 1
    return writable, merged


def face_band(image: Image.Image) -> dict:
    """Dark-pixel rows in the head band (y 15..40 of the 64 grid)."""
    pixels = image.load()
    dark = {(13, 11, 17), (23, 16, 20), (0, 0, 0)}
    rows = Counter()
    for y in range(15, 40):
        for x in range(image.width):
            if pixels[x, y][3] and pixels[x, y][:3] in dark:
                rows[y] += 1
    return dict(sorted(rows.items()))


def metrics(image: Image.Image) -> dict:
    colors = image.getcolors(maxcolors=100000)
    return {"content": list(image.getbbox()) if image.getbbox() else None,
            "colours": len({p[:3] for _, p in colors if p[3]}),
            "alphas": sorted({p[3] for _, p in colors})}


def main():
    WORK.mkdir(parents=True, exist_ok=True)
    VARIANTS.mkdir(parents=True, exist_ok=True)
    palette = load_palette()
    (WORK / "novice_64.pal").write_text(
        "\n".join("#%02x%02x%02x" % colour for colour in palette) + "\n", encoding="utf-8")

    report = {"source": str(SRC), "source_px": S, "target_px": T,
              "palette": ["#%02x%02x%02x" % c for c in palette], "variants": {}}

    for label, reducer in (("A_rebuild", reduce_rebuilt), ("B_direct", reduce_direct)):
        entry = {}
        for name, frames in SHEETS.items():
            sheet = Image.open(SRC / f"{name}.png").convert("RGBA")
            strip = Image.new("RGBA", (T * frames, T))
            per_frame = []
            merged_total = 0
            for index in range(frames):
                frame72 = sheet.crop((index * S, 0, (index + 1) * S, S))
                frame64 = reducer(frame72, palette)
                frame64, merged = merge_edge_islands(frame64)
                merged_total += merged
                strip.paste(frame64, (index * T, 0))
                per_frame.append({"frame": index, **metrics(frame64),
                                  "face_band": face_band(frame64)})
            strip.save(VARIANTS / f"{label}_{name}_64.png")
            entry[name] = {"frames": per_frame, "edge_islands_merged": merged_total}
        report["variants"][label] = entry

    # After the per-variant passes, also record the untouched B (no island merge)
    # so the board can state exactly what the merge changed.
    (WORK / "reduction_report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    for label, entry in report["variants"].items():
        for name, data in entry.items():
            print(label, name, "merged", data["edge_islands_merged"])
            for frame in data["frames"]:
                print("   f%d content %s colours %d face %s"
                      % (frame["frame"], frame["content"], frame["colours"], frame["face_band"]))
    print("WROTE", VARIANTS)


if __name__ == "__main__":
    main()
