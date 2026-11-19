"""Draw the armor and attack-speed formulas from scripts/data/stat_definitions.gd.

Formulas (constants copied from the game, not re-derived):
  damage_taken_percent = clamp(100 * 300 / (300 + armor), 5, 1000)   # int-rounded in game
  effective_points     = 100 * log2(1 + attack_speed / 100)  (attack_speed > 0)
                       = attack_speed                       (otherwise, min -90)
  interval_multiplier  = 1 / max(1 + effective_points / 300, 0.1)
  interval_seconds     = max(base_interval * interval_multiplier, 0.05)

Offline documentation tool. No gameplay code reads this file.
"""
import csv
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ARMOR_K = 300.0
ATTACK_SPEED_SCALE = 300.0
TAKEN_FLOOR = 5.0
TAKEN_CAP = 1000.0
MIN_INTERVAL = 0.05

OUT_DIR = Path("artifacts/reports/stat_curves")
CANVAS = (1640, 1120)
MARGIN = 20
GAP_X = 14
GAP_Y = 14

BG = (19, 26, 30)
PANEL = (24, 34, 40)
GRID = (38, 52, 60)
AXIS = (118, 140, 152)
TEXT = (216, 234, 244)
DIM = (138, 160, 172)
CYAN = (127, 212, 240)
MINT = (143, 224, 184)
AMBER = (242, 179, 77)
RED = (239, 123, 123)

FONT_PATH = None
for candidate in (r"C:\Windows\Fonts\msyh.ttc", r"C:\Windows\Fonts\simhei.ttf"):
    if Path(candidate).is_file():
        FONT_PATH = candidate
        break


def font(size: int) -> ImageFont.FreeTypeFont:
    if FONT_PATH:
        return ImageFont.truetype(FONT_PATH, size)
    return ImageFont.load_default()


def round_half_up(value: float) -> int:
    # Godot's roundi() rounds half away from zero; every value here is positive.
    return int(math.floor(value + 0.5))


def damage_taken(armor: float) -> float:
    denominator = ARMOR_K + armor
    if denominator <= 0.0:
        return TAKEN_CAP
    return min(max(ARMOR_K / denominator * 100.0, TAKEN_FLOOR), TAKEN_CAP)


def actual_taken(armor: float) -> int:
    return round_half_up(damage_taken(armor))


def effective_points(attack_speed: float) -> float:
    if attack_speed > 0.0:
        return 100.0 * math.log(1.0 + attack_speed / 100.0) / math.log(2.0)
    return attack_speed


def interval_multiplier(attack_speed: float) -> float:
    return 1.0 / max(1.0 + effective_points(attack_speed) / ATTACK_SPEED_SCALE, 0.1)


class Panel:
    """Outer card plus the inner plot rectangle."""

    def __init__(self, card, x_range, y_range, gutters=(74, 84, 22, 62)):
        self.card = card
        self.x0, self.x1 = x_range
        self.y0, self.y1 = y_range
        left, top, right, bottom = card
        left_gutter, top_gutter, right_gutter, bottom_gutter = gutters
        self.box = (left + left_gutter, top + top_gutter, right - right_gutter, bottom - bottom_gutter)

    def px(self, x):
        left, _, right, _ = self.box
        return left + (x - self.x0) / (self.x1 - self.x0) * (right - left)

    def py(self, y):
        _, top, _, bottom = self.box
        return bottom - (y - self.y0) / (self.y1 - self.y0) * (bottom - top)

    def point(self, x, y):
        return (self.px(x), self.py(y))


def draw_panel(draw, panel, title, subtitle, x_ticks, y_ticks, x_format, y_format, x_title):
    left, top, right, bottom = panel.box
    draw.rounded_rectangle(panel.card, radius=6, fill=PANEL)
    for value in y_ticks:
        y = panel.py(value)
        draw.line([left, y, right, y], fill=GRID)
        label = y_format(value)
        width = draw.textlength(label, font=font(15))
        draw.text((left - 10 - width, y - 10), label, font=font(15), fill=DIM)
    for value in x_ticks:
        x = panel.px(value)
        draw.line([x, top, x, bottom], fill=GRID)
        label = x_format(value)
        width = draw.textlength(label, font=font(15))
        draw.text((x - width / 2, bottom + 9), label, font=font(15), fill=DIM)
    draw.line([left, top, left, bottom], fill=AXIS, width=2)
    draw.line([left, bottom, right, bottom], fill=AXIS, width=2)
    draw.text((panel.card[0] + 14, panel.card[1] + 11), title, font=font(22), fill=TEXT)
    draw.text((panel.card[0] + 14, panel.card[1] + 42), subtitle, font=font(15), fill=DIM)
    width = draw.textlength(x_title, font=font(15))
    draw.text(((left + right) / 2 - width / 2, bottom + 32), x_title, font=font(15), fill=AXIS)


def polyline(draw, panel, points, color, width=3):
    pixels = [panel.point(x, y) for x, y in points]
    if len(pixels) > 1:
        draw.line(pixels, fill=color, width=width, joint="curve")


def marker(draw, panel, x, y, color, label, dx=12, dy=-26, anchor="left"):
    px, py = panel.point(x, y)
    draw.ellipse([px - 5, py - 5, px + 5, py + 5], fill=color)
    draw.ellipse([px - 2, py - 2, px + 2, py + 2], fill=BG)
    width = draw.textlength(label, font=font(15))
    tx = px + dx if anchor == "left" else px - width + dx
    draw.text((tx, py + dy), label, font=font(15), fill=TEXT)


def legend(draw, x, y, entries):
    for index, (color, label) in enumerate(entries):
        draw.line([x, y + index * 22 + 9, x + 22, y + index * 22 + 9], fill=color, width=4)
        draw.text((x + 30, y + index * 22), label, font=font(15), fill=DIM)


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    image = Image.new("RGB", CANVAS, BG)
    draw = ImageDraw.Draw(image)

    card_width = (CANVAS[0] - MARGIN * 2 - GAP_X) / 2
    card_height = (CANVAS[1] - MARGIN * 2 - GAP_Y - 26) / 2
    cards = []
    for row in range(2):
        for column in range(2):
            left = MARGIN + column * (card_width + GAP_X)
            top = MARGIN + 26 + row * (card_height + GAP_Y)
            cards.append((left, top, left + card_width, top + card_height))

    # 1. armor -> damage reduction / damage taken
    panel = Panel(cards[0], (0, 6000), (0, 100))
    draw_panel(draw, panel, "护甲 → 减伤",
               "受伤% = 300 / (300 + 护甲)，取整后夹在 5%~1000%",
               [0, 1000, 2000, 3000, 4000, 5000, 6000], [0, 20, 40, 60, 80, 100],
               lambda v: "%d" % v, lambda v: "%d%%" % v, "护甲")
    polyline(draw, panel, [(a, 100 - actual_taken(a)) for a in range(0, 6001, 5)], CYAN)
    polyline(draw, panel, [(a, actual_taken(a)) for a in range(0, 6001, 5)], RED, 2)
    legend(draw, panel.box[0] + 26, panel.box[1] + 6,
           [(CYAN, "减免比例"), (RED, "实际受伤%")])
    draw.text((panel.px(3260), panel.py(90.5)), "减伤上限 95%（5155 点起）", font=font(16), fill=CYAN)
    for armor in (100, 300, 900):
        marker(draw, panel, armor, 100 - actual_taken(armor), CYAN,
               "%d → 减伤 %d%%" % (armor, 100 - actual_taken(armor)), 14, -24)

    # 2. armor -> effective health multiplier
    panel = Panel(cards[1], (0, 6000), (1, 21))
    draw_panel(draw, panel, "护甲 → 等效生命倍率",
               "等效生命 = 最大生命 × (300 + 护甲) / 300",
               [0, 1000, 2000, 3000, 4000, 5000, 6000], [1, 5, 10, 15, 20],
               lambda v: "%d" % v, lambda v: "%.0fx" % v, "护甲")
    polyline(draw, panel, [(a, (ARMOR_K + a) / ARMOR_K) for a in range(0, 5701, 5)], MINT)
    polyline(draw, panel, [(a, 20.0) for a in range(5700, 6001, 5)], MINT, 2)
    draw.text((panel.px(330), panel.py(17.6)), "正护甲线性：每 300 点 = 多扛一整条血",
              font=font(16), fill=MINT)
    draw.text((panel.px(4980), panel.py(16.6)), "5700 点封顶 20x", font=font(16), fill=MINT)
    for armor, dy in ((300, -26), (900, -26), (2700, 13)):
        marker(draw, panel, armor, (ARMOR_K + armor) / ARMOR_K, MINT,
               "%dx" % ((ARMOR_K + armor) / ARMOR_K), 12, dy)

    # 3. attack speed -> interval multiplier
    panel = Panel(cards[2], (0, 1200), (0.35, 1.0))
    draw_panel(draw, panel, "攻速 → 攻击间隔倍率",
               "倍率 = 1 / (1 + log2(1 + 攻速/100) / 3)",
               [0, 200, 400, 600, 800, 1000, 1200], [0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0],
               lambda v: "%d" % v, lambda v: "%.0f%%" % (v * 100), "攻速")
    polyline(draw, panel, [(s, interval_multiplier(s)) for s in range(0, 1201, 2)], AMBER)
    for speed in (100, 300, 700):
        marker(draw, panel, speed, interval_multiplier(speed), AMBER,
               "%d → %.0f%%" % (speed, interval_multiplier(speed) * 100), 12, -24)
    draw.text((panel.px(690), panel.py(0.395)), "对数收益：越堆越平缓", font=font(16), fill=AMBER)

    # 4. negative armor -> damage multiplier
    panel = Panel(cards[3], (-300, 0), (0, 1100))
    draw_panel(draw, panel, "负护甲 → 受伤倍率",
               "分母趋近 0，-270 起顶到 10 倍伤害",
               [-300, -250, -200, -150, -100, -50, 0], [0, 200, 400, 600, 800, 1000],
               lambda v: "%d" % v, lambda v: "%.0f%%" % v, "护甲")
    polyline(draw, panel, [(a, actual_taken(a)) for a in range(-269, 1, 1)], RED)
    for armor in (-50, -100, -150, -200):
        marker(draw, panel, armor, actual_taken(armor), RED,
               "%d → %.0f%%" % (armor, actual_taken(armor)), 12, -24)
    draw.text((panel.px(-262), panel.py(1035)), "-270 及以下：1000%（10 倍伤害）",
              font=font(16), fill=RED)

    draw.text((MARGIN, 12), "护甲 / 攻速 公式 · 数据源 scripts/data/stat_definitions.gd",
              font=font(17), fill=DIM)
    path = OUT_DIR / "stat_curves.png"
    image.save(path)

    with (OUT_DIR / "armor_curve.csv").open("w", encoding="utf-8", newline="\n") as handle:
        writer = csv.writer(handle)
        writer.writerow(["armor", "damage_taken_percent", "damage_reduction_percent", "effective_hp_multiplier"])
        for armor in range(-300, 6001):
            taken = actual_taken(armor)
            writer.writerow([armor, taken, 100 - taken, round(100.0 / taken, 6)])
    with (OUT_DIR / "attack_speed_curve.csv").open("w", encoding="utf-8", newline="\n") as handle:
        writer = csv.writer(handle)
        writer.writerow(["attack_speed", "effective_points", "interval_multiplier", "dps_multiplier",
                         "interval_at_1s_base"])
        for speed in list(range(-90, 0, 5)) + list(range(0, 1501, 5)):
            mult = interval_multiplier(speed)
            writer.writerow([speed, round(effective_points(speed), 4), round(mult, 6),
                             round(1.0 / mult, 6), round(max(mult, MIN_INTERVAL), 4)])

    print(path, image.size)


if __name__ == "__main__":
    main()
