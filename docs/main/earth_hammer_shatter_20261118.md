# 裂地战锤：岩石碎裂崩落（2026-11-18）

战锤地面岩刺的**出现阶段保持原样**：`APPROVED_VFX.rock` 按原图集、原 18 Hz 帧序播放，节奏与 1.0.7 一致。变化只在**消失阶段**——原实现让岩刺原地 sank 并淡出，现在改为在岩刺长成、本该开始下沉的时刻把岩石本身切碎，翻倒散落在裂缝附近，最后缓缓淡出。

## 时序

| 时间 | 表现 |
| --- | --- |
| 0 → 0.62s | `APPROVED_VFX.rock` 原样播放（长成后不再下沉） |
| 0.62s | 取**当前岩石帧**（rock/branch 图集 frame 11），按抖动切点切成 7 片（分支 4 片）；因为切的就是这一帧，首帧碎裂画面与末帧岩石画面像素重合，无换皮跳变 |
| 0.62 → 约 1.2s | 每片 0~0.05s 错峰：横向只散开 ±13px、下落 4~18px，并绕底边翻倒 0.55~1.75 rad（方向与角度逐片随机）；另有 3 颗小碎石原地蹦起 |
| 落地后 | 停留 0.28~0.52s，再用 0.8s 淡出；整体寿命 0.62 + 1.9 = 2.52s |

碎块停留在各自裂缝附近，不再向外甩开；切点、延迟、下落、翻倒角度均按节点种子确定，同一节点每次表现一致。

## 资源

- 岩石碎片直接取正式图集 `assets/effects/approved_weapons/rock{0-4,branch0-4}.png`，不新增岩石素材。
- 小碎石使用 `assets/effects/approved_weapons/rock_debris.png`（6 形 × 4 个 90° 朝向，40px 单元格，0.15 MiB），由 `scripts/tools/generate_hammer_rock_debris.py` 离线生成，同时写出 `scripts/effects/hammer_rock_debris_frames.gd`。重新生成后需让 Godot 重新导入该 PNG。
- 运行时不生成图片；多射线（投射物数量）时按 `piece_count()` 收缩碎片预算，避免 6 道射线让碎片翻倍。进入地堡的预热会提交该图集。

## 实现入口

- 绘制与切分：`scripts/effects/hammer_rock_shatter.gd`
- 调用：`scripts/weapons/earth_hammer.gd`（`_draw_ground_cracks`、节点建立时的 `debris` 数据）
- 调参入口：`ROCK_TIME`、`SLICES_MAIN`/`SLICES_BRANCH`、`drift`/`drop`、`topple`、`hold`/`FADE`

## 审阅与回归

- 动图与前后对照：`artifacts/reviews/hammer_rock_shatter/hammer_shatter_loop.gif`、`hammer_shatter_before_after.gif`（1920×1080 原始像素、固定 30fps、裁切 660×300）。
- `weapon_trio_test`、`hammer_density_test`、`bounce_test`、`weapon_contact_regression_test` 在本机无头环境的失败项与改前基线一致。
