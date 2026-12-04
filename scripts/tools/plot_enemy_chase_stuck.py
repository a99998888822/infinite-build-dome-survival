"""Plot chasing-enemy traces from the enemy_chase_stuck_repro log.

Each trial in the log carries the nearby obstacle footprints, sampled positions
and (for a pinned enemy) the last twelve physics frames. This draws one panel
per requested trial: the real footprints, the route keep-out rectangle, the
walked path and the player, so a pin is visible without running the game.

Usage:
    python scripts/tools/plot_enemy_chase_stuck.py --log <log> --out <png>
        --trials sweep_lane0,sweep_lane70
"""
import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

BACKGROUND = (250, 249, 246)
GRID = (226, 224, 218)
FOOTPRINT = (120, 108, 92)
KEEPOUT = (196, 138, 96)
PATH = (36, 96, 158)
SAMPLE = (36, 96, 158)
PLAYER = (28, 132, 90)
PIN = (188, 40, 44)
TEXT = (38, 36, 32)

# BattleTerrainObstacle._routing_bounds_for for the grub capsule (60x26.4 body
# bounds + 8 px). The keep-out is the rectangle the route steers around.
KEEPOUT_X = 37.4
KEEPOUT_Y = 22.4


def parse_pair(text):
    left, right = text.split(",")
    return float(left), float(right)


def load_trials(path):
    trials = {}
    for line in Path(path).read_text(encoding="utf-8", errors="replace").splitlines():
        if line.startswith("TRIAL "):
            record = json.loads(line[len("TRIAL "):])
            trials[record.get("trial", "")] = record
    return trials


def footprint(record):
    for entry in record.get("field", []):
        center, size = entry.split("@")
        yield parse_pair(center), parse_pair(size)


def trace(record):
    points = []
    for entry in record.get("trace", []):
        _, position = entry.split(":")
        coordinates, _ = position.split("@")
        points.append(parse_pair(coordinates))
    return points


def draw_panel(image, record, box, title, scale):
    draw = ImageDraw.Draw(image)
    font = ImageFont.load_default()
    left, top, width, height = box
    origin_x = left + width * 0.5
    origin_y = top + height * 0.55

    def project(point):
        return (origin_x + point[0] * scale, origin_y + point[1] * scale)

    for step in range(0, width, int(50 * scale)):
        draw.line([(left + step, top), (left + step, top + height)], fill=GRID)
    for step in range(0, height, int(50 * scale)):
        draw.line([(left, top + step), (left + width, top + step)], fill=GRID)

    for center, size in footprint(record):
        x0 = center[0] - size[0] * 0.5
        y0 = center[1] - size[1] * 0.5
        keep = [project((x0 - KEEPOUT_X, y0 - KEEPOUT_Y)), project((x0 + size[0] + KEEPOUT_X,
                                                                    y0 + size[1] + KEEPOUT_Y))]
        draw.rectangle([keep[0], keep[1]], outline=KEEPOUT, width=1)
        body = [project((x0, y0)), project((x0 + size[0], y0 + size[1]))]
        draw.rectangle([body[0], body[1]], fill=FOOTPRINT, outline=FOOTPRINT)

    points = trace(record)
    if len(points) > 1:
        draw.line([project(point) for point in points], fill=PATH, width=2, joint="curve")
    for point in points:
        spot = project(point)
        draw.ellipse([spot[0] - 2, spot[1] - 2, spot[0] + 2, spot[1] + 2], fill=SAMPLE)

    player_at = parse_pair(record.get("player_at", "0,0"))
    player = project(player_at)
    draw.ellipse([player[0] - 6, player[1] - 6, player[0] + 6, player[1] + 6], fill=PLAYER)
    draw.text((player[0] + 9, player[1] - 5), "player", fill=PLAYER, font=font)

    enemy_at = parse_pair(record.get("enemy_at", "0,0"))
    start = project(enemy_at)
    draw.text((start[0] - 4, start[1] - 14), "spawn", fill=TEXT, font=font)

    end = project(parse_pair(record.get("end_at", "0,0")))
    draw.line([(end[0] - 6, end[1] - 6), (end[0] + 6, end[1] + 6)], fill=PIN, width=2)
    draw.line([(end[0] - 6, end[1] + 6), (end[0] + 6, end[1] - 6)], fill=PIN, width=2)
    draw.text((end[0] + 9, end[1] + 2), "enemy stop", fill=PIN, font=font)

    draw.text((left + 8, top + 6), title, fill=TEXT, font=font)
    if record.get("stuck"):
        verdict = "PINNED %.0f px away" % record["end_distance"]
        colour = PIN
    elif record.get("reached"):
        verdict = "REACHED the player"
        colour = PLAYER
    else:
        verdict = "still closing (tick limit), %.0f px away" % record["end_distance"]
        colour = PATH
    draw.text((left + 8, top + 20), "%s   net %.1f px / path %.1f px in the last 2.5 s" % (
        verdict, record.get("tail_net", 0.0), record.get("tail_path", 0.0)), fill=colour, font=font)
    draw.rectangle([left, top, left + width, top + height], outline=GRID)
    return font


def draw_flicker(image, record, box, font):
    """Magnified view of the last twelve physics frames inside the pin."""
    flicker = record.get("flicker") or []
    if len(flicker) < 2:
        return
    draw = ImageDraw.Draw(image)
    left, top, width, height = box
    draw.text((left + 8, top + 6), "last 12 physics frames (1 px grid)", fill=TEXT, font=font)
    plot_top = top + 24
    plot_height = height - 30
    xs = [int(entry.split(" v=")[0].split(",")[0]) for entry in flicker]
    ys = [int(entry.split(" v=")[0].split(",")[1]) for entry in flicker]
    span = max(max(xs) - min(xs), max(ys) - min(ys), 1)
    scale = min(plot_height / (span + 1), 64.0)
    origin_x = left + width * 0.5
    origin_y = plot_top + plot_height * 0.5

    def project(point):
        return (origin_x + (point[0] - (min(xs) + max(xs)) * 0.5) * scale,
                origin_y + (point[1] - (min(ys) + max(ys)) * 0.5) * scale)

    alpha = 0
    for index, entry in enumerate(flicker):
        position, velocity = entry.split(" v=")
        x_text, y_text = position.split(",")
        vx_text, vy_text = velocity.split(",")
        vx_text = vx_text.split(" esc=")[0]
        alpha = max(alpha, abs(int(vx_text)))
        point = project((int(x_text), int(y_text)))
        if index % 2 == 0:
            draw.line([(point[0], point[1] - 10), (point[0], point[1] + 10)], fill=GRID)
            offset = -24 if index % 4 == 0 else -13
            draw.text((point[0] - 3, point[1] + offset), str(index), fill=TEXT, font=font)
        draw.ellipse([point[0] - 3, point[1] - 3, point[0] + 3, point[1] + 3],
                     fill=(36, 96, 158, 255))
        tip = (point[0] + int(vx_text) * 0.9, point[1])
        draw.line([point, tip], fill=PIN, width=1)
    draw.text((left + 8, top + height - 14),
              "arrows = velocity x (max %d px/s); the enemy never leaves this box" % alpha,
              fill=TEXT, font=font)
    draw.rectangle([left, top, left + width, top + height], outline=GRID)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--log", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--trials", required=True,
                        help="comma separated trial names, first one pinned, second one passing")
    parsed = parser.parse_args()
    trials = load_trials(parsed.log)
    names = [name for name in parsed.trials.split(",") if name]
    missing = [name for name in names if name not in trials]
    if missing:
        parser.error("trials not in log: %s (have %s)" % (missing, sorted(trials)))

    width, height = 1180, 700
    image = Image.new("RGB", (width, height), BACKGROUND)
    font = ImageFont.load_default()
    ImageDraw.Draw(image).text((16, 10), "Chasing enemy vs production battle obstacles - %s" %
                               parsed.log.name, fill=TEXT, font=font)
    panel_width = (width - 36) // 2
    for index, name in enumerate(names[:2]):
        draw_panel(image, trials[name], (12 + index * (panel_width + 12), 30, panel_width, 460),
                   name, 0.85)
    pinned = [name for name in names[:2] if trials[name].get("stuck")]
    if pinned:
        draw_flicker(image, trials[pinned[0]], (12, 500, width - 24, 188), font)
    parsed.out.parent.mkdir(parents=True, exist_ok=True)
    image.save(parsed.out)
    print("wrote", parsed.out)


if __name__ == "__main__":
    main()
