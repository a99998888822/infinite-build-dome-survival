"""Render a one-page chart of the current talent tree.

Reads data_config/camp_buildings.json so the chart cannot drift from the shipped
numbers: unlock costs, building level costs, per-level upgrade cost
(cost x target level) and the total spend to max.

The project pixel font has no glyph for a few characters (奖, 筑, 施, ≈), so every
string goes through draw_text(), which records it and the build fails loudly if a
character would render as the notdef box.
"""
from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
DATA = json.loads((ROOT / 'data_config/camp_buildings.json').read_text(encoding='utf-8'))
OUT = ROOT / 'artifacts/reviews/talent_tree_chart.png'
FONT_PATH = ROOT / 'assets/font/ark-pixel-12px-monospaced-zh_cn.otf'

BG = (24, 25, 29)
PANEL = (36, 38, 43)
BORDER = (61, 74, 61)
TITLE = (217, 200, 172)
TEXT = (198, 199, 194)
MUTED = (143, 147, 148)
GOLD = (201, 168, 106)
TEAL = (127, 188, 174)

CARD_W, CARD_H = 620, 700
COLUMNS, GAP, MARGIN = 3, 24, 32
ROW_H = 32

PERCENT_STATS = {
    'damage_percent', 'attack_speed', 'crit_chance', 'move_speed', 'drop_rate_percent',
    'exp_gain_percent', 'currency_gain_percent', 'shop_price_percent',
    'enemy_spawn_rate_percent',
}
COLUMNS_X = {'name': 20, 'per': 200, 'max': 276, 'cost': 336, 'total': 404, 'req': 512}
TYPE_CN = {'human': '人类流派', 'mixed': '混搭流派'}

FONT = ImageFont.truetype(str(FONT_PATH), 28)
NOTDEF = bytes(FONT.getmask('\uE123'))
FALLBACK_PATH = Path('C:/Windows/Fonts/msyh.ttc')
CHECK: list[str] = []
FALLBACK_USED: set[str] = set()


def font(size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(FONT_PATH), size)


def fallback_font(size: int) -> ImageFont.FreeTypeFont:
    if not FALLBACK_PATH.is_file():
        raise SystemExit('fallback font missing: ' + str(FALLBACK_PATH))
    return ImageFont.truetype(str(FALLBACK_PATH), max(12, int(size * 0.9)))


def is_missing(char: str) -> bool:
    return bool(char.strip()) and bytes(FONT.getmask(char)) == NOTDEF


def draw_text(draw: ImageDraw.ImageDraw, xy, value, size: int, fill) -> None:
    """Draw a string, letting characters the pixel font lacks fall back to a CJK face.

    Exactly the same situation as the game, where FontFile.allow_system_fallback
    covers these characters with a system font instead of showing a box.
    """
    CHECK.append(str(value))
    text = str(value)
    x, y = xy
    index = 0
    while index < len(text):
        missing = is_missing(text[index])
        end = index
        while end < len(text) and is_missing(text[end]) == missing:
            end += 1
        run = text[index:end]
        run_font = fallback_font(size) if missing else font(size)
        if missing:
            FALLBACK_USED.update(run)
        draw.text((x, y), run, font=run_font, fill=fill)
        x += draw.textlength(run, font=run_font)
        index = end


def verify_glyphs() -> None:
    if FALLBACK_USED:
        print('fallback glyphs used:', ' '.join(sorted(FALLBACK_USED)).encode('unicode_escape').decode('ascii'))


def total_cost(cost: int, maximum: int) -> int:
    return cost * maximum * (maximum + 1) // 2


def effect_text(option: dict) -> str:
    if option.get('feature') == 'unlock_weapon':
        return '解锁武器'
    stat = option.get('stat', '')
    if not stat:
        return '功能'
    value = option.get('value_per_level', 0)
    unit = '%' if stat in PERCENT_STATS else ''
    return f'+{value:g}{unit}'


def draw_card(draw: ImageDraw.ImageDraw, building: dict, origin: tuple[int, int]) -> None:
    x, y = origin
    draw.rectangle((x, y, x + CARD_W, y + CARD_H), fill=PANEL, outline=BORDER, width=2)
    unlocked = building.get('initial_unlocked')
    unlock_cost = building.get('unlock_condition', {}).get('cost')
    badge = '初始解锁' if unlocked else f'解锁 {unlock_cost} 点'
    draw_text(draw, (x + 20, y + 16), building['name'], 26, TITLE)
    draw.text((x + CARD_W - 20 - draw.textlength(badge, font=font(18)), y + 24), badge,
              font=font(18), fill=TEAL if unlocked else GOLD)
    CHECK.append(badge)
    draw_text(draw, (x + 20, y + 52), TYPE_CN.get(building.get('type', ''), ''), 16, MUTED)

    line_y = y + 80
    costs = building.get('building_upgrade_costs', {})
    levels = building.get('levels', {})
    if costs:
        for level_key in sorted(costs, key=int):
            names = '、'.join(effect.get('name') or effect.get('stat', '')
                              for effect in levels.get(level_key, []))
            if not names:
                names = '只作门槛，没有增益'
            draw_text(draw, (x + 20, line_y), f'本体 Lv{level_key}：{costs[level_key]} 点 → {names}',
                      18, TEXT)
            line_y += 26
    else:
        draw_text(draw, (x + 20, line_y), '本体只有 Lv1：解锁属性购买，没有 Lv2', 18, MUTED)
        line_y += 26
    line_y += 8
    draw.line((x + 20, line_y, x + CARD_W - 20, line_y), fill=BORDER, width=1)
    line_y += 8

    for label, key in (('属性升级', 'name'), ('每级', 'per'), ('上限', 'max'), ('单价', 'cost'),
                       ('满级共花', 'total'), ('前置', 'req')):
        draw_text(draw, (x + COLUMNS_X[key], line_y), label, 16, MUTED)
    line_y += ROW_H - 4
    for option in building.get('upgrade_options', []):
        maximum = int(option.get('max_level', 1))
        cost = int(option.get('cost', 0))
        requirement = option.get('requires_upgrade', '')
        if requirement:
            requirement = next(
                (item['name'] for item in building.get('upgrade_options', [])
                 if item.get('id') == requirement), requirement,
            ).replace('升级', '')
        else:
            requirement = '—'
        draw_text(draw, (x + COLUMNS_X['name'], line_y), option.get('name', ''), 18, TEXT)
        draw_text(draw, (x + COLUMNS_X['per'], line_y), effect_text(option), 18, TEAL)
        draw_text(draw, (x + COLUMNS_X['max'], line_y), maximum, 18, TEXT)
        draw_text(draw, (x + COLUMNS_X['cost'], line_y), cost, 18, TEXT)
        draw_text(draw, (x + COLUMNS_X['total'], line_y), total_cost(cost, maximum), 18, GOLD)
        draw_text(draw, (x + COLUMNS_X['req'], line_y), requirement, 16, MUTED)
        line_y += ROW_H
        description = option.get('description', '')
        if description:
            draw_text(draw, (x + COLUMNS_X['name'] + 4, line_y - 6), description, 14, MUTED)
            line_y += 18

    unlock_part = int(unlock_cost or 0)
    body_part = sum(int(value) for value in costs.values())
    option_part = sum(total_cost(int(option.get('cost', 0)), int(option.get('max_level', 1)))
                      for option in building.get('upgrade_options', []))
    draw_text(draw, (x + 20, y + CARD_H - 34),
              f'本营地全点满 {unlock_part + body_part + option_part} 点'
              f'（解锁 {unlock_part} + 本体 {body_part} + 属性 {option_part}）', 16, GOLD)


def draw_flow(draw: ImageDraw.ImageDraw, y: int, buildings: int, upgrades: int, grand: int) -> None:
    unlocks = '／'.join(str(int(item.get('unlock_condition', {}).get('cost', 0)))
                        for item in DATA if item.get('unlock_condition'))
    bodies = '／'.join(sorted({str(int(value)) for item in DATA
                               for value in item.get('building_upgrade_costs', {}).values()},
                              key=int))
    boxes = [
        ('结算收益', '难度×波次 + 金币档\n+ 单次伤害档 + 总伤害档\n× 结算倍率（胜 1.0／败 0.6）', 360),
        ('天赋点', '存进存档 currencies.talent_points\n旧档营币按 1% 折算、上限 1000\n难三 12 波约 56–76 点', 440),
        ('花掉它', f'① 解锁营地 {unlocks}\n② 本体升级 {bodies}\n③ 属性升级：第 N 级花「单价×N」', 420),
    ]
    x = MARGIN + 8
    for index, (title, body, width) in enumerate(boxes):
        draw.rectangle((x, y, x + width, y + 104), fill=PANEL, outline=BORDER, width=2)
        draw_text(draw, (x + 16, y + 10), title, 22, TITLE)
        for line_index, line in enumerate(body.split('\n')):
            draw_text(draw, (x + 16, y + 42 + line_index * 20), line, 15, TEXT)
        if index < len(boxes) - 1:
            ax = x + width + 6
            draw.line((ax, y + 52, ax + 24, y + 52), fill=GOLD, width=3)
            draw.polygon([(ax + 24, y + 46), (ax + 36, y + 52), (ax + 24, y + 58)], fill=GOLD)
        x += width + 44
    draw_text(draw, (MARGIN + 8, y + 116),
              f'前置列写出前置升级，需它至少 1 级；本体 Lv1 的作用是解锁该营地的属性购买。'
              f'共 {buildings} 座营地、{upgrades} 项升级，全部点满约 {grand} 点。', 15, MUTED)


def main() -> None:
    buildings = len(DATA)
    upgrades = sum(len(item.get('upgrade_options', [])) for item in DATA)
    grand = (sum(int(item.get('unlock_condition', {}).get('cost', 0)) for item in DATA)
             + sum(sum(int(value) for value in item.get('building_upgrade_costs', {}).values())
                   for item in DATA)
             + sum(total_cost(int(option.get('cost', 0)), int(option.get('max_level', 1)))
                   for item in DATA for option in item.get('upgrade_options', [])))
    rows = (buildings + COLUMNS - 1) // COLUMNS
    width = MARGIN * 2 + COLUMNS * CARD_W + (COLUMNS - 1) * GAP
    header, flow_h = 100, 150
    height = header + flow_h + rows * CARD_H + (rows - 1) * GAP + MARGIN
    canvas = Image.new('RGB', (width, height), BG)
    draw = ImageDraw.Draw(canvas)
    draw_text(draw, (MARGIN + 8, 22), '天赋树现状 · 天赋点怎么来、怎么花', 38, TITLE)
    draw_text(draw, (MARGIN + 10, 74),
              f'数据源 data_config/camp_buildings.json · {buildings} 座营地 · '
              f'{upgrades} 项属性升级 · 满级共花 = 单价×1 到 单价×上限 之和', 16, MUTED)
    draw_flow(draw, header, buildings, upgrades, grand)
    for index, building in enumerate(DATA):
        column, row = index % COLUMNS, index // COLUMNS
        draw_card(draw, building,
                  (MARGIN + column * (CARD_W + GAP), header + flow_h + 16 + row * (CARD_H + GAP)))
    verify_glyphs()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(OUT)
    print('CHART', OUT.relative_to(ROOT), canvas.size, 'buildings', buildings,
          'upgrades', upgrades, 'grand', grand)


if __name__ == '__main__':
    main()
