# 战斗场景自然散件 r01（枯树 / 石堆 / 碎砖石）

> 目录 `artifacts/generated/battle_nature_scatter/r01/` 已于 2026-11-24 随中间产物清理删除，本页只剩文字与尺寸推导记录。

> 已由 [r02](battle_nature_scatter_r02.md) 取代：内容与尺寸沿用，画法改为高细节原图并加入倾斜角约束。本页只作对照与尺寸推导记录。

状态：**待用户审阅，未接入场景**。成品在 `artifacts/generated/battle_nature_scatter/r01/`，`data_config/cavern_meadow_battlefield.json` 与任何正式资源都未改动。

## 1. 这一批做了什么

沿用 [地牢道具美术风格基准](dungeon_prop_art_style.md) 的画法与锁色板，为当前战斗场景（草地 + 岩洞暗角的 cavern 场景）补三类地面散件，并让它们的**尺寸彼此不同且与真实大小对应**：

| 分类 | 数量 | 真实尺寸（宽 × 屏幕高） | 源尺寸 | 2× 屏幕尺寸 |
| --- | --- | --- | --- | --- |
| 枯树 | 3 | 大 3.6 × 5.2 m / 中 2.7 × 3.7 m / 幼苗 1.2 × 2.1 m | 89×129 / 68×92 / 31×52 | 178×258 / 136×184 / 62×104 |
| 石头 | 3 | 2.2 × 1.4 m / 1.4 × 1.2 m / 0.8 × 0.6 m | 55×36 / 35×30 / 20×14 | 110×72 / 70×60 / 40×28 |
| 碎砖石块 | 3 | 砖堆 0.9 × 0.4 m / 散砖 0.6 × 0.3 m / 碎石 0.5 × 0.3 m | 23×11 / 15×7 / 12×7 | 46×22 / 30×14 / 24×14 |

石类与碎砖的"高"是**投影剪影高**（41° 相机下包含顶面进深），不是物理高度；宽度不受透视压缩，可直接按 1 m = 50 屏幕像素换算。

## 2. 尺度的依据（为什么是这些像素）

场景里最可靠的真实尺度参照是玩家：`scenes/player/player_root.tscn` 用 `novice_96/idle.png`，`PLAYER_VISUAL_SCALE = 1.0`，可见轮廓 33×76 屏幕像素。按 1.5 m 身高折算得 **50 屏幕像素 = 1 m**，即 **25 源像素 = 1 m**（世界素材 1 源像素 = 2 屏幕像素）。同一张参照表还能对上现有资源：

| 现有资源 | 源尺寸 | 配置倍率 | 屏幕尺寸 | 按 50 px/m 折算 |
| --- | --- | --- | --- | --- |
| `prop_rock.png` | 75×65 | 2.0 | 150×130 | 3.0 × 2.6 m |
| `rubble_0.png` | 36×24（内容 26×17） | 1.0 | 26×17 | 0.5 × 0.3 m |
| 玩家 | 96 画布 | 1.0 | 33×76 | 0.7 × 1.5 m |

因此新批次的尺寸落点：碎砖石块（0.3–0.9 m）比现有 `rubble_0` 略大但同档；石头（0.6–1.4 m 剪影）介于散石与 `prop_rock` 之间；枯树是新的高层级——最大株 5.2 m，约玩家身高 3.4 倍。

先按 66 px/m 做过一版（树 170 源像素），对照玩家后整体偏大约 1.5 倍，已按 50 px/m 重出；`review_scale_2x.png` 中第 1–3 项就是换算基准。

## 3. 生成与处理链路

| 环节 | 实际内容 |
| --- | --- |
| 模型 | `gpt-image-2`（Token 槽 1），`--size 1024x1024`，异步任务 `task_bd2ec3db6b7d4fb6b6ff30a5e7cb430f` |
| 返回 | 1254×1254，**真 alpha**（bbox 从 y=17 起，无品红键、无棋盘格） |
| 参考图 | `corner_construction_reference.png`（四角成品 2× + 锁定 16 色板条，按 `foreground_0..3.png` 重建） |
| prompt | `r01/prompt.txt`，3×3 网格、每类三件、显式写出真实尺寸与"只允许这 16 色" |
| 分件 | `tools/split_board.py`：alpha 连通域（游程 + 并查集），14 个连通块 → 9 件（散砖 4 块、碎石 3 块按板面坐标合并） |
| 定尺 | `tools/prepare_assets.py`：按第 2 节尺寸 BOX 缩放到目标像素，贴到共用 192×192 世界画布、底边对齐 y=184 |
| 降像素 | Picxel `build --sizes 192 --prepared-dir prepared --background none`，anchor 固定 16 色 palette |
| 复核 | `tools/review_assets.py` 出 `review_scale_2x.png` / `review_detail_4x.png`，并统计连通色块 |
| 定稿 | `select` + `finish`（成品图在 `work/成品图/`），`tools/make_final.py` 裁掉透明边并写 manifest |

`prompt.txt` 里明确要求：平涂硬边、每面 2–3 阶、不画外圈黑描边、41° 正交俯视、每件 6–10 个块面、件与件之间留白且不重叠、只要 16 色。模型给出的块面数偏多（石头上有渐变过渡），降像素到目标尺寸后由色板收敛成 2–3 阶。

## 4. 验收数据

| 素材 | 连通色块 | 前 8 大色块占比 | 用色数 |
| --- | --- | --- | --- |
| tree_dead_large | 160 | 62.2% | 9 |
| tree_dead_medium | 99 | 81.2% | 10 |
| tree_sapling | 26 | 86.8% | 8 |
| rock_boulder | 120 | 56.4% | 8 |
| rock_medium | 62 | 77.2% | 8 |
| rock_small | 31 | 86.7% | 8 |
| rubble_brick_pile | 26 | 54.1% | 5 |
| rubble_brick_scatter | 12 | 85.7% | 4 |
| pebble_cluster | 9 | 96.6% | 3 |

风格基准的不合格线是连通色块 > 1000、大块面平均 < 1.5%；本批最碎的大树为 160 块，落在四角成品（144 / 226 / 326）区间内。用色全部来自锁定 16 色，暗部以 `#2e2131` / `#15111c` 承担，石面受光用 `#779a96` / `#537a73`，树皮与砖用 `#4d3133` / `#693d3a`。

## 5. 文件清单

| 路径 | 内容 |
| --- | --- |
| `r01/final/*.png` + `manifest.json` | 9 张裁边成品，manifest 写尺寸、屏幕尺寸、米制尺寸、锚点（底边中心）、显示倍率 2.0、碰撞半径（树） |
| `r01/raw/board.png` | 1254×1254 原始板面（sha256 `36e13a25…`） |
| `r01/cut/` | 分件中间稿与带编号的 `contact_sheet.png`（分件依据留档） |
| `r01/refs/` `r01/prepared/` `r01/work/` | Picxel 输入、192 画布、`.pxg` 网格与 @4x 复核图 |
| `r01/review_scale_2x.png` | 尺度对照：玩家 + 现有 prop_rock / rubble_0 + 9 件新素材，均按游戏内显示倍率，附 1 m 标尺 |
| `r01/review_detail_4x.png` | 4× 最近邻细节复核 |
| `r01/scene_mock_2x.png` | 离线合成图：真实 `pit-ground.png` + 四角成品 + 真实玩家 + 现有 prop_rock / rubble_0 |
| `r01/tools/*.py` | 全流程脚本（可重跑） |

## 6. 接入方式（尚未执行，待批准）

`manifest.json` 已给出可直接使用的字段。落位方式与现有道具一致：`Sprite2D`、`TEXTURE_FILTER_NEAREST`、`scale = 2.0`、`offset = size*0.5 - anchor`（锚点即底边中心）。

需要注意两点代码现状：

1. `cavern_population_backdrop.gd::_make_solid()` 里碰撞半径按 `entry.index` 硬编码（index 0 用 31×12，其余 28×5）。三棵树需要各自的足迹半径（manifest 的 `footprint_radius` 18×7 / 14×6 / 6×4），否则会被当成小石头挡路块处理。
2. `rubble` 组的显示倍率是 `placement_scale / texture_density`。本批碎砖石块按 2.0 显示出图；生产背景 `cavern_population_backdrop.gd` 给 `index >= 2` 的散件取 0.85–1.16 倍，所以新条目要写 **`texture_density: 0.5`** 才能落到 1.7–2.3 倍；若沿用默认 1.0，会缩成目标的一半。

树是否进遮挡（`occluding_rocks` + `cavern_player_occlusion`）也需要一起定：目前只有 index 0 的石头启用玩家遮挡，树比玩家高得多，理应加入。

## 7. 已知限制

1. 底排三件是"碎砖石块"，模型给的是**棱角砖块/石块**，没有砖缝与砌筑面；远看读作红褐色碎石堆，符合"碎砖石"但不算整齐的砌砖。
2. 三棵树是**枯树**（无叶）。锁定 16 色里没有绿色，留青苔/地衣的 `#537a73` / `#779a96` 是唯一可用的"绿"。若要成排绿叶针叶树（像已删除的 `camp/tree1.png`），需要先决定是否给调色板加冷绿两阶。
3. 本轮只提交一次生成，没有第二版；原始板面 `raw/board.png` 与全部中间稿都留在 `r01/` 下，便于对账或重切。
4. 只有第 4 节的静态验收，**没有实机截图**：`scripts/tools/run_godot_background.py` 在本机私有桌面连续两次以 signal 11 崩溃（日志 `artifacts/previews/nature_scatter/capture2.log`），因此 `scene_mock_2x.png` 是离线合成，不是运行时截图。
5. `docs/asset/dungeon_prop_art_style.md` 的"世界道具统一 64"是针对小道具的档位规则；本批枯树/巨石按该文第 4 节尺寸表的**中/大型结构**档取 128 级画幅（源高最长 129），理由是高 5.2 m 的树在 64 画幅里只能占满 64 像素、读成灌木。若要严格压到 64，只能把树做成 2 m 级别的矮树。
