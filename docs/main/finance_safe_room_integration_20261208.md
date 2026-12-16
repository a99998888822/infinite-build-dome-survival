# 理财界面 → 地堡安全屋：接入与替换方案（v2，2026-12-08 按新六条重做分析）

> v1 的同名文档已按下列六条需求重写。**v1 中被推翻的结论**会在 §0 表格里标出，不要按旧版实现。
> 底图：`assets/sprites/background/bunker/room_plate_800x450.png`（800×450，**严格 2×** → 1600×900）。
> 场景：`scenes/bunker/finance_safe_room.tscn`（已有墙体/家具碰撞，缺脚本与交互）。

---

## 0. 六条需求对方案的影响

| # | 你的要求 | v1 结论 | v2 结论 | 代价 |
| --- | --- | --- | --- | --- |
| 1 | 800×450 严格 2× = 1600×900，未填满全黑 | 同 | 同；黑边是常态：横向永远 320px、纵向永远 180px，只是随相机分配 | 0 |
| 2 | **相机跟随玩家，不许钉死** | ~~固定相机 (0,0)~~ | 直接用玩家自带 `Camera2D`（与战斗同一套 `_sync_camera`）；黑边随走位左右/上下移动 | 需要收窄可行走区（§2） |
| 3 | 加可行走区与障碍；柜台/附魔台**扣出来**，能走到背后被遮住 | 未涉及 | 拆成独立道具 + 底图补洞 + 手动 z 判定遮挡；碰撞沿用现有 | **最大的新工作量**（§3） |
| 4 | 靠近亮白边 + "按E交互" | 未涉及 | 新增 outline shader + 世界内提示标签 + `Area2D` 触发区 | 中（§4） |
| 5 | 柜台：旧理财 HUD 去底图，保留立绘/左下银行/中间商店/底部日志；附魔台：新写居中 HUD | ~~强制 compact、立绘退役~~ | 柜台 = **保留宽屏 `FinanceSceneLayout` 拼版**，只隐藏 `scene_background`；附魔台 = **新写**居中面板 | 柜台几乎免费；附魔台是新 UI（§5/§6） |
| 5.1 | 两个 HUD 后面保留地堡底图并略微模糊 | 未涉及 | **复用已有** `shaders/ui/modal_backdrop.gdshader` + `ModalBackdrop`(layer 20)，调亮 tint、调小 blur | 小（§7） |
| 6 | 属性栏常驻 | 未涉及 | `FINANCE_POPUP` 现在只是"自动展开"（`DRAWER_AUTO_OPEN_STATES`），要加进 `DRAWER_LOCKED_OPEN_STATES` | 1 行（§8） |

沿用 v1 且**不变**的结论：`STATE_FINANCE_POPUP` 继续当"备战阶段"（不新开 `STATE_SAFE_ROOM`），
这样 `main_flow_coordinator.gd` 的 26 处状态守卫、`battle_hud.gd` 四张表、11 个理财测试文件都不用改语义；
服务层（`rewards/*`、`shop_offer_generator.gd`、`shop_pricing.gd`）一行不动。

---

## 1. 显示：严格 2×、黑边、相机跟人

**几何**（世界坐标，单位为屏幕像素，zoom = 1）：

| 项 | 数值 |
| --- | --- |
| 底图世界尺寸 | 1600×900，居中 → x −800…800，y −450…450 |
| 画布 | 1920×1080 |
| 永久黑边 | 横向 1920−1600 = **320**，纵向 1080−900 = **180**（分配到左/右、上/下） |
| 相机 | 玩家自带 `Camera2D`（`player_root.tscn`），`_sync_camera` 每物理帧把相机贴到玩家 + 战斗同款 framing offset（`player_controller.gd:1003-1019`） |
| 底板渲染 | `Sprite2D` scale 2、`texture_filter = nearest`；黑底用房间自带 `Backdrop/Black`（`CanvasLayer -64`，不随相机移动，所以板外永远是纯黑） |

**黑边随走位变化**（左黑 = 160 − px，右黑 = 160 + px；上黑 = 90 − py，下黑 = 90 + py）：

| 玩家世界 x | 左黑 | 右黑 | | 玩家世界 y | 上黑 | 下黑 |
| --- | --- | --- | --- | --- | --- | --- |
| −300 | 460 | 0 | | 48（地板后沿） | 42 | 138 |
| 0 | 160 | 160 | | 150 | 0 | 240 |
| +300 | 0 | 460 | | 300 | 0 | 390 |

> 结论：**黑边不可避免**（板本身就比画布小），相机跟人只是把它从"两侧均分"变成"偏到一边"。
> 地板可走到 y≈390 时下方会有约 **390–480px** 黑区，视觉上像"站在崖边"。见 §2 的裁剪建议。

---

## 2. 可行走区与障碍

现状（`finance_safe_room.tscn` 已有，直接沿用）：

| 节点 | 类型 | 作用 |
| --- | --- | --- |
| `WalkBounds/FloorBoundary` | `CollisionPolygon2D`（`build_mode = 1` = **segments**） | 房间地板轮廓＝**墙** |
| `WalkBounds/Counter` | `CollisionPolygon2D`（solids） | 柜台实体（世界 x −554…−302, y 54…226） |
| `WalkBounds/EnchantmentTable` | `CollisionPolygon2D`（solids） | 附魔台实体（世界 x 358…506, y 70…164） |
| `WalkBounds.collision_layer = 16` | 房间玩家 `collision_mask = 16` | 只和房间碰撞体互动，不碰战斗层 |

要补的：

1. **出生点**：现在 tscn 里是 `(0, 84)`（正对门，容易误触出战）→ 建议改到房间下沿 `(0, 300)`，背对门。
2. **建议裁剪可行走区**（避免走位把整间房推出画面）：把 `FloorBoundary` 的内圈收一档，
   建议 **x ∈ [−300, 300]、y ∈ [40, 260]**；此时最坏黑边为单侧 460（x）、下 350（y）。
   如果坚持"地板画到哪就能走到哪"，把 y 放到 390 也成立，只是下方黑区会到 480px。
3. **门**：不设碰撞（门是交互体，不是墙），门的触发区在世界 x −110…120、y 30…110。
4. **移动方式**：沿用战斗的"点地面 → `request_move` + `CharacterBody2D` 滑行"，
   **不做寻路**（项目里没有任何 `NavigationRegion2D`/`NavigationAgent2D`，战斗也是直线走 + 撞上停下）；
   撞到柜台会沿边滑，`finance_safe_room_player.gd:16-21` 的"撞停清目的地"逻辑保留。

---

## 3. 拆图：柜台 / 哥布林 / 附魔台（新工作的大头）

要"走到背后被挡住"，三个物件必须是**独立 sprite**，并且**底图上原来的位置要补洞**。

### 3.1 拆哪些、拆多大（母版像素 → 世界）

| 物件 | 母版 bbox（含阴影/光池） | 世界矩形 | 说明 |
| --- | --- | --- | --- |
| 柜台 | x 116–256 / y 246–348 | x −568…−288, y 42…246 | 木柜台本体 + 地面阴影 |
| 哥布林老板 | x 150–218 / y 228–250（仅台面以上部分） | x −500…−364, y 6…50 | **下半身没画**（被柜台遮住），见 3.2 |
| 附魔台 | x 572–660 / y 252–316 | x 344…520, y 54…182 | 石台 + 书 + 紫宝石 + 琥珀光池边缘 |

底图补洞要面对的三种材质：
- 柜台后面是**墙脚 + 地板交界**（有苔藓、碎石），不是纯地板 → 需要按行克隆相邻墙脚像素，不能简单用地面色块填。
- 附魔台坐在**琥珀色光池**上，光池是渐变 → 补洞必须延续光池的色阶，否则会出现一块"没被照到"的洞。
- 两处都有地面阴影，补完要和周围石板缝对齐。

> **这活建议按像素画手工补，不要用插值/模糊**：底图只有 ~78 色、硬边，任何插值都会留下软过渡，一眼看得见。
> 可复用 r04 的调色板（`artifacts/previews/bunker_r04_picxel_800x450/r04/conversion.json` 里的 7 组 layer palette）。

### 3.2 哥布林的下半身是**没画**的（必须先定方案）

柜台把哥布林切在台面线上，扣出柜台后那块区域是空的。三个选项：

| 方案 | 做法 | 结果 | 工作量 |
| --- | --- | --- | --- |
| **A 柜台+哥布林作为一个道具**（推荐） | 只切一块 bbox（x 116–256, y 228–348），哥布林和柜台一起被扣出来，永远同一个 sprite | 玩家绕到柜台后面时，被"柜台+老板"整体挡住，最像原画 | 最小（补洞只需补墙脚+地板） |
| B 哥布林单独一个 sprite | 哥布林永远排在柜台之后（`z_index` 相对 +1） | 可以做待机小动画；但**只要他动，切面就会露出来** | 中（还要补腿部或限制动画幅度） |
| C 重画腿部 | 补一张哥布林下半身 | 最完整，也最贵 | 大 |

推荐 **A**。如果之后要做老板的待机动画，再升级到 B 并补腿部。

### 3.3 遮挡判定（不要用 Y-sort，手算 z）

玩家节点原点不在脚底（碰撞体在 +15、`GROUND_ANCHOR = (0, 41)`），直接用 `y_sort_enabled` 会按躯干排序，容易错。
三个道具、一个玩家，直接每帧比较一条水平线最稳：

```
玩家脚底 y = player._body_shape.global_position.y          # 碰撞体中心，≈脚底
柜台前里沿 = 246（世界 y）    附魔台前里沿 = 182
若 玩家脚底 y > 里沿 → 玩家在道具前方 → 道具 z = -1
否则               → 玩家在道具后方 → 道具 z = +1（盖住玩家）
```

（`z_index` 相对值，容器统一；切换时不需要重排节点。）

**可选**：战斗里"走到岩石后面"其实还有一层效果——`shaders/battle/cavern_player_occlusion.gdshader`
会把玩家剪影画到岩石上（半隐半透），由 `cavern_population_backdrop.gd:469-472` 给指定道具挂材质。
柜台只有 100 源像素高，**被整体挡住是合理的**；如果想要同款"剪影"，照抄那个 shader 的参数化方式即可，作为二期 polish。

---

## 4. 交互：白边 + "按E交互"

| 需求 | 实现 |
| --- | --- |
| 靠近亮白边 | 新增 `shaders/ui/interactable_outline.gdshader`（`canvas_item`，`next_pass` 挂在道具 `Sprite2D` 上）：按 `TEXTURE_PIXEL_SIZE` 取上下左右 4/8 邻域 alpha，边缘→白；宽度 1 源像素 = 屏幕上 2px，保持像素画颗粒；`uniform vec4 outline_color` + `uniform float width_px` |
| 提示文本 | 世界空间 `Label`（房间不在 SubViewport，1 世界单位 = 1 屏幕像素，字号 20 直接清晰）；文案走 `L10n`，新增 key：`ui.safe_room.interact_counter`（"按 E 交互"）、`ui.safe_room.interact_altar`、`ui.safe_room.interact_door` + 英文目录 |
| 触发范围 | 三个 `Area2D`（矩形）：柜台 x −580…−270 / y 250…330；附魔台 x 340…530 / y 190…270；门 x −110…120 / y 30…110。进出即切白边与提示 |
| 触发方式 | 桌面：`KEY_E`（项目没有 InputMap，全代码判键，沿用 `safe_room_root.gd` 的写法）；鼠标左键点道具同效；手机：点道具＝走过去并自动触发（沿用 `finance_safe_room_player.gd:42-59` 的地面点换算） |
| 与 HUD 互斥 | HUD 打开时房间不消费输入、玩家 `active_controls = false`；HUD 里 Esc/点外面 = 收起 HUD（不是离开房间） |
| 门 | 同一个交互体系（白边 + 提示），**二次确认**后再走 `flow.close_finance_popup()` 出战 |

---

## 5. HUD A：柜台＝旧理财页去底图（几乎免费）

按你的要求保留：**哥布林立绘、左下理财区（银行）、中间购买区（商店）、底部日志条**。
这正好是现在的**宽屏拼版** `FinanceSceneLayout.arrange()`（`finance_scene_layout.gd:17-105`）：立绘腰线 593、银行列 x 57、
商店在中间、`_scene_footer_back` + `economy_log` 在底部。所以：

| 动作 | 位置 |
| --- | --- |
| 隐藏底图 | `finance_popup.gd:332-338` `scene_background` → 房间模式下 `hide()`（`BACKGROUND` preload :7 保留给快捷附魔） |
| 强制宽屏拼版 | `FinanceSceneLayout.supports()` 已经按视口判定（≥1000×540），**不用改**；`_layout():728` 的 `_active_tab = "shop"` 正合"中间购买区" |
| 页签 | 建议房间模式隐藏「附魔」页签（附魔只在附魔台做），其余保留 |
| 出战按钮 | 底部 `start_button`（`:477`）建议隐藏——出战改由门完成（若你要保留按钮，也能与门并存） |
| 立绘 | 保留 `BankCounterPortrait`。**注意**：房间里已经有一个哥布林（拆图后的道具），HUD 里再出现一次立绘是"同一角色的画框"，风格上能解释得通，但会重复 |
| 面板底 | `main_panel` 仍是全屏 Panel（`FinanceSceneLayout:35` 铺满），会吞掉世界点击 → 房间模式下把它改成"只在内容区可点"，空白区 `mouse_filter = IGNORE` |

触发方式不变：柜台 `Area2D` → 打开这个 HUD（`flow` 侧的 `modal_requested` / `presentation` 开关照 v1 §1）。

---

## 6. HUD B：附魔台（新写，居中）

内容对标现有 `EnchantmentWorkbench`（`enchantment_workbench.gd`：武器横排 → 附魔槽排 → 背包网格 → 装填/左右移/出售/金币升级 + 反馈条）。

两条路线：

| 路线 | 做法 | 评价 |
| --- | --- | --- |
| **B1 新外壳 + 复用内容控件**（推荐） | 新建 `scripts/ui/enchant_altar_hud.gd` + 场景：居中的 `PanelContainer`（约 1120×720，1920×1080 居中）＋标题「附魔台」＋把 `EnchantmentWorkbench` 直接塞进内容区＋复用 `_feedback`/`_tooltip` | 风格与柜台一致、代码量小、装填/拖放逻辑全部继承 |
| B2 完全重写 | 自己排版武器/槽位/背包 | 只是重复劳动，还会和 `weapon_range_finance_review` 那批断言打架 |

B1 的具体约束：
- 居中面板要避开右侧属性栏（见 §8），建议矩形 `Rect2(300, 150, 1120, 720)`（左侧 300 让出立绘/银行列的位置，右侧留到 1420 给抽屉）；
- 移动端：改成 `Rect2(24, 96, viewport−48−496, viewport_h−192)`，列数沿用 workbench 的 4 列分支；
- 关掉 `finance_popup` 的「附魔」页签后，这里就是唯一入口（快捷附魔仍走旧全屏，不受影响）。

---

## 7. 5.1 模糊底图：复用现成的 ModalBackdrop

项目里已经有这套东西，**不需要新写**：

- 着色器：`shaders/ui/modal_backdrop.gdshader`（`hint_screen_texture` + 8 抽头模糊 + `dark_tint`），
- 节点：`ModalBackdrop/Backdrop`（`CanvasLayer 20`，`battle_hud.gd:184` 取用），
- 而且**理财状态本来就打开它**：`battle_hud.gd:1102` 对 `STATE_FINANCE_POPUP` / `STATE_QUICK_ENCHANTMENT` 直接显示。

所以"保留地堡底图 + 略微模糊"= 把它的参数调轻：`dark_tint` 从 `(0.03,0.05,0.08,0.62)` 降到透明度 ~0.30，
`blur_radius` 从 3.0 降到 2.0–3.0（"略微"）。**必须是实时模糊**（`screen_texture`），
因为相机跟着玩家走，预烘焙一张模糊图会对不上位置。

性能：一次全屏 8-tap，1920×1080；移动端可把 `blur_radius` 降到 1.5，或按 `PerformanceBudget` 关闭模糊只留暗色。

---

## 8. 属性栏常驻（1 行 + 一处冲突）

现状：`FINANCE_POPUP` 在 `DRAWER_AUTO_OPEN_STATES`（进来自动展开，`battle_hud.gd:88-95`），
**但不在** `DRAWER_LOCKED_OPEN_STATES`（`:83-87`，只有升级/商店/ESC），所以现在玩家能把属性栏关掉。

改：把 `STATE_FINANCE_POPUP` 加进 `DRAWER_LOCKED_OPEN_STATES` → 常驻、不可关。

**冲突**：抽屉展开占右侧 **496px**（`MODAL_FALLBACK_RIGHT_OPEN = 496`，`battle_hud.gd:74`），
附魔台在世界 x 344…520 → 相机居中时屏幕 x ≈ 1304…1480，**正好压进抽屉区**。处理：
1. 附魔台的触发区往左放（x 300…470），提示标签也放左侧，别放台子正上方；
2. 柜台 HUD 的宽屏拼版本来就留了抽屉位（`finance_scene_layout.gd:28` 的 `right` 计算），不用改；
3. 走位时玩家可能被抽屉挡住——这是常态（战斗里也一样），不再额外处理。

另外 `STATUS_HIDDEN_MODAL_STATES` / `TOP_BAR_TIMER_HIDDEN_STATES` 已包含 `FINANCE_POPUP`（`:96-115`），
属性面板和波次计时在房间里本来就隐藏，符合预期。

---

## 9. 状态与流程（沿用 v1，不重复论证）

- `STATE_FINANCE_POPUP` 继续当"备战阶段"，房间只是它的呈现层（加一个 `presentation` 开关）；
- 进入点 `_request_wave_end_finance`（`main_flow_coordinator.gd:929`），离开点 `close_finance_popup`（:430）→ 挑战 → 下一波；
- **禁止**重开面板时再调 `_request_wave_end_finance`（:939 会重抽货架），只走 `get_preparation_payload()`（:1297）；
- 利息只结一次、手动存取每波一次、交易/挑战"本次备战"标记——全部照旧，房间不写新状态；
- 门二次确认后走同一套 `close_finance_popup`，不新增状态。

---

## 10. 代码与素材改动清单

### 代码

| 文件 | 改什么 | 量 |
| --- | --- | --- |
| `scripts/bunker/finance_safe_room.gd`（新） | 壳：交互区、白边/提示、门确认、HUD 开关、输入、相机（不新建相机） | M |
| `scenes/bunker/finance_safe_room.tscn` | 加 3 个 `Area2D`、道具 sprite、提示 Label、出生点移到 `(0,300)`、裁 `FloorBoundary` | M |
| `scripts/bunker/finance_safe_room_player.gd` | 去掉 `_sync_camera` 自绘（用 `PlayerController` 的）、加"HUD 打开时不动"、遮挡排序键 | S |
| `shaders/ui/interactable_outline.gdshader`（新） | 白边 | S |
| `scripts/core/main_flow_coordinator.gd` | `presentation` 字段、房间显隐、`close_finance_popup` 拆"关 HUD / 出战" | M |
| `scripts/ui/finance_ui_controller.gd` | 房间模式：只开柜台 HUD；附魔台走新 HUD；`ModalBackdrop` 参数 | S |
| `scripts/ui/finance_popup.gd` | `scene_background.visible = false`（房间模式）、隐藏「附魔」页签与出战按钮、`main_panel` 空白区放行点击 | S |
| `scripts/ui/enchant_altar_hud.gd` + `scenes/ui/finance/enchant_altar_hud.tscn`（新） | 居中附魔台 HUD（内嵌 `EnchantmentWorkbench`） | M |
| `scripts/ui/battle_hud.gd` | `DRAWER_LOCKED_OPEN_STATES` 加 `FINANCE_POPUP` | XS |
| `shaders/ui/modal_backdrop.gdshader` | 房间模式参数（tint 透明度、blur_radius） | XS |
| `localization/catalogs/ui.*` | 三个交互提示文案 | S |
| `scripts/rewards/*`、`shop_offer_generator.gd`、`shop_pricing.gd` | **不改** | 0 |

### 素材（按 800×450 母版拆，全部 2× 显示）

| 产出 | 规格 | 说明 |
| --- | --- | --- |
| `room_plate_800x450.png`（改） | 800×450 | 挖掉柜台+老板（x 116–256, y 228–348）与附魔台（x 572–660, y 252–316），补墙脚/地板/光池 |
| `prop_counter_800.png`（新） | 约 140×120 | 柜台+老板整体（方案 A） |
| `prop_altar_800.png`（新） | 约 88×64 | 附魔台+书+宝石 |
| 白边 | 无新图 | shader 生成 |

---

## 11. 测试与验收（在 v1 的 12 条上更新）

- 现有 11 个理财测试文件仍可用（柜台 HUD 保留），**只有"银行不是页签"相关断言要注意**（宽屏拼版没变，反而更省）。
- 新增：
  1. 房间进入/离开；相机始终跟随（玩家屏幕位置恒定，板随之滑动）；
  2. 像素对齐：底板 1600×900、`scale=2`、`filter=nearest`；黑边 = 320/180 总量不变；
  3. 走到柜台/附魔台后方时，道具 z 翻转、玩家被完全覆盖；走到前方时不被覆盖；
  4. 靠近 0.5 格亮白边 + 提示文案出现；离开消失；E 键与点按都能触发；
  5. 柜台 HUD：立绘/银行/商店/日志条都在，`scene_background` 不在；附魔页签不存在；出战按钮不存在（若采纳）；
  6. 附魔台 HUD：居中矩形在视口内、避开右侧 496px 抽屉；
  7. `ModalBackdrop` 在 HUD 打开时可见、关闭时隐藏，模糊参数生效；
  8. 抽屉在房间里**不可关闭**（常驻）；
  9. 手机：点按道具 → 走过去并触发；交互区不被抽屉/手势条覆盖；
  10. 16:9 与 20:9 各一张截图，含"站在柜台后"与"HUD 打开"两种状态。

截图验收沿用 `scripts/tools/run_godot_background.py`（私有桌面、`--background-capture`、不抢焦点）。

---

## 12. 风险

| 风险 | 说明 | 缓解 |
| --- | --- | --- |
| 底图补洞 | 墙脚/光池/阴影三种材质，补歪一眼可见 | 手工按像素补 + r04 调色板；先用方案 A 缩小补洞面积 |
| 哥布林无下半身 | 拆开后台面下方是空的 | 方案 A（柜台+老板整体）；要做动画再补腿部 |
| 黑边过大 | 相机跟人 + 板 1600×900 → 站到地板下沿下方黑 390–480px | 裁可行走区（y ≤ 260）；或接受"崖边感" |
| 遮挡判错 | 玩家原点不在脚底 | 用碰撞体中心 y 作比较键，不用 Y-sort |
| 属性栏压住附魔台 | 抽屉 496px 覆盖 x 1304–1480 | 触发区/提示左移 |
| HUD 吞点击 | `main_panel` 默认 STOP 铺满全屏 | 房间模式空白区 `IGNORE` |
| 快捷附魔共用弹窗 | 战斗中 `STATE_QUICK_ENCHANTMENT` 仍走旧全屏版式 | 按状态分呈现，底图/宽屏代码不删 |
| 回退 | 任一步出问题 | `presentation = "popup"` 一个常量切回现状 |

---

## 13. 待你确认（6 条）

1. **哥布林处理**：柜台+老板作为一个道具（方案 A，推荐）／老板单独一个 sprite（B）／补画腿部（C）。
2. **可行走区**：裁到 y ≤ 260（黑边不至于过大，推荐）还是保持地板原样（走到底部黑 480px）。
3. **柜台 HUD 的「附魔」页签**：隐藏（推荐，附魔只走附魔台）／保留。
4. **出战按钮**：从柜台 HUD 底部移出（只在门交互，推荐）／保留按钮 + 门并存。
5. **门**：是否也走"白边+按E+二次确认"（建议是）。
6. **模糊程度**：`blur_radius` 2.0（很轻）／3.0（现状）／4.5（明显模糊）。
