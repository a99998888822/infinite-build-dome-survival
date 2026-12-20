# 主战斗场景重构 · 美术素材

本目录存放主战斗场景重构（探索模式）的美术素材，按 `source/`（原图与抠图）和 `processed/`（像素化成品）两类平铺。

## 制作规则（生成主战斗场景概念图 / 制作素材时必读）

1. **概念图生成**
   - 调用 asset-generator（`godot-art-asset-generator` 技能）生成“主战斗场景改造概念图”时，必须使用附图——当前主战斗场景的游戏截图 `source/battle_scene_reference.jpg`（2400×1080，含玩家、怪物、HUD）——作为辅助参考，用于理解场景结构、机位、地面与障碍物的构成。
   - 生成的概念图中**不得出现玩家、怪物、HUD**（血条、波次、金币、按钮、武器栏、摇杆等全部去掉）。
   - 概念场景**最好与截图保持相同的整体结构**（洞窟顶部暗带、草地与土斑地面、左右下角的紫晶暗岩、俯视机位、现有场景的构成），但**地面和障碍物要改成不同的**：采用重构后的新地面与障碍物。
   - **尽量生成新内容**：概念场景中不要出现之前已经生成过的障碍物或场景设计（已生成过的探索素材、道具与场景元素都不要重复使用），每次生成都应尽量采用全新的障碍物与场景设计。
   - 生成的概念图原图先交用户审阅；**用户明确审阅通过前，不进入抠图与 Picxel 处理环节**。

2. **抠图与 Picxel 处理**
   - 只有经用户审阅通过的概念图才进入抠图与 Picxel 处理。
   - 抠图默认按轮廓精准抠图，**不要默认多留余量**；只有当抠图效果不理想、用户明确要求多留余量时，才多留余量（保留透明底与原始分辨率，分别放入 `source/crops/`、`source/prepared/`、`source/anchors/`）。
   - Picxel 处理结果要**符合主战斗场景的像素设置**：每图最多 16 色、alpha 0/255、不抖色；主战斗场景世界素材统一 2× 显示、最近邻过滤。
   - **按实际比例制作**：物品大小以实际尺寸为参考，基准是存量角色——灰发角色 72×72 源尺寸、2× 显示约 2.5 m（约 25 源像素/米，2× 显示下 1 m ≈ 25 源像素、50 屏幕像素）。石头类要按真实大小：小石头比角色小很多、大石块/巨石相应更大；树木要比角色高；建筑与大型场景件按实际尺寸放大；存量道具/障碍保持相近比例。
   - 按 2× 放大倍率换算源分辨率可直接放入场景：概念原图 6336×2688 相对 20:9 画面 2400×1080 为 2.489 倍，所需源分辨率 ≈ 概念图内容 ÷ 4.978；支持档位为 12/18/24/32/36/48/64/72/96/128/192/372，选用最接近的档位。

3. **二次审阅与归档**
   - Picxel 结果放回场景交用户二次审阅（审阅图留在 `artifacts/` 下，不进入本目录），**以用户最终审阅确认的结果为准**。
   - 用户确认后，原图和处理图都放入 `assets/sprites/battle_rework/`：原图/裁切/抠图/约定放 `source/`，16 色像素成品 PNG 放 `processed/`。`processed/` 只放将来要用于主战斗场景重构的美术资源，不放审阅图/报告。
   - 未经用户二次审阅确认的产物不进入本正式目录，作业中间产物保留在 `artifacts/` 下。

## 目录

```
battle_rework/
  source/
    concept_scene_raw.jpg        # 探索场景概念原图 6336×2688 (JPEG，第一版)
    battle_scene_reference.jpg   # 输入的游戏截图 2400×1080（含 HUD/角色，仅作构图参考）
    scene_r02_raw.jpg            # r02 场景概念原图 6336×2688（以游戏截图为底图生成，无 HUD/角色/怪物）
    scene_r03_raw.jpg            # r03 场景概念原图 6336×2688（全新内容，无 HUD/角色/怪物）
    scene_r03_graded.png         # r03 调色后的场景概念图 6336×2688（第三批 11 件的抠图源）
    crops/                       # 20 个素材的原图裁切（不透明，同画布）
    prepared/                    # 20 个素材的透明底抠图（原始分辨率）
    anchors/                     # 20 份 Picxel 外部图片流程的检查约定 JSON
  processed/                     # 16 色像素化成品（2× 显示），以及已接入主战斗场景的障碍物/地面装饰物原样引用；不放审阅图
```

## 尺度规则

主战斗场景世界素材按 **2× 显示**（1 源像素 = 2 屏幕像素），PNG 在引擎中直接以 `scale = 2`、最近邻过滤绘制。

概念原图 6336×2688 对应 20:9 游戏画面 2400×1080 的 **2.489 倍**（2688 ÷ 1080），因此：

- 概念图中的屏幕占位 = 概念图内容尺寸 ÷ 2.489
- 2× 显示所需的源分辨率 = 屏幕占位 ÷ 2 ≈ **概念图内容尺寸 ÷ 4.978**

### 第一版 4 件（从 concept_scene_raw.jpg 抠出）

| 素材 | 原图裁切 | 原图内容 | 概念中屏幕占位 | 所需源分辨率(≈) | 成品画布 / 不透明内容 | 2× 屏幕占位 |
| --- | --- | --- | --- | --- | --- | --- |
| 遗迹小院 | 1920×1260 | 1920×1210 | 771×486 | 386×243 | 372×372 / 320×202 | 640×404 |
| 遗迹方尖碑 | 665×815 | 611×773 | 245×311 | 123×155 | 192×192 / 122×154 | 244×308 |
| 自然合围区 | 1720×1520 | 1720×1520 | 691×611 | 346×305 | 372×372 / 344×304 | 688×608 |
| 封印石柱 | 670×840 | 472×642 | 190×258 | 95×129 | 128×128 / 78×106 | 156×212 |

成品：`processed/exploration_courtyard_372.png`、`processed/exploration_obelisk_192.png`、`processed/exploration_grove_372.png`、`processed/exploration_pillar_128.png`（审阅图留在 `artifacts/previews/exploration_scene_assets/r01/review_sheet.png`）。

### 第二批 5 件（从 scene_r02_raw.jpg 圈选范围重新抠出，多留余量）

轮廓外扩约 48px、裁切框放大 60px，留足草地余量供手动清理。

| 素材 | 成品 | 画布 / 不透明内容 | 2× 显示 | 说明 |
|---|---|---|---|---|
| 封印石门+锁链巨石+土崖 | `processed/sealed_gate_ravine_372.png` | 372×372 / 324×106 | 648×212 | 保留土崖 |
| 打开的宝箱+断墙 | `processed/chest_wall_open_96.png` | 96×96 / 90×58 | 180×116 | 目标分辨率由 192 减半为 96 |
| 断墙直段 | `processed/wall_straight_96.png` | 96×96 / 81×51 | 162×102 | 含小石块与草地余量 |
| 断墙转角 | `processed/wall_corner_128.png` | 128×128 / 108×58 | 216×116 | 含草地余量 |
| 石块+草丛 | `processed/rock_grass_72.png` | 72×72 / 70×54 | 140×108 | 含草地余量 |

审阅图留在 `artifacts/previews/rework_assets_r03/`（`review_sheet.png` 透明棋盘总览、`review_in_scene.png` 按 2× 叠回 r02 场景原位置），不放入 `processed/`。

### 第三批 11 件（从调色后的 r03 场景 scene_r03_graded.png 由 Codex CLI 抠图）

| 素材 | 成品 | 画布 / 不透明内容 | 2× 显示 | 档位 |
|---|---|---|---|---|
| 断拱遗迹 | `processed/arch_ruin_372.png` | 372×372 / 306×294 | 612×588 | 372 |
| 倒下的石柱鼓 | `processed/column_drum_128.png` | 128×128 / 106×78 | 212×156 | 128 |
| 巨蘑菇群 | `processed/giant_mushrooms_96.png` | 96×96 / 86×62 | 172×124 | 96 |
| 石堆 | `processed/stone_cairn_64.png` | 64×64 / 60×58 | 120×116 | 64 |
| 倒伏巨像头部 | `processed/statue_head_192.png` | 192×192 / 168×128 | 336×256 | 192 |
| 泉水池（含左侧小石灯，不含长溪流） | `processed/spring_pool_372.png` | 372×372 / 323×172 | 646×344 | 372 |
| 树根藤蔓墙 | `processed/vine_wall_372.png` | 372×372 / 310×248 | 620×496 | 372 |
| 巨剑与苔石台 | `processed/sword_slab_192.png` | 192×192 / 120×167 | 240×334 | 192 |
| 石灯笼 | `processed/stone_lantern_64.png` | 64×64 / 32×55 | 64×110 | 64 |
| 椭圆洞口 | `processed/cave_entrance_372.png` | 372×372 / 294×212 | 588×424 | 372 |
| 刻纹石块（含旁边小石子） | `processed/carved_block_48.png` | 48×48 / 38×40 | 76×80 | 48 |

审阅图与报告留在 `artifacts/previews/rework_assets_r05_pixcel/`（`review_sheet.png`、`review_in_scene.png`、`report.txt`），不放入 `processed/`。原图/抠图/约定分别在 `source/crops/`、`source/prepared/`、`source/anchors/`（同名 11 件）。

### 当前主战斗场景已接入的障碍物与地面装饰物（原样引用，13 件）

以下文件是主战斗场景（`scenes/battle/battle_root.tscn`，Backdrop = CavernSunlightBackdrop，配置 `cavern_meadow_battlefield.json` + `battle_obstacles.json`）当前实际保留的障碍物与地面装饰贴图，**原样拷贝**到 `processed/`，未做任何改动，仅作存量参照：

| 分组 | 文件（`processed/` 下） | 原始路径 | 尺寸 |
|---|---|---|---|
| 障碍物（6） | `boulder_rounder.png`、`chunk_angular.png`、`conifer_broad.png`、`conifer_tall.png`、`conifer_young.png`、`stump_dead.png` | `assets/sprites/background/meadow/battle_obstacles/` | 56×50、48×46、60×46、34×88、36×56、34×36 |
| 碎石/瓦砾贴花（3） | `rubble_0.png`、`rubble_1.png`、`decal_stacked_bricks.png` | `assets/sprites/background/cavern/`、`assets/sprites/background/wetland/` | 36×24、24×16、64×64 |
| 地面小物（3） | `slab_flat.png`、`pebble_cluster.png`、`rubble_brick_scatter.png` | `assets/sprites/background/meadow/ground_decor/` | 68×28、32×18、40×20 |
| 接触阴影（1） | `pit-contact-shadow.png` | `assets/sprites/background/meadow/` | 96×48 |

已从 `processed/` 删除并同步从主战斗场景清理的 14 件：地面草丛 4（`G09_grass_short-32.png`、`G10_grass_dense-32.png`、`G11_grass_long-32.png`、`G12_grass_dry_mix-32.png`）、草簇 4（`grass_tuft_a.png`~`grass_tuft_d.png`）、湿地贴花 6（`decal_single_brick.png`、`decal_brick_fragments.png`、`decal_scattered_stones.png`、`decal_high_rubble.png`、`decal_low_rubble.png`、`decal_flat_stones.png`）。

## 处理方式

1. 概念原图按原始像素裁出各区域（`source/crops/`）。
2. 第一版 4 件：颜色分类 + 边界漫水填充 + 轮廓保护生成透明底蒙版；第二批 5 件：多边形蒙版外扩大约 48px 生成透明底蒙版；第三批 11 件：由 Codex CLI（本地 Python + Pillow/OpenCV）从 `source/scene_r03_graded.png` 抠出，透明底蒙版保存在 `source/prepared/`（见 `artifacts/previews/rework_assets_r05_codex/` 的 `cut_props.py` 与 `PROMPT.txt`）。
3. Picxel 外部图片流程做 16 色限色与像素网格化（未调用生图模型）：`external_pixel.py build refs -o work --sizes N --prepared-dir prepared --background none --only <name>`。
4. 第三批按实际比例选档：源像素 ≈ 原图内容 ÷ 4.978，取最接近档位（372/192/128/96/64/48），全部 ≤16 色、alpha 0/255。

## 已知说明

- 第一版 4 件：小院与合围区部分边缘带少量深色草地/暗带过渡像素；合围区顶部有极细暗色残留条，右上树冠有小透明缺口。
- 第二批 5 件：按要求多留余量，裁切与透明底保留了四周草皮/土色，可在编辑器中手动清理；成品内容尺寸与概念占位的差异主要来自 Picxel 档位（12/18/24/32/36/48/64/72/96/128/192/372）与整数分块缩放。
- 第三批 11 件：由 Codex CLI 从调色后的 r03 场景抠图（原生分辨率、未重绘未改色）；部分边缘仍带少量原地面/接触阴影（草丛、藤蔓附近），拱门洞口透明，泉水池含池边小石灯、不含长溪流。尺寸与真实比例对照：石灯笼约 2.2 m、石堆约 2.4 m、石柱鼓约 3 m 长，拱门/巨像为大型地标，泉水池与藤蔓墙为大型场景件。
- 全部成品 16 色、alpha 0/255；尚未接入 Godot 场景。
