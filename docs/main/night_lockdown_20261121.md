# 夜间封锁（取代黑雾缩圈）

## 触发

入夜（`wave_time_left <= 0` 且非最后一波）后进入 `NightEvacuation`。夜间收益持续衰减，
衰减到 `minimum_reward_multiplier`（默认 0.2）时进入**封锁**：

```
lockdown_start_elapsed = reward_decay_start + reward_decay_period × log2(1 / minimum_reward_multiplier)
                       = 15 + 24 × 2.3219 ≈ 70.73 秒
```

`lockdown_at_minimum_reward = false` 时改用固定值 `lockdown_start_seconds`。
正常撤离只需 7~12 秒，因此封锁只惩罚「收益见底后还在拖」的玩家。

## 封锁做什么

- 关闭三条刷怪通道：普通增援（`_spawn_reinforcements`）、侧翼（`_process_flank_spawn`）、
  精英猎手（`_spawn_hunter`）。`advance()` 在封锁态直接跳过它们。
- 清空积攒的欠账：`WaveManager.clear_pending_spawns()`。上限只在积攒、不会超过上限
  （`PENDING_SPAWN_LIMIT = 600`，每帧最多派发 `PENDING_SPAWN_DRAIN_PER_FRAME = 6`，
  且按剩余空位派发）；封锁时把这些欠账全部丢弃，人口从此只能下降。
- 兜底：`spawn_deferred()` 在封锁态返回 `null`，`_drain_pending_spawns()` 也在封锁态直接
  返回，即使队列被重新塞入也不会派发。
- 已在场上的怪**不受影响**：不消失、不掉血、继续按出生时快照的属性追击。
- 夜本身不变：`elapsed` 继续走，收益衰减、距离指引、入圈撤离照旧。封锁不再造成任何伤害，
  黑雾缩圈、暴露计时、每秒掉血三档、顶部黑雾横幅全部移除。

> 2026-12-02 追加：夜里那层「屏幕变暗」覆盖也一并删除（`evacuation_night.gdshader`、CanvasLayer 19、
> `night_darkness` 与入场预热里的夜幕矩形）。夜间只剩地堡、蓝色光圈、金色箭头与 HUD 文案，
> 变暗不再作为「夜幕降临」的信号；封锁、收益衰减、增援与追击规则不变。

## 指引

只剩一层金色箭头（layer 20，带脉冲与 3 层光晕）+ 地堡距离文字，地堡进入画面后换成
「进入光圈避难」提示。原来的金色虚线面包屑（`GUIDE_DASH_*`）已删除：箭头本身已经指向
地堡，多一条线只是重复信息。

## 夜间生命成长翻倍

`health_growth_rate` 由 0.5 提到 1.0，即成长斜率与公共压力曲线一致：

```
生命倍率 = 1 + (pressure - 1) × health_growth_rate
pressure  = 1 + min(periods,1) + max(0,periods-1) × 0.35,  periods = (入夜秒数 - 0) / 30
```

对比（未计波次/侵蚀底数）：

| 入夜 | 生命倍率（旧 0.5） | 生命倍率（新 1.0） | 伤害倍率 |
|---:|---:|---:|---:|
| 10s | 1.17× | 1.33× | 1.00× |
| 30s | 1.50× | 2.00× | 1.33× |
| 50s | 1.62× | 2.23× | 2.00× |
| 70s | 1.73× | 2.47× | 2.23× |
| 110s | 1.97× | 2.97× | 2.70× |

伤害仍受「单次不超过玩家最大生命 1/3」的封顶，移速仍封在 `玩家移速 − 15`，
两者都不受这次改动影响。

## 配置（`data_config/night_evacuation.json`）

| 键 | 默认 | 含义 |
|---|---:|---|
| `lockdown_at_minimum_reward` | true | 以收益触底作为封锁触发点 |
| `lockdown_start_seconds` | 70.0 | 关闭上项时的固定触发秒数 |
| `health_growth_rate` | 1.0 | 生命成长相对压力曲线的斜率（0.5 = 旧版半速） |

已删除的黑雾键：`fog_start_at_minimum_reward`、`fog_start_seconds`、`fog_start_padding`、
`fog_min_radius`、`fog_shrink_gap`、`fog_min_shrink_speed`、`fog_tier_seconds`、
`fog_ground_ratio`、`fog_edge_softness`。夜幕着色器同步删掉 `fog_*` uniform，
`PlayerController.apply_black_fog_damage()` 与 `ui.evacuation.black_fog*` 文案一并移除。

## 验证

- `scenes/tests/night_lockdown_test.tscn`：触发点、封锁前增援照常、满员只积攒不超上限、
  暂停无法触发、过线后清空积攒、三条通道全静默、在场旧怪存活、箭头保留且虚线/横幅/雾
  uniform 均已消失、`reset()` 后重新开刷。
- `scenes/tests/night_growth_test.tscn`：生命成长斜率翻倍后的刷怪倍率、伤害封顶、移速封顶。
- `scenes/tests/night_evacuation_test.tscn`：完整入夜与撤离事务（该夹具显式关掉封锁，
  以便在收益见底之后继续压测刷怪通道）。
