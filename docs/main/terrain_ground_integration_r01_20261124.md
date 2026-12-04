# 程序化地表接入主战斗场景（正式版）

战斗场景的地表是**程序化生成**的，不采样任何地表贴图。实现对照最终参考帧调过一轮，
调色板直接取自参考帧采样值。

审阅图：`artifacts/previews/terrain_battle_review/`

| 图 | 看什么 |
| --- | --- |
| [rolls_stack](../../artifacts/previews/terrain_battle_review/rolls_stack.png) | **三局不同种子**（推荐先看） |
| [battle_roll_01](../../artifacts/previews/terrain_battle_review/battle_roll_01.png) | 单局完整界面 |
| [battle_dither_mask](../../artifacts/previews/terrain_battle_review/battle_dither_mask.png) | 抖动自检：红=亮/暗边界，蓝=深/浅边界 |
| [seam_zoom_3x](../../artifacts/previews/terrain_battle_review/seam_zoom_3x.png) | 3× 放大：草土交界的杂乱像素点 |
| [battle_field_mask](../../artifacts/previews/terrain_battle_review/battle_field_mask.png) | 草土场掩码（白=草、黑=土） |
| [seam_vs_reference](../../artifacts/previews/terrain_battle_review/seam_vs_reference.png) | 参考图路缘 vs 正式版路缘 |

## 文件与职责

| 文件 | 职责 |
| --- | --- |
| `shaders/terrain/noise.gdshaderinc` | 纯 ALU 的哈希 / 值噪声 / fBm / Bayer（GL Compatibility 可用） |
| `shaders/terrain/ground_field.gdshaderinc` | 地表场：草土分块、接缝散点、草簇与沙粒、浅沙斑块、调色板 |
| `shaders/terrain/meadow_ground.gdshader` | **正式地表着色器**：光照三档 + 棋盘边界 + 远景渐隐 |
| `shaders/terrain/ground_field.gdshader` | 实验台入口（同一份 include，便于调参） |
| `scripts/battle/cavern_sunlight_backdrop.gd` | 挂载正式着色器并写入全部参数 |
| `scripts/battle/cavern_meadow_backdrop.gd` | 基础 backdrop；同样挂程序化着色器（非 sunlight 子类也能用） |

美术像素：着色器把世界坐标除以 `art_px = 4`，一个美术像素 = 4×4 屏幕像素，与实验台的
480×270 再放大 4 倍等价，因此实验台调好的观感能 1:1 复现到 1920 场景。

## 最终调色板

参考帧的亮度对这套场景来说太亮（地面会比石头、草簇、角色明显更亮），所以色板回到
**和之前场景同一档**的暗橄榄色，只保留参考帧的结构（三档、散点交界、浅沙斑块）。

| 项 | 值 | 屏上实测 |
| --- | --- | --- |
| 草地 | `grass_low (0.275,0.420,0.212)` · `grass_mid (0.330,0.495,0.255)` · `grass_hi (0.400,0.575,0.310)` | 均值 **`(39,60,30)`**（旧版受光 47,68,30 / 背光 30,50,28） |
| 土地 | `dirt_mid (0.545,0.480,0.330)` · `dirt_pale (0.610,0.545,0.395)` · `dirt_low (0.460,0.400,0.270)` | 均值 **`(88,79,58)`**（旧版约 85,73,46） |
| 亮度 | `tone_dim = 0.62` | — |
| 阴影 | `light_shade 0.85` / `light_deep 0.72` | 轻对比 |

> 参考帧采样值（`grass (69,112,56)`、`sand (175,162,127)`）留在本文件历史上，
> 现在的实现刻意比它暗一档，以贴合场景其余元素。

## 三档阴影

| 档位 | 判据 | 占比 |
| --- | --- | --- |
| 亮 | `direct >= shade_direct (0.5)` | 47% |
| 浅阴影 | `direct < 0.5` | 31% |
| 深阴影 | 96px 半径低通 `< deep_level (0.16)` | **10%** |

深色**不能**用第二个光照阈值：云内部 `direct` 被 clamp 在平台值（≈0.12），阈值一动就是
"全有或全无"。现在改用大半径低通（`ring_blur` 取 8 点平均），只有大阴影正中间的平均光照
仍然很暗才算深色，于是得到小块、圆润、离边界远的深色区。

## 边界画法

- **阴影边界**：硬台阶 + **一格宽的 50/50 有序棋盘带**（`light_edge_px = 2`，带宽按当地
  光照梯度换算成固定像素数），带外纯色；深色边界同样一格棋盘。
  > 曾试过"随机散点 + 羽化"（更接近参考帧的喷溅感），观感太离散，已回退。
- **土 / 草交界**：**块状互锁 + 双向像素喷点**（`seam_mode = 3`，`seam_band = 0.010`）。
  2–3 像素尺度的噪声把草土判定打散成互相咬合的小块，再在带内撒两向高对比点：
  草地侧撒浅沙点（15%）、土地侧撒暗草点（18%）。结构和参考图路缘一致，对比度受既定的暗色调限制。
  > 样式有开关：`seam_mode` 0 = 有序 Bayer 棋盘、1 = 密度渐变散点、2 = 密集散点、3 = **块状互锁 + 双向喷点（当前）**。
  > 四种样式的对照图在 `artifacts/previews/terrain_seam_options/seam_variants.png`。

## 沙地与草地细节

- 沙地：单一 `dirt_mid` 底色 + **浅沙斑块**（低频掩码 + 散点过渡）+ 浅色颗粒。
- 草地：单一底色 + 3 种浅色草点（横着两格、竖着两格、3×3 的"丫"字形草芽）。
  点色只比地块亮半步（`tuft_tone 0.85` 向地块色拉回）；撒点用**三套错开的格子**
  （位移 `(0,0)` / `(3,2)` / `(5,4)` 美术像素，各自独立哈希），格内抖动铺满整格，
  所以密集处是散落的点而不是行列棋盘。密处再单独用 `tuft_dense 0.33` 压薄，
  疏处与中密度处不受影响。
- 点缀物受 `litter` 权重控制：阴影内部权重降低，避免亮点浮在暗处。

## 小草簇与草地点缀（本轮新增）

### 四个草簇素材

参考图里的 4 个小草簇从 `artifacts/reference/grass_assets/grass_list.png` 切出，去掉网格线后
单独存成 4 个透明 PNG：

| 素材 | 尺寸 | 说明 |
| --- | --- | --- |
| `grass_tuft_a.png` | 6×5 | 双叶带高光 |
| `grass_tuft_b.png` | 2×4 | 细叶 |
| `grass_tuft_c.png` | 1×3 | 单点细芽 |
| `grass_tuft_d.png` | 3×5 | 双叶 |

配色按"相对地面"给定，而不是固定色值，这样它随地面色调一起走：

| 部位 | 颜色 | 相对地面 |
| --- | --- | --- |
| 草杆（原描边像素） | `(32,50,25)` | 地面 ×0.75（加深，2026-11-30 由 ×0.84 改为 ×0.75） |
| 草叶（原高光像素） | `(52,80,40)` | 地面 ×1.20（略浅，未改） |

> 地面基准 = `grass_low × tone_dim = (43,66,33)`。原始素材的 `(13,23,9)` / `(70,128,45)`
> 对比过强，实机看起来像黑块，所以按上面的比例重涂了 4 张 PNG。草杆再加深一档后，草簇读成
> "暗草杆 + 浅草尖"，和参考图里的小草簇一致；4 张图仍各只有 2 个颜色，像素位置没有改动
> （重涂脚本：`scripts/tools/recolor_grass_tufts.py`）。
>
> 对比图：[grass_dots_r20_review.png](../../artifacts/previews/terrain_review/turf_r20/grass_dots_r20_review.png)
> —— 密处与疏处各 2x 的前后对照（密处点数减半、疏处未动）、三种形态，
> 以及 4 个小草素材放大 16x。

摆放时按 `TUFT_SCALE = 4` 放大（与地面 4×4 美术像素同格），不额外消耗 RNG
（用 `TerrainField.hash12` 定位）。

### 放置规则（`cavern_meadow_backdrop.gd`）

- 每个 cell 内按 `TUFT_STEP (112,104)` 布候选点，`TUFT_CHANCE 0.8` 决定是否放；
  `TUFT_PAIR_CHANCE 0.3` 决定是否在旁边再放一个（两两组合）。
- **只放在草地地块上**：`_on_grass()` 用 CPU 版地表场 `scripts/battle/terrain_field.gd`
  在中心 + 上下左右 26px 五点上判定，必须全部 ≥ `TUFT_GRASS_MARGIN (0.06)`。
  用五点而不是单点，是为了即便 CPU 移植与着色器有像素级偏差，也不会骑在草土交界上。
- 草丛作为 `kind = "tuft"` 进入 `cells`，带 `decoration.gdshader` 光照，随 cell 一起回收。

### 草地点缀像素（着色器）

`ground_field.gdshaderinc` 的 `spark_rate` / `spark_color`：在草地上撒极稀疏的单像素点，
颜色用的就是素材高光 `(0.275,0.502,0.176)`。

| 项 | 值 | 对比 |
| --- | --- | --- |
| 草地点缀 `spark_rate` | **0.0015** | 土地沙点 `grain_rate` 是 0.02，约 1/27 |
| 点缀色 | `(0.204,0.314,0.157)` = 地面 ×1.20 | 与草叶同色 |

点缀同样受 `litter` 权重影响，阴影内部会淡出。

### 场一致性自检

新增调试模式 `debug_mode`：

| 值 | 输出 |
| --- | --- |
| 0 | 正常渲染 |
| 1 | 抖动自检（红=亮/暗边界，蓝=深/浅边界） |
| 2 | **草土场掩码**（白=草、黑=土） |

截图脚本每次都会输出 `battle_field_mask.png`，草簇是否落在草地上可以直接对照这张图。
实机实测草地占比 66%（着色器），CPU 场在同一区域约 61%（采样区域与地平线渐隐不同）。
## 每局随机（重要）

地表、草、云影现在**每局都不同**：

| 项 | 来源 | 代码 |
| --- | --- | --- |
| 草土地块 | 地面着色器 `seed` | `cavern_sunlight_backdrop.gd::apply_environment()` |
| 草簇摆放 | 同一个 `seed`（CPU 场必须同步，否则草丛会落到土上） | `cavern_meadow_backdrop.gd::terrain_seed` |
| 云影图案 | `cloud_shift`（云纹理整体偏移） | `sunlight.gdshaderinc` |
| 云影相位 | `phase_start`（开局 `sun_time`） | 同上 |

`apply_environment(roll)` 用一个种子同时算出三项，因此**可复现**：

```gdscript
terrain_seed = rng.randf_range(1, 999) + 0.5
cloud_shift  = Vector2(rng.randf_range(-1200, 1200), rng.randf_range(-900, 900))
phase_start  = rng.randf_range(0, 240)
```

每局入口是 `roll_environment(population_seed)`（`_setup()` 里调用），`population_seed` 本身每局
`randomize()`，所以两局的地表和云影都不一样。

> 摆件（石头 / 碎石 / 大草丛）本来就有独立随机，不受这套影响。

### CPU 场必须和着色器同单位（踩过的坑）

地面着色器在**美术像素**空间（世界坐标 ÷ `art_px = 4`）计算场，`ground_scale` / `block_scale` /
`warp_px` 都是美术像素单位。`TerrainField.grass_amount()` 一开始直接吃了世界坐标，等于频率高
4 倍，草丛会成片落在土地上。现在函数内部先 `/ art_px`，实测草地占比 CPU 65.2% vs 着色器 66.1%
（采样区域略有差别），基本一致。

### 多局审阅

截图脚本支持 `--rolls=1,2,3,4,5`：一次运行内依次 `apply_environment(roll)` 并截图，
输出 `battle_roll_01..05.png` 与 `rolls_contact_sheet.png`。
## 枯木 / 岩石的投影（本轮修正）

约定：

- **贴住素材**：接触线用素材**作者指定的地面锚点**（`_make_solid` 里的 `anchor`，也就是
  `sprite.position`），而不是贴图 alpha 边界——很多道具贴图在底部烘焙了一圈暗色接触影，
  alpha 边界落在暗影下缘，按它定位就会露出空隙（之前两轮"浮空"的真正原因）。
  alpha 边界只用来取**左右边缘与宽度**。
- **遮挡 10%**：剪影镜像压扁后（`squash = 0.55` 道具 / `0.45` 碎石），上沿再上提
  `cover * 障碍物高度 + cover * 阴影高度`（`cover = 0.10`），即阴影顶部有约 10% 被障碍物
  盖住；阴影**排在素材之前绘制**，被盖住的部分完全隐藏。
- **横向位移限幅**：`shift ≤ 障碍物宽度 × 0.25`，否则小石头会出现"影子跑到旁边"的观感。
- **随人物方向摆动**：方向 = 从人物指向道具的单位向量。人物在左 → 投影落右；人物在右 → 投影落左。
  实现是「整体位移 + 远端剪切」：
  `shift = away * (26, 6+|away.y|*6) * reach`，`lean = away.x * 0.42..0.62 * reach`。
- **距离决定长度**：`reach = clamp(|道具-人物| / 240, 0.35, 1.0)`，人离得越远影子拉得越长。
- **每帧只在人物移动超过 6px 时重算**（`_update_cast_shadows()`，`_shadow_anchor` 缓存）。

实现在 `scripts/battle/cavern_grassland_backdrop.gd`：`_apply_cast_shadow()` / `_update_cast_shadows()`，
清单 `_cast_shadows` 在 cell 回收时自动剔除失效节点。

### 哪些物件有投影

| 物件 | kind | squash | lean | 位移 | 遮挡 |
| --- | --- | --- | --- | --- | --- |
| 大岩石 | `prop` index 0 | 0.55 | 0.42 | ≤26px | 10% |
| 枯木 | `prop` index 1 | 0.55 | 0.62 | ≤26px | 10% |
| 碎石（全部） | `rubble` | 0.45 | 0.34 | ≤13px | 10% |
| 草丛 | `grass` | — | — | 只用接触椭圆 | — |

碎石更矮，所以压得更扁、摆动更小。所有投影都排在各自的素材**之前**绘制。

> 投影强度在 `shaders/battle/meadow/sunlight/shadow.gdshader` 里：
> `alpha = tex.a * (0.07 + 0.30 * direct) * depth`。云影很重的区域会很淡，这是有意的。
## 常改参数

| 想要 | 改 |
| --- | --- |
| 地块更大/更小 | `ground_scale`（150，单位美术像素） |
| 草地/土地比例 | `threshold`（0.45；调高 → 土多） |
| 阴影更暗/更亮 | `light_shade` / `light_deep` |
| 深阴影更大/更小 | `deep_level`（0.16） / `deep_blur_px`（96） |
| 边界棋盘更宽 | `light_edge_px`（2） |
| 土草交界带更宽/更窄 | `seam_band`（0.010） |
| 土草交界样式 | `seam_mode`：0 棋盘 / 1 渐变散点 / 2 密集散点 / 3 块状互锁 |
| 浅沙斑块更多 | `sand_patch_threshold`（0.54，调低 → 更多） |
| 每局地形差异更大/更小 | `apply_environment()` 里 `terrain_seed` 的范围 |
| 关掉每局随机（固定地形） | `_setup()` 里 `roll_environment(...)` 换成固定值 |
| 草簇更密/更疏 | `TUFT_CHANCE`（0.8）/ `TUFT_STEP`（112,104） |
| 草丛大小 | `TUFT_SCALE`（4） |
| 草地点缀更少 | `spark_rate`（0.0015） |
| 投影更长/更短 | `reach` 里的 240 除数 |
| 投影更斜 | `lean` 系数（0.42 / 0.62） |
| 遮挡比例 | `cover`（0.10） |

## 验证

- `--headless --editor --quit`：0 错误；实验台 headless 正常启动。
- 实机：`[terrain_review] done, ground shader=res://shaders/terrain/meadow_ground.gdshader tone_dim=1.0`，
  13 张 1920×1080 截图 + 24 帧动图，无 SHADER ERROR。
- 全部截图/动图跑在私有桌面（`foreground_samples=0`）。

## 抖动自检

着色器带调试开关 `show_dither_mask`：红 = 亮/暗边界棋盘、蓝 = 深/浅边界棋盘、G 通道 = 当前
亮暗系数。截图脚本每次都会输出 `battle_dither_mask.png`，红色/蓝色必须只勾出各自的边界，
出现整片色块就说明边界判定漏了（历史上踩过 clamp 边界与档位数两个坑）。

## 上线时清理掉的内容

| 删除 | 原因 |
| --- | --- |
| `shaders/battle/meadow/sunlight/ground.gdshader` | 旧贴图地面的最后引用点 |
| `shaders/battle/meadow/pit_ground.gdshader` | 贴图地面着色器，程序化版取代 |
| `assets/sprites/background/meadow/pit-ground.png` | 贴图地面纹理，程序化版取代 |
| `data_config/cavern_meadow_battlefield.json` 的 `surface_texture` | 同上 |
| `artifacts/reference/rain_devlog02/` 旧帧素材 | 已改用最终参考帧（存于 `artifacts/reference/final_target/`） |
| 试做着色器与 40 余个 `artifacts/previews/terrain_umbra_*` | 迭代中间产物 |
| `scripts/tools/prototype_ground_cloud_blend.py` 等一次性脚本 | 原型验证已完成 |

仍然保留、不要误删：

- `assets/sprites/background/meadow/pit-ground-context.png` —— 草簇 / 道具**落点**的湿度图，删了草地上就没有草簇；
- `pit-contact-shadow.png` —— 碎石 / 灌木的接地椭圆；
- `assets/sprites/background/meadow/grass_tufts/` —— 四个草簇素材（本轮新增）；
- `artifacts/reference/grass_assets/grass_list.png` —— 草簇原始素材表；
- `artifacts/reference/final_target/` —— 最终参考帧与并排对照图。

旧洞穴布景审阅依赖已移除的 `BattleEnvironment` 脚本类型，整套旧入口已移出项目审阅场景；使用 `scenes/tests/terrain_battle_review.tscn` 审阅现行地表。

## 仍未解决

1. 参考帧草地内部还有大片斑驳 + 细碎噪点，本版按需求**没有**加全域碎点，所以草地比参考更平。
2. 场景其他受光物件（草簇、道具、角色）走场景原本的连续 `receive_sun`，地面是分档 + 棋盘，
   两者在明暗交界处会有轻微不一致。
3. 参考帧有雨丝与大量树木遮挡，本作未做（已确认不要雨）。
