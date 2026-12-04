# 怪物碰撞体与同屏上限（2026-11-30）

> 2026-12-02 后续：夜间撤离机制已整体移除，文中与 `night_evacuation.gd` 及其回归相关的条目仅作历史记录。

两条规则：**怪物之间互相顶开，不再完全重叠**；**同屏普通怪上限 36，小 Boss 不计入**。
第二版修正了两个副作用：命中范围回到改动前；金币交易压力阈值与同屏上限解耦。

## 0. 结论

1. 同屏普通怪 72 → **36**，小 Boss（精英）在配额之外。同一构建、同一台机器上，压力方案 **20.7 → 34.8 FPS**，p50 **43.9 → 22.4 ms**，模拟推进 **0.88× → 0.98×**（不再半速）。
2. 怪物现在会互相顶开，但**碰撞体保持原尺寸**。原因：Godot 2D 的碰撞层按 body 生效、不按 shape，而 AoE／扫掠武器直接用 `intersect_shape` 读物理体——**物理体就是命中体**。想同时要“半个视觉的小碰撞体”就得改掉十余处武器查询（热路径），本次选择命中范围完全不变。
3. 金币交易压力阈值改用固定基准 `CROWD_PRESSURE_BASIS = 72`，阈值回到 **22 / 15**，不再随同屏上限漂移。
4. 顺带发现并修掉一个真实卡顿源：草地／岩石装饰贴图未导入时，日志里每轮 18 次 `No loader found` + 114 次 `Cannot call method 'get_width' on a null value`，同一配置（上限 72）只有 **20.7 FPS**；此前带这堆报错跑出的压力方案是 **11.1 FPS**。

## 1. 碰撞

### 1.1 之前为什么会重叠

敌人一直是 `CharacterBody2D` 且每个场景都有 `CollisionShape2D`，但 `EnemyController._ready()` 只把**路障、地形、场景物**写进 `collision_mask`，没有写敌人自己的层（layer 2）。所以怪物之间没有任何物理接触，可以全部挤在同一个点上。

### 1.2 现在

| 位置 | 改动 |
|---|---|
| [enemy_controller.gd](../../scripts/enemies/enemy_controller.gd) | 新增 `ENEMY_BODY_LAYER = 2`；`_ready()` 把它加进 mask，怪物互相顶开 |
| 敌人场景 | **形状不动**：幼体 `CapsuleShape2D` 26.4×60（旋转 90°）、蝙蝠 `CircleShape2D` r 9.6、铁甲骑士胶囊 48×102、地下狼胶囊 55×91 |

实测间距（无头夹具）：一只幼体朝站在路上的同类移动，停在 **60.00 / 60.00 px**，两者不重叠；再加一层“命中边界”断言——2px 探针仍在胶囊边缘 1px 处接触、超出 5px 就不再接触。

### 1.3 为什么放弃“视觉一半”的碰撞体

第一版把幼体改成 r 17.5 的圆、蝙蝠改到 r 18.25，结果是：

- 幼体横向命中范围比美术窄约 **12.5px/边**；
- 蝙蝠命中范围几乎翻倍（19 → 36.5 直径），怪物整体更容易被打中。

这两条都是没被要求的行为变化。要摆脱它们只有两条路：

| 方案 | 代价 |
|---|---|
| 物理体 = 小圆，另建命中体 | 武器命中体要逐个重写：`camp_dagger`、`coin_projectile`、`cannon_pellet`、`saber_runtime`、`furnace_runtime`、`mobility_weapon_runtime`、`nightwatch_spear`、`directed_weapon_runtime` 以及 `CombatTargetQuery` 的调用方全部要处理“同一个敌人有两个碰撞体”的去重与解析，属战斗热路径，风险大 |
| 物理体保留原形状（本版） | 碰撞体不再是“视觉一半”，但**防重叠目标仍然达成**，只是间距按各怪原体积算（幼体 60 宽、蝙蝠 19） |

选后者：命中判定与平衡零变化优先。如果之后要做前者，建议单独一轮，并且必须重跑命中类回归（`contact_query_interior`、`continuous_contact`、等离子／水波／落雷套件）与帧率对照。

### 1.4 小 Boss 的技能不会被杂兵卡住

36 只杂兵能把路完全堵死，铁甲骑士的蓄力冲刺和地下狼的腾跃都会撞在杂兵身上。两处移动查询里临时摘掉 `ENEMY_BODY_LAYER`，墙与地形照旧阻挡：

| 位置 | 说明 |
|---|---|
| [elite_rusher.gd](../../scripts/enemies/elite_rusher.gd) 冲刺段 | 只在这一次 `move_and_collide` 期间关闭；玩家本来就有 collision exception |
| [underworld_wolf.gd](../../scripts/enemies/underworld_wolf.gd) 腾跃段 | 空中阶段忽略普通怪，落点仍是锁定点（不会改打别人） |

夹具里在冲刺路径上放一只幼体，骑士仍然走满 **240.0 / 240.0 px**。

## 2. 同屏上限 36（小 Boss 不计入）

| 位置 | 改动 |
|---|---|
| [battle_difficulty.gd](../../scripts/data/battle_difficulty.gd) | `ENEMY_LIMIT` 72 → **36**，三个难度共用；新增 `CROWD_PRESSURE_BASIS = 72` |
| [wave_manager.gd](../../scripts/waves/wave_manager.gd) | 新增 `is_crowd_quota_exempt()`、`ordinary_enemy_count()`；`ordinary_spawn_room()` = `36 − 普通怪数` |
| [night_evacuation.gd](../../scripts/battle/night_evacuation.gd) | 夜袭三条上限判断（增援、猎人、侧翼）改用普通怪计数；猎人属小 Boss，不占配额，删掉“为播报追兵预留一格” |

**小 Boss 的定义**（`EnemyController.is_miniboss()`）：`enemy_data.enemy_type` 为 `elite` 或 `boss`；挑战精英、债务目标原有的 meta 豁免保留。屏幕上可以同时出现 **36 只普通怪 + 若干小 Boss**（单波计划最多 9 只）。

**为什么不是全量计数**：把精英算进配额，满场时精英替换会被自己的人数挡掉，等于删掉“每波至少一只”的承诺。

### 2.1 经济副作用修复

`goblin_trade_system.finish_combat()` 用“基准人数”算剩余敌人阈值。原本传的是实时上限，上限从 72 变 36 后阈值会被动从 22/15 掉到 15/8。现在：

- [wave_manager.gd](../../scripts/waves/wave_manager.gd) 传 `BattleDifficulty.CROWD_PRESSURE_BASIS`（72），函数参数改名为 `crowd_basis`；
- 阈值回到压力 **22**、交易 **15**，与改动前一致；夹具直接断言 `enemy_threshold == 22`。

以后要调阈值，改 `goblin_trades.json` 的 `enemy_ratio` / `enemy_minimum`，不会再被同屏上限顺手改掉。

## 3. 实测（桌面 60 Hz、GTX 1060 / ANGLE、1920×1071、vsync 关）

压力方案（5 武器 15 附魔、侵蚀 200、刷怪 +200%）三态对照：

| 状态 | 平均 FPS | p50 | p99 | 同屏敌人 | 模拟推进 |
|---|---:|---:|---:|---:|---:|
| 最初：上限 72、无自碰撞、装饰贴图**未导入** | 11.1 | 86.9 | 189.7 | 66 | 0.49× |
| 上限 72、已导入、有自碰撞 | 20.7 | 43.9 | 102.9 | 69 | 0.88× |
| **最终：上限 36** | **34.8** | **22.4** | **82.9** | **36** | **0.98×** |

轻量方案（最终状态）：

| 方案 | 武器/附魔 | FPS | p50 | p99 | 模拟推进 |
|---|---|---:|---:|---:|---:|
| 长枪 · 分裂与火焰（内置） | 1 / 2 | 86.0 | 8.0 | 40.8 | 0.94× |
| 理智与侵蚀 · 第8波（内置） | 1 / 2 | 107.2 | 7.0 | 34.3 | 1.00× |
| 木弓电浆炮突击短匕 | 3 / 5 | 101.6 | 7.4 | 35.1 | 0.99× |

读数注意：
- 11.1 → 20.7 这一段**不是**碰撞或上限的功劳，主要是补上了缺失的贴图导入（那 114 次脚本报错本身在吃帧）。同机重复测量有 ±20% 波动，看量级。
- 20.7 → 34.8 是上限 72 → 36 的净效果（同一构建、同样导入状态、同样探针）。
- 压力方案仍未到“稳定 30 且无慢帧”：p99 82.9 ms、每秒 9.2 帧超过 33.33 ms。这属于 `performance_progress_20261127.md` 里仍未定位的尖刺，与本次无关。
- `电浆炮压力测试`（附魔装填失败）和 `长枪与战锤`（负载 131 > 100）仍进不去战斗，与本次改动无关。

## 4. 验证

新增 [enemy_crowd_limit_test.gd](../../scripts/tests/enemy_crowd_limit_test.gd)，**28 项 0 失败**：
幼体/蝙蝠形状与半径（命中范围不变的直接断言）、2px 探针在胶囊边缘接触/超出不接触、移动体停在 60.00 px 不重叠、mask 含 layer 2、同屏上限 36 且三难度一致、36 普通怪 + 2 小 Boss 时普通计数仍 36、真实刷怪计时器不能破限、被拒批次转为欠账、清一只恰好放出一格、小 Boss 冲刺不被杂兵阻断、交易压力基准 72 且阈值为 22。

回归（无头）0 失败：`difficulty_balance` 206、`night_evacuation` 50、`night_growth` 91、`night_lockdown` 36、`route_spatial` 2491、`contact_query_interior` 16040、`erosion_pressure` 123、`challenge_expansion` 96、`dense_combat_regression`、`underworld_wolf_hit_feedback` 168、`enemy_terrain_obstacle` 49。

两处断言按新语义更新（普通怪配额，而不是注册总数）：`spawn_density_test` “raised ordinary crowd cap is enforced”、`night_evacuation_test` “long overtime obeys the ordinary enemy cap”。

**确认与本次无关的既有失败**（把改动临时回退后逐项复跑，结果相同）：`spawn_density_test` 15 项 “full-wave ordinary enemies at least double” 旧锚点、`elite_capsule_test` 6 项胶囊几何、`goblin_trade_test` 2 项、`battle_loading_test` 1 项、`goblin_trade_expansion_test` 1 项、`continuous_contact_test` 3 项；`enemy_terrain_obstacle_test` 在同机 0–2 项之间抖动（同一份代码两次结果不同）。

## 5. 复现

```powershell
$godot = 'E:\engineSoftware\Godot_v4.7.1-stable_win64.exe\Godot_v4.7.1-stable_win64.exe'
$env:APPDATA = (Join-Path (Get-Location) '.tmp\probe_appdata')   # 本机用户目录不可写时
python scripts\tools\run_headless_scene.py --godot $godot --log artifacts\reports\enemy_crowd\crowd_test.log `
  --timeout 240 -- --path . --scene res://scenes/tests/enemy_crowd_limit_test.tscn
python scripts\tools\run_godot_background.py --godot $godot --log artifacts\reports\enemy_crowd\final_all.log `
  --timeout 900 -- --path . --scene res://scenes/tests/preset_perf_probe.tscn `
  -- --seconds=6 --output=res://artifacts/reports/enemy_crowd/final.json
```

## 6. 未提交

按 AGENTS.md 未提交。本次改动：`scripts/data/battle_difficulty.gd`、`scripts/enemies/enemy_controller.gd`、`scripts/enemies/elite_rusher.gd`、`scripts/enemies/underworld_wolf.gd`、`scripts/waves/wave_manager.gd`、`scripts/battle/night_evacuation.gd`、`scripts/rewards/goblin_trade_system.gd`、两个既有测试的断言、新增 `scripts/tests/enemy_crowd_limit_test.gd` + `scenes/tests/enemy_crowd_limit_test.tscn` + `scripts/tools/run_headless_scene.py` + 本文档。

敌人场景未改动（形状与 HEAD 一致）。另：为跑图形对照执行过一次无头编辑器导入，补上了新增草地/岩石装饰缺失的导入，并清掉 7 个源图早已删除的孤儿 `.import`；只影响 `.godot` 缓存与 `.import` 元数据。
