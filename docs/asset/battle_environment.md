# 当前战场环境

[battle_root.tscn](../../scenes/battle/battle_root.tscn)使用 `cavern_sunlight_backdrop.gd` 和 `cavern_pit_horizon.gd`，正式资源来自 `data_config/`、`assets/` 与 `shaders/`。

- 场景由洞窟远景、洞口之间的四种遗迹、草地、草簇、战斗障碍、云影斑驳和椭圆暗沿组成。
- A01 圆石与 A05 倒木仅作为战斗障碍，保留随机生成、底座碰撞与遮挡，不在超远景重复摆放。
- 战斗障碍由**簇场**生成（`cavern_population_backdrop.gd`）：世界被切成 `OBSTACLE_BLOCK`
  (700×480) 的块，每块按 `OBSTACLE_CLUSTER_CHANCE` 决定长不长一簇，簇的大小按权重抽取
  **1 棵 3 / 2 棵 5 / 3–5 棵 10 / 6–10 棵 5**（先抽区间再在区间内均匀取），簇内行错位、
  每棵树又带一个深度斜率，所以树冠在**左右和上下两个方向**都有层叠，按 y 排序前后遮挡。一屏（1920×1080）平均 **16 棵**，
  实测 400 个种子范围 2–41 棵（完全随机，不做保底）。
- 每**一波开始**都会 `reroll_obstacles()`：换一个 `obstacle_seed`，把已建 cell 全部回收再
  按新种子重新流式生成；地形与云影种子不变，所以只有障碍物洗牌。
- 障碍物的脚印在 `BattleTerrainObstacle.SCENERY_LAYER`（第 5 层）：玩家与**怪物**的
  `collision_mask` 都包含这一层，怪物会被石头/树挡住；`BattleTerrainObstacle.Route`
  让它们绕行而不是卡住（回归测试见 `enemy_terrain_obstacle_test.tscn` 的
  "swept motion stops at scenery / chases around scenery without penetration"）。
- 遗迹与洞窟共用水平视差，保持洞口避让、跨周期连续性和同局返回位置稳定。
- 摄像机构图将玩家放在画面高度的约 57%，位置按屏幕像素取整。
- 草簇批次使用绝对 Z -192，在角色和战斗特效之后；玩家按当前动画的不透明脚底与怪物、立体障碍排序。地面与前景特效分别遵循[战斗特效层级](combat_effect_layers_20261023.md)，投影与接地关系随素材和缩放维护。
- **地面装饰**（平整石板 / 卵石堆 / 碎砖）是纯装饰层：素材在
  `assets/sprites/background/meadow/ground_decor/`，配置写在
  [cavern_meadow_battlefield.json](../../data_config/cavern_meadow_battlefield.json) 的 `ground_decor`
  里，由 `cavern_sunlight_backdrop.gd` 按 `GROUND_DECOR_BLOCK`(960×540) 的块随机散落：一块
  按 78% 概率落 1 件，一屏（1920×1080 = 2×2 块）计划 **3.2 件**；远景渐隐带（约屏幕
  y≤336 的 31%）会吃掉一件，**清楚可见的约 2.2 件**（实测 180 屏均值 2.19、单屏 0-4 件）。
  这是上一版 6-8 件/屏的**三分之一**（2026-11-30 定的稀疏度）。每件下面垫一圈
  **固定阴影**，做法与障碍物投影同一套：剪影按接地行镜像、压扁
  （`GROUND_DECOR_SHADOW_SQUASH` 0.45），再用 `GROUND_DECOR_SHADOW_OVERLAP`(0.70) 把上方
  70% 藏进素材背后，只露出下面 30% 作为落地影；着色器同样是障碍物的
  `sunlight/shadow.gdshader`（阴处约 32%、光斑里约 74% 不透明度）。区别是它**不倾斜、不偏移、
  不随角色重新瞄准**，所以角色走位不会改变这一圈影；渲染在同一 `decals` 节点的下一层，
  因此被素材盖住的部分真的不可见。它们不进
  `config.props`/`config.rubble`，所以**没有碰撞、
  没有接地椭圆、也没有跟随角色的投影**，只接收云影/日照（`sunlight/decoration.gdshader` 的 `flat_ground`：
  按落点的地面行采样光照，而不是按立起来的轮廓）。挂在 `GROUND_DECALS_Z`(-240)，压在草地之下、
  草簇和角色之前；种子绑定 `population_seed` 与块坐标，所以同局重访、跨波次洗牌都不移动，
  换一局才换一套。2 倍显示与障碍同一像素粒度。专项断言见
  [ground_decor_test.tscn](../../scenes/tests/ground_decor_test.tscn)，画面复核用
  [ground_decor_review.tscn](../../scenes/reviews/ground_decor_review.tscn)。
- 每局使用独立地形种子，同局分块由种子和坐标确定。重新访问、暂停恢复及加载顺序变化保持布局稳定，不消耗玩法全局随机序列。

地表**不再采样贴图**，改由 [meadow_ground.gdshader](../../shaders/terrain/meadow_ground.gdshader) 程序化生成：
草地/土地大块、接缝抖动带、草簇与沙粒都在着色器里算，色板与参数见
[程序化地表接入说明](../main/terrain_ground_integration_r01_20261124.md)。
材质仍由 `CavernSunlightBackdrop` 挂在同一个 `ground_material` 上，倾斜（`projection_y`）、
远景渐隐（`fade_*`）和云影光照（`receive_sun` 的光源）全部沿用原值。

采样图 [cavern_meadow_battlefield.json](../../data_config/cavern_meadow_battlefield.json) 仍然决定
**草簇、道具与地面装饰的落点**（`surface_context` 的 alpha 是湿度），远景由 [cavern_battlefield.json](../../data_config/cavern_battlefield.json)配置。地面分布图透明像素携带颜色信息，保留 `process/fix_alpha_border=false` 的导入约定。

修改布局或导入设置后检查地形、碰撞、草簇遮挡、镜头往返与随机数隔离。配置来源专项为 [cavern_config_source_test.tscn](../../scenes/tests/cavern_config_source_test.tscn)，后台画面验证使用项目私有桌面工具。
