# 地堡内部：480×270 像素底图 + 2× 展示场景（2026-12-07）

## 0. 结论

- 底图已从 r03 母版重做成 **480×270 / 16 色 / 1px 纯黑轮廓** 的像素画；场景里按 **2× 显示 = 960×540**，四周纯黑；
- 场景 `scenes/bunker/safe_room_root.tscn` 直接把战斗用的 `PlayerRoot` 放进去：**WASD / 点击移动**，**相机永远是玩家居中**，底图在他脚下滑动，出不了黑边（行走范围已夹在房间地板内）；
- 判定数据（1920×1080 实机截图，见 `artifacts/previews/bunker_safe_room_20261207/report.json`）：
  - 底图 480×270 × scale 2 = 屏幕 960×540，`texture_filter = nearest`；
  - 玩家屏幕坐标 空闲 (960, 536) → 移动后 (959.7, 536.2)，世界坐标位移 −153px，**屏幕漂移 < 0.4px**。

## 1. 底图是怎么做出来的

输入：`artifacts/generated/bunker_scene_20261204/raw/scene_master3.png`（r03 母版 5504×3072，用户指定的那张，不裁切）。
输出：`assets/sprites/background/bunker/room_plate_480x270.png`（480×270，16 色）。
工具：`artifacts/tools/bunker_plate_480.py`（确定性脚本，可重跑；不是模型重绘）。

> **关于 Picxel**：本项目的 Picxel 入口只接受方形网格（12/18/24/32/36/48/64/72/96/128/192/372），480×270 这种 16:9 画幅不在其规格内，所以这一张按同一套 Picxel 规则（≤16 色、纯黑轮廓、大色块、去碎点、逐处对照原图）用脚本实现，参数与色板全部落在报告里，可复核、可重出。角色、道具仍走 `$picxel-external-images` 的原流程。

管线（每一步都可调参重跑）：

1. 母版 → 960×540（2× 目标，保留亚像素线条）→ BOX 降到 480×270；
2. 拆出「笔触」与「填充」：对局部高斯均值做比较，把画家画的深色线判为笔触，其余像素用局部均值回填，避免缩图时把线条糊进色块；
3. 填充吸附到 **本图自己的 16 色**（见下表），琥珀/紫两族必须「挣得」：只有源像素确实偏暖（R−B>28）或确实偏紫（B>G、R>G）才允许落到强调色，否则退回中性阶梯——否则暖光会把台面上的羊皮纸整片染成橙色；
4. 3×3 众数滤波 2 遍 + 连通块合并（<3 格并入邻域主色），把色块做大、去掉抖动碎点；
5. 用笔触覆盖率（每格 ≥30%）重建 1px 硬轮廓：先补 1 格断口，再削掉埋在笔画内部的粗格，再删掉孤立点；地板区（下 48%）单独用更高的连通阈值（16 格），因为那里的碎石划痕在 2× 下就是噪点；
6. 强制 1px 纯黑外框，让底图可以直接坐在纯黑场地上。

色板（16 色，全部取自这张图）：

| 组 | 色值 |
| --- | --- |
| 岩壁 | `#232a2f` `#3b4a4c` `#4f6263` `#6f8a84` |
| 浅石/羊皮纸 | `#9aa49c` |
| 地面 | `#4c4f44` `#5e6152` `#787b68` |
| 木作 | `#4a3a2e` `#5f4835` `#7a5c42` |
| 灯焰 | `#d2985e` `#ffbd6b` |
| 水晶紫 | `#744890` `#9e66c6` |
| 轮廓 | `#0a090d` |

过程版本：`artifacts/previews/bunker_pixel_480x270/r01…r07`（r01 首次量化，r02 限定色，r03 加暖/紫判定，r05 删短碎线，r06 地板分区清理，r07 放松暖色判定 = **采用**）。对照图 `warm_gate_compare.png`。

## 2. 场景

| 文件 | 作用 |
| --- | --- |
| `scenes/bunker/safe_room_root.tscn` | 场景壳：黑底 CanvasLayer、底图 Sprite2D、PlayerRoot |
| `scripts/bunker/safe_room_root.gd` | 2× 显示、行走范围夹取、玩家居中、键鼠/触摸输入 |
| `assets/sprites/background/bunker/room_plate_480x270.png` | 480×270 底图 |
| `scenes/tests/bunker_safe_room_review.tscn` + `scripts/tests/bunker_safe_room_review.gd` | 私有桌面截图验证 |

关键 4 条：

1. **2× 显示**：`RoomPlate.scale = Vector2(2,2)`，`texture_filter = 1`（nearest），脚本里由 `PLATE_SCALE` 常量统一；
2. **黑底**：`Backdrop`（CanvasLayer, layer −64）里的 `ColorRect` 全屏纯黑，相机移动时它不跟着动，所以底图外永远是纯黑；
3. **玩家居中**：沿用 `PlayerRoot` 自带的战斗相机（`top_level`），但把 `camera_2d.offset.y` 每帧压回 0——战斗里默认让主角低 7%（`CAMERA_SUBJECT_Y = 0.57`），这个场景要的是正中；
4. **行走范围**：`walk_bounds = Rect2(-380, 30, 760, 160)`（世界单位）。底图居中于原点，所以这个矩形正好落在房间地板上；撞边时清掉移动目标，人不会滑进黑里。

输入：键盘（`CombatSettings.keyboard_movement` 打开时 WASD/方向键，走 `accept_move_key`）或鼠标左/右键、触摸点击（走 `request_move`）。底图与房间比例不变，所以玩家走到哪底图就滑到哪，画面里始终是 960×540 那间屋子的一整块。

## 3. 已知限制

1. **玩家显示倍率**：战斗当前是 `player_action_animator.gd` 的 `DISPLAY_SCALE = 1.5`（72 → **108px**），不是文档写的 2.0/144px。本场景沿用现状（108px 放在 480×270 的底图上约合 2.0m 身高，和 2.9m 的门刚好读得过去）；截图 `04_player_2x_144.png` 是强行 2.0 的对照，那时他会明显高过门框。要把正式尺寸改成 144，改那一个常量即可。
2. 底图里的暖光是褐色的（16 色里没有足够的暖色位），灯池读起来偏「锈」，不是原图的琥珀光。
3. 底图左右岩壁比原图暗、暗角更实；哥布林柜台那一块在 480 下只剩剪影。
4. 场景**没有接进 MainFlow**（还没有 `STATE_SAFE_ROOM`）：现在是一个可运行、可截图的独立场景，避免动到现有的理财流程。
5. 手机端没有接摇杆；触摸点击可以移动，但和战斗的虚拟摇杆是两套输入。

## 4. 复现命令

```powershell
# 底图
python -B artifacts/tools/bunker_plate_480.py artifacts/generated/bunker_scene_20261204/raw/scene_master3.png artifacts/previews/bunker_pixel_480x270/r07

# 场景校验（headless）
godot --headless --path . --scene res://scenes/bunker/safe_room_root.tscn --quit-after 90

# 截图（私有桌面，不抢焦点）
python scripts/tools/run_godot_background.py --godot <godot.exe> --log <log> -- --path . --scene res://scenes/tests/bunker_safe_room_review.tscn -- --capture-dir=<dir>
```

> Windows 沙盒下 `%APPDATA%` 不可写会让 Godot 启动即崩（`user://logs` 打不开）——把 `APPDATA` 指到工程内的临时目录再跑即可。
