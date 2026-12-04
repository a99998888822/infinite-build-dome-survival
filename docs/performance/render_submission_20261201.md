# 渲染提交优化的尝试与真实成本拆分（2026-12-01）

承接 [uncovered_builds_20261130.md](uncovered_builds_20261130.md)：那份报告的结论是“慢帧都在主线程，疑似渲染提交”。本轮先做当时排第一的候选——**把伤害数字合并成单个图层**，并顺手把渲染成本按类别拆开。

## 0. 结论

1. **伤害数字单图层：draws 大降、帧率反降，已回退为可选开关。**
   普查夹具里 draws 266 → 89（−66%）；实机压力预设 29.4 → 26.7 FPS，轻量预设 121.9 → 98.3 FPS（多轮中位）。原因：图层每帧用 GDScript 重建全部文本命令，而 160 个 Label 仍然逐帧动画——省下的提交抵不过重建成本。
2. **draw call 数量不是这台机器上的瓶颈。** 配对 A/B（冻结模拟、只切可见性）显示：法术特效层只有 17.6 个 draw 却吃掉 1.84 ms；伤害数字 180 个 draw 值 1.14–1.40 ms；敌人本体 46.5 个 draw 只值 0.19 ms；地面阴影 48 个节点 ≈ 0。**贵的不是 draw 数，是大面积半透明图块的填充率。**
3. **渲染侧可削减的总量只有约 3–4 ms/帧，而压力预设单帧 25 ms（p50）、60 ms（p90）。** 剩下的约 20 ms 在模拟侧（36 敌 AI/物理、15 附魔命中链、约 60 个特效节点逐帧更新、160 个数字标签逐帧动画、HUD）。继续在渲染提交上抠收益很低，下一步应该给模拟侧加分段计时。

## 1. 方法

- **普查夹具** [draw_call_census.tscn](../../scenes/tests/draw_call_census.tscn)：48 只静止敌人 + 7 武器，逐帧手动驱动，**配对帧 A/B**（偶数帧隐藏某类、奇数帧显示），另有冻结模拟后的纯渲染 A/B（`frozen` 段）。隐藏只改 `visible`，并用逐敌血量做泄漏守卫。
- **预设探针** [preset_perf_probe.gd](../../scripts/tests/preset_perf_probe.gd)：走录制台同一套 `RecordingSession`，实机游戏循环帧时间。
- 每项至少 2–3 轮，报中位与区间。

## 2. 伤害数字单图层 A/B（实机，真实录制会话）

开关：`EnemyController.BATCHED_NUMBERS_FLAG`（`damage_numbers_batched`，默认关闭）。图层实现原本就在 [damage_number_layer.gd](../../scripts/effects/damage_number_layer.gd)，本轮把它设为默认开启做 A/B，测完回退。

| 预设 | 关闭（现状） | 开启单图层 | draws 均值 |
|---|---:|---:|---|
| 压力（5 武器 15 附魔、36 敌） | **29.4 FPS**（25.6–31.7，n=3） | 26.7（25.1–28.3，n=3） | 568 → 468 |
| 轻量（内置长枪、1 武器） | **121.9 FPS**（112.1–131.7，n=2） | 98.3（92.7–104.0，n=2） | 202 → 216 |

普查夹具（48 敌 / 7 武器 / 160 个数字）：draws 266 → 89，draws p99 442 → 147，但该夹具的墙钟几乎不变（14.4 → 14.8 ms）。

**为什么更慢**：图层在 `_draw` 里每帧遍历父节点、按字号/文本取缓存 `TextLine`、再按缩放桶 `draw_set_transform` 分批重画；而标签本身的动画（位移/缩放/透明度）照旧每帧进行。也就是“少提交的绘制”小于“每帧重建的命令”。

代码里保留了开关与这段测量结论（[enemy_controller.gd](../../scripts/enemies/enemy_controller.gd) 中 `BATCHED_NUMBERS_FLAG` 的注释），需要压 draw 预算的场景仍可手动开启。

## 3. 渲染成本按类别拆开（配对冻结 A/B）

同一夹具、冻结模拟后只切换可见性（每项一次运行，n=1，配对 120 帧）：

| 隐藏的类别 | 省下 draw | 省下帧时间 | 备注 |
|---|---:|---:|---|
| 法术特效层（`spell_vfx`） | 17.6 | **1.84 ms** | draw 很少但面积大 → 填充率 |
| 伤害数字（`combat_damage_number.gd`） | 158（类别口径 180） | **1.14–1.40 ms** | 160 个 Label |
| 状态图标 / 冰火（`status_visual`） | −0.3 | −0.02 ms | 基本免费 |
| 敌人本体（`enemies`） | 46.5 | 0.19 ms | 小图块 |
| 敌人地面阴影（`enemy_ground_shadow.gd`） | 1.0 | **−0.06 ms** | 48 个节点几乎免费，不必动美术 |

冻结帧本身只有约 1.5–3 ms（没有模拟），所以这些差值就是**纯渲染**的份额。

结论：渲染侧合计约 **3.4 ms**（1.84 + 1.14 + 0.19），与压力预设 p50 24.7 ms 相比只占 ~14%。

## 4. 正确的结论与下一步

1. **停止在 draw call 合并上投入。** 少 draw 不换帧数（数字单图层实测 −9% / −19%）。
2. **渲染侧唯一剩下的杠杆是填充率**：大块半透明法术图块的面积/层数。理论上限约 1.8 ms，而且会改视觉，需要美术点头，性价比一般。
3. **真正的大头在模拟侧（约 20 ms/帧）**，但目前只被插桩了约 7%（`weapon_impacts`、`take_damage`、`chain_loop` 等）。下一步应该按这个顺序加分段计时（CLI 开关包裹 `Time.get_ticks_usec()`，关闭时零成本）：
   - `EnemyController._physics_process`（36 敌 × 每帧最多 3 个物理步）
   - 特效节点的逐帧更新（约 60 个 Node）
   - 伤害数字动画器（160 个标签的位移/缩放）
   - 武器施法与命中链（已有部分插桩）
   - HUD 刷新
   先回答“20 ms 花在哪”，再决定改什么；不要再用单点猜测。
4. 之前那份报告的其余条目仍然有效：vsync / OBS 录制链路、真机采样、六个旧实验开关按 36 敌口径取舍。

## 5. 测试

本轮代码改动只有一个注释（默认值回退到改动前），另外探针加了慢帧上下文与 `--autocast/--diag/--capture`。
运行：`damage_number_animator_test` 234/0、`vfx_review_regression_test` 54/0、`damage_event_copy_test` 95/0、`hud_native_layout_test` 31/0；
`battle_hud_damage_test` 34/1：`lethal hit agrees with combat number and dead target cannot double count` 失败——该断言只涉及伤害计量与致死钳制，本轮没有改动相关代码（`battle_hud.gd` 在工作区里本来就有未提交改动），判为既有失败，待单独确认。

## 6. 复现

```powershell
$godot = 'E:\engineSoftware\Godot_v4.7.1-stable_win64.exe\Godot_v4.7.1-stable_win64.exe'
$env:APPDATA = (Join-Path (Get-Location) '.tmp\probe_appdata')
# 类别成本（配对冻结 A/B）
python scripts\tools\run_godot_background.py --godot $godot --log artifacts\reports\enemy_crowd\hide_spell_vfx.log `
  --timeout 400 -- --path . --scene res://scenes/tests/draw_call_census.tscn -- `
  --frames=180 --hide=spell_vfx --output=res://artifacts/reports/enemy_crowd/hide_spell_vfx_out.json
# 伤害数字单图层 A/B（实机）：探针加 --legacy-damage-numbers 对照，或临时把默认值改回 true
python scripts\tools\run_godot_background.py --godot $godot --log artifacts\reports\enemy_crowd\ab_heavy_on_1.log `
  --timeout 400 -- --path . --scene res://scenes/tests/preset_perf_probe.tscn -- `
  --index=4 --seconds=10 --output=res://artifacts/reports/enemy_crowd/ab_heavy_on_out.json
```

原始数据：`artifacts/reports/enemy_crowd/hide_*_out.json`、`ab_*_*.log`、`census_*_out.json`。

## 7. 未提交

按 AGENTS.md 未提交。本轮改动：`scripts/enemies/enemy_controller.gd`（注释记录测量）、`scripts/tests/preset_perf_probe.gd`（慢帧上下文、`--diag`、`--autocast`、`--capture`、玩家血量）、本文档。
