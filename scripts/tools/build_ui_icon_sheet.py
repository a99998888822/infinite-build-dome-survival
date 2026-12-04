"""Pack the meta-UI glyphs and button skins into the single runtime sheet.

Sources:
  artifacts/sources/ui_icons_r05/  the final glyphs (36 px each) cut 1:1 out of
                                   the supplied 384x340 board; board.png is kept
                                   beside them as the reviewable original
  assets/ui/hud/neutral_iron/      button + hover control, nine-sliced at 2x
  focus frame                      drawn in the settings accent colour

The sheet only places pixels, it never rescales, and it verifies every packed
region against its source file or drawn skin.

    python scripts/tools/build_ui_icon_sheet.py
"""
from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
SOURCES = ROOT / 'artifacts/sources/ui_icons_r05'
HUD = ROOT / 'assets/ui/hud/neutral_iron'
SHEET = ROOT / 'assets/ui/shared/ui_icon_sheet.png'
MANIFEST = ROOT / 'assets/ui/shared/ui_icon_sheet.json'
PREVIEW = ROOT / 'artifacts/previews/ui_icon_sheet_r07/sheet_preview.png'

CANVAS = (384, 340)
BUTTON_SIZE = (320, 78)
BUTTON_MARGIN = 4  # 1:1 with the settings control, so the frame stays thin
# id: (source file or drawn skin, sheet position)
LAYOUT = {
    'icon.waves': ('icon_waves.png', (2, 2)),
    'icon.gold': ('icon_gold.png', (40, 2)),
    'icon.max_hit': ('icon_max_hit.png', (78, 2)),
    'icon.damage': ('icon_damage.png', (116, 2)),
    'icon.talent_points': ('icon_talent_points.png', (154, 2)),
    'icon.menu_battle': ('icon_menu_battle.png', (2, 42)),
    'icon.menu_talent': ('icon_menu_talent.png', (40, 42)),
    'icon.menu_settings': ('icon_menu_settings.png', (78, 42)),
    'icon.menu_quit': ('icon_menu_quit.png', (116, 42)),
    'button.normal': ('button_normal.png', (2, 90)),
    'button.hover': ('button_hover.png', (2, 172)),
    'button.focus': ('button_focus.png', (2, 254)),
}


def nine_slice(source: Image.Image, size: tuple[int, int], margin: int = BUTTON_MARGIN) -> Image.Image:
    """Nine-slice a settings control at 2x so corners and bands keep source texels."""
    width, height = size
    out = Image.new('RGBA', size, (0, 0, 0, 0))
    sx = [0, margin, source.width - margin, source.width]
    sy = [0, margin, source.height - margin, source.height]
    sx2 = [0, margin * 2, width - margin * 2, width]
    sy2 = [0, margin * 2, height - margin * 2, height]
    for y in range(3):
        for x in range(3):
            piece = source.crop((sx[x], sy[y], sx[x + 1], sy[y + 1]))
            target_w = sx2[x + 1] - sx2[x]
            target_h = sy2[y + 1] - sy2[y]
            if piece.width == 0 or piece.height == 0:
                continue
            if piece.width != target_w:
                piece = piece.resize((target_w, piece.height), Image.Resampling.NEAREST)
            if piece.height != target_h:
                piece = piece.resize((piece.width, target_h), Image.Resampling.NEAREST)
            out.alpha_composite(piece, (sx2[x], sy2[y]))
    return out


def focus_frame(size: tuple[int, int]) -> Image.Image:
    width, height = size
    frame = Image.new('RGBA', size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(frame)
    accent = (199, 173, 130, 255)
    shadow = (16, 18, 21, 255)
    draw.rectangle((0, 0, width - 1, height - 1), outline=shadow, width=1)
    draw.rectangle((1, 1, width - 2, height - 2), outline=accent, width=2)
    for x0, y0 in [(1, 1), (width - 6, 1), (1, height - 6), (width - 6, height - 6)]:
        draw.rectangle((x0, y0, x0 + 4, y0 + 4), fill=accent)
    return frame


def skin(name: str) -> Image.Image:
    if name == 'button.focus':
        return focus_frame(BUTTON_SIZE)
    control = 'button_hover.png' if name == 'button.hover' else 'button.png'
    return nine_slice(Image.open(HUD / control).convert('RGBA'), BUTTON_SIZE)


def build() -> None:
    sheet = Image.new('RGBA', CANVAS, (0, 0, 0, 0))
    entries = {}
    for icon_id, (name, position) in LAYOUT.items():
        if name in ('button_normal.png', 'button_hover.png', 'button_focus.png'):
            tile = skin(icon_id)
        else:
            tile = Image.open(SOURCES / name).convert('RGBA')
        sheet.alpha_composite(tile, position)
        packed = sheet.crop((position[0], position[1], position[0] + tile.width, position[1] + tile.height))
        if ImageChops.difference(packed, tile).getbbox() is not None:
            raise SystemExit(f'{icon_id}: packed pixels differ from the source')
        entries[icon_id] = {
            'source': name,
            'rect': [*position, *tile.size],
            'display': list(tile.size),
            'scale': [1.0, 1.0],
        }
    SHEET.parent.mkdir(parents=True, exist_ok=True)
    if SHEET.exists():
        SHEET.unlink()
    sheet.save(SHEET)
    MANIFEST.write_text(json.dumps({
        'sheet': 'res://assets/ui/shared/ui_icon_sheet.png',
        'canvas': list(CANVAS),
        'canvas_basis': '1920x1080 logical canvas, 1:1 source pixels',
        'stat': 36, 'total': 36, 'total_display': 72, 'menu': 36,
        'icons': entries,
    }, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    write_preview(sheet, entries)
    print('UI_ICON_SHEET_OK', SHEET.relative_to(ROOT), len(entries), 'regions')


def write_preview(sheet: Image.Image, entries: dict) -> None:
    """Nearest 2x board with ids, so the packed pixels can be checked by eye."""
    PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    font = ImageFont.load_default()
    icons = [item for item in entries.items() if not item[0].startswith('button.')]
    skins = [item for item in entries.items() if item[0].startswith('button.')]
    scale, cell, columns = 2, 160, 5
    rows = (len(icons) + columns - 1) // columns
    skins_height = sum(entry['rect'][3] + 30 for _, entry in skins)
    preview = Image.new('RGBA', (columns * cell, rows * (cell + 16) + skins_height + 16), '#18191d')
    draw = ImageDraw.Draw(preview)
    for index, (icon_id, entry) in enumerate(icons):
        column, row = index % columns, index // columns
        x, y = column * cell + 8, row * (cell + 16) + 8
        left, top, tile_width, tile_height = entry['rect']
        tile = sheet.crop((left, top, left + tile_width, top + tile_height))
        tile = tile.resize((tile_width * scale, tile_height * scale), Image.Resampling.NEAREST)
        draw.rectangle((x - 1, y - 1, x + tile.width, y + tile.height), outline='#3d4a3d')
        preview.alpha_composite(tile, (x, y))
        draw.text((x, y + tile.height + 4), '%s %d' % (icon_id, tile_width), font=font, fill='#c8c2a8')
    y = rows * (cell + 16) + 8
    for icon_id, entry in skins:
        left, top, tile_width, tile_height = entry['rect']
        tile = sheet.crop((left, top, left + tile_width, top + tile_height))
        preview.alpha_composite(tile, (8, y))
        draw.text((8, y + tile_height + 4), '%s %dx%d' % (icon_id, tile_width, tile_height), font=font, fill='#c8c2a8')
        y += tile_height + 30
    preview.convert('RGB').save(PREVIEW)


if __name__ == '__main__':
    build()
