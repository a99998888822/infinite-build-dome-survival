# 怪物追踪被障碍物卡住：复现记录（2026-12-02）

> 2026-12-02 后续：夜间撤离机制已整体移除，地堡屏障不再存在。文中 `EvacuationBunker` 的引用仅作当时记录；`outside_point` 与 `crosses` 已迁到 `BattleTerrainObstacle`，其余寻路逻辑与结论不变。

## 现象

主战斗场景中，怪物（本次用最基础的 `enemy_mutated_grub`）向站着不动的玩家追踪时，会在某块
石头/树的前面停住，原地左右抖动，永远走不到玩家身边。玩家站在障碍物另一侧时最容易看到。

## 结论

已稳定复现：**怪物根本没有碰到障碍物**，是 `BattleTerrainObstacle.Route` 的转向逻辑自锁。

`Route.direction()` 对同一个障碍物有两条互斥指令：

- 第一条：只要身位在「脚印矩形按身体外扩 + 8 px」得到的膨胀矩形内，就朝最近的边「走出去」
  （`EvacuationBunker.outside_point`）。
- 第二条：否则沿膨胀矩形的四个角绕行（`EvacuationBunker.find_route`）。

膨胀矩形的角点本身就在该矩形的边界上，于是贴着边界走的时候两条指令逐帧互相否定：
进 1 px 判为「在里面」→ 往左顶出去；出 1 px 判为「在外面」→ 往右回角点。
速度因此在 ±50 px/s 之间来回变化，位移只有 1-3 px，进入永久极限环。

叠加两个放大因素：

1. 膨胀量很大。怪物胶囊 60x26.4，膨胀矩形在脚印外再扩 37.4 px（横向）/22.4 px（纵向）。
   战斗道具的脚印很小（`data_config/battle_obstacles.json` 的树是 6x4..11x5 半径，乘场景 2 倍
   后仅 24x16 世界像素），所以**一颗小树的禁行区约 99x61**，怪物中心离道具 30+ px 就已经
   「在膨胀矩形里」。日常擦身而过都会进入这个判定。
2. `Route` 一次只看**一个**障碍物（离起点最近、且起点到目标的线段与之相交的那个）。绕行角点
   落在邻居的禁行区里时同样走不过去；实测还有第二种卡法（转向 + 物理挤压）。

## 复现方法

```powershell
# 场景：scenes/tests/enemy_chase_stuck_repro.tscn
# 说明：加载正式 game_root → 进入战斗 → 冻结刷怪与玩家 → 用正式的 _placement/_make_solid 摆
#      正式障碍几何 → 生成正式 EnemyController → 逐物理帧采样
godot --headless --path . --scene res://scenes/tests/enemy_chase_stuck_repro.tscn
# exit code 1 = 复现到卡死（至少一个怪物没走到玩家）

# 实心栅栏 / 错位门 / 三面口袋（继承同一套装置，只换用例）
godot --headless --path . --scene res://scenes/tests/enemy_chase_blocking_sweep.tscn
```

本机在 DSH 沙箱下运行时 Godot 无法写 `%APPDATA%`，需要把 `APPDATA` 指到工程内 `Godot\` 目录，
否则引擎在初始化阶段崩溃（与本次问题无关）：

```powershell
$env:APPDATA = "<project>\Godot"
```

画面化：`python scripts/tools/plot_enemy_chase_stuck.py --log <log> --out <png> --trials sweep_lane0,sweep_lane70`

## 数据（同一份日志，`artifacts/analysis/enemy_chase_stuck/before_fix.log`）

| 场景 | 结果 |
| --- | --- |
| 单块石头（对照组） | 走到玩家 |
| 两块石头并排 | 走到玩家 |
| 两块石头 + 后方错位一块 | **卡在 286 px 处** |
| 5 块石头两排 | 走到玩家 |
| 正式簇 ×4（n4 / n5 / n8 / n4，`population_seed=7`） | **4/4 全部卡住**，卡在 339-394 px 处 |
| 同一簇 7 条进场通道 | **4/7 卡住**（-70 / -35 / 0 / +35），-140 / +70 / +140 通过 |
| 卡死样本跑 30 s | 最后 2.5 s 净位移 2.9 px，仍在原地 |

障碍布局每局重摇（`obstacle_seed` 随机），所以每次跑的簇不一样：同一套用例再跑一遍是
4 个簇里卡 2 个、7 条通道里卡 2 条（`after_restore_verify.log`），比例会浮动，
但「抽到的簇里总有一半以上卡住」这个结论稳定。手工搭的 4 个对照用例每次数值完全一致，
用来校验代码版本。

卡死样本的共同签名（150 帧窗口）：
- 净位移 3.9-4.8 px，折返路径 57-67 px，方向反转 21 次
- `hit_counts` 为空：全程**没有与任何障碍物发生物理碰撞**
- 把碰撞去掉、只按 `Route` 给的方向步进（`STEER-ONLY` 探针）：900 步里 898-899 次方向反转，
  距离 250-450 px 一点没变 —— 也就是说这不是「被撞住」，是转向指令本身在自锁

抽样帧（`sweep_lane0`，位置 / 速度 / 是否走了「走出去」分支）：

```
-74,20 v=-36,0 esc=0     -72,20 v=36,0 esc=1
-75,20 v=-21,0 esc=0     -72,20 v=21,0 esc=1
-75,20 v=-6,0  esc=0     -72,20 v=6,0  esc=1
-75,20 v=9,0   esc=0     -72,20 v=-9,0 esc=1
-74,20 v=24,0  esc=0     -72,20 v=-24,0 esc=1
```

`esc` 翻转的同时速度反号，位置在 2 px 内来回 —— 这就是上面说的两条指令互相否定。

## 尝试过的修法（只作诊断，已回退）

`artifacts/analysis/enemy_chase_stuck/experimental_route_fix.diff`：

1. 只修「边界抖动」（把走出去判定改成 `bounds.grow(-3)` 内才触发，目标点放到 `grow(8)` 边界）：
   12/20 场景反而**完全冻结**。原因是贴着边界不再触发走出去，于是进到 `find_route`；从膨胀矩形
   内部出发时四个角都被判定为「要穿过去」，`find_route` 返回空数组，函数以
   `Vector2.ZERO` 收尾，怪物原地站死。**这是现有代码里的第二个坑**。
2. 同时补上「空路由就往外走」的兜底：一部分场景恢复（`row2_staggered`、`five_2_rows`、
   1 个簇、4 条通道），仍有 6 个场景卡住，`esc=144/150` —— 这次是「往外走」的目标点被邻居
   挡住，永远出不来。

说明单纯调常量不够：需要**多障碍物联合的绕行**（或 NavigationRegion2D/NavigationAgent2D 的
真实寻路，配合流式 cell 的导航网格重建），否则「只绕最近的一个矩形」这个模型在密簇里必然出问题。

## 更明显的阻拦（实心栅栏 / 错位门 / 三面口袋）

前面的卡死都发生在擦边几何上，所以另开一组用例，用**真的挡住去路的栅栏**验证
（`scenes/tests/enemy_chase_blocking_sweep.tscn`，石头 96x40 世界像素，间距 60 px 焊成一条）。

| 场景 | 几何 | 结果 |
| --- | --- | --- |
| `wall3_solid` | 3 块石头贴成 336 px 栅栏，玩家在正后方 | **卡在 231 px** |
| `wall5_solid` | 5 块 → 576 px 栅栏 | **卡在 231 px（与 wall3 完全同点）** |
| `wall9_solid` | 9 块 → 816 px 栅栏 | **卡在 231 px（同点）** |
| `pocket_u` | 左/上/下三面封死，只有远端开口 | **卡在 187 px** |
| `fence_gate_offline` | 一根 1056 px 栅栏，x=0 处留 96 px 门；玩家在门的另一侧偏右 | 走到玩家（从门里穿过） |
| `big_rock_scale4` | 单块放大 4 倍石头（192x80 脚印） | 走到玩家 |

三点结论：

1. **栅栏越长越没用**。`wall3` / `wall5` / `wall9` 的轨迹、停留点、抖动次数一模一样
   （终点都在 (88,-53)，距离玩家 231 px，最后 2.5 s 净位移 5.0 px、折返 66 px）。
   怪物在**撞上第一块石头的那一刻**就锁死了，后面的墙长什么样它根本不知道。
2. **它不是被墙挡住的**。三个 wall 用例的 `hit_counts` 都是空：怪物停在栅栏前 22.4 px
   （正好是膨胀矩形的下边界 y=-53.4），身体没碰到石头，在原地左右抖 ±2 px、速度 ±51 px/s。
3. 有门的时候能不能过是**运气**：`fence_gate_offline` 里怪物正好沿着栅栏正面的膨胀边界滑到
   门口，于是穿门而过；玩家站在栅栏正后方（`wall*`）时，绕行角点被邻居的膨胀矩形占住，
   就再也走不动了。

![栅栏 vs 错位门](../../artifacts/analysis/enemy_chase_stuck/wall_vs_gate.png)

## 修复（2026-12-02 已落地，未提交）

### 改了什么

1. **`BattleTerrainObstacle.Route` 重写**（`scripts/battle/battle_terrain_obstacle.gd`）：
   - 收集「走廊内」的所有膨胀矩形（线段 120 px 内，按距离保留最近 10 个），而不是只收
     直线穿过的那一个 —— 绕行时会贴着邻居走；
   - 只用**外轮廓角点**建图（被邻居覆盖的角点丢掉），在角点间跑 Dijkstra，可见性判断内联成
     线性 slab 测试（预存 `grow(-0.5)` 的矩形，避免每次调用都 `grow`）；
   - 计划缓存：目标移动 < 32 px 且注册表 revision 未变时复用；另有 12 帧的交错重算兜底
     （相位来自 body instance id，36 只怪不会挤在同一帧）；
   - 不再返回 `Vector2.ZERO`：目的地被道具占住时走向「可达且离目的地最近的角点」；
   - 新增 `BattleTerrainObstacle.revision`，注册/回收/换波自动失效缓存。
2. **地堡并进同一条路径**：`EvacuationBunker` 的屏障矩形作为第 0 个 keep-out 进入同一个计划，
   删掉 `EvacuationBunker.Route`，`EnemyController._bunker_route` 一并删除，
   `_chase_direction()` 现在只有一次 `_terrain_route.direction()`。
3. **守卫测试换成不变量**（这是本方案的破坏性代价）：
   - `route_spatial_test`：原来对着冻结的旧实现逐位比对；现在断言「只按路线走、不做碰撞也能到」
     （这正是卡死的场景）、「停住身体和目标准备方向不反转」、「流式回收不冻结」、「变更不崩」，
     并保留吞吐基准；
   - `idle_update_test.route_checks`：同样改为不变量（身体/道具变更时必须有方向、卸载后直线）；
   - 两个冻结副本（`fixtures/route_spatial_original_obstacle.gd`、`fixtures/idle_original_terrain_obstacle.gd`）
     与其 `.uid` 已删除；
   - `bunker_obstacle_test` 改读 `_terrain_route`（断言不变）。

### 结果

| 验证 | 修复前 | 修复后 |
| --- | --- | --- |
| 复现集 16 例（簇 / 通道 / 手工几何） | **10 卡死** | **0** |
| 实心栅栏 / 错位门 / 三面口袋 6 例 | **4 卡死** | **0**（含 9 块栅栏、口袋） |
| 停住时的方向反转（150 帧） | 21 次 | 0 次 |
| `enemy_terrain_obstacle_test` | 49 通过 | 49 通过 |
| `bunker_obstacle_test` | 48 通过 | 48 通过 |
| `night_evacuation_test` | 50 通过 | 50 通过 |
| `idle_update_test` | 643 通过 | 643 通过 |
| `route_spatial_test` | 2491 项等价性 | 21 项不变量，全过 |

### 成本（同一台机、headless 调试构建，55-94 个活跃障碍）

| 用例 | 修复前 | 修复后 |
| --- | --- | --- |
| 单次查询（普通追踪，含缓存） | 49-58 µs | **17-19 µs** |
| 36 只怪 / 物理步 | 1.8-2.1 ms | **0.6-0.7 ms** |
| 120 只怪 / 物理步 | 5.9-7.0 ms | **2.0-2.3 ms** |
| 最坏（目标每查询都跳 > 32 px） | 52 µs | 189 µs |

最坏那行是人为压测：玩家最快约 170 px/s ≈ 2.8 px/帧，远小于 32 px 的缓存门槛，
所以实战里走不到那一行；而且道具成簇时角点被裁掉，反而更便宜（同一基准里 dense 走廊 49 µs）。

![修复后：绕过整条栅栏](../../artifacts/analysis/enemy_chase_stuck/wall_vs_gate_after.png)

## 影响面与注意事项

- 只影响追踪判定；怪物确实撞不穿障碍物（碰撞层 5 的接触测试 `enemy_terrain_obstacle_test`
  仍然成立）。问题在「绕不过去」，不在「穿过去」。
- 修复后玩家站着不动也会被绕到；原来的「有时卡有时不卡」是因为移动打断了极限环。
- 已知边界：走廊内超过 10 个膨胀矩形时只保留最近的 10 个（极长的连续树墙最远那段可能被截断），
  表现是绕大圈而不是卡死；再往上要合并外轮廓（布尔并集），单纯提上限会让角点数平方增长。
- 地堡屏障已并入同一条路径（`EvacuationBunker.Route` 已删除），由 `bunker_obstacle_test`
  的 16 组「绕地堡无穿模」用例守住。
- 精英冲撞、狼跳、蝙蝠飞行有各自的技能位移，不都走这条路径；受影响的以普通追踪为主。
