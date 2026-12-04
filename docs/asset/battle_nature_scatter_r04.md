# 战斗场景小树与小石 r04

状态：**待审阅，未接入场景**。本批与 [r03](battle_nature_scatter_r03.md) 互补：r03 是大枯树 / 中大型石堆，r04 是"小小的树 + 各式各样的石头"。

仓库保留 `artifacts/generated/battle_nature_scatter/r04/` 下的像素成品、清单和提示词；`hires/` 高清分件留在本地，不随 Git 分发。像素成品已导出到桌面 `待处理素材\`（与 r03 共 27 张）。

## 1. 生成（两次，正好用满额度）

| 板 | 任务 ID | 内容 |
| --- | --- | --- |
| trees | `task_0b5cea4aca7a4384adaaf67f5d49fc2a` | 9 件小树：3 针叶、3 光秃树、1 树桩、2 灌木、1 双干幼树 |
| stones | `task_9e25a9b9b9ba46179e23576bdcbc5624` | 9 件石头：圆巨石、薄石板、棱角块、叠石、三石组、裂石、单石、碎石把、低矮瓦砾堆 |

两张都用同一份参考图 [`reference_forest_tone.png`](../../artifacts/generated/battle_nature_scatter/r04/reference_forest_tone.png)：左半是你给的森林截图裁出的三块（避开播放按钮与字幕），用来给"树种多样、彼此挨着但不重叠"的形状语言；右半是场景色调色阶条，用来锁暗度。prompt 里明确写"照抄形状语言和明度区间，不要抄任何具体物件"。

尺寸按 50 屏幕像素 = 1 m 定，全部是小件：最高 2.1 m（细高松），最矮 0.3 m（碎石）。

## 2. 像素化（Picxel）

与 r03 同一套做法：全部放在 768 px 准备画布（192×4），`build --sizes 192 --preserve-canvas`，每个输出像素由 4×4 源块投票，出图即目标像素；裁掉透明边后交付。

**色板有一处必要改动**：树木板把锁定 16 色里的 4 个水晶紫（`#382340` `#463150` `#713b8f` `#b574c2`）换成了 4 阶从 `pit-ground.png` 采样的草地绿（`#343f37` `#3a453b` `#43453e` `#4a5548`），其余 12 色不变。原因：锁定色板里最暗的绿是 `#465d5b`，比画稿上的针叶暗部亮得多，直接用会把松针全部压成 `#2e2131`/`#3d3e44` 的紫灰——第一版就是这样，松树读成了灰树。改动后针叶落在 `#343f37`–`#537a73`，既有暗绿又有受光。石头板仍用完整锁定 16 色。

| 小树 | 最终像素 | 屏幕 2× | 真实宽 | 用色 |
| --- | --- | --- | --- | --- |
| conifer_tall | 17×44 | 34×88 | 0.68 m | 7 |
| conifer_broad | 30×23 | 60×46 | 1.20 m | 7 |
| conifer_young | 18×28 | 36×56 | 0.72 m | 6 |
| tree_bare_forked | 24×31 | 48×62 | 0.96 m | 3 |
| tree_bare_gnarled | 28×34 | 56×68 | 1.12 m | 3 |
| stump_dead | 17×18 | 34×36 | 0.68 m | 3 |
| shrub_round | 22×17 | 44×34 | 0.88 m | 7 |
| shrub_spiky | 19×15 | 38×30 | 0.76 m | 7 |
| sapling_twin | 25×25 | 50×50 | 1.00 m | 3 |

| 石头 | 最终像素 | 屏幕 2× | 真实宽 | 用色 |
| --- | --- | --- | --- | --- |
| boulder_round | 28×25 | 56×50 | 1.12 m | 5 |
| slab_flat | 34×14 | 68×28 | 1.36 m | 5 |
| chunk_angular | 24×23 | 48×46 | 0.96 m | 5 |
| rock_stacked_pair | 30×22 | 60×44 | 1.20 m | 5 |
| rock_cluster_three | 28×20 | 56×40 | 1.12 m | 5 |
| rock_split | 24×19 | 48×38 | 0.96 m | 5 |
| stone_single | 16×13 | 32×26 | 0.64 m | 5 |
| pebbles_handful | 14×14 | 28×28 | 0.56 m | 5 |
| rubble_heap_low | 22×14 | 44×28 | 0.88 m | 5 |

### 为可读性抬过的尺寸

| 素材 | 物理尺寸 | 采用 | 原因 |
| --- | --- | --- | --- |
| sapling_twin | 15×15 | 25×25 | 两根细干在 15×15 并成一团 |
| stump_dead | 15×15 | 17×18 | 树桩顶部裂口消失 |
| pebbles_handful | 9×8 | 14×14 | 四颗石子糊成两点 |
| rubble_heap_low | 17×10 | 22×14 | 碎块糊成一条 |

尺寸按画稿实际长宽比等比缩放，不拉伸（`pipeline.py` 里按 `min(tw/w, th/h)` 拟合），所以实际宽度与 prompt 里写的目标值有出入，以上表为准。

## 3. 交付

2026-11-24 清理：整板原稿、分件、refs/prepared、Picxel 作业目录（含 `work_v1` 草稿）、复核图、JSON 报告、参考图与脚本已删除；工作区只剩最终像素、高清原图、manifest 与 prompt。

| 路径 | 内容 |
| --- | --- |
| `r04/trees/final/*.png` `r04/stones/final/*.png` | 最终像素 PNG，透明底，各 9 张 |
| `r04/trees/hires/*.png` `r04/stones/hires/*.png` | 高清原图，各 9 张，重做像素化的源 |
| `r04/trees/manifest.json` `r04/stones/manifest.json` | 每件的原图尺寸、目标像素、屏幕尺寸、米制宽度 |
| `r04/trees/prompt.txt` `r04/stones/prompt.txt` | 两板的生成 prompt |
| 桌面 `待处理素材\` | 27 张最终 PNG（r03 的 9 + r04 的 18）+ 合并 `manifest.json` |

## 4. 已知限制

1. 松针的绿是从地面贴图采样的 4 阶，不是原参考图那种明快的森林绿；要更亮的绿需要给项目色板正式加 2 阶绿（会影响全部素材的一致性，得单独决定）。
2. 这批比 r03 更暗更小，在草地上主要靠剪影辨识；若觉得太糊，可以把 sapling / shrub 再抬一档，成本是尺寸偏离真实比例。
3. `scene_mock_r04.png` 用的是纯色地面：工作区里 `assets/sprites/background/meadow/pit-ground.png` 目前处于被删除状态（`git status` 记为 D），脚本已做回退，不是渲染错误。
4. 实机截图仍然没有：`run_godot_background.py` 在本机私有桌面连续两次 signal 11 崩溃。
5. 本轮生成正好两次，没有第三版。
