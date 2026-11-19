"""Offline balance report: relic inventory plus the luck -> rarity weight curve.

Reads the authored data in data_config/ and mirrors:
  ShopOfferGenerator.get_shop_rarity_weights() / _threshold_ramp()
No gameplay code reads this file; it only writes artifacts/reports/relic_balance/.
"""
import csv
import json
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(".")
OUT = ROOT / "artifacts/reports/relic_balance"
RELICS = json.loads((ROOT / "data_config/relics.json").read_text(encoding="utf-8"))

RARITIES = ["common", "uncommon", "rare", "epic", "mythic", "legendary"]
LUCK_DIFFICULTY_SCALE = 1.5
LUCK_RARITY_CEILING_SCALE = 0.75
RARITY_LUCK_REQUIREMENTS = {"common": 0, "uncommon": 0, "rare": 0, "epic": 40, "mythic": 150, "legendary": 350}
RARITY_LABELS = {
    "common": "普通",
    "uncommon": "罕见",
    "rare": "稀有",
    "epic": "史诗",
    "mythic": "神话",
    "legendary": "传说",
}
BASE_PRICE = 15
PRICE_STEP = 5

BG = (19, 26, 30)
PANEL = (24, 34, 40)
GRID = (38, 52, 60)
AXIS = (118, 140, 152)
TEXT = (216, 234, 244)
DIM = (138, 160, 172)
SERIES = {
    "common": (150, 160, 168),
    "uncommon": (127, 212, 140),
    "rare": (127, 190, 240),
    "epic": (186, 143, 240),
    "mythic": (242, 130, 200),
    "legendary": (242, 190, 77),
}
HIGH = (242, 179, 77)
HIGHER = (239, 123, 123)

FONT_PATH = None
for candidate in (r"C:\Windows\Fonts\msyh.ttc", r"C:\Windows\Fonts\simhei.ttf"):
    if Path(candidate).is_file():
        FONT_PATH = candidate
        break


def font(size):
    if FONT_PATH:
        return ImageFont.truetype(FONT_PATH, size)
    return ImageFont.load_default()


def roundi(value):
    return int(math.floor(value + 0.5))


def ramp(luck, start, duration, power):
    if luck <= start:
        return 0.0
    if duration <= 0.0 or luck >= start + duration:
        return 1.0
    return ((luck - start) / duration) ** max(power, 0.01)


def rarity_weights(luck, scale=LUCK_DIFFICULTY_SCALE, ceiling=LUCK_RARITY_CEILING_SCALE):
    safe = max(0.0, float(luck)) / scale
    uncommon = 17.0 + (15.0 * ceiling - 17.0) * ramp(safe, 0.0, 240.0, 1.0)
    rare = 5.0 + (30.0 * ceiling - 5.0) * ramp(safe, 0.0, 240.0, 0.8)
    epic = 25.0 * ceiling * ramp(safe, 40.0, 260.0, 1.15)
    mythic = 15.0 * ceiling * ramp(safe, 150.0, 220.0, 1.4)
    legendary = 5.0 * ceiling * ramp(safe, 350.0, 180.0, 2.1)
    weights = {
        "uncommon": roundi(uncommon * 100.0),
        "rare": roundi(rare * 100.0),
        "epic": roundi(epic * 100.0),
        "mythic": roundi(mythic * 100.0),
        "legendary": roundi(legendary * 100.0),
    }
    weights["common"] = max(0, 10000 - sum(weights.values()))
    return {key: weights[key] / 100.0 for key in RARITIES}


def price(relic):
    index = RARITIES.index(str(relic.get("rarity", "common")))
    return BASE_PRICE + index * PRICE_STEP


SHIELD_REFERENCE = 0.5
SHIELD_STEP = 0.25
SHIELD_DECAY_PERCENT = 15
SHIELD_FLOOR_PERCENT = 10


def shield_supply_percent(current):
    """Mirrors ShopOfferGenerator._resolve_soft_gate_percent for shield_regen."""
    value = max(0.0, float(current))
    if value <= SHIELD_REFERENCE:
        return 100
    steps = max(0, int(math.floor((value - SHIELD_REFERENCE) / SHIELD_STEP)))
    return max(SHIELD_FLOOR_PERCENT, 100 - steps * SHIELD_DECAY_PERCENT)


def stat_deltas(relic):
    deltas = {}
    for effect in relic.get("effects", []) or []:
        stat_id = str(effect.get("stat", "")).strip()
        if stat_id:
            deltas[stat_id] = deltas.get(stat_id, 0.0) + float(effect.get("value", 0))
    return deltas


class Panel:
    def __init__(self, card, x_range, y_range, gutters=(76, 84, 24, 64)):
        self.card = card
        self.x0, self.x1 = x_range
        self.y0, self.y1 = y_range
        left, top, right, bottom = card
        gl, gt, gr, gb = gutters
        self.box = (left + gl, top + gt, right - gr, bottom - gb)

    def px(self, x):
        left, _, right, _ = self.box
        return left + (x - self.x0) / (self.x1 - self.x0) * (right - left)

    def py(self, y):
        _, top, _, bottom = self.box
        return bottom - (y - self.y0) / (self.y1 - self.y0) * (bottom - top)

    def point(self, x, y):
        return (self.px(x), self.py(y))


def draw_panel(draw, panel, title, subtitle, x_ticks, y_ticks, x_fmt, y_fmt, x_title):
    left, top, right, bottom = panel.box
    draw.rounded_rectangle(panel.card, radius=6, fill=PANEL)
    for value in y_ticks:
        y = panel.py(value)
        draw.line([left, y, right, y], fill=GRID)
        label = y_fmt(value)
        width = draw.textlength(label, font=font(15))
        draw.text((left - 10 - width, y - 10), label, font=font(15), fill=DIM)
    for value in x_ticks:
        x = panel.px(value)
        draw.line([x, top, x, bottom], fill=GRID)
        label = x_fmt(value)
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


def marker(draw, panel, x, y, color, label, dx=10, dy=-24):
    px, py = panel.point(x, y)
    draw.ellipse([px - 5, py - 5, px + 5, py + 5], fill=color)
    draw.ellipse([px - 2, py - 2, px + 2, py + 2], fill=BG)
    draw.text((px + dx, py + dy), label, font=font(15), fill=TEXT)


def write_inventory():
    OUT.mkdir(parents=True, exist_ok=True)
    ordered = sorted(RELICS, key=lambda r: (RARITIES.index(str(r.get("rarity", "common"))),
                                            str(r.get("id", ""))))
    rows = []
    for relic in ordered:
        deltas = stat_deltas(relic)
        shield_stats = {key: value for key, value in deltas.items() if key in ("shield", "shield_regen")}
        rows.append({
            "id": relic.get("id", ""),
            "name": relic.get("display_name", ""),
            "rarity": relic.get("rarity", "common"),
            "price": price(relic),
            "max_stack": int(relic.get("max_stack", 0)),
            "description": relic.get("description", ""),
            "tags": ",".join(relic.get("tags", []) or []),
            "shield_touch": ";".join("%s=%+g" % (key, value) for key, value in sorted(shield_stats.items())),
            "stat_gate": "stat_gate" in (relic.get("tags", []) or []),
        })

    with (OUT / "relics.csv").open("w", encoding="utf-8", newline="\n") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(rows[0].keys()))
        writer.writeheader()
        writer.writerows(rows)

    lines = []
    lines.append("# 遗物清单与幸运权重")
    lines.append("")
    lines.append("数据源：`data_config/relics.json`、`scripts/ui/shop_offer_generator.gd`。"
                 "本文件由 `scripts/tools/build_relic_balance_report.py` 生成。")
    lines.append("")
    counts = {rarity: sum(1 for r in rows if r["rarity"] == rarity) for rarity in RARITIES}
    lines.append("## 总览")
    lines.append("")
    lines.append("| 稀有度 | 数量 | 基础价 | 重量份额（luck 0 / 530+） |")
    lines.append("|---|---:|---:|---|")
    low = rarity_weights(0)
    high = rarity_weights(795)
    for rarity in RARITIES:
        lines.append("| %s (%s) | %d | %d | %.2f%% / %.2f%% |" % (
            RARITY_LABELS[rarity], rarity, counts[rarity], BASE_PRICE + RARITIES.index(rarity) * PRICE_STEP,
            low[rarity], high[rarity]))
    lines.append("| **合计** | **%d** | | 100%% / 100%% |" % len(rows))
    lines.append("")
    stackable = sum(1 for r in rows if r["max_stack"] == 0)
    lines.append("可无限叠加（`max_stack = 0`）：%d 件；其余 %d 件有叠加上限。"
                 "带 `stat_gate` 平衡标签：%d 件。" % (
                     stackable, len(rows) - stackable, sum(1 for r in rows if r["stat_gate"])))
    lines.append("")
    lines.append("## 每秒护盾 / 护盾相关")
    lines.append("")
    lines.append("| 稀有度 | 名称 | 基础价 | 叠加 | 护盾改动 | 说明 |")
    lines.append("|---|---|---:|---|---|---|")
    for row in rows:
        if "shield" in row["shield_touch"]:
            lines.append("| %s | %s | %d | %s | %s | %s |" % (
                RARITY_LABELS[row["rarity"]], row["name"], row["price"],
                "可叠加" if row["max_stack"] == 0 else str(row["max_stack"]),
                row["shield_touch"], row["description"]))
    lines.append("")
    lines.append("## 每秒护盾的供给软上限（已实现）")
    lines.append("")
    lines.append("`shield_regen` 本身没有数值上限，压的是**刷新权重**：`ShopOfferGenerator.SOFT_STAT_GATE_RULES`")
    lines.append("里的 `shield_regen` 规则配合两件遗物的 `stat_gate` 标签，当前每秒护盾越高，")
    lines.append("这两件遗物出现在商店候选里的权重越低（每档 -%d%%，10%% 触底）。" % SHIELD_DECAY_PERCENT)
    lines.append("")
    lines.append("| 当前每秒护盾 | 候选权重 | 等效说明 |")
    lines.append("|---:|---:|---|")
    for value in (0.0, 0.2, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0):
        percent = shield_supply_percent(value)
        copies = "首次/单件" if value <= SHIELD_REFERENCE else "约 %.1f 件触手或 %.0f 张结晶" % (
            value / 0.5, value / 0.2)
        lines.append("| %.2f/s | %d%% | %s |" % (value, percent, copies))
    lines.append("")
    lines.append("## 幸运曲线（难度 ×1.5，封顶 ×0.75）")
    lines.append("")
    lines.append("`ShopOfferGenerator.LUCK_DIFFICULTY_SCALE = 1.5`：权重按 `幸运 / 1.5` 取样，")
    lines.append("解锁需求同倍数放大，因此同一幸运值下高稀有度权重更低，满档点从 530 推到 795。")
    lines.append("`LUCK_RARITY_CEILING_SCALE = 0.75`：曲线走完后的满档权重再乘 0.75，")
    lines.append("差额全部回到普通；0 幸运的基值（罕见 17 / 稀有 5）保持不变。")
    lines.append("")
    lines.append("| 稀有度 | 解锁幸运（旧 → 新） | 满档幸运（旧 → 新） | 满档权重（旧 → 新） |")
    lines.append("|---|---:|---:|---:|")
    for rarity, old_start, old_duration, old_top in (("epic", 40, 260, 25.0),
                                                     ("mythic", 150, 220, 15.0),
                                                     ("legendary", 350, 180, 5.0)):
        lines.append("| %s | %d → %d | %d → %d | %.1f%% → %.2f%% |" % (
            RARITY_LABELS[rarity], old_start, int(round(old_start * LUCK_DIFFICULTY_SCALE)),
            old_start + old_duration,
            int(round((old_start + old_duration) * LUCK_DIFFICULTY_SCALE)),
            old_top, rarity_weights(1200)[rarity]))
    lines.append("| 稀有 | 0 → 0 | 240 → 360 | 30.0%% → %.2f%% |" % rarity_weights(1200)["rare"])
    lines.append("| 罕见 | 0 → 0 | 240 → 360 | 15.0%% → %.2f%% |" % rarity_weights(1200)["uncommon"])
    lines.append("| 普通（余量） | — | — | %.1f%% → %.2f%% |" % (
        100.0 - 15.0 - 30.0 - 25.0 - 15.0 - 5.0, rarity_weights(1200)["common"]))
    lines.append("")
    lines.append("| 幸运 | 史诗+（旧 → 新） | 传说（旧 → 新） | 3 张卡至少一张史诗+（新） |")
    lines.append("|---:|---:|---:|---:|")
    for luck in (60, 90, 150, 225, 282, 350, 450, 525, 600, 700, 795):
        new = rarity_weights(luck)
        old = rarity_weights(luck, 1.0, 1.0)
        new_epic = sum(new[r] for r in RARITIES[3:])
        old_epic = sum(old[r] for r in RARITIES[3:])
        chance = (1.0 - (1.0 - new_epic / 100.0) ** 3) * 100.0
        lines.append("| %d | %.1f%% → %.1f%% | %.1f%% → %.1f%% | %.0f%% |" % (
            luck, old_epic, new_epic, old["legendary"], new["legendary"], chance))
    lines.append("")
    lines.append("## 全量清单")
    lines.append("")
    for rarity in RARITIES:
        group = [row for row in rows if row["rarity"] == rarity]
        if not group:
            continue
        lines.append("### %s · %d 件 · 基础价 %d" % (RARITY_LABELS[rarity], len(group),
                                                    BASE_PRICE + RARITIES.index(rarity) * PRICE_STEP))
        lines.append("")
        lines.append("| 名称 | ID | 叠加 | 效果 | 标签 |")
        lines.append("|---|---|---|---|---|")
        for row in group:
            stack = "∞" if row["max_stack"] == 0 else str(row["max_stack"])
            lines.append("| %s | `%s` | %s | %s | %s |" % (
                row["name"], row["id"], stack,
                row["description"].replace("|", "\\|"), row["tags"]))
        lines.append("")
    (OUT / "relic_inventory.md").write_text("\n".join(lines), encoding="utf-8", newline="\n")
    print("inventory", len(rows))


def write_luck_curve():
    luck_values = list(range(0, 1201))
    series = {rarity: [rarity_weights(luck)[rarity] for luck in luck_values] for rarity in RARITIES}
    previous = {rarity: [rarity_weights(luck, 1.0, 1.0)[rarity] for luck in luck_values] for rarity in RARITIES}
    with (OUT / "luck_rarity_weights.csv").open("w", encoding="utf-8", newline="\n") as handle:
        writer = csv.writer(handle)
        writer.writerow(["luck"] + RARITIES + ["at_least_rare", "at_least_epic",
                                              "previous_epic", "previous_at_least_epic"])
        for index, luck in enumerate(luck_values):
            row = [luck] + [round(series[rarity][index], 2) for rarity in RARITIES]
            row.append(round(sum(series[r][index] for r in RARITIES[2:]), 2))
            row.append(round(sum(series[r][index] for r in RARITIES[3:]), 2))
            row.append(round(previous["epic"][index], 2))
            row.append(round(sum(previous[r][index] for r in RARITIES[3:]), 2))
            writer.writerow(row)

    image = Image.new("RGB", (1640, 780), BG)
    draw = ImageDraw.Draw(image)
    draw.text((24, 12), "幸运 → 商店稀有度权重（难度 ×1.5，封顶 ×0.75，满档 795）",
              font=font(17), fill=DIM)

    left_card = (24, 46, 806, 756)
    right_card = (832, 46, 1616, 756)
    panel = Panel(left_card, (0, 1200), (0, 80))
    draw_panel(draw, panel, "各稀有度权重",
               "0 幸运：普通 78% / 罕见 17% / 稀有 5%；795 满档：普通 32.5% / 稀有+ 56.3%",
               [0, 200, 400, 600, 800, 1000, 1200], [0, 20, 40, 60, 80],
               lambda v: "%d" % v, lambda v: "%d%%" % v, "幸运")
    for luck in (60, 225, 525):
        x = panel.px(luck)
        for y in range(int(panel.box[1]), int(panel.box[3]), 12):
            draw.line([x, y, x, y + 6], fill=(90, 110, 120))
    for rarity in RARITIES:
        polyline(draw, panel, list(zip(luck_values, previous[rarity])), (74, 88, 96),
                 1 if rarity in ("epic", "mythic", "legendary") else 1)
    for rarity in RARITIES:
        polyline(draw, panel, list(zip(luck_values, series[rarity])), SERIES[rarity],
                 3 if rarity in ("rare", "epic") else 2)
    legend_x = panel.px(760)
    legend_y = panel.py(78)
    for index, rarity in enumerate(RARITIES):
        y = legend_y + index * 22
        draw.line([legend_x, y + 9, legend_x + 20, y + 9], fill=SERIES[rarity], width=4)
        draw.text((legend_x + 28, y), "%s %.1f%%" % (RARITY_LABELS[rarity], rarity_weights(1200)[rarity]),
                  font=font(15), fill=DIM)
    draw.text((panel.px(66), panel.py(37)), "60：史诗解锁", font=font(15), fill=DIM)
    draw.text((panel.px(245), panel.py(37)), "225：神话解锁", font=font(15), fill=DIM)
    draw.text((panel.px(556), panel.py(37)), "525：传说解锁", font=font(15), fill=DIM)
    marker(draw, panel, 795, rarity_weights(795)["legendary"], SERIES["legendary"],
           "795 后不再变化", 10, -22)
    draw.text((panel.px(620), panel.py(50)), "灰线 = 旧的 1.0 倍难度", font=font(15), fill=(120, 136, 146))

    panel = Panel(right_card, (0, 1200), (0, 100))
    draw_panel(draw, panel, "高稀有度合计概率",
               "稀有及以上 / 史诗及以上随幸运增长；795 满档为 56% / 34%",
               [0, 200, 400, 600, 800, 1000, 1200], [0, 20, 40, 60, 80, 100],
               lambda v: "%d" % v, lambda v: "%d%%" % v, "幸运")
    at_least_rare = [sum(series[r][i] for r in RARITIES[2:]) for i in range(len(luck_values))]
    at_least_epic = [sum(series[r][i] for r in RARITIES[3:]) for i in range(len(luck_values))]
    previous_epic = [sum(previous[r][i] for r in RARITIES[3:]) for i in range(len(luck_values))]
    polyline(draw, panel, list(zip(luck_values, previous_epic)), (74, 88, 96), 2)
    polyline(draw, panel, list(zip(luck_values, at_least_rare)), HIGH, 3)
    polyline(draw, panel, list(zip(luck_values, at_least_epic)), HIGHER, 3)
    legend_x = panel.box[0] + 24
    legend_y = panel.box[1] + 8
    draw.line([legend_x, legend_y + 9, legend_x + 20, legend_y + 9], fill=HIGH, width=4)
    draw.text((legend_x + 28, legend_y), "稀有及以上 %.0f%%" % at_least_rare[-1], font=font(15), fill=DIM)
    draw.line([legend_x, legend_y + 31, legend_x + 20, legend_y + 31], fill=HIGHER, width=4)
    draw.text((legend_x + 28, legend_y + 22), "史诗及以上 %.0f%%" % at_least_epic[-1], font=font(15), fill=DIM)
    draw.line([legend_x, legend_y + 53, legend_x + 20, legend_y + 53], fill=(74, 88, 96), width=2)
    draw.text((legend_x + 28, legend_y + 44), "旧曲线（史诗及以上）", font=font(15), fill=DIM)
    for luck, dy in ((90, -26), (282, 12), (538, 14)):
        marker(draw, panel, luck, sum(rarity_weights(luck)[r] for r in RARITIES[3:]), HIGHER,
               "%d 幸运：史诗+ %.0f%%" % (luck, sum(rarity_weights(luck)[r] for r in RARITIES[3:])), 10, dy)
    path = OUT / "luck_rarity_weights.png"
    image.save(path)
    print("chart", path, image.size)


def main():
    write_inventory()
    write_luck_curve()
    print("luck | new: uncommon rare epic mythic legend | rare+ epic+ | old epic+")
    for luck in (0, 60, 90, 150, 225, 282, 350, 450, 525, 538, 600, 700, 795):
        weights = rarity_weights(luck)
        old_epic = sum(rarity_weights(luck, 1.0, 1.0)[r] for r in RARITIES[3:])
        epic_plus = sum(weights[r] for r in RARITIES[3:]) / 100.0
        legendary = weights["legendary"] / 100.0
        print("luck %4d | %5.1f %5.1f %5.1f %5.1f %5.1f | rare+ %5.1f epic+ %5.1f | old epic+ %5.1f | 3 cards epic+ %5.1f%% legend %4.1f%%" % (
            luck, weights["uncommon"], weights["rare"], weights["epic"], weights["mythic"], weights["legendary"],
            sum(weights[r] for r in RARITIES[2:]), sum(weights[r] for r in RARITIES[3:]), old_epic,
            (1.0 - (1.0 - epic_plus) ** 3) * 100.0, (1.0 - (1.0 - legendary) ** 3) * 100.0))


if __name__ == "__main__":
    main()
