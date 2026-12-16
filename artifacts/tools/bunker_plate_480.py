"""Convert the r03 bunker interior plate into a 480x270 pixel-art background.

Deterministic and reviewable; no image model is involved.

Pipeline (each step is a parameter you can re-run):

1. downscale the master to 2x the target (960x540) to keep sub-pixel strokes;
2. split the plate into "strokes" (the painter's dark contour lines, found against a
   blurred local mean) and "fill" (the same pixels replaced by the local mean);
3. snap the fill to a 16 colour palette sampled from this plate (rock teal, floor
   grey-green, timber brown, lantern amber, crystal purple, near black);
4. merge colour islands smaller than N cells into their dominant neighbour, then run
   a 3x3 majority filter so fills become large blocks instead of dithered patches;
5. rebuild hard 1px contours from the stroke mask, close 1 cell gaps, thin double
   cells, and paint them pure black;
6. force a pure black 1px outer frame so the plate can sit on a black field.

Usage:
    python artifacts/tools/bunker_plate_480.py <source.png> <out_dir> [--report]
"""

from __future__ import annotations

import json
import sys
from collections import Counter
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

TARGET = (480, 270)
WORK = (960, 540)

# 16 colours sampled from the plate itself (index 0..15). Order matters: the last
# entry is the pure black contour, so `line_index` is always len(palette) - 1.
PALETTE: list[tuple[int, int, int]] = [
    (0x23, 0x2A, 0x2F),  # dark rock
    (0x3B, 0x4A, 0x4C),  # rock shadow
    (0x4F, 0x62, 0x63),  # rock mid
    (0x6F, 0x8A, 0x84),  # rock light
    (0x9A, 0xA4, 0x9C),  # pale stone / parchment
    (0x4C, 0x4F, 0x44),  # floor shadow
    (0x5E, 0x61, 0x52),  # floor mid
    (0x78, 0x7B, 0x68),  # floor light
    (0x4A, 0x3A, 0x2E),  # timber dark
    (0x5F, 0x48, 0x35),  # timber mid
    (0x7A, 0x5C, 0x42),  # timber light
    (0xD2, 0x98, 0x5E),  # lantern amber
    (0xFF, 0xBD, 0x6B),  # lantern core
    (0x74, 0x48, 0x90),  # crystal purple
    (0x9E, 0x66, 0xC6),  # crystal highlight
]
LINE = (0x0A, 0x09, 0x0D)
PALETTE.append(LINE)
AMBER = {11, 12}
PURPLE = {13, 14}
ACCENTS = AMBER | PURPLE
LINE_INDEX = len(PALETTE) - 1


def snap(arr: np.ndarray) -> np.ndarray:
    pal = np.array(PALETTE, dtype=np.float32)
    flat = arr.reshape(-1, 3).astype(np.float32)
    weight = np.array([0.85, 1.15, 0.75], dtype=np.float32)
    dist = (((flat[:, None, :] - pal[None, :, :]) * weight) ** 2).sum(axis=2)
    best = dist.argmin(axis=1)

    # Accents must be earned: keep amber only where the source is genuinely warm and
    # purple only where it is genuinely violet, otherwise fall back to the plain ramp.
    r, g, b = flat[:, 0], flat[:, 1], flat[:, 2]
    warm = (r - b) > 28
    violet = (b > g + 10) & (r > g + 2)
    accent_allowed = np.zeros(flat.shape[0], dtype=bool)
    accent_allowed |= np.isin(best, list(AMBER)) & warm
    accent_allowed |= np.isin(best, list(PURPLE)) & violet
    denied = np.isin(best, list(ACCENTS)) & ~accent_allowed
    if denied.any():
        plain = [i for i in range(len(PALETTE)) if i not in ACCENTS]
        sub = dist[denied][:, plain]
        best[denied] = np.array(plain)[sub.argmin(axis=1)]
    return best.reshape(arr.shape[:2]).astype(np.int16)


def split_strokes(work: Image.Image) -> tuple[Image.Image, np.ndarray]:
    arr = np.asarray(work).astype(np.float32)
    luma = arr @ np.array([0.299, 0.587, 0.114], dtype=np.float32)
    blurred = work.filter(ImageFilter.GaussianBlur(5))
    blur_arr = np.asarray(blurred).astype(np.float32)
    blur_luma = blur_arr @ np.array([0.299, 0.587, 0.114], dtype=np.float32)
    strokes = (luma < blur_luma * 0.62) & (luma < 132)
    fill = np.where(strokes[..., None], blur_arr, arr).astype(np.uint8)
    return Image.fromarray(fill, "RGB"), strokes


def stroke_cells(strokes: np.ndarray, coverage: float = 0.30) -> np.ndarray:
    h, w = strokes.shape
    blocks = strokes.reshape(TARGET[1], h // TARGET[1], TARGET[0], w // TARGET[0])
    return blocks.mean(axis=(1, 3)) >= coverage


def close_gaps(cells: np.ndarray, rounds: int = 2) -> np.ndarray:
    out = cells.copy()
    for _ in range(rounds):
        n = np.zeros(out.shape, dtype=np.int16)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            n += np.roll(np.roll(out, dy, axis=0), dx, axis=1).astype(np.int16)
        out = out | (n >= 5)
    return out


def thin_lines(cells: np.ndarray, rounds: int = 1) -> np.ndarray:
    out = cells.copy()
    for _ in range(rounds):
        n = np.zeros(out.shape, dtype=np.int16)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            n += np.roll(np.roll(out, dy, axis=0), dx, axis=1).astype(np.int16)
        # drop line cells that are buried inside a thick stroke, keep the ones that
        # still connect other line cells
        out = out & (n <= 3)
    return out


def mode_filter(idx: np.ndarray, passes: int = 2) -> np.ndarray:
    labels = len(PALETTE)
    out = idx.copy()
    for _ in range(passes):
        counts = np.zeros((labels, *out.shape), dtype=np.int16)
        for dy, dx in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            shifted = np.roll(np.roll(out, dy, axis=0), dx, axis=1)
            for label in range(labels):
                counts[label] += (shifted == label)
        best = counts.argmax(axis=0).astype(np.int16)
        keep = np.isin(out, list(ACCENTS | {LINE_INDEX}))
        out = np.where(keep, out, best)
    return out


def prune_line_dots(cells: np.ndarray) -> np.ndarray:
    """A contour cell that touches no other contour cell is noise, not a line."""
    n = np.zeros(cells.shape, dtype=np.int16)
    for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
        n += np.roll(np.roll(cells, dy, axis=0), dx, axis=1).astype(np.int16)
    return cells & (n >= 2)


def prune_short_lines(cells: np.ndarray, min_cells: int = 6) -> np.ndarray:
    """Keep only contour islands long enough to read as a drawn line."""
    h, w = cells.shape
    out = cells.copy()
    seen = np.zeros((h, w), dtype=bool)
    for y in range(h):
        for x in range(w):
            if not out[y, x] or seen[y, x]:
                continue
            stack = [(y, x)]
            seen[y, x] = True
            island: list[tuple[int, int]] = []
            while stack:
                cy, cx = stack.pop()
                island.append((cy, cx))
                for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
                    ny, nx = cy + dy, cx + dx
                    if 0 <= ny < h and 0 <= nx < w and out[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        stack.append((ny, nx))
            if len(island) < min_cells:
                for cy, cx in island:
                    out[cy, cx] = False
    return out


def despeckle(idx: np.ndarray, min_area: int = 3) -> np.ndarray:
    h, w = idx.shape
    out = idx.copy()
    seen = np.zeros((h, w), dtype=bool)
    protected = ACCENTS | {LINE_INDEX}
    for y in range(h):
        for x in range(w):
            if seen[y, x]:
                continue
            label = out[y, x]
            stack = [(y, x)]
            seen[y, x] = True
            cells: list[tuple[int, int]] = []
            while stack:
                cy, cx = stack.pop()
                cells.append((cy, cx))
                for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    ny, nx = cy + dy, cx + dx
                    if 0 <= ny < h and 0 <= nx < w and not seen[ny, nx] and out[ny, nx] == label:
                        seen[ny, nx] = True
                        stack.append((ny, nx))
            if int(label) in protected or len(cells) >= min_area:
                continue
            votes: Counter = Counter()
            for cy, cx in cells:
                for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
                    ny, nx = cy + dy, cx + dx
                    if 0 <= ny < h and 0 <= nx < w and out[ny, nx] != label:
                        votes[int(out[ny, nx])] += 1
            if votes:
                fill = votes.most_common(1)[0][0]
                for cy, cx in cells:
                    out[cy, cx] = fill
    return out


def build(src: Path, out_dir: Path, min_area: int = 3) -> dict:
    out_dir.mkdir(parents=True, exist_ok=True)
    master = Image.open(src).convert("RGB")
    work = master.resize(WORK, Image.Resampling.LANCZOS)

    fill, strokes = split_strokes(work)
    small = fill.resize(TARGET, Image.Resampling.BOX)
    idx = snap(np.asarray(small))
    idx = mode_filter(idx, passes=2)
    idx = despeckle(idx, min_area=min_area)

    lines = stroke_cells(strokes)
    lines = close_gaps(lines, rounds=2)
    lines = thin_lines(lines, rounds=1)
    lines = prune_line_dots(lines)
    lines = prune_short_lines(lines, min_cells=8)
    # The open floor only carries pebble scratches; a longer minimum there removes the
    # scattered dashes that read as noise under the player.
    floor = np.zeros_like(lines)
    floor[int(TARGET[1] * 0.52):, int(TARGET[0] * 0.10):int(TARGET[0] * 0.90)] = True
    lines = (lines & ~floor) | prune_short_lines(lines & floor, min_cells=16)
    idx[lines] = LINE_INDEX

    idx[0, :] = LINE_INDEX
    idx[-1, :] = LINE_INDEX
    idx[:, 0] = LINE_INDEX
    idx[:, -1] = LINE_INDEX

    pal = np.array(PALETTE, dtype=np.uint8)
    plate = Image.fromarray(pal[idx], "RGB")
    plate.save(out_dir / "bunker_room_480x270.png")
    x2 = plate.resize((TARGET[0] * 2, TARGET[1] * 2), Image.Resampling.NEAREST)
    x2.save(out_dir / "bunker_room_480x270_x2.png")
    plate.resize((TARGET[0] * 4, TARGET[1] * 4), Image.Resampling.NEAREST).save(
        out_dir / "bunker_room_480x270_x4.png"
    )

    used = sorted({tuple(int(v) for v in c) for c in np.asarray(plate).reshape(-1, 3)})
    report = {
        "source": str(src),
        "target": list(TARGET),
        "palette": ["#%02x%02x%02x" % c for c in PALETTE],
        "used": ["#%02x%02x%02x" % c for c in used],
        "used_count": len(used),
        "line_color": "#%02x%02x%02x" % LINE,
        "line_cells": int(lines.sum()),
        "stroke_coverage": round(float(strokes.mean()), 4),
        "min_area": min_area,
    }
    (out_dir / "plate_report.json").write_text(json.dumps(report, indent=1), encoding="utf-8")
    return report


if __name__ == "__main__":
    report = build(Path(sys.argv[1]), Path(sys.argv[2]))
    print(json.dumps(report, indent=1))

