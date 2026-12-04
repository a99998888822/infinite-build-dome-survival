# 模拟侧分段计时：帧时间到底花在哪（2026-12-01）

承接 [render_submission_20261201.md](render_submission_20261201.md)：那轮证明“合并 draw call”不换帧数、渲染侧合计只有约 3.4 ms，于是本轮把**脚本侧逐阶段插桩**，回答“压力预设 20–25 ms 的帧时间里，代码花在哪”。

## 0. 结论

1. 插桩 10 个阶段后，**脚本侧只占整帧约 35%**（压力预设、36 敌）。最大单项是**敌人移动 `move_and_slide`：约 4.0–4.7 ms/帧（18%）**，其余阶段全部 <2.5%。
2. **敌人自碰撞不是成本来源**：去掉自碰撞反而更慢（25.4 vs 41.9 FPS；`enemy_move` 10.9 vs 4.4 ms/帧）。原因是不再互相顶开之后敌人叠在玩家身上，触发更多接触伤害与击退，移动查询反而更重。这同时说明上一轮加的“怪物体积碰撞”既正确也便宜。
3. **剩下约 65% 仍未插桩**，按性质分三类：引擎侧（渲染提交/呈现、物理引擎内部）、特效脚本（35 个带逐帧回调的脚本）、投射物脚本。要继续必须补这两块，其中特效脚本是最后一个“可能藏着大项”的地方。

## 1. 方法

新增 [frame_profiler.gd](../../scripts/battle/frame_profiler.gd)：`--profile-phases` 开启，默认关闭时 `begin()` 不读时钟、`finish()` 一个分支即返回，正式运行零成本。阶段按 `Time.get_ticks_usec()` 成对包裹，累计总时长/调用数/单次峰值。

包裹的位置（语义不变，只在外层加计时）：

| 阶段 | 位置 |
|---|---|
| `enemy_tick` + 子项 `enemy_status` / `enemy_special` / `enemy_move` / `enemy_contact` / `enemy_visual` | `EnemyController`（含 4 个子类：蝙蝠、蝙蝠音波、铁甲骑士、地下狼） |
| `player_tick` | `PlayerController._physics_process` |
| `weapon_tick` / `weapon_auto_attack` | `ActiveWeaponCasting.tick/auto_attack` |
| `wave_manager` | `WaveManager._process` |
| `hud` | `BattleHUD._process` |
| `status_visual` / `status_visual_flush` | `EnemyStatusVisual` |
| `damage_numbers` | `DamageNumberAnimator.advance` |
| `sonic_wave` | `EchoBatSonic._physics_process` |

注意：`enemy_tick` 是父桶，子项包含在它内部；不要把两者相加。

## 2. 压力预设（5 武器 15 附魔、36 敌）

两次运行，帧均值 21.8 ms / 26.3 ms（38–46 FPS，本预设轮间波动很大）：

| 阶段 | 占测量窗口 | 每帧毫秒 | 单次 | 峰值 |
|---|---:|---:|---:|---:|
| `enemy_tick`（父桶） | 23.9% / 23.3% | 5.2 / 6.1 ms | 106 / 105 µs | 1.8 / 1.1 ms |
| └ `enemy_move`（`move_and_slide`） | **18.4% / 18.0%** | **4.0 / 4.7 ms** | 93 / 96 µs | 1.7 / 1.1 ms |
| └ `enemy_status` | 1.6% / 1.4% | 0.34 / 0.37 ms | 7.0 / 6.4 µs | 0.9 / 0.6 ms |
| └ `enemy_contact` | 1.2% / 1.1% | 0.25 / 0.29 ms | 6.2 / 6.2 µs | 0.6 / 0.3 ms |
| └ `enemy_special` | 0.5% | 0.10 / 0.12 ms | 2.3 µs | — |
| └ `enemy_visual` | 0.4% | 0.08 / 0.10 ms | 2.2 µs | — |
| `hud` | 2.4% / 2.4% | 0.53 / 0.63 ms | 364 / 425 µs | 5.7 / 5.5 ms |
| `wave_manager` | 1.9% / 1.9% | 0.42 / 0.50 ms | 288 / 335 µs | 31 / 31 ms |
| `weapon_auto_attack` | 1.1% / 1.1% | 0.23 / 0.29 ms | 161 / 201 µs | 5.9 / 6.8 ms |
| `player_tick` | 0.9% | 0.20 / 0.25 ms | 124 / 128 µs | — |
| `status_visual_flush` | 0.8% | 0.18 / 0.21 ms | 7 / 10 µs | — |
| `damage_numbers` | 0.5% | 0.12 / 0.13 ms | 114 / 127 µs | — |
| `weapon_tick` | 0.4% | 0.09 / 0.11 ms | 60 / 72 µs | — |
| `status_visual` | 0.4% | 0.09 / 0.08 ms | 3–4 µs | — |
| `sonic_wave` | 0.1% | 0.02 / 0.04 ms | 19 / 16 µs | — |
| **合计** | **约 35%** | 约 7.7 / 9.1 ms | | |

## 3. 轻量预设（内置长枪、6 敌、帧均值 7.1–7.6 ms / 131–142 FPS）

| 阶段 | 占窗口 | 每帧毫秒 |
|---|---:|---:|
| `enemy_tick` | 4.9% / 4.8% | 0.37 / 0.37 ms |
| `hud` | **4.6% / 4.6%** | 0.35 / 0.33 ms |
| `wave_manager` | 1.2% | 0.09 ms |
| `weapon_auto_attack` | 0.9% | 0.07 ms |
| `player_tick` | 0.5% | 0.04 ms |
| 其余 | <1% | <0.03 ms |
| **合计** | 约 12.5% | 约 0.95 ms |

轻量预设里 **HUD 与敌人逻辑同量级**：每帧无条件 `_refresh_all()` 在 140 FPS 下占 4.6%。

## 4. 敌人自碰撞的价格（A/B）

`--no-enemy-collision`（[enemy_controller.gd](../../scripts/enemies/enemy_controller.gd) 里的 A/B 开关，默认关闭即保留自碰撞）：

| 配置 | FPS（中位，n=2） | p50 | `enemy_move` |
|---|---:|---:|---:|
| 有自碰撞（现状） | **41.9**（38.0–45.9） | 17.5 ms | **4.4 ms/帧**（94 µs/次） |
| 无自碰撞 | 25.4（22.8–27.9） | 32.3 ms | 10.9 ms/帧（148 µs/次） |

玩家血量两种配置都保持 1000、状态都是 `wave_combat`，不是“玩家死了导致窗口失真”。解释：不互相顶开时敌人全部叠在玩家身上，接触伤害与击退频率大幅上升（击退分支也要 `move_and_slide`，且位移更长、查询更重）。**结论：自碰撞保留，别为省帧去掉它。**

## 5. 还没插桩的 65%：下一步

| 类别 | 规模 | 怎么补 |
|---|---|---|
| 特效脚本 | 35 个脚本带 `_process`/`_physics_process`（水波、冰场、落雷、火焰地面、光辉剑、黑洞、风刃、电火花、等离子球、木箭、粒子世界、敌人地面阴影、受击反馈…） | 先只包压力预设实际用到的 10–12 个，再加 `effects` 汇总桶 |
| 投射物 | `projectile_instance`、`coin_projectile`、`grenade_projectile`、军刀/炉火运行时 | 同上，按 `_physics_process` 包裹 |
| 引擎侧 | 渲染提交/呈现（上一轮的 fill-rate 结论）、物理引擎（36 体 `move_and_slide` 已在里面，占 18%） | 引擎不可插桩，只能用消融法与 `--cpu-samples/--wait-samples` 推断 |

## 6. 现在就能做的小项（有数据支撑，尚未改）

1. **HUD 每帧全量刷新**：0.35–0.63 ms/帧（轻量预设 4.6%、压力 2.4%）。加脏检查或 20 Hz 节流预计省 0.3–0.5 ms/帧。
2. **`wave_manager._process`**：0.42–0.50 ms/帧（1.9%），其中 `_flush_reward_hud` 与 `_process_pending_rewards` 每帧都跑；可加“无待处理即早退”。
3. 其余阶段都在噪声量级，不值得动。

以上两项都要单独 A/B（≥3 轮）再合入，且 HUD 刷新涉及 UI 断言，需要跑 `hud_native_layout_test`、`battle_hud_damage_test` 等。

## 7. 测试

本轮包裹了敌人/玩家/武器/HUD/状态视觉/数字动画六个入口，语义不变。回归（无头）：

| 套件 | 结果 |
|---|---|
| `enemy_crowd_limit_test` | 28 / 0 |
| `difficulty_balance_test` | 206 / 0 |
| `night_evacuation_test` | 50 / 0 |
| `underworld_wolf_hit_feedback_test` | 168 / 0 |
| `damage_number_animator_test` | 234 / 0 |
| `mobility_jump_timing_test` | 143 / 0 |
| `wave_pressure_test` | 328 / 0 |
| `dense_combat_regression_test` | 45 / 0 |
| `hud_native_layout_test` | 31 / 0 |
| `active_combat_integration_test` | 145 / **5**（书页冷却、熔炉施放、重施拒绝等）——**既有失败**：把本轮加的两个包裹临时撤掉后复跑，仍是同样 5 项，与插桩无关 |

## 8. 复现

```powershell
$godot = 'E:\engineSoftware\Godot_v4.7.1-stable_win64.exe\Godot_v4.7.1-stable_win64.exe'
$env:APPDATA = (Join-Path (Get-Location) '.tmp\probe_appdata')
python scripts\tools\run_godot_background.py --godot $godot --log artifacts\reports\enemy_crowd\sub_heavy_1.log `
  --timeout 400 -- --path . --scene res://scenes/tests/preset_perf_probe.tscn -- `
  --index=4 --seconds=12 --profile-phases --output=res://artifacts/reports/enemy_crowd/sub_heavy_out_1.json
# 去掉自碰撞对照：追加 --no-enemy-collision
```

新增 `FrameProfiler` 后需要让 Godot 重扫全局类：`--headless --editor --path . --quit`（本次已执行，`.godot/global_script_class_cache.cfg` 已含 `FrameProfiler`）。

原始数据：`artifacts/reports/enemy_crowd/sub_heavy_out_*.json`、`nocoll_heavy_out_*.json`、`phase_light_out_*.json`。

## 9. 未提交

按 AGENTS.md 未提交。本轮新增/修改：`scripts/battle/frame_profiler.gd`（新）、敌人 5 个脚本与玩家/武器施法/波次管理器/HUD/状态视觉/数字动画的计时包裹、`scripts/enemies/enemy_controller.gd` 的 `--no-enemy-collision` A/B 开关、本文档。所有包裹在未加 `--profile-phases` 时零成本。
