"""Convert the r06 bunker interior plate into a 720x405 pixel-art background with alpha.

Deterministic and reviewable; no image model is involved (same approach as
bunker_plate_480.py, which the project already uses for this plate's predecessor).

Why a script and not the Picxel panel: the project's Picxel entry only accepts the
square grids 12/18/24/32/36/48/64/72/96/128/192/372, so a 720x405 (16:9) plate is
outside its spec. This tool implements the same rules by hand and records every
parameter in plate_report.json: <=16 colours, flat colour blocks, no dithering.

Two line modes:

* ``props`` (default, adopted): draw a pure black 1px outline ONLY on the cave
  silhouette and on the three props the scene needs to read - the goblin banker, the
  teller counter and the stone enchanting table. Everything else keeps the master's
  own light and shade, so the walls, floor, gate and lanterns stay close to the
  painting instead of being covered in synthetic contour lines.
* ``lines`` (previous round, kept for comparison): rebuild every painted stroke as a
  1px black line across the whole plate.

Pipeline:

 1. downscale the 2560x1440 master to WORK = 1440x810 to keep sub-pixel strokes;
 2. flood the near-black border from every edge seed -> the cave silhouette; that
    silhouette becomes the alpha channel (outside = fully transparent);
 3. for each prop: flood its padded box from the box border, so everything the flood
    cannot reach is the prop; keep the largest unreachable blob, fill its holes and
    take its boundary as the outline;
 4. snap the plate to a 16 colour palette: 11 body clusters (k-means on the interior),
    2 lantern amber, 2 crystal purple, 1 pure black contour - exactly like the player
    sprite's outline colour;
 5. merge colour islands smaller than N cells, then run a 3x3 majority filter so fills
    become large blocks instead of dithered patches;
 6. paint the cave ring and the prop rings pure black, keeping each ring exactly 1
    cell thick, then export RGBA with 0/255 alpha only.

Usage:
    python artifacts/tools/bunker_plate_720.py <source.png> <out_dir> [--mode props|lines]
"""

from __future__ import annotations

import argparse
import json
import sys
from collections import Counter
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

TARGET = (720, 405)
WORK = (1440, 810)
LINE = (0x00, 0x00, 0x00)          # pure black, same as the player frame's outline
N_BODY, N_AMBER, N_PURPLE = 10, 2, 2
RNG_SEED = 20261207

# Tight boxes around the three props (plate pixels), just clear of each painted outline.
PROPS = {
    "goblin": (130, 166, 202, 252),
    "counter": (94, 226, 234, 304),
    "table": (508, 192, 598, 288),
}
# Hand-measured silhouettes (plate pixels, clockwise from the top-left). These are the
# only outlines the plate draws besides the cave frame: the three props must read as
# separate objects, everything else keeps the master's own light and shade.
PROP_POLYGONS = {
    "counter": [
        (107, 241), (219, 237), (223, 244), (223, 281), (217, 289), (110, 289), (105, 283), (105, 249),
    ],
    "goblin": [
        (151, 182), (173, 182), (173, 199), (176, 202), (168, 206), (170, 212), (178, 220), (188, 232),
        (189, 240), (142, 240), (141, 232), (145, 221), (142, 204), (150, 201),
    ],
    "table": [
        (529, 208), (566, 208), (570, 214), (584, 220), (584, 252), (579, 262), (579, 273), (523, 273),
        (519, 262), (522, 252), (522, 216),
    ],
}
FLOOD_MARK = (255, 0, 255)


# --------------------------------------------------------------------------- palette
def kmeans(sample: np.ndarray, k: int, rounds: int = 24) -> np.ndarray:
    rng = np.random.default_rng(RNG_SEED)
    centres = [sample[rng.integers(len(sample))]]
    for _ in range(k - 1):
        d = ((sample[:, None, :] - np.array(centres)[None, :, :]) ** 2).sum(axis=2).min(axis=1)
        centres.append(sample[int(np.argmax(d))])
    centres = np.array(centres, dtype=np.float64)
    for _ in range(rounds):
        dist = ((sample[:, None, :] - centres[None, :, :]) ** 2).sum(axis=2)
        label = dist.argmin(axis=1)
        for i in range(k):
            sel = sample[label == i]
            if len(sel):
                centres[i] = sel.mean(axis=0)
    return np.rint(centres).astype(np.int16)


def build_palette(work: np.ndarray, inside: np.ndarray,
                  strokes: np.ndarray) -> tuple[list[tuple[int, int, int]], dict]:
    """10 body tones + 1 seam tone + 2 lantern amber + 2 crystal purple (+ pure black).

    The seam tone is sampled from the master's own painted contour lines. Without it the
    wall joints and plank seams either vanish or, if the darkest body cluster is allowed
    to drift to black, smear the whole wall into near-black blotches.
    """
    a = work.astype(np.float32)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    purple = (b > g + 22) & (r > g + 8) & (b > 90)
    amber = (r > 150) & (r - b > 55)
    body_mask = inside & ~purple & ~amber & ~strokes
    body = a[body_mask]
    if len(body) > 60000:
        body = body[np.linspace(0, len(body) - 1, 60000).astype(int)]
    centres = kmeans(body, N_BODY)
    centres = centres[np.argsort(-(centres @ np.array([0.299, 0.587, 0.114])))]
    seam_px = a[strokes & inside]
    seam = np.median(seam_px, axis=0) if len(seam_px) else np.array([0x1A, 0x1A, 0x1C])
    amber_px, purple_px = a[amber], a[purple]
    accents = [
        np.median(amber_px, axis=0), np.percentile(amber_px, 92, axis=0),
        np.median(purple_px, axis=0), np.percentile(purple_px, 85, axis=0),
    ]
    accents = [np.rint(x).astype(np.int16) for x in accents]
    palette = [tuple(int(v) for v in c) for c in centres] + [tuple(int(v) for v in np.rint(seam).astype(np.int16))]
    palette += [tuple(int(v) for v in c) for c in accents]
    meta = {
        "body_clusters": ["#%02x%02x%02x" % tuple(int(v) for v in c) for c in centres],
        "seam": "#%02x%02x%02x" % tuple(int(v) for v in np.rint(seam).astype(int)),
        "amber": ["#%02x%02x%02x" % tuple(int(v) for v in c) for c in accents[:2]],
        "purple": ["#%02x%02x%02x" % tuple(int(v) for v in c) for c in accents[2:]],
    }
    return palette, meta


# --------------------------------------------------------------------------- helpers
def snap(arr: np.ndarray, palette: list[tuple[int, int, int]], amber_i: set[int], purple_i: set[int]) -> np.ndarray:
    pal = np.array(palette, dtype=np.float32)
    flat = arr.reshape(-1, 3).astype(np.float32)
    weight = np.array([0.85, 1.15, 0.75], dtype=np.float32)
    dist = (((flat[:, None, :] - pal[None, :, :]) * weight) ** 2).sum(axis=2)
    best = dist.argmin(axis=1).astype(np.int16)
    r, g, b = flat[:, 0], flat[:, 1], flat[:, 2]
    warm = (r - b) > 26
    violet = (b > g + 10) & (r > g + 2)
    allowed = np.zeros(flat.shape[0], dtype=bool)
    allowed |= np.isin(best, list(amber_i)) & warm
    allowed |= np.isin(best, list(purple_i)) & violet
    accents = np.isin(best, list(amber_i | purple_i))
    denied = accents & ~allowed
    if denied.any():
        plain = [i for i in range(len(palette)) if i not in amber_i | purple_i]
        sub = dist[denied][:, plain]
        best[denied] = np.array(plain)[sub.argmin(axis=1)]
    return best.reshape(arr.shape[:2])


def split_strokes(work: Image.Image, blur: int, ratio: float, ceiling: int) -> tuple[Image.Image, np.ndarray]:
    """Separate the painted dark lines from the flat fill underneath them."""
    arr = np.asarray(work).astype(np.float32)
    luma = arr @ np.array([0.299, 0.587, 0.114], dtype=np.float32)
    blur_arr = np.asarray(work.filter(ImageFilter.GaussianBlur(blur))).astype(np.float32)
    blur_luma = blur_arr @ np.array([0.299, 0.587, 0.114], dtype=np.float32)
    strokes = (luma < blur_luma * ratio) & (luma < ceiling)
    fill = np.where(strokes[..., None], blur_arr, arr).astype(np.uint8)
    return Image.fromarray(fill, "RGB"), strokes


def block_reduce(mask: np.ndarray, coverage: float) -> np.ndarray:
    h, w = mask.shape
    blocks = mask.reshape(TARGET[1], h // TARGET[1], TARGET[0], w // TARGET[0])
    return blocks.mean(axis=(1, 3)) >= coverage


def neighbours8(cells: np.ndarray) -> np.ndarray:
    n = np.zeros(cells.shape, dtype=np.int16)
    for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
        n += np.roll(np.roll(cells, dy, axis=0), dx, axis=1).astype(np.int16)
    return n


def close_gaps(cells: np.ndarray, rounds: int = 1) -> np.ndarray:
    out = cells.copy()
    for _ in range(rounds):
        out = out | (neighbours8(out) >= 5)
    return out


def thin_lines(cells: np.ndarray, rounds: int = 1) -> np.ndarray:
    out = cells.copy()
    for _ in range(rounds):
        n = np.zeros(cells.shape, dtype=np.int16)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            n += np.roll(np.roll(out, dy, axis=0), dx, axis=1).astype(np.int16)
        out = out & (n <= 3)
    return out


def prune_line_dots(cells: np.ndarray) -> np.ndarray:
    return cells & (neighbours8(cells) >= 2)


DIRS8 = ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1))


def bridge_gaps(cells: np.ndarray, max_len: int = 4) -> np.ndarray:
    """Join a line's dead end to the next line cell that continues its direction."""
    h, w = cells.shape
    out = cells.copy()
    endpoints = cells & (neighbours8(cells) == 1)
    for y, x in zip(*np.nonzero(endpoints)):
        for dy, dx in DIRS8:
            if not (0 <= y + dy < h and 0 <= x + dx < w) or not cells[y + dy, x + dx]:
                continue
            for step in range(2, max_len + 2):
                ny, nx = y + dy * step, x + dx * step
                if not (0 <= ny < h and 0 <= nx < w):
                    break
                if cells[ny, nx]:
                    for fill_step in range(1, step):
                        out[y + dy * fill_step, x + dx * fill_step] = True
                    break
            break
    return out


def islands(cells: np.ndarray):
    h, w = cells.shape
    seen = np.zeros((h, w), dtype=bool)
    for y in range(h):
        for x in range(w):
            if not cells[y, x] or seen[y, x]:
                continue
            seen[y, x] = True
            stack, group = [(y, x)], []
            while stack:
                cy, cx = stack.pop()
                group.append((cy, cx))
                for dy, dx in DIRS8:
                    ny, nx = cy + dy, cx + dx
                    if 0 <= ny < h and 0 <= nx < w and cells[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        stack.append((ny, nx))
            yield group


def prune_short_lines(cells: np.ndarray, min_cells: int) -> np.ndarray:
    out = cells.copy()
    for group in islands(cells):
        if len(group) < min_cells:
            for cy, cx in group:
                out[cy, cx] = False
    return out


def mode_filter(idx: np.ndarray, labels: int, protect: set[int], passes: int = 2) -> np.ndarray:
    out = idx.copy()
    for _ in range(passes):
        counts = np.zeros((labels, *out.shape), dtype=np.int16)
        for dy, dx in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            shifted = np.roll(np.roll(out, dy, axis=0), dx, axis=1)
            for label in range(labels):
                counts[label] += (shifted == label)
        best = counts.argmax(axis=0).astype(np.int16)
        keep = np.isin(out, list(protect))
        out = np.where(keep, out, best)
    return out


def despeckle(idx: np.ndarray, min_area: int, protect: set[int]) -> np.ndarray:
    out = idx.copy()
    for label in range(int(idx.max()) + 1):
        if label in protect:
            continue
        for group in islands(idx == label):
            if len(group) >= min_area:
                continue
            votes: Counter = Counter()
            for cy, cx in group:
                for dy, dx in DIRS8:
                    ny, nx = cy + dy, cx + dx
                    if 0 <= ny < TARGET[1] and 0 <= nx < TARGET[0] and out[ny, nx] != label:
                        votes[int(out[ny, nx])] += 1
            if votes:
                fill = votes.most_common(1)[0][0]
                for cy, cx in group:
                    out[cy, cx] = fill
    return out


def fill_holes(mask: np.ndarray) -> np.ndarray:
    """Anything enclosed by the mask is part of the object."""
    h, w = mask.shape
    outside = np.zeros((h, w), dtype=bool)
    stack = [(0, 0)]
    outside[0, 0] = True
    while stack:
        cy, cx = stack.pop()
        for dy, dx in DIRS8:
            ny, nx = cy + dy, cx + dx
            if 0 <= ny < h and 0 <= nx < w and not mask[ny, nx] and not outside[ny, nx]:
                outside[ny, nx] = True
                stack.append((ny, nx))
    return ~outside


def clean_alpha(mask: np.ndarray) -> np.ndarray:
    out = mask.copy()
    for group in list(islands(out)):
        if len(group) <= 2:
            for cy, cx in group:
                out[cy, cx] = False
    for group in list(islands(~out)):
        if len(group) <= 2:
            for cy, cx in group:
                out[cy, cx] = True
    return out


def erode4(mask: np.ndarray) -> np.ndarray:
    n = np.zeros(mask.shape, dtype=np.int16)
    for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        n += np.roll(np.roll(mask, dy, axis=0), dx, axis=1).astype(np.int16)
    return mask & (n == 4)


def largest_island(mask: np.ndarray) -> np.ndarray:
    best: list[tuple[int, int]] = []
    for group in islands(mask):
        if len(group) > len(best):
            best = group
    out = np.zeros_like(mask)
    for cy, cx in best:
        out[cy, cx] = True
    return out


def prop_mask(work_img: Image.Image, box_plate: tuple[int, int, int, int],
              dark: float = 0.62, ceiling: int = 110, pad: int = 2) -> np.ndarray:
    """Prop silhouette = everything the outside cannot reach, blocked by its own outline.

    The painting already draws a closed dark contour around the goblin, the counter and
    the table, so flooding the box background against those dark cells recovers exactly
    the silhouette the artist drew: no hand tracing, no colour guesses. The dark mask is
    dilated by one cell first so anti-aliased gaps cannot leak the flood inside.
    """
    x0, y0, x1, y1 = box_plate
    box_work = (x0 * 2, y0 * 2, x1 * 2, y1 * 2)
    crop = work_img.crop(box_work)
    arr = np.asarray(crop).astype(np.float32)
    luma = arr @ np.array([0.299, 0.587, 0.114], dtype=np.float32)
    blur_luma = np.asarray(crop.filter(ImageFilter.GaussianBlur(3))).astype(np.float32) @ \
        np.array([0.299, 0.587, 0.114], dtype=np.float32)
    dark_cells = (luma < blur_luma * dark) & (luma < ceiling)
    # dilate once (8-neighbour) so the contour is watertight
    grown = dark_cells.copy()
    for dy, dx in DIRS8:
        grown |= np.roll(np.roll(dark_cells, dy, axis=0), dx, axis=1)

    h, w = grown.shape
    reachable = np.zeros((h, w), dtype=bool)
    stack = [(y, x) for y in (0, h - 1) for x in range(w)] + [(y, x) for x in (0, w - 1) for y in range(h)]
    for y, x in stack:
        if not grown[y, x]:
            reachable[y, x] = True
    stack = [p for p in stack if reachable[p[0], p[1]]]
    while stack:
        cy, cx = stack.pop()
        for dy, dx in DIRS8:
            ny, nx = cy + dy, cx + dx
            if 0 <= ny < h and 0 <= nx < w and not grown[ny, nx] and not reachable[ny, nx]:
                reachable[ny, nx] = True
                stack.append((ny, nx))

    # The prop is the biggest unreachable blob that does NOT touch the box border: any
    # background pocket the wall cracks cut off touches the border and is dropped.
    best: list[tuple[int, int]] = []
    for group in islands(~reachable):
        touches_border = any(y in (0, h - 1) or x in (0, w - 1) for y, x in group)
        if touches_border:
            continue
        if len(group) > len(best):
            best = group
    mask = np.zeros_like(grown)
    for cy, cx in best:
        mask[cy, cx] = True
    mask = fill_holes(mask)
    full = np.zeros((WORK[1], WORK[0]), dtype=bool)
    full[box_work[1]:box_work[3], box_work[0]:box_work[2]] = mask
    return full


def polygon_mask(points: list[tuple[int, int]]) -> np.ndarray:
    canvas = Image.new("L", TARGET, 0)
    ImageDraw.Draw(canvas).polygon(points, fill=255)
    return np.asarray(canvas) > 0


def prop_outline(work_img: Image.Image, box_plate: tuple[int, int, int, int],
                 ratio: float = 0.80, ceiling: int = 165) -> np.ndarray:
    """The prop's outer contour = only the painted strokes that touch open background.

    Flooding the padded box from its border, blocked by the dilated dark strokes, marks
    everything outside the prop. Strokes adjacent to that reachable area are the artist's
    outer contour; strokes buried inside the prop (plank seams, the goblin's face) are
    not adjacent to it and stay untouched, which is exactly the rule the scene wants.
    """
    x0, y0, x1, y1 = box_plate
    box_work = (x0 * 2, y0 * 2, x1 * 2, y1 * 2)
    crop = work_img.crop(box_work)
    arr = np.asarray(crop).astype(np.float32)
    luma = arr @ np.array([0.299, 0.587, 0.114], dtype=np.float32)
    blur_luma = np.asarray(crop.filter(ImageFilter.GaussianBlur(2))).astype(np.float32) @ \
        np.array([0.299, 0.587, 0.114], dtype=np.float32)
    strokes = (luma < blur_luma * ratio) & (luma < ceiling)

    grown = strokes.copy()
    for dy, dx in DIRS8:
        grown |= np.roll(np.roll(strokes, dy, axis=0), dx, axis=1)

    h, w = grown.shape
    reachable = np.zeros((h, w), dtype=bool)
    border = [(y, x) for y in (0, h - 1) for x in range(w)] + [(y, x) for x in (0, w - 1) for y in range(h)]
    stack = []
    for y, x in border:
        if not grown[y, x] and not reachable[y, x]:
            reachable[y, x] = True
            stack.append((y, x))
    while stack:
        cy, cx = stack.pop()
        for dy, dx in DIRS8:
            ny, nx = cy + dy, cx + dx
            if 0 <= ny < h and 0 <= nx < w and not grown[ny, nx] and not reachable[ny, nx]:
                reachable[ny, nx] = True
                stack.append((ny, nx))

    # the flood stopped one dilated ring short of the painted stroke, so grow it by two
    near_outside = reachable.copy()
    for _ in range(2):
        grown_near = near_outside.copy()
        for dy, dx in DIRS8:
            near_outside |= np.roll(np.roll(grown_near, dy, axis=0), dx, axis=1)
    outer = strokes & near_outside
    # Keep only the prop's own contour: the long loops. Background crack fragments that
    # happen to touch open floor are one or two dozen cells and get dropped here.
    groups = list(islands(outer))
    big = [g for g in groups if len(g) >= 150]
    kept = np.zeros_like(outer)
    if not big:
        # the contour is drawn in several short pieces; keep them all rather than none
        for group in groups:
            if len(group) >= 25:
                for cy, cx in group:
                    kept[cy, cx] = True
    else:
        ys = [y for g in big for y, _ in g]
        xs = [x for g in big for _, x in g]
        by0, by1, bx0, bx1 = min(ys) - 6, max(ys) + 6, min(xs) - 6, max(xs) + 6
        for group in groups:
            if len(group) < 40:
                continue
            # keep the prop's contour and the pieces that continue it, drop wall cracks
            if not any(by0 <= y <= by1 and bx0 <= x <= bx1 for y, x in group):
                continue
            for cy, cx in group:
                kept[cy, cx] = True

    pad = np.zeros((WORK[1], WORK[0]), dtype=bool)
    pad[box_work[1]:box_work[3], box_work[0]:box_work[2]] = kept
    cells = block_reduce(pad, 0.25)
    cells = close_gaps(cells, rounds=2)
    cells = thin_lines(cells, rounds=1)
    cells = bridge_gaps(cells, max_len=3)
    cells = prune_line_dots(cells)
    cells = prune_short_lines(cells, 6)
    return cells


# --------------------------------------------------------------------------- build
def build(src: Path, out_dir: Path, *, mode: str = "props", fill_source: str = "plain",
          mask_source: str = "polygon",
          flood_thresh: int = 26, prop_thresh: int = 20, min_area: int = 3, mode_passes: int = 1,
          blur: int = 2, ratio: float = 0.78, ceiling: int = 165,
          min_line: int = 12, floor_min_line: int = 18, bridge: int = 2) -> dict:
    out_dir.mkdir(parents=True, exist_ok=True)
    master = Image.open(src).convert("RGB")
    work_img = master.resize(WORK, Image.Resampling.LANCZOS)
    work = np.asarray(work_img).copy()

    # --- 1. cave silhouette -> alpha ------------------------------------------------
    probe = work_img.copy()
    for seed in [(0, 0), (WORK[0] - 1, 0), (0, WORK[1] - 1), (WORK[0] - 1, WORK[1] - 1),
                 (WORK[0] // 2, 0), (WORK[0] // 2, WORK[1] - 1), (0, WORK[1] // 2), (WORK[0] - 1, WORK[1] // 2)]:
        ImageDraw.floodfill(probe, seed, FLOOD_MARK, thresh=flood_thresh)
    parr = np.asarray(probe)
    outside = (parr[..., 0] == 255) & (parr[..., 1] == 0) & (parr[..., 2] == 255)
    inside_work = ~outside

    # --- 2. palette + stroke/fill separation ----------------------------------------
    fill_img, strokes = split_strokes(work_img, blur, ratio, ceiling)
    palette, pal_meta = build_palette(work, inside_work, strokes)
    palette.append(LINE)
    line_index = len(palette) - 1
    amber_i = {line_index - 4, line_index - 3}
    purple_i = {line_index - 2, line_index - 1}

    # --- 3. fill -> target grid -----------------------------------------------------
    base_img = fill_img if fill_source == "blur" else work_img
    small = base_img.resize(TARGET, Image.Resampling.BOX)
    idx = snap(np.asarray(small), palette, amber_i, purple_i)
    idx = mode_filter(idx, len(palette), amber_i | purple_i | {line_index}, passes=mode_passes)
    idx = despeckle(idx, min_area, amber_i | purple_i | {line_index})
    inside = clean_alpha(block_reduce(inside_work, 0.5))

    # --- 4. outlines ----------------------------------------------------------------
    rings = [inside & ~erode4(inside)]         # the cave frame, always 1 cell thick
    prop_stats: dict[str, dict] = {}
    if mode == "props":
        for name, box in PROPS.items():
            if mask_source == "polygon":
                mask = polygon_mask(PROP_POLYGONS[name]) & inside
                ring = mask & ~erode4(mask)
            else:
                ring = prop_outline(work_img, box) & inside
                mask = ring
            rings.append(ring)
            prop_stats[name] = {
                "mask": mask_source,
                "cells": int(mask.sum()),
                "outline_cells": int(ring.sum()),
            }
        lines = np.zeros_like(inside)
        for ring in rings:
            lines |= ring
        lines &= inside
    else:
        line_cells = block_reduce(strokes, 0.30) & inside
        line_cells = close_gaps(line_cells, rounds=1)
        line_cells = thin_lines(line_cells, rounds=1)
        line_cells = prune_line_dots(line_cells)
        if bridge > 0:
            line_cells = bridge_gaps(line_cells, max_len=bridge)
        line_cells = prune_short_lines(line_cells, min_line)
        floor = np.zeros_like(line_cells)
        floor[int(TARGET[1] * 0.55):, int(TARGET[0] * 0.08):int(TARGET[0] * 0.92)] = True
        line_cells = (line_cells & ~floor) | prune_short_lines(line_cells & floor, floor_min_line)
        lines = (line_cells | rings[0]) & inside
    idx[lines] = line_index

    # --- 5. export -------------------------------------------------------------------
    rgba = np.zeros((TARGET[1], TARGET[0], 4), dtype=np.uint8)
    pal = np.array(palette, dtype=np.uint8)
    rgba[..., :3] = pal[idx]
    rgba[..., 3] = np.where(inside, 255, 0)
    plate = Image.fromarray(rgba, "RGBA")
    plate.save(out_dir / "room_plate_720x405.png")
    plate.resize((TARGET[0] * 2, TARGET[1] * 2), Image.Resampling.NEAREST).save(out_dir / "room_plate_720x405_x2.png")
    plate.resize((TARGET[0] * 4, TARGET[1] * 4), Image.Resampling.NEAREST).save(out_dir / "room_plate_720x405_x4.png")

    used = sorted({tuple(int(v) for v in c) for c in pal[idx][inside]})
    island_len = [len(g) for g in islands(lines)]
    report = {
        "source": str(src),
        "mode": mode,
        "target": list(TARGET),
        "work": list(WORK),
        "palette": ["#%02x%02x%02x" % c for c in palette],
        "body_clusters": pal_meta["body_clusters"],
        "amber": pal_meta["amber"],
        "purple": pal_meta["purple"],
        "line_color": "#%02x%02x%02x" % LINE,
        "used_count": len(used),
        "line_cells": int(lines.sum()),
        "line_islands": len(island_len),
        "alpha_inside_ratio": round(float(inside.mean()), 4),
        "props": prop_stats,
        "params": {
            "flood_thresh": flood_thresh, "prop_thresh": prop_thresh, "min_area": min_area,
            "mode_passes": mode_passes, "blur": blur, "ratio": ratio, "ceiling": ceiling,
            "min_line": min_line, "floor_min_line": floor_min_line, "bridge": bridge,
        },
    }
    (out_dir / "plate_report.json").write_text(json.dumps(report, indent=1), encoding="utf-8")
    return report


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("source")
    ap.add_argument("out_dir")
    ap.add_argument("--mode", default="props", choices=("props", "lines"))
    args = ap.parse_args()
    print(json.dumps(build(Path(args.source), Path(args.out_dir), mode=args.mode), indent=1))
