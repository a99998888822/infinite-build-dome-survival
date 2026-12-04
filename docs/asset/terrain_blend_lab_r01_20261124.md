# 地形拼接 + 像素云影实验台 r01

独立验证场景，用来在真实渲染里调"随机大块土地拼接草地"和"像素边缘云影"。
算法、着色器、场景都是新写的，没有搬主战斗场景的地表/云影实现。
从主场景只取三样**数据**，因为都要跟主场景同源：地面倾斜比例 `AttackFootprint.ELLIPSE_RATIO`（第 1 节）、
地表色系（第 3 节）、以及用来做色系比对的实拍截图。

本轮确认的取舍：

1. 一块草地/土地约占屏幕 **1/3**（`ground_scale = 150`）；
2. 云影**全屏压暗**，树/道具/地皮一起压（SubViewport 内最后一层 `blend_mul`）；
3. 云影边缘走**更像素**的路线：少档位硬台阶 + 2–3 px 棋盘边；
4. 雨水层（水面镜像/雨丝/涟漪）本轮**不做**。

第二轮反馈后的三处调整：

5. 接缝（草土交界）从"零碎散点"改成**恒定像素宽的密集抖动带**，散点大幅减少；
6. 地表装饰（草簇、土颗粒）密度**减半**；
7. 地表块场与云影场都按**地面倾斜**（`145/220`）映射到地面平面，大块与云影都按 41° 视角压扁。

第三轮反馈后的两处调整：

8. 色系换成主战斗场景的原始素材色（橄榄草 + 暗灰暖土），不再对齐参考视频的饱和绿（见第 3 节）；
9. 草/沙点缀物改成**多形状、多尺寸、明暗混排**，密度保持不变。

第四轮反馈后的修正（第 3 节已改写）：

10. 暖黄土 + 绿草地的色相**保持不变**，改用末尾乘算 `tone_dim = 0.60` 整体压暗到主场景的亮度档；
11. 草点缀物改成**比底色亮**、数量提到 8% 格子，避免在暗草上看不见。

第五轮反馈后的修正：

12. 土的点缀物**改回细颗粒散点**（1 px、2–3 px 聚簇），去掉 4 px 网格的块状颗粒和亮顶卵石；
13. 交界处的亮绿像素：**默认关掉接缝亮边**，并让草簇避让接缝 5 px（原因见 3.3）。

![默认参数](../../artifacts/previews/terrain_blend_lab_r01/01_default_blocks_1_3_x4_1920x1080.png)

接缝放大 6 倍（密集抖动带，不是散点）：

![接缝 6 倍](../../artifacts/previews/terrain_blend_lab_r01/zoom_seam_x6.png)

## 文件

| 文件 | 作用 |
| --- | --- |
| [terrain_blend_lab.tscn](../../scenes/tests/terrain_blend_lab.tscn) | 场景：480×270 SubViewport + 4× nearest 放大 + 参数面板 |
| [terrain_blend_lab.gd](../../scripts/tests/terrain_blend_lab.gd) | 滑块/开关、9 组预设、倾斜参考圆、私有桌面截图流程 |
| [ground_field.gdshader](../../shaders/terrain/ground_field.gdshader) | 地表块场 + 接缝抖动带 + 色板查表 |
| [cloud_shadow_overlay.gdshader](../../shaders/terrain/cloud_shadow_overlay.gdshader) | 云影：档位量化 + 邻域判边的棋盘边 |
| [noise.gdshaderinc](../../shaders/terrain/noise.gdshaderinc) | 哈希值噪声 / fBm / 4×4 有序抖动，纯 ALU，无贴图 |

## 运行

交互调参：Godot 里打开 `scenes/tests/terrain_blend_lab.tscn`，F6 运行，左侧面板实时改参数。

批量出图（不抢焦点，跑在私有桌面）：

```powershell
python scripts/tools/run_godot_background.py --godot <godot.exe> --log artifacts/logs/lab_capture_tool.log -- `
  --path <project> --log-file <project>/artifacts/logs/lab_run.log `
  --scene res://scenes/tests/terrain_blend_lab.tscn `
  --capture=res://artifacts/previews/terrain_blend_lab_r01
```

沙箱或受限环境下 `user://` 不可写会让引擎在写日志时直接崩，所以必须带 `--log-file`。

## 场景结构

```
TerrainBlendLab
├─ SubViewportHost (SubViewportContainer, 1920×1080, stretch_shrink=4, nearest)
│   └─ WorldViewport (480×270)
│       ├─ Ground        ← ground_field.gdshader（全屏 ColorRect）
│       ├─ Props         ← 石块/倒木，验证"云影会不会压到道具上"
│       ├─ TiltProbe     ← 可选：地面平面上的圆，应读成 1.52:1 宽椭圆
│       └─ CloudShadow   ← cloud_shadow_overlay.gdshader，render_mode blend_mul
└─ UI (CanvasLayer)      ← 参数面板，不在 SubViewport 里，因此不受云影影响
```

两个关键决定：

- **渲染在 480×270**，再 4× nearest 放大。像素格天然对齐（着色器里 `FRAGCOORD` 就是游戏像素），
  填充率只有 1080p 的 1/16。
- **云影是 SubViewport 内的最后一层**（`blend_mul`），所以它压暗一切画在它下面的东西；
  UI 在 SubViewport 外面，永远是干净的颜色。

## 1. 地面倾斜（本轮新增）

主战斗场景是斜俯视，口径写在 [地面倾斜与指示器口径](../../docs/main/ground_tilt_indicators_20261107.md)：
地面上的圆，垂直半轴 = 水平半轴 × `145/220 ≈ 0.659`，唯一来源是
[attack_footprint.gd](../../scripts/battle/attack_footprint.gd) 的 `AttackFootprint.ELLIPSE_RATIO`。

实验台直接引用这个常量（`const GROUND_TILT := AttackFootprint.ELLIPSE_RATIO`）当默认值，
好处是主场景改了比例这里会自动跟随，不会悄悄跑偏。

落进着色器的方式：

```glsl
vec2 p = floor(FRAGCOORD.xy) + world_offset;      // 屏幕/世界像素
vec2 ground = vec2(p.x, p.y / projection_y);      // 地面平面坐标
```

- **地块块场、云影场用 `ground` 采样**：特征按 1.52:1 横向拉伸，看起来是"躺在地上的"，
  和武器指示器的椭圆一致。
- **1 px 细节（土颗粒、草簇）用屏幕坐标 `p` 采样**：颗粒保持圆点，不会拉成竖条。
  草簇是竖着的小短划，本来就该在屏幕空间。
- 抖动用的 Bayer 坐标也用世界像素 `p`（不是屏幕像素），否则相机平移时棋盘相位会跳。
  实测：用屏幕坐标时平移残差 1.29/255，改成世界坐标后降到 0.50/255。

面板顶部有一个"倾斜参考圆"开关，勾上会在画面中间画一个**地面平面上的圆**：

![倾斜参考圆](../../artifacts/previews/terrain_blend_lab_r01/09_tilt_probe_x4_1920x1080.png)

实测该圆的包围盒 116×78 px，y/x = **0.672**，标称 0.659（1 px 线宽带来的 +0.01），
所以地表朝向和主场景是同一套投影。

## 2. 接缝（第二轮改过）

第一版接缝是"clump 噪声 + 抛点"，靠近看全是零碎单像素，正是反馈里说的问题。现在的做法：

```glsl
// 粗碎块只负责把等值线顶成舌状，不再制造碎点
d2 = d + (clump - 0.5) * clump_amp * exp(-(d / clump_window)^2)
// 交界处改成恒定 seam_px 像素宽的密集抖动带
gradient  = length(vec2(dFdx(d2), dFdy(d2)))
half_band = gradient * seam_px                     // 带宽 / 梯度 == seam_px，恒为 2 px
inside    = (d2 + half_band) / (2 * half_band)
is_grass  = bayer4(p) < inside                     // 带内用棋盘在两材质间过渡
```

- `seam_px = 2.0`，即交界处是 4 px 宽的棋盘过渡带，比散点密集得多，也读得出来。
- **不要给 `half_band` 加绝对上限**：我试过 `min(..., 0.012)`，结果在陡的地方带宽被压成亚像素，
  看起来反而更"干净"、抖动带消失。带宽要按梯度换算才和像素宽度挂钩。
- 抛点从 `0.40` 降到 `0.03`，只在接缝附近留极少数"草根"，不再往地里撒点。
- `clump_cell` 2.0 → 3.0、`clump_amp` 0.10 → 0.09：碎块变大变整，少单像素锯齿。

## 3. 色系与点缀物（第三、四轮）

### 3.1 暖色板 + 整体压暗（不是换色相）

**目标色板保持不变**：暖黄土 + 绿草地，8 键如下（作者色，未压暗）：

| 槽位 | 色值 | 说明 |
| --- | --- | --- |
| `grass_hi` | `#6e9e54` | 草高光 / 草点缀物主色 |
| `grass_mid` | `#5d8d46` | 草次亮 |
| `grass_low` | `#496f37` | **草主色** |
| `grass_deep` | `#37572a` | 草暗部 / 草团 |
| `dirt_pale` | `#998b69` | 漂白沙斑 |
| `dirt_mid` | `#857650` | **土主色**（暖黄土） |
| `dirt_low` | `#786845` | 沙粒 |
| `dirt_deep` | `#61553c` | 深点 / 卵石暗面 |

**要变暗就跟主场景一样暗，但绝不换色相**。做法是一个末尾乘算的 `tone_dim`：

```glsl
COLOR = vec4(col * tone_dim, 1.0);   // tone_dim = 0.60
```

- 实测：主场景实拍地面均值 `(61,70,52)`，实验台 `(65,72,47)` —— 同亮度档。
  饱和度仍是 30.9 vs 19.9（黄土比主场景的灰土暖，这是**要保留**的差别）。
- **不要为了"贴近主场景"把土改成灰**：上一版就是那么做的，结果黄土变灰土、草地上的点缀物对比全丢。
- 土的暖度预留了余量（R−B 比正常值更大），因为在低亮度下中性土会向灰漂。
- `tone_dim` 是给接入场景用的开关：**如果宿主场景自己还有一层暗化，把它设回 1.0**，否则会叠两次。

对比图（上：主战斗场景实拍地面；下：实验台关闭云影的地面）：

![色系对比](../../artifacts/previews/terrain_blend_lab_r01/tone_compare_battle_vs_lab.png)

**两个仍在生效的历史教训**（第三轮踩的）：

1. 直接抄实战截图的**最终上屏色**会整体偏暗——那张图已经吃过洞窟暗化层，照抄会闷成一片。
2. 主场景是**草比土亮**，把沙做得比草亮会读成沙丘而不是草甸。

### 3.2 点缀物

**草：3 种形态 + 疏密两级分化 + 贴近地块的颜色（2026-11-30 修订）**。`tuft_cell = 7`；
实验台与主战斗场景都用 `tuft_rate = 0.915`。形态只保留三种，都是"能读成一根草"的最小图形：

| 变体 | 形状 | 尺寸 | 明暗 |
| --- | --- | --- | --- |
| 0 | 横着两格 | 2×1 | 次亮 / 亮 |
| 1 | 竖着两格 | 1×2 | 次亮 / 亮 |
| 2 | 丫字形（左右两个尖 + 两格草杆） | 3×3 | 次亮 / 亮 |

> 2026-11-30 第二轮：上一版 12 种形态里，单像素点、4 px 长划、2×2 草团、阶梯、拱形在战斗
> 尺度下读成"噪点"而不是草，已全部删掉。判定点仍然是参考图草地的密度。
> 第三轮：① 布点改成**两级分化**（有的成片、有的干净）；② 颜色从"整档浅绿"改成
> **向地块色拉近的半步**；④（同轮再调）格子从 8 px 收到 7 px、峰值拉到近满格，
> 让"密"的那片真的成片。

七条硬规则：

1. **草点颜色只比地块亮半步**：直接用 `grass_mid` / `grass_hi` 整档色值会在暗草上读成
   "淡白点"，和地块不搭。现在先取两档浅色的混合（`tuft_bright_share = 0.30` 的点取
   `mix(grass_mid, grass_hi, 0.55)`，其余取 `grass_mid`），再用 `tuft_tone = 0.85`
   把这档颜色往当前像素的地块色拉回 15%。实机上点色 `(51,76,39)` / `(56,82,43)`
   vs 地块 `(43,66,33)`，只差 8–13 级，读起来是草地纹理而不是漂浮的亮点。
2. **草簇要避让接缝**：`tuft_seam_clear_px = 5`，距草土交界 5 px 内不生成草簇。
   否则亮色草簇正好压在最容易被盯着看的边界上，读起来就是"边界线上冒出亮绿像素"。
3. **形态只留三种**：横两格 / 竖两格 / 丫字形，都是能读成一根草的最小图形。
4. **疏密两级分化**（关键）：两个八度的 `th_value_noise` 决定哪里长草点 —— 粗层
   （`p / tuft_cell × 0.063`，约 110 美术像素）说明"这片长得旺不旺"，细层
   （`× 0.263`，约 27 像素）把边界打碎；**两层都减 0.5**（实测两个八度的均值都是 0.50；
   早期版本误用了 0.343 / 0.374，等于整体抬高了密度的预期，是"太密"的一个来源），
   按 0.65 : 0.35 混合后减去 `tuft_bias = 0.06` 把整体推向"疏"，再乘
   `tuft_contrast = 5.0` 夹到 0–1 得到 band。最后用
   `mix(tuft_floor 0.0, tuft_ceiling 22.0, band)` 作局部出力倍率：疏处**一棵不长**，
   旺处出力超过 1（三套格子同时全开）。
   实测（同一局截图，点像素 / 明亮草地像素）：总量 1.39 个点 / 100 px（再上一版是 3.88）。
5. **密处单独再减半**（`tuft_dense = 0.33`）：`smoothstep(0.40, 0.80, band)` 只在 band 的高段
   把 `tuft_ceiling` 乘下来。需要单独一个旋钮，是因为直接降 `tuft_ceiling` 会把中密度一起削掉；
   `tuft_dense` 只动最旺的那一小片。
   实测（25×25 美术像素小块内的点数）：p99 402 → **201**、最大 432 → **208**（正好一半），
   而 p90 64 → 62、中位 0 不变 —— 疏处和中密度处原样保留。
6. **三套错开的格子撒点**：单套格子等于"每 7 px 一格、每格最多一个点"，
   密集时会变成可见的行列棋盘。现在把同一份出力拆给**三套位移不同的格子**
   （位移 `(0,0)` / `(3,2)` / `(5,4)` 个美术像素，各自独立哈希、独立形态、独立明暗），
   每套最多拿 1/3 出力。位移是整数像素，所以每个点仍然**精确落在美术像素网格上**。
7. **格内抖动铺满整格**：`spread = tuft_cell`（不是 `tuft_cell - 1`），锚点可以落在
   格内任意一个像素上，3×3 的丫字形因此可以压到格边、甚至探进相邻格两个像素，
   相邻格的点会粘连成小团。加上三套格子的错位，最近邻间距在 2–7 px 之间跳动，
   密集处读成"散落的草"而不是地砖。
   > 调参手感：`tuft_rate` 控总量（越大越稀，现在 0.915）；`tuft_bias` 控"成片占多少面积"；
   > `tuft_dense` 只压密处（1.0 = 不压，0 = 密处和中密度拉平）；`tuft_ceiling` 控旺处有多密；
   > `tuft_contrast` 控疏密边界有多硬。

**沙：改回细颗粒**（第五轮）。之前那版 4 px 网格的 1–4 px 颗粒 + 亮顶卵石太"块状"，
现在回到单像素散点，靠 2–3 px 的噪声聚簇：

```
sand  = fbm(ground / 240) > 0.60 ? dirt_pale : dirt_mid
grit  = noise(p / 2.6)
grain = hash(p)
grain < 0.05  && grit > 0.50 -> dirt_low      # 约 2.5% 覆盖
grain < 0.015 && grit > 0.60 -> dirt_deep     # 深点
```

放大看（草地 8× / 沙地 8× / 接缝 9×）：

![草地点缀物](../../artifacts/previews/terrain_blend_lab_r01/zoom_grass_x8.png)

![沙地点缀物](../../artifacts/previews/terrain_blend_lab_r01/zoom_sand_x8.png)

![接缝](../../artifacts/previews/terrain_blend_lab_r01/zoom_seam_x9.png)

旋钮：`tuft_rate`（越大越稀）、`tuft_seam_clear_px`、`grain_rate`、`speck_rate`、`tone_dim`；
另有「草簇 / 沙粒 / 亮边」三个开关便于对比。

### 3.3 接缝上那圈亮绿像素是哪来的（第五轮修掉）

1. **接缝亮边**（`show_seam_rim`）：草侧 1 px 用 `grass_mid` 画边，比草底色亮一档，
   位置又正好在最显眼的交界上。现在**默认关闭**（开关保留，用于对比）。
2. **亮色草簇落到了边界上**：草簇用 `grass_hi`（最亮），6.5% 的概率正好压在接缝附近。
   现在用 `seam_dist = |d2| / |∇d2|`（像素单位）把 5 px 内清空。

另外说明：接缝中间那条**棋盘抖动带**是特意做的过渡（`seam_px = 2`，约 4 px 宽），
它由草/土两色的像素交替组成，本身不是"亮点"；如果觉得它太宽，调 `seam_px` 即可。

### 3.4 土地中间那条明显的分界（第六轮修掉）

反馈截图里圈出的那条线**不是**接缝，也不是云影，而是**"漂白沙斑"的二元阈值**：

```glsl
// 旧写法：低频噪声 + 硬阈值
float sand = fbm(ground / 240.0);
col = sand > 0.60 ? dirt_pale : dirt_mid;   // 差 12 个色阶，边缘没有任何过渡
```

逐像素验证：边界两侧正好是 `(80,71,51)` = `dirt_mid × tone_dim` 和 `(92,83,63)` = `dirt_pale × tone_dim`。
低频噪声的等值线本身很光滑，硬阈值就把它变成一条**像画上去的曲线**——整片地形里唯一没有像素过渡的边，
所以特别扎眼。

修法两步（和接缝同一套语言）：

```glsl
float delta   = sand - sand_threshold;
float band    = |∇delta| * sand_edge_px;              // 恒定 sand_edge_px 像素宽
patch         = |delta| < band ? bayer4(p) < (delta + band) / (2*band) : delta > 0;
col           = mix(dirt_mid, dirt_pale, patch);       // 交界变 2–3 px 棋盘
```

1. 交界处改成 2–3 px 的有序抖动带，和接缝、云影边一致；
2. 顺带把两个沙色的差距从 12 个色阶收到 8 个，斑块还在但不抢眼。

`dirt_pale` 从 `#947d64` 附近收到 `#937f61` 一档；范围与带宽分别是 `sand_threshold` / `sand_edge_px`。

![漂沙斑交界 10 倍](../../artifacts/previews/terrain_blend_lab_r01/zoom_sandpatch_x10.png)

## 4. 参数

### 视角（两个着色器共用）

| uniform | 默认 | 作用 |
| --- | --- | --- |
| `projection_y` | 0.659091 | 地面倾斜（`AttackFootprint.ELLIPSE_RATIO`） |

### 地表（`ground_field.gdshader`）

| uniform | 默认 | 作用 |
| --- | --- | --- |
| `tone_dim` | 0.60 | **整体压暗**（1.0 = 作者色，宿主场景自带暗化时设 1.0） |
| `ground_scale` | 150 | 大块尺度（地面平面单位；屏幕横向约 1/3 屏） |
| `block_scale` | 210 | "块身份"场尺度，决定相邻大块的差异 |
| `warp_px` | 22 | 边界扭曲幅度（地面平面像素） |
| `threshold` / `threshold_var` | 0.5 / 0.30 | 草土分界基准；每块阈值浮动 = 拼接感来源 |
| `clump_cell` / `clump_amp` / `clump_window` | 3.0 / 0.09 / 0.026 | 接缝舌状块的尺度、强度、生效窗口 |
| `seam_px` | 2.0 | 接缝棋盘过渡带的半径（游戏像素） |
| `stray_amount` / `stray_radius` | 0.03 / 0.030 | 接缝附近残留的"草根" |
| `rim_width` | 0.006 | 亮边宽度（配合 `show_seam_rim`，**默认关闭**） |
| `tuft_cell` / `tuft_rate` | 7.0 / 0.915 | 草点网格与平均稀疏度（`tuft_rate` 越大越稀） |
| `tuft_contrast` / `tuft_bias` | 5.0 / 0.06 | 疏密斑块的对比强度（越大边界越硬、成片越小），以及整体推向"疏"的程度 |
| `tuft_floor` / `tuft_ceiling` | 0.0 / 22.0 | 疏处与密处的出力倍率；疏处 0 = 一棵不长，密处 >12 = 三套格子同时全开 |
| `tuft_dense` | 0.33 | 只压密处：1.0 = 不压，0 = 把最旺的几片压到中密度 |
| `tuft_bright_share` | 0.30 | 草点里走高半档色的比例（`mix(grass_mid, grass_hi, 0.55)`），其余走 `grass_mid` |
| `tuft_tone` | 0.85 | 点色向地块色拉回的比例；1.0 = 直接用调色板色值 |
| `tuft_seam_clear_px` | 5.0 | 距接缝多少像素内不长草簇 |
| `grain_rate` / `speck_rate` | 0.05 / 0.015 | 沙粒 / 沙深点密度（单像素散点） |
| `sand_threshold` | 0.60 | 漂白沙斑的范围（越小斑越大） |
| `sand_edge_px` | 2.0 | 漂沙斑交界的抖动带宽（游戏像素） |
| `show_tufts` / `show_grains` / `show_seam_rim` | on / on / **off** | 分项开关 |

色板 8 键见 3.1。整套色值与形状都在着色器里，不需要贴图。

### 云影（`cloud_shadow_overlay.gdshader`）

| uniform | 默认 | 作用 |
| --- | --- | --- |
| `cloud_scale` | 190 | 云体尺度（地面平面单位） |
| `cloud_threshold` / `cloud_softness` | 0.555 / 0.16 | 覆盖率与过渡陡峭度 |
| `cloud_steps` | 3 | 明暗档位数（2 最"图形"，3 更接近参考） |
| `edge_px` | 1.5 | 棋盘边带宽（游戏像素），成品约 2–3 px |
| `cloud_amount` | 1.0 | 最大压暗强度 |
| `cloud_tint` | (0.70, 0.75, 0.87) | 压暗色；三档后约 ×0.90 / ×0.80 / ×0.70 |
| `draw_contour` / `contour_depth` | off / 0.12 | 可选 1 px 暗轮廓 |
| `drift_main` / `drift_detail` | (9, 5) / (-24, -12) px/s | 两层反向漂移 |

**`edge_px` 是这套东西能不能像像素画的关键**。第一版用屏幕导数估梯度来定带宽，
一个 clamp 上限（0.75 > 距离上限 0.5）就把条件变成恒真，结果是整屏规则点阵、像"屏幕门"。
现在的做法是**直接采样 ±edge_px 处的档位**：只要邻域档位和当前档位不同，就判定这一像素在边界带上，
再在这个带里用 4×4 Bayer 在两个相邻档位之间抖动。这样无论云多大、多慢，棋盘边恒定 2–3 px，
且带外永远是实心色块。

## 5. 预设与截图

| 截图 | 内容 | 看什么 |
| --- | --- | --- |
| [01_default_blocks_1_3](../../artifacts/previews/terrain_blend_lab_r01/01_default_blocks_1_3_x4_1920x1080.png) | 默认：1/3 屏大块 + 3 档云影 | 综合效果 |
| [02_ground_only](../../artifacts/previews/terrain_blend_lab_r01/02_ground_only_x4_1920x1080.png) | 关云影 | 地表本身：大块、接缝、草簇、沙粒 |
| [03_blocks_1_6](../../artifacts/previews/terrain_blend_lab_r01/03_blocks_1_6_x4_1920x1080.png) | 块尺度 ≈ 1/6 屏 | 和你选的 1/3 对比 |
| [04_blocks_1_2](../../artifacts/previews/terrain_blend_lab_r01/04_blocks_1_2_x4_1920x1080.png) | 块尺度 ≈ 1/2 屏 | 上限参照 |
| [05_cloud_pixel_edge](../../artifacts/previews/terrain_blend_lab_r01/05_cloud_pixel_edge_x4_1920x1080.png) | `edge_px=3` | 棋盘边放到最宽的观感 |
| [06_cloud_two_steps](../../artifacts/previews/terrain_blend_lab_r01/06_cloud_two_steps_x4_1920x1080.png) | 2 档 + `edge_px=2.2` | 最"图形"的云影 |
| [07_pan_plus_37x21](../../artifacts/previews/terrain_blend_lab_r01/07_pan_plus_37x21_x4_1920x1080.png) | 同一 seed，镜头平移 (37, 21) px | 像素稳定性 |
| [09_tilt_probe](../../artifacts/previews/terrain_blend_lab_r01/09_tilt_probe_x4_1920x1080.png) | 倾斜参考圆 | 地面投影比例 |
| [tone_compare_battle_vs_lab](../../artifacts/previews/terrain_blend_lab_r01/tone_compare_battle_vs_lab.png) | 主场景实拍地面 vs 实验台地面 | 色系是否同族 |
| [zoom_seam_x6](../../artifacts/previews/terrain_blend_lab_r01/zoom_seam_x6.png) | 接缝放大 6 倍 | 密集抖动带 |
| [zoom_grass_x8](../../artifacts/previews/terrain_blend_lab_r01/zoom_grass_x8.png) | 草地放大 8 倍 | 草点缀物的数量与可读性 |
| [zoom_sand_x8](../../artifacts/previews/terrain_blend_lab_r01/zoom_sand_x8.png) | 沙地放大 8 倍 | 细颗粒散点（不是块状） |
| [zoom_seam_x9](../../artifacts/previews/terrain_blend_lab_r01/zoom_seam_x9.png) | 接缝放大 9 倍 | 边界上已无亮绿像素 |
| [zoom_sandpatch_x10](../../artifacts/previews/terrain_blend_lab_r01/zoom_sandpatch_x10.png) | 漂沙斑交界放大 10 倍 | 硬阈值已改成抖动带 |
| [00_ui_panel](../../artifacts/previews/terrain_blend_lab_r01/00_ui_panel_1920.png) | 参数面板 | 调参界面 |
| `08_cloud_drift_t0..t2` | `time_override` 0 / 2.5 / 5 秒 | 云影漂移 |

## 6. 已跑过的验证

- **解析/运行**：`--headless --editor --quit` 无 parse/compile 错误；`--headless --scene ... --log-file ...` 退出码 0。
- **像素稳定性**：01 与 07 两张 480×270 原图互相关对齐，最佳偏移正好 (21, 37)。
  平均绝对差 **0.50/255**；差异像素只占 **0.79%**，且全部落在接缝抖动带上
  （差异图见 `pan_diff_map.png`）。原因是接缝带宽来自 `dFdx`，奇偶位移会改变 2×2 像素分组，
  让带宽差半个像素；其余画面逐像素完全相同，没有亚像素爬行。
- **云影压到道具上**：同一 seed 开关云影，被云盖住的石块区域亮度比 **0.870**，
  半覆盖的石块 **0.950**，亮区 **1.000**。
- **倾斜一致**：参考圆包围盒 y/x = 0.672（标称 0.659，差值是 1 px 线宽）。
- **亮度已对齐主场景**：`tone_dim = 0.60` 后实验台地面均值 `(65,72,46)`，主场景实拍 `(61,70,52)`，
  同一亮度档；饱和度 30.9 vs 19.9，差值是刻意保留的黄土暖度。
- **点缀物数量**：草 8% 格子 ≈ 每 100×100 px 10 个；沙细颗粒覆盖约 2.5%。
  哈希分布已单独审计（`artifacts/analysis/audit_tuft_hash.py`，1600 个格子里 71 个命中，与 5% 设定一致）。
- **接缝无亮色像素**：9 倍放大肉眼核对 + 亮边默认关闭；草簇避让半径 5 px 由
  `seam_dist = |d2| / |∇d2|` 计算，与抖动带用的是同一个梯度。
- **云影在动**：t0/t1/t2 三帧均值 106.8 / 105.9 / 105.5（换色板前的采样，动画本身未改）。
- **不抢焦点**：`run_godot_background.py` 报告 `foreground_samples=0`。

## 7. 已知限制 / 下一轮

- **云影成本**：每像素 5 次云场求值（约 140 次哈希）。480×270 下无压力；若要按 1080p 全屏画，
  建议先把云 mask 渲到 240×135 的离屏纹理再采样，或把邻域判边降到对角 2 次采样。
- **接缝带宽的半像素抖动**：要彻底消掉得把 `Fdx` 换成"采样 ±seam_px 的 d2"（多 4 次场求值）。
  当前 0.79% 的差异看不出来，先不动。
- **`tone_dim` 会和宿主场景的暗化叠加**：本方案已按主场景亮度压到 `0.60`，
  接入时若场景还有暗化层，把它设回 `1.0`，否则会再暗一层。
- **草仍有两档大面积色域**：若觉得块感太强，r02 可只留一档主色、把第二档收到极小面积。
- **和现有 `sunlight` 云影共存会双重压暗**：接入主场景前必须二选一，或把本方案的云场输出给那边复用。
- 无雨水层（按本轮范围）；水面、雨丝、涟漪都还没做。
