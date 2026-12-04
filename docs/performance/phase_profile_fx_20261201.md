# 帧时间归因（二）：特效脚本、投射物与波次管理器（2026-12-01）

承接 [phase_profile_20261201.md](phase_profile_20261201.md)（第一版只包了敌人/玩家/武器/HUD 等 10 个阶段，脚本侧看到约 35%，剩下的 65% 里还混着**特效脚本、投射物脚本**）。本轮把这两类补齐，得出完整归因。

## 0. 结论

1. **特效脚本几乎不花钱**：压力预设里全部 `fx_*` 桶加起来只有 **约 3% 帧时间**（水波 0.02%、落雷 0.12%、火焰地面 0.32%、元素反应 0.31%、地面阴影 0.76%…）。法术特效的成本确实在**绘制/填充率**，不在脚本——与上一轮消融结论一致。
2. **投射物里最贵的是赤铜炉灯的逐帧更新**：`proj_lamp` 占 **2.7–3.0%**（600–680 µs/次），其余 `proj_hammer` 1.1%、`proj_grenade` 0.9%、`proj_domain` 0.8%，几乎都低于 1%。
3. **波次管理器完全不是瓶颈**：`wave_manager` 只占 1.3–1.4%，四个子桶（奖励刷新 0.01%、压力采样 0.01%、刷怪计时 0.44~0.49%、欠账补刷 0.54~0.69%、经济 tick 0.01%）都很小。上一版看到的 190 ms 峰值是随机尖刺落在这一帧，没有复现。
4. **脚本侧合计 39–42%**，其中 **敌人移动 `move_and_slide` 独占 18.6–22.2%**（约 6–7 ms/帧）；剩余 ~58–60% 是引擎侧（渲染提交/呈现、物理引擎内部）。**代码侧的可优化空间基本到头了。**

## 1. 方法修正（重要）

第一版的百分比被高估，原因有两个，本轮已修：

1. **把插桩 reset 放在场景加载之前**：`RecordingSession.prepare()` 会实例化整个 `game_root`，那段加载时间（含首次资源/管线加载）被算进桶里。现在 reset 放在**预热之后、采样循环之前**。
2. **采样循环会把 >250 ms 的帧当成加载停顿丢弃**（`if frame_ms > 250.0: continue`），所以会出现「桶的峰值（1.58 s / 278 ms）大于上报的帧最大值」的情况——**尖刺是真实存在的，只是没进 `wall_ms` 统计**。看尖刺要看桶峰值。

另外发现一个**测量 bug**：`proj_projectile` / `proj_spear` 在轻量预设那次运行里给出 8184 次调用、总时长 3.7×10⁶ ms、单次峰值 1.58 s（同一次运行丢弃后最大帧只有 50 ms），数量级上不可能。这两个桶本轮**不采信**，待查（怀疑与这两个脚本的调用时机有关，其他 47 个被包裹的函数都正常）。

## 2. 压力预设完整归因（5 武器 15 附魔、36 敌、20 秒窗口）

两次运行，帧均值 33.5 ms（29.8 FPS）、36–37 敌、draws 527–548：

| 阶段 | 占帧 | 每帧 | 单次 |
|---|---:|---:|---:|
| **`enemy_move`（`move_and_slide`）** | **18.6% / 22.2%** | **6.2 / 7.4 ms** | 109 / 118 µs |
| `proj_lamp`（赤铜炉灯） | 3.00% / 2.67% | 1.0 / 0.9 ms | 679 / 600 µs |
| `hud` | 1.37% / 1.26% | 0.46 / 0.42 ms | 461 / 421 µs |
| `wave_manager`（父桶） | 1.39% / 1.33% | 0.47 / 0.45 ms | 466 / 446 µs |
| └ `wm_drain`（欠账补刷） | 0.69% / 0.54% | 0.23 / 0.18 ms | 230 / 183 µs |
| └ `wm_spawn`（刷怪计时） | 0.44% / 0.49% | 0.15 / 0.16 ms | 146 / 164 µs |
| └ `wm_pressure` / `wm_rewards` / `wm_finance` | 0.01~0.02% | <0.01 ms | <6 µs |
| `enemy_status` | 1.4% | 0.35–0.47 ms | 7 µs |
| `enemy_contact` | 1.1% | 0.27–0.36 ms | 7 µs |
| `proj_hammer` / `proj_grenade` / `proj_domain` | 1.1% / 0.9% / 0.8% | 0.2–0.3 ms | 216 / 44 / 236 µs |
| `fx_ground_shadow` | 0.76% | 0.15–0.26 ms | 8 µs |
| `player_tick` | 0.7–0.9% | 0.2 ms | 132–136 µs |
| `status_visual_flush` / `status_visual` | 0.67% / 0.23% | 0.12 ms | 11 / 4 µs |
| `scheduler` | 0.54% | 0.21 ms | 208 µs |
| `fx_wind` / `fx_light_sword` / `fx_fire` / `fx_reaction` | 0.52% / 0.48% / 0.32% / 0.31% | 0.1–0.2 ms | 150/77/18/5 µs |
| `fx_hit_feedback` | 0.50% | 0.19 ms | 9 µs |
| `enemy_special` / `enemy_visual` | 0.49% / 0.34% | 0.1 ms | 2–3 µs |
| `damage_numbers` | 0.35% | 0.14 ms | 137 µs |
| `fx_black_hole` / `fx_electric_spark` / `fx_lightning` / `fx_thunder_fire` / `fx_particles` / `fx_water` / `fx_status_extra` / `fx_sorted_visual` | 0.15% / 0.15% / 0.12% / 0.05% / 0.03% / 0.02% / 0.02% / 0.01% | 全部 <0.06 ms | — |
| `proj_coin` | 0.04% | 0.02 ms | 3 µs |
| **脚本侧合计（不含 `enemy_tick` 父桶）** | **39.4% / 41.8%** | 约 13–14 ms | |

轻量预设（内置长枪、7 敌、帧均值 11.2 ms）同样是 `enemy_move`（6.8%）> `hud`（3.2%）> `weapon_auto_attack`（1.4%）> 其余。

## 3. 归因结论

```
单帧 ~33 ms（36 敌、压力预设）
├─ 脚本侧            ≈ 13–14 ms   (39–42%)
│  ├─ 敌人移动        ≈ 6–7 ms     ← 唯一的大项（kinematic move_and_slide）
│  ├─ 投射物/灯       ≈ 1.5 ms
│  ├─ HUD/波次/状态   ≈ 1.2 ms
│  └─ 全部特效脚本    ≈ 1.0 ms
├─ 渲染可见类别      ≈ 3.4 ms      (上一轮配对消融：法术层 1.84 + 伤害数字 1.14 + 敌人 0.19)
└─ 剩余 ≈ 16 ms      引擎侧：渲染提交/呈现、物理引擎内部、未包裹的引擎回调
```

**代码侧已经基本到头**：剩下的 16 ms 里，物理引擎那部分就是上面 `enemy_move` 之外的内部开销（36 个 kinematic body × 每帧最多 3 个物理步），渲染那部分上一轮已证明“合并 draw call 无用、只有填充率有意义”。

## 4. 现在还能做的（按证据强度）

1. **敌人移动是唯一的脚本大项**（6–7 ms/帧）。可选方向，都有代价：
   - 降低物理步上限（现在 3）——会重新引入低帧慢放（文档 §1.1 已否决）；
   - 减少同屏上限（现已 36）——直接减敌人数量，但那是玩法取舍；
   - 简化移动逻辑（`_process_chase` 里的转向/限速/夜间限速分支）——本次测得 `enemy_move` 的 **93% 在 `move_and_slide` 内部**（`_process_chase` 只有几 µs 的脚本部分），所以改脚本几乎无用，必须动物理。
2. **HUD 每帧全量刷新**（0.42–0.46 ms/帧，1.3%；轻量预设 3.2%）：脏检查或 20 Hz 节流，预计省 0.3–0.4 ms/帧，是最便宜的一项。
3. **`proj_lamp` 3%**：赤铜炉灯每次更新 600–680 µs，比同屏其他所有投射物加起来还多两倍；值得单独看它每 tick 做了什么（本文件未深入）。
4. 特效脚本无需再优化（合计 3%）。
5. 引擎侧：只能靠“少画面积”（填充率）或换渲染后端/降低分辨率类手段，收益与风险都比脚本侧高得多。

## 5. 测试

本轮包裹了 49 个特效/投射物回调与波次管理器子阶段，语义不变。回归（无头）：

| 套件 | 结果 |
|---|---|
| `difficulty_balance_test` | 206 / 0 |
| `night_evacuation_test` | 50 / 0 |
| `night_growth_test` | 91 / 0 |
| `night_lockdown_test` | 36 / 0 |
| `wave_pressure_test` | 328 / 0 |
| `enemy_crowd_limit_test` | 28 / 0 |

开启插桩需要 `--profile-phases`，未开启时每个包裹只多一次布尔判断。

## 6. 复现

```powershell
$godot = 'E:\engineSoftware\Godot_v4.7.1-stable_win64.exe\Godot_v4.7.1-stable_win64.exe'
$env:APPDATA = (Join-Path (Get-Location) '.tmp\probe_appdata')
python scripts\tools\run_godot_background.py --godot $godot --log artifacts\reports\enemy_crowd\fx4_heavy_1.log `
  --timeout 500 -- --path . --scene res://scenes/tests/preset_perf_probe.tscn -- `
  --index=4 --seconds=20 --profile-phases --output=res://artifacts/reports/enemy_crowd/fx4_heavy_out_1.json
```

数据：`artifacts/reports/enemy_crowd/fx4_heavy_out_*.json`、`fx3_heavy_out_1.json`、`fx2_*_out_*.json`。

## 7. 未提交

按 AGENTS.md 未提交。本轮改动：49 个特效/投射物脚本加计时包裹（单头文件插入，函数体原样保留）、`wave_manager.gd` 的 5 个子阶段、`preset_perf_probe.gd` 把 reset 移到预热之后、本文档。
