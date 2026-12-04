# 三条设计思路的落地设计与技术方案（2026-12-04）

> 输入：①法术改成接近 Noita 的可编程发射器；②现有障碍物可破坏（点燃、击碎）；③改造波次，加入可探索的场景内容，最好能和法术联动（例如开启祭台获得稀有法术）。
>
> 本文把三条思路收成一个循环，给出数据 schema、执行模型、文件级改动、分批交付与验收口径。所有"现状"都对应仓库实现，不引用外部说法。

## 0. 一句话：三条思路其实是一个循环，而且现有流程已经给了它骨架

```
白天（有限时间）：探索 → 用法术/武器处理场景 → 拿到稀有法术与材料
        ↓ 日落
夜晚（现在就有）：带着战利品跑回地堡 → 回程越远越危险 → 收益随时间衰减
        ↓ 进屋
经营（现在就有）：存款/升级/装填 → 决定明天敢不敢跑更远
```

现有"白天倒计时 + 夜幕撤离 + 收益衰减 + 封锁 + 地堡抽税"正好就是这个循环的骨架，**不需要推翻**。真正缺的是"白天那 25–45 秒里有什么可做的事"。

三条思路各补一块：

| 思路 | 补的是 | 在循环里的位置 |
|---|---|---|
| ① 可编程发射器 | **手段**：法术能被设计、能表达意图 | 白天与夜晚的战斗和"开锁" |
| ② 可破坏场景 | **材料**：世界对法术有反应 | 探索路线、捷径、开山取宝 |
| ③ 可探索场景内容 | **理由**：值得为它冒险 | 白天窗口与回程风险 |

三者互相供给：③ 给出"值得去的地方"，② 让"去的方式"有选择，① 让"用什么去"有意义；而 ③ 的奖励（稀有法术）又回流到 ①。

---

## 1. 思路一：可编程发射器

### 1.1 现状（代码事实）

- 一把武器 = 发射器：`attachment_slots` 1→3（Lv3/Lv4 各 +1），每个槽装一枚附魔卷轴。
- 附魔**已经是按槽位顺序执行的一条链**：`weapon.get_enchantment_sequence()` 返回 `[{item_instance_id, effect_id}...]`，命中时 `combat_effect_world.trigger_weapon_impact()` 从 `damage_event.enchantment_start` 开始按序遍历、逐条派发（`_dispatch_effect` 的 `match effect_id`）。
- 已经有"程序"的雏形，但只有一条语义：**全部是"命中时触发"**。唯一的控制流是 `split`——它是结构边界：父弹到 split 就断，子弹从 split 之后的槽位继续（`damage_event.enchantment_start`），并且有 `proc_budget` 上限（非子弹 3 次）。
- 时序参数也已经存在：`active_cooldown_ms` ≈ 充能（recharge），`attack_interval_ms` ≈ 施法延迟（cast delay）。**缺的只有法力**。
- 16 把武器里 **13 把是各自的手写施放分支**（`active_weapon_casting.gd` 按 `is_furnace / is_saber / is_mobility_weapon / is_copper_lamp / is_mutant_tentacle / is_earth_hammer / is_camp_dagger / is_nightwatch_spear / is_meteor_flail / is_ritual_tome / is_grenade / is_coin_purse` 逐一派发），只有木质弓箭、电浆炮、巨型手持火炮走统一的投射物路径。

**结论：不要把"可编程"理解成重写武器。正确做法是把现有"命中链"升级成"带作用域的程序"，武器只负责提供"基础施放"这一格。**

### 1.2 目标模型

程序 = 有序槽位序列，每个条目属于四类之一：

| 类别 | 语义 | 现有 25 个卷轴的归属 |
|---|---|---|
| `cast` 施放 | 产生一次实体动作（投射物/近战/领域） | 武器自身的基础攻击（隐式第 0 格）；未来的"稀有法术"作为一个独立 cast |
| `modifier` 修正 | **作用于其后最近的 cast**（Noita 的 modifier 语义） | 巨力、智慧、会心、致命、迅捷、领域、多投、巨弹、环射、卫星、环绕、穿透 |
| `trigger` 触发 | 挂在"当前 cast 的命中事件"上，命中后执行子程序 | 火焰、水流、结霜、落雷、电火花、闪电链、黑洞、光辉剑、风刃、龙卷、震荡、分裂、弹跳 |
| `control` 时序 | 改变后续条目的挂载点或次数 | 分裂（边界）、未来的延迟/连发/蓄力 |

配套三条"发射器约束"：

- **法力**：每个条目有 `mana_cost`；一次施法动作结算法力，不足时**降级**（跳过最贵的 trigger），而不是整个哑火——避免玩家站在场上按不出来。
- **施法延迟**：`modifier` 的 `cast_delay_ms` 叠加到本次施法；`weapon.attack_interval_ms` 继续作为基准。
- **充能**：`active_cooldown_ms` 继续作为"整套程序重新上膛"的时间，程序越长、充能越久。

### 1.3 数据 schema（增量，默认值 = 现状，保证不破坏现有平衡）

`data_config/augmentations.json` 每条新增（全部可选）：

```json
{
  "id": "scroll_fire",
  "slot_kind": "trigger",          // cast | modifier | trigger | control；缺省 = trigger（现状）
  "trigger_on": "hit",             // hit | expire | kill | ground；缺省 = hit
  "mana_cost": 8,                  // 缺省 0
  "cast_delay_ms": 0,              // 仅 modifier 生效
  "scope": "next_cast",            // modifier 缺省 next_cast；trigger 缺省 self
  "program": []                    // 可选：trigger 内嵌子程序，用于"触发后再触发"
}
```

`data_config/weapons.json` 每把新增（可选）：

```json
"caster": {
  "max_mana": 100,
  "mana_regen": 18,          // 每秒
  "recharge_ms": 2000        // 缺省沿用 active_cooldown_ms
}
```

**兼容策略**：没有 `slot_kind` 的条目一律按 `trigger/hit` 处理，程序退化成现在的"命中时按顺序触发"。所以 schema 可以先落地、内容可以分批迁移，任何时候游戏都能跑。

### 1.4 执行模型

新增 `scripts/weapons/spell_program.gd`，负责把"槽位序列"编译成"步骤列表"，缓存到 `weapon`（附魔变更时失效）：

```
compile(sequence) -> steps:
  pending_modifiers = []
  for entry in sequence:
    kind = entry.slot_kind
    if kind == modifier: pending_modifiers.push(entry)          # 只作用于其后的 cast
    elif kind == cast:   steps.push({kind: cast, modifiers: pending_modifiers, payload: entry}); pending_modifiers = []
    elif kind == control: apply_control(entry)                  # 改变挂载点，不改伤害
    else:               steps.last.triggers.push(entry)         # trigger 挂到最近的 cast
```

运行期（复用现有派发器，不重写效果）：

1. `active_weapon_casting.cast()` 时把 `steps` 里的 cast 交给武器自己的基础动作（13 把特例武器只需实现"给我一份 modifiers 我照做"）。
2. 命中时由 `combat_effect_world.trigger_weapon_impact()` **改为遍历 `cast.triggers`**（现在遍历的是扁平 sequence），保留：
   - `proc_budget`（防扇出）；
   - `split` 的结构边界与 `enchantment_start` 续接语义；
   - `EffectScheduler` 的错峰与预算。
3. 法力在 `cast()` 入口统一扣除；不足按"从最贵的 trigger 开始跳过"降级，并在 HUD 用一个可读的提示（缺法力闪一下），不做静默失败。

**这一步是纯"重构 + 语义扩展"，不动任何效果实现（火/冰/雷/黑洞/风/龙卷都是现成的 spawner）。**

### 1.5 13 把特例武器怎么接

不需要重写，只需要让每把武器的施放接受一份 `modifiers` 上下文：

| 武器形态 | 例子 | 接入方式 |
|---|---|---|
| 投射物族（3） | 弓箭、电浆炮、手持火炮 | 已走通用路径，直接吃 modifiers |
| 近战/突进族 | 短刃、长刀、长枪、摆锤、战锤 | 基础动作不变；modifiers 影响"伤害范围/数量/元素"等已有的 stat |
| 领域/持续族 | 炉灯、秘仪书、刚焰炉、触手 | 基础动作不变；trigger 挂在它产生的伤害事件上（已有 `trigger_ground_weapon_impact`） |
| 位移族 | 突进短刃、移星秘典、巨炮 | 位移本身不加 trigger，只加"落地冲击"这一格 |

也就是：**cast 是每把武器的既有动作，program 是包裹它的外壳。**

### 1.6 必须一起解决的一个冲突：自动索敌 vs 有目的的施法

现在攻击默认自动、索敌最近敌人。可编程法术要有意义，玩家必须能"有目的地用某套程序"。三个方案（可组合）：

1. **按技能键 = 强制该技能出手**（已有：数字键手动施放 + 快捷施法），把"手动 = 有目的"这条做实；
2. **手动瞄准给收益**（例如手动施放 +10% 暴击或 −10% 冷却），让"瞄"不是纯吃亏；
3. **交互目标不受自动索敌影响**（见 3.3：祭台靠"靠近 + 注入元素"打开，而不是靠打中），这样自动战斗不会误触发场景内容。

推荐 1+3 先做，2 作为可选平衡钩子。

### 1.7 分步与验收

| 步 | 内容 | 验收 |
|---|---|---|
| 1a | 只加 schema + 编译器，默认全 trigger（行为不变） | 现有 `enchantment_order_test` / `enchantment_stacking_test` 全绿；新增"编译结果与旧 sequence 等价"断言 |
| 1b | 引入 modifier 作用域（作用于其后 cast）、`mana_cost` 与法力条 | 新增测试：修正只影响其后条目；法力不足按最贵 trigger 降级；HUD 有法力显示 |
| 1c | `control`：延迟/连发 各 1 个 | 新增测试：延迟不改变伤害总量、只改变时序 |
| 1d | 稀有法术作为独立 `cast`（见 3.3 的奖励） | 测试：装备稀有法术后出现第 4 类 cast，可正常施放与冷却 |

---

## 2. 思路二：可破坏场景

### 2.1 现状（代码事实）

- 场景道具由 `cavern_population_backdrop.gd` **按流式 cell 程序化撒点**，每个 prop 生成一个 `BattleTerrainObstacle`（`StaticBody2D`，碰撞层 5 = SCENERY，12 边形脚印），挂一张 Sprite，并把 entry 写进 `set_meta("scenery", entry)`。
- `BattleTerrainObstacle` 只有脚印与路径绕行（`Route`），**没有生命值、没有材质、没有受击处理**；`battle_obstacles.json` 只有 `category`（stone / tree）、纹理、权重、碰撞半径。
- 投射物的碰撞掩码是 `ENEMY | TERRAIN(层3)`，**不含 SCENERY(层5)**——也就是子弹会穿树穿石。近战/地面技走各自的 `WeaponContactQuery`。
- 已有可破坏地形的原型：`scripts/terrain/destructible_test_area.gd`，`projectile_instance._on_body_entered()` 里有一段专门处理它（`destroy_point` + 火花 + 销毁）。**这就是现成的挂钩点。**

### 2.2 材质表与破坏规则

给 `battle_obstacles.json` 与 props 增加 `material`，用"谁怕什么"决定破坏方式：

| 材质 | 吃 | 免疫 | 破坏后果 |
|---|---|---|---|
| `wood` 枯木/木料 | 火焰、斩击、爆炸 | — | 碎木屑；火焰可引燃相邻 wood（小预算） |
| `foliage` 草丛/树冠 | 火焰、风、斩击 | — | 只消失，不改通行（视觉与走位反馈） |
| `stone` 石头/石堆 | 钝击（战锤/摆锤/榴弹）、爆炸 | 火焰、闪电 | 碎石；**通行改变**（路线重算） |
| `crystal` 晶簇 | 闪电、冰、爆炸 | 火焰 | 法术碎片（掉落 → 材料） |
| `ice` 冰墙/冰封 | 火焰、爆炸 | 冰 | 化为水洼（打湿地面，导电） |

"钝击"判定沿用武器标签：`weapons.json` 里补 `tags`（如 `blunt` / `slash` / `pierce` / `element_fire` / `element_ice` / `element_lightning`），命中时由 `_on_body_entered` 把 `{element, tags, damage}` 交给 prop。

### 2.3 破坏的后果（这才是"可破坏"的价值）

1. **通行改变**：石头被击碎 → `BattleTerrainObstacle._exit_tree` 自动从 `active` 摘除并 `revision += 1`，敌人路径缓存自动失效（这条机制已经实现并被 `route_spatial_test` 守住）。所以"打碎石头开一条路"是零成本的。
2. **捷径**：藤蔓墙/枯木挡在两地之间，烧掉后白天能跑更远（见 3.4 的距离风险）。
3. **开山取宝**：石堆后面藏 POI（矿脉/宝箱），必须先破坏才能取。
4. **连锁**：wood 之间小范围引燃，形成"烧一条路"；water + lightning 走现有元素反应。
5. **战术**：打碎一根石头可以造出"安全角"，也可以破掉自己的掩体（有风险的选择）。

### 2.4 持久化（流式 cell 重入）

cell 会被卸载重载。必须在**本局**内记住"哪些 prop 已经被毁"：

- 每个 prop 生成时带 `cell_key + index`（`scenery` entry 里已有 `point`，可派生稳定 key）；
- 被毁时写入 `run_scenery_state.destroyed[cell_key] -> [index...]`（`WaveManager` 或新的 `SceneryState` 单例持有，波间保留、整局结束清空）；
- cell 重新生成时跳过已毁条目；
- 走出再走回不会"复活"障碍物。

### 2.5 性能预算

- 破坏 VFX 走现有 `EffectScheduler` / `EffectVisualBudget`，每帧最多 N 个破坏表现（建议 2），超出只做逻辑不播效果。
- 碎片复用现有 `hammer_rock_debris_frames.gd`，不新做一套粒子。
- 只有"石头/晶簇/冰"这类会给掉落或改通行的才播放完整表现，草/树冠用 1 帧消失 + 轻火花。

### 2.6 第一批内容（够验证循环即可）

`battle_obstacles.json` 先给 6 种现有 prop 补材质与 HP：`boulder_rounder`(stone)、`chunk_angular`(stone)、`conifer_*`(wood/foliage)、`stump_dead`(wood)。再加 2 个新 prop：`vine_wall`(wood，挡路)、`crystal_cluster`(crystal，掉落)。

---

## 3. 思路三：可探索的场景内容 + 法术联动

### 3.1 现状

- 12 波同一套刷怪（`waves.json` 全部 `enemy_mutated_grub`），敌人从玩家外围 400–500 px 环形成簇刷出，主动找人。
- 战场是流式平地 + 装饰物，没有房间、没有 POI、没有目标，除了"活着"没有别的事可做。
- 地堡在**入夜那一刻**才在玩家脚下 1250 px 处选一个方向生成（`night_evacuation.choose_location`）。**所以无论白天跑多远，回程都是 1250 px。**

### 3.2 改造后的白天

保留倒计时（它现在叫"日落"），但白天有了三件事：

1. **探索环带**：每波在"离地堡 600–1800 px"的环带上生成 1–3 个 POI，越远越值钱；
2. **处理方式**：用武器打碎、用元素开锁、靠近注入法力、或用某个稀有法术直接解；
3. **回程成本**：地堡位置**在白天开始时确定**（并在 HUD 显示方向与距离），跑得越远，日落时跑回去越久、路上越危险（现有夜景的收益衰减与封锁自动生效）。

**这一步把"距离"变成了本作的资源轴**，而且不需要地牢生成器：现有撤离系统的全部机制（指引箭头、距离文本、收益衰减、封锁、圈内判定）直接复用。

### 3.3 POI 清单与法术联动矩阵

| POI | 打开条件 | 奖励 | 联动的思路 |
|---|---|---|---|
| **火盆祭台** | 带火焰类附魔的武器（靠近 + 注入）或火焰命中 | 稀有法术卷轴（`cast` 类） | ①③：没有火焰法术就开不了 |
| **冰封宝箱** | 火焰融冰，或钝击砸开 | 遗物 / 金币 | ②③ |
| **藤蔓墙** | 火焰 / 斩击 | 打开捷径（改变白天可跑多远） | ②③ |
| **矿脉 / 石堆** | 钝击 / 爆炸 | 金币 / 材料（法术碎片） | ② |
| **导电石柱** | 闪电 + 湿润（水） | 对周围敌人连锁 | 元素反应规则化的第一例 |
| **封印法阵** | 站上去持续施法 / 消耗法力 | 稀有法术 或 额外撤离点 | ①③ |

设计原则：

- **打开条件是"你有没有某种法术"，而不是"你瞄得准不准"**——移动端友好，且让构筑选择直接决定这一局能开几个 POI；
- 只有"石堆/藤蔓"走命中破坏路径（②），其余走"靠近 + 元素注入"，避免和自动索敌打架；
- 奖励以**稀有法术**为主，让 POI 和思路①形成正循环（开祭台 → 得法术 → 能开更多祭台）。

### 3.4 距离即风险

| 距离地堡 | 内容 | 回程 | 收益 |
|---|---|---|---|
| 0–600 px | 普通怪、少量材料 | 几秒 | 低 |
| 600–1200 px | 1 个 POI | 5–10 秒 | 中 |
| 1200–1800 px | 1–2 个 POI + 小 Boss 概率 | 15–25 秒 | 高 |
| > 1800 px | 稀有 POI（祭台/封印） | 30 秒+ | 最高，但封锁风险大 |

这张表就是"贪不贪"的决策表，也是 `project.md` 那条主题（"少量的贪婪是可以的，但系统会惩罚过于贪婪的玩家"）第一次有了对应机制。

### 3.5 波次改造（不推翻，只加目标）

`data_config/waves.json` 每波新增（可选）：

```json
{
  "id": "wave_stage_05",
  "duration_seconds": 45,
  "poi_count": 2,
  "poi_radius": [1000, 1800],
  "poi_pool": ["brazier_altar", "ice_chest"],
  "shelter_anchor": "fixed"        // 白天开始就确定地堡位置
}
```

`wave_manager` 侧：

1. `start_next_wave()` 时若 `shelter_anchor == fixed`，先 `night_evacuation.prepare_location()`（只定位、不激活），并把方向/距离推给 HUD；
2. 在 POI 环带生成 1–3 个 POI（走 `cavern_population_backdrop` 的 landmark 系统，避开障碍与撤离圈）；
3. POI 完成 → 结算奖励（复用现有掉落/授卷轴通道，不要新造一套）；
4. 日落 → 现有 `evacuation.begin()`，但**沿用已确定的地堡位置**，不再重新选点。

**这一步完全保留现有的 12 波与撤离，改的是"白天有什么可做"。**

### 3.6 夜晚保持不变

夜景的追兵、收益衰减、封锁、圈内撤离都已经实现且有回归测试。它现在是"带着战利品回家的最后一段"，价值反而更高了。唯一建议：给"日落"一个可感知的视觉节拍（项目刚在 2026-12-02 删掉了夜幕变暗，可考虑恢复一个克制的黄昏色调，而不是全屏变暗）。

---

## 4. 三者互锁后，一局实际长什么样

第 1 波：白天 25 秒，只有一个近处 POI；玩家用初始弓箭（无元素）打碎一个石堆拿到金币；日落跑回地堡。
第 5 波：白天 45 秒，地堡在东边 1400 px 处。玩家往西跑了 1600 px 开了两座祭台，火焰附魔点着了藤蔓墙，开出一条近路；日落时带着两枚稀有法术往回跑，封锁在第 70 秒触发，玩家在第 40 秒进圈。
第 9 波：玩家已经有一套"分裂 + 火焰 + 龙卷"的程序，一次施法把整条走廊点燃；但法力只有 100，连发两次就得站着回蓝——他把回蓝窗口安排在"夜里的地堡门口"。
第 12 波：最后一个祭台在 2000 px 外，回程要 35 秒，封锁风险高。是拿这枚稀有法术，还是活着回去？——**这就是"收手"第一次成为玩法。**

---

## 5. 落地顺序与工作量

| 阶段 | 交付 | 改动面 | 依赖 |
|---|---|---|---|
| **P0** 地堡固定 + POI 骨架 | 白天开始确定地堡（HUD 显示方向/距离）；`battle_poi.gd` 基类；1 个原型 POI（火盆祭台）；奖励接现有授卷轴通道 | `night_evacuation`、`wave_manager`、新增 POI 脚本与 1 个测试场景 | 无 |
| **P1** 可破坏场景 | 材质表 + `apply_hit()` + 破坏表现 + cell 持久化；6 种 prop 补材质；`battle_obstacles.json` 扩展 | `battle_terrain_obstacle`、`cavern_population_backdrop`、`projectile_instance`、`combat_effect_world` | P0（POI 需要"打碎才能取"） |
| **P2** 程序化法术 | schema + 编译器（1a/1b），modifier 作用域 + 法力 + HUD；只迁移 modifier 类 12 个 | 新增 `spell_program.gd`；`weapon_instance`、`combat_effect_world`、`active_weapon_casting` | 可与 P1 并行 |
| **P3** 内容与联动 | 6 类 POI、1–2 个稀有 `cast` 法术（如"火墙/冰锥"）、导电石柱（元素规则化第一例）、距离风险表调参 | 数据为主 + 少量脚本 | P0–P2 |
| **P4**（可选） | 真房间/下潜结构、自伤、手动瞄准收益 | 大 | P3 之后再看数据 |

**建议先做 P0：改动最小（一个选点函数 + 一个 POI 脚本），但能立刻验证"白天探索、夜里回撤"这个循环成不成立。** 这是三条思路共同的地基。

## 6. 风险

| 风险 | 说明 | 缓解 |
|---|---|---|
| 自动索敌与有目的施法冲突 | 玩家可能"想开祭台但自动打怪" | POI 用"靠近 + 元素注入"，不走命中；数字键强制出手 |
| POI 被无视 | 奖励不够、白天太短（第 1 波只有 25 秒） | 第一版奖励就给稀有法术；远处 POI 的期望收益必须明显高于近处 |
| 探索把玩家拖进性能尖峰 | 跑远后同屏敌人变多 | 现有敌人上限与空间索引；POI 环带放在已有流式 cell 内 |
| 破坏 VFX 泛滥 | 大量草/树同时被烧 | 草只消失不播效果；每帧破坏表现上限 2 |
| 移动端 | 探索 + 回程 = 更多移动与更长的夜战 | 摇杆已验证；地堡方向指引复用撤离箭头；测试 1324×745 与 20:9 |
| 主题漂移 | 变成"到处捡垃圾" | 距离风险表 + 本金/侵蚀/利息仍然是结算核心；POI 收益必须能换成本金或战力 |

## 7. 需要你定的三件事

1. **P0 的奖励**：POI 第一版直接掉"稀有法术"（新内容），还是先掉"现有卷轴 + 金币"（零新内容，先验证循环）？
2. **POI 的打开方式**：按本文的"靠近 + 元素注入"（移动端友好），还是"必须命中"（更 Noita，但和自动索敌打架）？
3. **法力是否要有**：加了法力才有"程序成本"，但会让现有 16 把武器的连发手感变慢；可以先只加"程序长度 → 充能时间"的代价，暂不加蓝色法力条。

## 附：证据索引

| 判断 | 位置 |
|---|---|
| 附魔按槽位顺序执行、split 是结构边界、proc_budget | `scripts/effects/combat_effect_world.gd`、`scripts/weapons/projectile_instance.gd` |
| 充能/施法延迟已有 | `data_config/weapons.json`（`active_cooldown_ms` / `attack_interval_ms`） |
| 13 把武器各自的手写施放分支 | `scripts/weapons/active_weapon_casting.gd` |
| 槽位 1→3 | `weapons.json` 的 `level_upgrades` / `attachment_slots` |
| prop 是 StaticBody2D、层 5、无 HP | `scripts/battle/cavern_population_backdrop.gd`、`scripts/battle/battle_terrain_obstacle.gd` |
| 投射物不碰场景层 | `scripts/weapons/projectile_instance.gd`（`collision_mask = ENEMY \| TERRAIN`） |
| 可破坏地形原型 | `scripts/terrain/destructible_test_area.gd` |
| 障碍注册表与路径缓存失效 | `BattleTerrainObstacle.active` / `revision`、`route_spatial_test` |
| 地堡在入夜时相对玩家 1250 px 生成 | `night_evacuation.choose_location()` |
| 白天的收益衰减 / 封锁 | `data_config/night_evacuation.json`、[night_lockdown_20261121.md](night_lockdown_20261121.md) |
| 12 波同一套刷怪 | `data_config/waves.json` |
| 元素反应与效果 spawner 已存在 | `scripts/effects/combat_effect_world.gd`、`element_reaction_resolver.gd` |
