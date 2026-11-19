# 绘制提交归因普查（2026-11-18）

## 目的

`performance_analysis_20261117.md` 与 `mobile_30fps_plan.md` 都指向"渲染提交是帧时间大头"（约 850 draw calls、约 62% 帧时间），但没有回答**这 850 次提交分别是谁提交的**。本轮只做测量，不改任何游戏行为，产出一份可据此排期的归因清单。

## 方法

场景与既有压力测试一致：七武器 5 级、分裂/火焰/闪电附魔、48 个静态高血量敌人、固定步 1/60、种子 741，与 `seven_weapon_performance.gd` 的固定步路径同源。

归因用**单次运行内交替帧 A/B**：

- 偶数帧隐藏目标类别，奇数帧显示，同一运行的相邻帧配对，比较 `RENDER_TOTAL_DRAW_CALLS_IN_FRAME`；
- 配对消除运行间漂移。这一点是必需的：实测两次完全相同的基线运行，逐帧 draws 在 139/300 帧上不同，最大差 23 draws，跨运行对比的可信区间比多数类别本身还大；
- 对照类别：`ui` 在该场景中没有任何绘制项，它的读数就是方法噪声底噪（±2.3 draws，标准误 4.7，判读阈值 9.4 draws）；
- 毫秒数据来自第二阶段的**冻结帧 A/B**：模拟已停止，只切换类别可见性，配对测纯渲染提交耗时，避免探针自身的遍历开销污染。

运行环境：Godot 4.7.1、GL Compatibility、后台私有 Windows 桌面，`foreground_samples=0`（没有抢占前台窗口）；每次运行 300 帧 + 120 帧冻结段。

## 结果

基线 **578.2 draws/帧**。六个类别合计 **570.8 draws（99%）**，其余（`status_visual`、`player`、`ui`）落在噪声内。

| 类别 | draws/帧 | 占比 | 冻结帧省下 ms | µs/draw | 绘制项 | 每项 draws |
|---|---:|---:|---:|---:|---:|---:|
| 伤害数字 damage_numbers | 298.1 | 52% | 1.89 | 6.1 | 160 | 1.86 |
| 反应文字 reaction_text | 124.4 | 22% | 0.94 | 5.3 | 48 | 2.59 |
| 法术特效 spell_vfx | 60.8 | 11% | 3.00 | 22.6 | 216 | 0.28 |
| 敌人 enemies | 43.1 | 7% | 0.21 | 5.2 | 48 | 0.90 |
| 投射物 projectiles | 32.0 | 6% | 1.15 | 20.3 | 97 | 0.33 |
| 命中反馈 hit_feedback | 12.4 | 2% | 0.33 | 16.7 | 38 | 0.33 |

## 结构性根因

两类飘字合计 422 draws，占 73%，根因相同：**每一条飘字都是一个独立 CanvasItem**，因此无法与同类合批。

- 伤害数字是 `CombatDamageNumber`（`Label`）。主题同时设置了 `font_outline_color`+`outline_size` 与 `font_shadow_color`+`shadow_offset`（[enemy_controller.gd](../scripts/enemies/enemy_controller.gd:932)），所以每个数字至少提交"阴影 + 描边/正文"两遍，实测正好 1.86 draws/项。池上限 160（[enemy_controller.gd](../scripts/enemies/enemy_controller.gd:21)），普通数字 128、暴击可占满 160，动画 0.62 s——同屏最多 160 个数字同时存在。
- 反应文字是 `Node2D` + 自定义 `_draw`，每条画 4 遍：1 px 偏移的描边 + 正文、原点描边 + 正文（[element_reaction_text.gd](../scripts/effects/element_reaction_text.gd:77)）。48 条同时存在即 124 draws。

单个 draw 的成本差异很大：字体类约 5–6 µs/draw，而法术特效与投射物约 20–23 µs/draw（自定义着色器、MultiMesh 混合）。所以"减少提交次数"和"降低单次提交成本"是两条独立的线。

## 削减方案（按优先级）

| 优先级 | 改动 | 预计削减 | 工作量 / 风险 |
|---|---|---:|---|
| P0 | 把伤害数字与反应文字合并为**一个飘字 CanvasItem**：一份 `_draw` 里遍历活跃条目，逐条 `TextLine.draw` | 422 → 约 6 draws，提交耗时约 −2.0 ms | 中高；需要保留池、动画、预算语义，改动集中在新图层与两处调用点 |
| P1 | 伤害数字主题去掉阴影一遍（`font_shadow_*`） | 已落地：−125 draws，−0.57 ms | 低；纯视觉改动，已出对比样张 |
| P1 | 反应文字 4 遍改 2 遍（去掉 1 px 偏移那层） | 已落地：−64 draws，−0.25 ms | 低；已出对比样张 |
| P2 | 法术特效按材质合并/降级 | 复测后约 1.2 ms，且分布在多个小项（见下） | 中；没有单一热点，收益分散 |
| P3 | 降低 `MAX_DAMAGE_NUMBERS` 或缩短 0.62 s 动画 | 线性削减，160→64 约 −110 draws | 极低工作量，但直接改变战斗可读性，需要手感评审 |

### 法术特效复测纠正

上表中"法术特效 60 draws 却占 3.0 ms"是**单次运行**读数。随后用 200 帧窗口复测两次，得到 58.6 draws / 1.15 ms 与 57.0 draws / 1.22 ms，因此该类别的可信值是**约 1.2 ms**，不是 3.0 ms。

按脚本单独隐藏（`--hide-script=`）后也没有单一热点：

| 脚本 | 绘制项 | 配对节省 draws | 冻结帧节省 |
|---|---:|---:|---:|
| plasma_ball_visual | 20 | 12.0 ± 3.1 | 0.50 ms |
| lightning_hit_sprite_burst | 68 | 12.0 ± 4.0 | 0.13 ms |
| pixel_fire_visual | 20 | 20.5 ± 2.6 | 0.12 ms |
| aligned_atlas | 28 | 1.1 ± 3.2 | 0.04 ms |
| lightning_pixel_bolt | 58 | 5.0 ± 3.4 | 约 0 |
| enemy_ground_shadow | 48 | −1.0 ± 3.6 | 约 0 |

两点结论：`aligned_atlas` 的 28 个绘制项只产生约 1 次提交，说明图集类的合批本来就有效；`lightning_pixel_bolt` 的 58 项只值 5 draws。也就是说法术特效的主要问题不是"提交次数多"，而是"每次提交贵"（20–200 µs/draw 不等），靠合并 CanvasItem 收不到多少，只能从材质/着色器或内容密度下手。

## 局限

- 冻结帧测的是**CPU 提交**，不含 GPU 填充与 overdraw。真实战斗中大量叠加的加色特效，实际 GPU 成本高于本表；本表因此是下限，不能直接换算成"帧率会涨多少"。
- 本轮 µs/draw 约 5–23，低于旧文档按整体差值反推的 29 µs/draw。旧数字来自实时 GPU 采集（含每帧 CanvasItem 更新与 GPU 工作），本轮的冻结夹具无法复现那一部分，两者不能直接对比。
- 夹具不含生产场景的 HUD、地形与 `CombatHitFeedback` 全屏着色器，因此这里归因的是战斗世界层。
- 旧文档的 850 draws 与本次 578 draws 的差异来自场景配置不同（本轮为固定步、静态敌人）；占比结论不受影响。

## 复现

```powershell
python scripts/tools/run_godot_background.py --godot <godot.exe> --log <log> --timeout 120 -- `
  --path <project> --log-file <engine log> --scene res://scenes/tests/draw_call_census.tscn `
  -- --hide=damage_numbers --enchanted --frames=300 --output=res://artifacts/performance/census_damage_numbers.json
python scripts/tools/compare_draw_census.py
```

`--hide=` 取值：`none`、`damage_numbers`、`reaction_text`、`hit_feedback`、`spell_vfx`、`projectiles`、`status_visual`、`enemies`、`player`、`ui`（后四类在本场景为对照/噪声）。

原始数据与自动汇总在 `artifacts/performance/`（已被 .gitignore 忽略）：

- `census_<类别>.json`：逐帧 draws、可见性状态、类别构成、伤害回执
- `draw_call_census_summary.md` / `.json`：本轮汇总
- `census_<类别>_engine.log`：引擎日志

## 与"移速变慢"的关系

移速变慢的开关是帧时间是否超过 33.3 ms（见 `docs/performance/mobile_30fps_plan.md` 与 `max_physics_steps_per_frame`）。本轮识别出的飘字层是压力场景里最大的一笔绘制提交，但它只覆盖压回 30 FPS 所需差值的一部分；要真正消掉慢动作，仍需按此清单继续处理法术特效的单次提交成本与内容密度。

## 已落地改动（P1：去掉伤害数字的阴影一遍）

改动位置：[enemy_controller.gd](../../scripts/enemies/enemy_controller.gd:932) 的 `_get_damage_number_theme`，删除 `font_shadow_color`、`shadow_offset_x/y`、`shadow_outline_size` 四项，保留描边。原因是 Label 的阴影是独立的一遍绘制，而描边已经单独承担可读性。

### 性能前后（同一普查工具、同一夹具、各 300 帧 + 120 帧冻结段）

| 指标 | 改动前 | 改动后 | 变化 |
|---|---:|---:|---|
| 伤害数字成本（交替帧配对） | 298.1 ± 18.0 draws/帧 | **173.0 ± 10.1** | **−42%** |
| 每个数字的 draws | 1.93 | **0.92** | 每项少一遍 |
| 冻结帧内隐藏伤害数字省下的时间 | 1.89 ms | **1.32 ms** | **−0.57 ms** |
| 冻结帧内隐藏伤害数字省下的 draws | 308.9 | 147.1 | −52% |
| 场景总绘制（基线运行） | 638.7 draws/帧 | 397.9 draws/帧 | 运行间种群不同，差值含约 ±75 draws 漂移，不作为收益依据 |

配对指标是本轮唯一可信的收益读数；两次运行的总绘制量本来就随末帧种群摆动，不能直接相减。

### 视觉对比

评审样张用生产主题函数渲染，深色/日照/苔地三种地面 × 普通/暴击两种字号 × 五种数量级。`--shadow=1` 只是把改动前那四项常量加回样张自己的 Theme 副本，因此前后差异精确对应被删掉的那一遍。

- `artifacts/reviews/dn_theme_before.png` / `dn_theme_after.png`：整张样张
- `artifacts/reviews/dn_compare_dark_normal.png`、`dn_compare_dark_critical.png`、`dn_compare_bright_critical.png`：8 倍放大对照
- `artifacts/reviews/dn_theme_diff.png`：逐像素变化图

量化：整张样张 2,073,600 像素中 10,498 像素变化（0.51%），且全部落在 6 条飘字行内（阴影偏移区 + 字边缘抗锯齿），说明带底、标签文字逐像素未变。

结论：深色地面上对比度基本持平（描边仍在），亮色地面上阴影原本也帮不上多少，反而少了一层深色涂抹。

### 回归

| 检查 | 结果 |
|---|---|
| `damage_number_animator_test` | 232 checks / 0 failures |
| `element_reaction_test` | 69 checks / 0 failures |
| `damage_number_visual_review` | 338 checks / 1 failure，与改动前**同一项**（`critical popup recycled after lethal target freed`，改动前已存在） |
| `combat_hitch_regression_test` | 99 checks / 2 failures；把阴影加回去重跑仍是同样 2 项（商店卡片皮肤），与本改动无关 |

### 剩余空间

改动后伤害数字仍是 173 draws/帧，因为它还是"一个数字一个 CanvasItem、一个 draw"。要再往下只有 P0：把飘字合并进单一 CanvasItem。代价是 `DamageNumberAnimator` 与 5 个断言 Label 节点的测试（`damage_number_visual_review`、`damage_number_animator_test`、`combat_hitch_regression_test`、`element_reaction_test`、`enchantment_order_test`）需要同步重构，属于需要先出方案再动手的改动。

## 已落地改动（P1：反应文字 4 遍 → 2 遍）

改动位置：[element_reaction_text.gd](../../scripts/effects/element_reaction_text.gd:77) 的 `_draw`，删除 `Vector2(1, 1)` 那对偏移绘制（1 px 阴影），保留原点处的 2 px 描边与正文。原因与伤害数字相同：阴影是独立一遍。

| 指标 | 改动前 | 改动后 | 变化 |
|---|---:|---:|---|
| 反应文字成本（交替帧配对） | 124.4 ± 8.0 draws/帧 | **60.5 ± 3.9** | **−51%** |
| 每个条目的 draws | 3.68 | **1.82** | 4 遍 → 2 遍 |
| 冻结帧内隐藏它省下的时间 | 0.94 ms | **0.69 ms** | −0.25 ms |
| 冻结帧内隐藏它省下的 draws | 176.4 | 87.2 | −51% |

视觉样张：`artifacts/reviews/reaction_text_{before,after}.png`（雷火爆发/导电 × 5 个动画时刻 × 3 种地面）、`rt_compare_dark.png`、`rt_compare_bright.png`、`reaction_text_diff.png`。变化像素 4,314 / 2,073,600（0.21%），全部落在文字行内。观感：暗底上略"轻"但仍清楚，亮底上反而少了一层深色涂抹。

回归：`element_reaction_test` 69 checks / 0 failures。

## 两处改动合计

| 指标 | 数值 |
|---|---:|
| 每帧少掉的绘制提交 | 约 189 draws（298.1→173.0 与 124.4→60.5） |
| 冻结帧提交耗时 | 约 −0.82 ms（1.89→1.32 与 0.94→0.69） |

两处都是"去掉一次独立绘制"，属于低风险改动；剩下的 233 draws 靠它们已经压不动，需要 P0 或内容密度调整。

## P0 第一步：伤害数字交给单一图层绘制（默认关闭）

新增 [damage_number_layer.gd](../../scripts/effects/damage_number_layer.gd)：一个 CanvasItem 画出父节点下所有活跃飘字。Label 仍然负责池、主题、预算和动画时钟，只在分批模式下把文本清空、改由图层绘制。开关是运行时标志 `damage_numbers_batched`（默认 false，所以线上行为不变），普查工具用 `--batched-numbers` 打开。

### 合批的关键不是"合并成一个节点"

第一版把所有数字放进一个 `_draw` 却只省了 21%，原因是被两次打断合批：

1. **每个数字一次 `draw_set_transform`**（为了应用缩放）会切断合批；
2. **描边与填充交替**（描边₁、填充₁、描边₂、填充₂…）每交替一次就断一批。

最终结构：缩放为 1 的数字用无变换绘制，**先画全部描边、再画全部填充**；弹出期（缩放 0.84→1.0）的数字按 0.05 分桶，每桶共享一个变换。另外把字色、字号、字体、描边参数在生成时拷到节点上，帧内不再查主题（160 个数字 × 约 8 次主题查询是上一版吃掉收益的主因）。

### 性能

| 指标 | Label 自绘（现状） | 单一图层（P0） | 变化 |
|---|---:|---:|---|
| 伤害数字成本（交替帧配对） | 172.6 ± 10.0 draws/帧 | **7.6 ± 1.1** | **−96%** |
| 冻结帧内隐藏它省下的 draws | 150.9 | **1.8** | −99% |
| 冻结帧内隐藏它省下的时间 | 1.42 ms | **1.17 ms** | −0.25 ms |

**要诚实看这行毫秒**：提交次数少了 149 次，但墙钟只省 0.25 ms。因为绘制 160 条字符串是"命令构建"受限，不是"提交次数"受限——图层自己的命令构建约 1.17 ms，Label 约 1.42 ms。桌面（D3D11/ANGLE）上每次提交很便宜，所以这 149 次省不下多少；Android 驱动的每次提交更贵，理论上收益更大，但本机没有真机数据，不能替它下结论。

### 视觉一致性

样张：`artifacts/reviews/dn_mode_compare_zoom.png`（普通 99999）、`dn_mode_compare_critical.png`（暴击 1000000）。

整张 1920×1080 样张逐像素比较：**16,245 / 2,073,600 像素不同（0.78%）**，差异集中在描边抗锯齿边缘（最大通道差 251，属于边缘半透明像素互换），文字位置、字号、颜色、描边宽度在 6–8 倍放大下一致。

对齐过程中修掉两个真实 bug：清除 Label 文本会让控件尺寸塌成 0（改用共享常量取矩形中心）；偏移量必须从"矩形中心"而非"矩形左上"起算。

### 回归（默认关闭，因此线上路径不变）

| 检查 | 结果 |
|---|---|
| `damage_number_animator_test` | 232 checks / 0 failures |
| `element_reaction_test` | 69 checks / 0 failures |
| `damage_number_visual_review` | 338 checks / 1 failure（与改动前同一项） |
| `combat_hitch_regression_test` | 99 checks / 2 failures（同样两项存量失败） |

### 打开默认之前还缺什么

1. 三个测试只在**分批模式**下才会失败，需要改断言：`combat_hitch_regression_test`（池子子节点数会多一个图层）、`element_reaction_test`（读 `.text`，分批模式下文本已被清空，应读 `display_text`）、`damage_number_visual_review`（读 `get_theme_font_size/color`，应读节点字段）。
2. `damage_number_animator_test._pixels()` 现在比较两个 Label；分批模式下两侧都会是空白，会变成"假通过"。应改成 Label 画一侧、图层画另一侧，并允许抗锯齿容差。
3. 真机验证：本轮桌面数据不支持"打开默认就能提速"，需要用手机跑一次 `--enchanted` 压力场景再决定。
