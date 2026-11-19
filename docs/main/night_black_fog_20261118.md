# 夜间黑雾缩圈

## 触发

入夜（`wave_time_left <= 0` 且非最后一波）后进入 `NightEvacuation`。黑雾在该夜收益衰减到
`minimum_reward_multiplier`（默认 0.2）时出现：

```
fog_start_elapsed = reward_decay_start + reward_decay_period × log2(1 / minimum_reward_multiplier)
                  = 15 + 24 × 2.3219 ≈ 70.73 秒
```

`fog_start_at_minimum_reward = false` 时改用固定值 `fog_start_seconds`。正常撤离只需 7~12 秒，
因此黑雾只惩罚「收益见底后还在拖」的玩家。

## 形状与判定

- 圆心是当晚地堡的 `ring_center`，形状按地面投影压扁（`fog_ground_ratio = 0.659`，写 1.0 为正圆）。
- 圈内保持原本的夜间可见度；**圈外被全屏乘法压成纯黑**（`shaders/battle/evacuation_night.gdshader`
  的 `fog_*` uniform），包括玩家自己的光池，所以被雾吞掉后看不见自己。
- 边缘是从浓到淡的**椭圆渐变**：`ratio = |delta / fog_radius|`，在 `1 - band`（开始变浓）到
  `1 + 0.62 × band`（完全黑）之间做一条带曲率的 `smoothstep`，`pow(…, 1.24)` 让密集的一侧保持更久；
  轮廓不做扰动，所以边界始终是干净的椭圆，只是浓淡过渡很宽（`fog_edge_softness = 0.30` 时约占半径的 30%）。
- 渐变叠加 3px 像素量化，过渡是像素阶梯而不是平滑渐变；雾沿还有极轻微的呼吸（±6%）避免死板。
- 玩家自身辉光不再随入夜放大（原实现会拉到 0.36，约为基准的 2.25 倍）；夜幕本身已经照亮
  英雄光池，叠加会过曝。
- 指引箭头与虚线在 layer 20（夜幕在 layer 19、HUD 在 28~30），因此黑雾中仍能看到方向。

## 缩圈

```
初始半径 R0 = |(玩家脚印 - 地堡圆心) / (1, fog_ground_ratio)| + fog_start_padding(1000)
缩圈速度   = max(玩家当前移速 - fog_shrink_gap(50), fog_min_shrink_speed(30))
半径下限   = fog_min_radius(360)，地堡光圈本身永远在圈内
```

初始距离与圈内判定使用同一椭圆投影，避免远处纵向玩家在黑雾出现时已经处于圈外。

`移速 − 50` 让「朝地堡直线跑」永远比边界快 50/s，站着不动则按 `待收距离 / 速度` 被抓；
移速实时读取，减速构筑也不会把速度压成 0 或负数。

## 伤害

```
tier       = floor(黑雾暴露时间 / fog_tier_seconds(10))
每秒伤害   = tier + 1            # 0-10s:1  10-20s:2  20-30s:3 …
```

- 暴露时间只在雾里增长，**离开黑雾不回退**，下一波 `reset()` 才清零。
- 伤害走 `PlayerController.apply_black_fog_damage()`：不吃护盾、不吃护甲、不吃 0.5s 无敌帧，
  但保留 `health_damage_taken` / `hp_changed` / `damage_taken` 与 `_die()` 死亡流程。
- 站在地堡光圈里（`evacuation_sheltered`）完全免疫。

## 提示

顶部常驻横幅 `ui.evacuation.black_fog`：未知黑雾来临，请尽快前往地堡，接触黑雾将承受巨量伤害。
暴露超过 10 秒后追加 `ui.evacuation.black_fog_tier`：当前黑雾侵蚀：每秒 N 点生命。
横幅在 layer 20，带呼吸脉冲；地堡方向的**稀疏黄色虚线**（`GUIDE_DASH_*`，26px 亮芯 + 104px 间隔，
外加一层 10px 低透明光晕）始终从玩家指向地堡，黑雾中依然可见。

## 配置（`data_config/night_evacuation.json`）

| 键 | 默认 | 含义 |
|---|---:|---|
| `fog_start_at_minimum_reward` | true | 以收益触底作为触发点 |
| `fog_start_seconds` | 70.0 | 关闭上项时的固定触发秒数 |
| `fog_start_padding` | 1000.0 | 初始半径相对玩家的余量 |
| `fog_min_radius` | 360.0 | 半径下限 |
| `fog_shrink_gap` | 50.0 | 缩圈速度与移速的差值 |
| `fog_min_shrink_speed` | 30.0 | 缩圈速度下限 |
| `fog_tier_seconds` | 10.0 | 每档伤害的持续秒数 |
| `fog_ground_ratio` | 0.659 | 地面压扁比例 |
| `fog_edge_softness` | 0.30 | 椭圆渐变的过渡宽度（占半径比例） |

## 验证

`scenes/tests/black_fog_test.tscn`（36 项）：触发点、初始半径、缩圈速度与下限、三档伤害、
圈内免疫与暴露保留、穿透护盾/护甲/无敌、暂停冻结、shader uniform 与横幅、重置规则。
另补充远距离纵向、斜向初始覆盖，以及黑雾致死后停止访问已清空刷怪计时器的回归。
GPU 审阅图位于 `artifacts/previews/black_fog/`：`night_fog_01_wall.png`（球状边界）、
`night_fog_02_inside.png`（玩家站在雾沿 + 虚线）、`night_fog_03_dash_close.png`（虚线特写），
用私有桌面捕获，`foreground_samples=0`。
