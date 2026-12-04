# 未覆盖武器 / 法术的卡顿调查与尖刺取证（2026-11-30）

承接 [enemy_crowd_and_bodies_20261130.md](../main/enemy_crowd_and_bodies_20261130.md) 与 [performance_progress_20261127.md](../../performance_progress_20261127.md)。
问题：录制预设已经不卡了，但**预设里没出现过的武器和法术**是否还会卡？数值类卷轴（力量/智慧/领域/精准/致命）不在范围内。

## 0. 结论

1. **“换了预设没测过的武器/法术就掉帧”这个假设不成立。** 在 36 只满场、波 10、单把 5 级武器的统一条件下，14 个未覆盖对象的平均帧率落在 **45.8–73.3 FPS**，和“只有一把守夜长枪”的基线（45.9 FPS）同一个区间；而同一配置重复跑的波动就有 ±50%（57.5 / 83.8 / 43.0 FPS）。决定帧率的仍是**人群 + 每秒特效实例**，不是哪一件法术。
2. **尖刺（100–220 ms）与武器/法术名单无关**：同一配置重复三次，最大帧 50 / 92 / 110 ms；内置“长枪·分裂与火焰”一次跑出 **221 ms**，另一次只有 48 ms。尖刺是**随机的、低频**事件，出现在所有构筑里。
3. **尖刺发生的那一帧，特效层节点数和 draw call 都没有异常**（fx 4–6、draws≈该用例均值），所以不是“某个法术实例化的代价”。
4. **CPU / 等待采样给出方向**：>30 ms 的慢帧里主线程 CPU 占用约 94%（进程也在 100% 附近）→ **主线程自己在忙**，不是在等 GPU；1348 个采样里只有 1 次是主线程 0% 而其它线程 186%（渲染线程停顿）。也就是说剩下的成本集中在**主线程的引擎侧工作（渲染提交/物理）**，而项目里的 `DIAGNOSTICS` 桶只覆盖了整帧的约 7%。
5. 两个真正需要补测的对象：`weapon_hand_cannon`、`weapon_saber` 站桩时 **0 伤害（没触发）**，这两件今天的数据无效。唯一有“结构性额外成本”的是**龙卷（scroll_tornado）**：它增加常驻特效节点（fx 9–14 vs 基线 5），放大组合里是最慢的一档（36.5 FPS）。

## 1. 覆盖缺口

预设（4 个方案）实际用到 **10/16 武器、12/25 卷轴**：

| 类别 | 未出现在任何预设里 |
|---|---|
| 武器（6） | `weapon_mutant_tentacle`（异化触手）、`weapon_camp_dagger`（营地短匕）、`weapon_meteor_flail`（陨石摆锤）、`weapon_hand_cannon`（手持火炮）、`weapon_furnace`（熔炉）、`weapon_saber`（斩马刀） |
| 特效类卷轴（8） | `scroll_tornado`（龙卷）、`scroll_radial`（环射）、`scroll_orbit`（环绕）、`scroll_giant`（巨弹）、`scroll_guard`（格挡）、`scroll_satellite`（卫星）、`scroll_bounce`（反弹）、`scroll_pierce`（穿透） |
| 纯数值卷轴（5，本次不计） | `scroll_might`、`scroll_wisdom`、`scroll_domain`、`scroll_precision`、`scroll_lethality` |

## 2. 单件矩阵

条件：波 10、难度 1、侵蚀 0、刷怪 +300%、等级 10、一把 5 级武器（卷轴用例统一用守夜长枪，穿透用木弓）、玩家 1000 血 / 300 护甲 / 2000 盾、所有武器强制自动施法。人群饱和在 36。

| 用例 | FPS | p50 | p90 | max | 特效节点 | draws |
|---|---:|---:|---:|---:|---:|---:|
| C00 只有守夜长枪（基线） | 45.9 | 13.9 | 44.5 | 84.8 | 4.1 | 191 |
| S_tornado 龙卷 | 59.7 | 10.5 | 36.4 | 53.1 | 7.0 | 217 |
| S_radial 环射 | 53.0 | 12.5 | 39.5 | 73.6 | 4.1 | 240 |
| S_orbit 环绕 | **73.3** | 9.9 | 27.8 | 46.8 | 4.8 | 218 |
| S_giant 巨弹 | 45.8 | 15.6 | 41.0 | 76.6 | 4.1 | 297 |
| S_guard 格挡 | 55.3 | 12.0 | 36.0 | 106.6 | 4.1 | 215 |
| S_satellite 卫星 | 61.2 | 10.8 | 33.8 | 56.2 | 4.1 | 252 |
| S_bounce 反弹 | 49.0 | 14.3 | 40.2 | 128.7 | 4.1 | 264 |
| S_pierce 穿透（木弓） | 54.4 | 11.5 | 38.9 | 71.3 | 4.5 | 286 |
| W_mutant_tentacle 异化触手 | 49.5 | 13.7 | 40.3 | **222.3** | 4.1 | 253 |
| W_camp_dagger 营地短匕 | 46.7 | 14.1 | 43.4 | 126.9 | 4.1 | 260 |
| W_meteor_flail 陨石摆锤 | 46.4 | 14.5 | 42.2 | 151.0 | 4.3 | 215 |
| W_hand_cannon 手持火炮 | 49.7 | 13.2 | 42.6 | 125.0 | 4.0 | 248 |
| W_furnace 熔炉 | 50.4 | 12.5 | 41.3 | 91.0 | 4.3 | 274 |
| W_saber 斩马刀 | 46.4 | 14.7 | 44.8 | 72.4 | 4.0 | 246 |

读数：
- 全部用例的自适应画质几乎全程 **档 0（最简）**，说明 36 只满场 + 任意单武器已经压到预算下限。
- `W_hand_cannon` 和 `W_saber` 的 `weapon_damage` 为空 → 站桩不会开火，**这两行不能当结论**，需要自动走位/瞄准的夹具重测。
- 单件之间 46–73 FPS 的差距基本落在测量噪声里（见 §4.1）。

## 3. 放大组合（多投 + 分裂 + 未覆盖卷轴）

玩家实战里更常见的是叠卷轴，所以补了 5 组，每组跑两次：守夜长枪 + `scroll_multishot` + `scroll_split` + 目标卷轴。

| 组合 | FPS（两次） | 特效节点 | 最大帧 |
|---|---|---|---:|
| 对照（多投+分裂） | 58.0 / 52.6 | 5.3 | 84 / 73 |
| + 龙卷 | **36.5 / 48.1** | **13.9 / 9.2** | 131 / 78 |
| + 反弹 | 43.5 / 60.2 | 5.6 | 131 / 140 |
| + 环射 | 38.0 / 67.8 | 4.1 | 90 / 55 |
| + 巨弹 | 52.1 / 58.7 | 4.1 | 70 / 61 |

只有**龙卷**表现出结构性差异：常驻特效节点从 5 涨到 9–14，两次都是最慢档。其余差距在噪声内；单次最大帧（反弹 140 ms）对照组也能出现 84 ms，属同一随机分布。

## 4. 尖刺取证

采集手段：探针每帧记录 `t / 帧时 / 存活敌人 / 特效层子节点 / draw call / 画质档`，另加 `--cpu-samples --wait-samples` 采主线程和进程 CPU 时间与等待链。

### 4.1 尖刺是随机的，不能归因到构筑

同一配置（异化触手、波 10、36 只满场）在**同一个进程里连跑三次**：

| 次 | FPS | p50 | p99 | max | draws |
|---|---:|---:|---:|---:|---:|
| 1 | 57.5 | 11.0 | 60.4 | 91.9 | 266 |
| 2 | 83.8 | 9.0 | 39.4 | 50.0 | 195 |
| 3 | 43.0 | 15.5 | 64.7 | 109.5 | 289 |

三次完全相同的配置，FPS 差一倍、最大帧 50–110 ms。内置“长枪·分裂与火焰”同样在不同批次跑出过 221 ms 与 48 ms。结论：**用单次 10 秒窗口比较两个武器/法术的 FPS 是没有意义的**，只能比“尖刺出现率”，而且要比多轮。

### 4.2 尖刺那一帧没有视觉异常

对每个用例取最大的几帧，逐帧对照：

```
W_mutant_tentacle  t=1.14s ms=222.3 enemies=32 effects=5  draws=243   (用例均值 fx 4.1 / draws 253)
W_meteor_flail     t=7.93s ms=151.0 enemies=36 effects=4  draws=222   (均值 fx 4.3 / draws 215)
S_bounce           t=8.13s ms=128.7 enemies=36 effects=6  draws=310   (均值 fx 4.1 / draws 264)
W_camp_dagger      t=8.42s ms=126.9 enemies=36 effects=5  draws=299   (均值 fx 4.1 / draws 260)
```

大尖刺出现时特效层节点数与 draw call 都在均值附近（只有 S_bounce / W_camp_dagger 略高），**不存在“某法术实例集中创建”**。这与 `performance_progress` §3.3“145–210 ms 尖刺与渲染层无关”的旧结论一致，并且把这个结论从“四层全隐藏后仍在”推进到“单帧逐项对照也没有异常”。

### 4.3 CPU vs 等待：慢帧是主线程自己在忙

20 秒采样（内置长枪，1348 个采样区间，采样器自身间隔中位 23.5 ms）：

| 区间 | 样本 | 主线程 CPU 占用（中位） | 进程 CPU 占用 | 墙钟（中位） |
|---|---:|---:|---:|---:|
| 全部 | 1348 | 69% | 102% | 23.5 ms |
| 慢帧（>30 ms） | 86 | **94%** | 101% | 33.7 ms |

即：慢帧期间主线程几乎跑满，**不是等 GPU**。1348 个区间里只有 1 次（50.4 ms）主线程 0%、进程 186% —— 那一次是主线程在等其它线程（渲染/驱动），属文档里“独立绘制等待”的少数派。

同时，重负载时段的 `DIAGNOSTICS` 桶加总只占整帧约 **7%**（`weapon_impacts` 131.8 ms、`lamp_damage` 121.7、`take_damage` 120.3、`directed_nearest` 112.8、`chain_loop` 100.9 / 10 秒窗口）。也就是说**主线程的时间主要花在没被插桩的引擎工作上**（2D 渲染提交、物理、场景遍历），而不是被计时的法术结算函数。

## 5. 因此还需要做什么

1. **不要按“法术/武器清单”查卡顿。** 数据不支持“某件未覆盖内容特别卡”；要看的是每帧提交量（draws）与主线程占用。
2. **下一步的大杠杆是主线程提交量**：draws 在 190–770 之间波动，慢帧期间主线程 94% 占用，而隐藏法术层之前测得能吃下约 30% 帧时间。落点是文档 §4 的选项 B / §6 建议 1：伤害数字单图层（代码里已有能力但默认关闭）、状态图标单图层、火焰/碎片节点合并。目标：录制预设 draws <300。
3. **龙卷单独处理**：它是唯一有常驻节点成本的未覆盖卷轴（fx 5 → 9–14）。给常驻实例设上限或缩短寿命，并纳入基准矩阵。
4. **补测两件测不到的武器**：`weapon_hand_cannon`、`weapon_saber` 站桩 0 伤害。需要一个“自动走位 + 自动瞄准”的夹具（项目已有 `auto_mobility_planner`），否则它们永远处于未验证状态。
5. **把矩阵做成常规夹具**：本次用的用例生成器 + 探针（`--autocast`）可以扩成 16 武器 × 25 卷轴的按需组合，新增内容后跑一遍，避免“新内容没人测过”。
6. **尖刺长尾取证要换方法**：200 ms 事件约每 10 秒一次且随机，10 秒窗口抓不到。需要连续 3–5 分钟战斗全程记录，并配合 ETW / Perfetto 或持续 `--wait-samples`；单点采样只能判断“主线程忙/闲”。
7. **测量方法本身要升级**：至少 3 次重复、报中位数与尖刺出现率；单次 FPS 差异在 ±50% 以内不可当结论（本次三次同配置为 43.0 / 57.5 / 83.8 FPS）。

## 6. 复现

```powershell
$godot = 'E:\engineSoftware\Godot_v4.7.1-stable_win64.exe\Godot_v4.7.1-stable_win64.exe'
$env:APPDATA = (Join-Path (Get-Location) '.tmp\probe_appdata')
# 用例写在 user://recording_studio/presets.json（真实方案已备份为 presets_real.json）
python scripts\tools\run_godot_background.py --godot $godot --log artifacts\reports\enemy_crowd\matrix_run2.log `
  --timeout 1800 -- --path . --scene res://scenes/tests/preset_perf_probe.tscn `
  -- --autocast --seconds=10 --output=res://artifacts/reports/enemy_crowd/matrix2.json
# 尖刺取证（CPU + 等待链）
python scripts\tools\run_godot_background.py --godot $godot --log artifacts\reports\enemy_crowd\spike_wait.log `
  --timeout 300 --cpu-samples --wait-samples -- --path . --scene res://scenes/tests/preset_perf_probe.tscn `
  -- --index=0 --seconds=20 --output=res://artifacts/reports/enemy_crowd/spike_wait_out.json
```

原始数据：`artifacts/reports/enemy_crowd/matrix2.json`、`repeat_out.json`、`amp_out.json`、`spike_wait_out.json`、`spike_wait.cpu.json`、`spike_wait.wait.json`。
注意：`run_godot_background.py` 会把 `<log>.json` 写成自己的报告，探针输出必须用不同的 `--output` 名字。

## 7. 未提交

按 AGENTS.md 未提交。本次新增：本文档；探针改动 `scripts/tests/preset_perf_probe.gd`（慢帧上下文、`--diag` 桶、`--autocast`、`--capture`、玩家血量）；用例数据仅在 `.tmp/probe_appdata` 的 `user://` 目录里（真实方案已备份为 `presets_real.json`，未改动你保存的方案）。
