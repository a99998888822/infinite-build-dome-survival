# 近景四角 64×64 转换记录（2026-11-24）

## 输入与目标

- 输入：`assets/sprites/background/cavern/foreground_0..3.png`，四张 128×128 屏幕空间近景暗角成品。
- 现状问题：原图不透明像素只占 34.5%–51.3%，四角带大量空透明通道，内容相对画布偏小。
- 目标：按 Picxel 项目流程出 **64×64**，并让画面内容充盈画布，只保留约定的 1 px 透明边。
- **未改动** `assets/` 与 `data_config/cavern_battlefield.json`。`AGENTS.md` 把现有四角定为成品、禁止重出，本批只作为审阅稿交付，接入需另行确认。

## 任务目录

`artifacts/previews/foreground_corners/64_v1/`

| 目录 | 内容 |
| --- | --- |
| `refs/` | 原图副本 + `*.anchor.json`（16 色锁定、kind: item） |
| `prepared_raw/` | 面积投票底稿，未修整（对照用） |
| `prepared/` | 修整后底稿，即 Picxel 输入，与最终网格 1:1 |
| `work/` | `*.pxg`、64 PNG、`@4x` 预览、`batch-report.json`、`成品图/` |
| `work_raw/` | 第一轮未修整构建（对照用，未登记） |

复现脚本在 `artifacts/previews/foreground_corners/scripts/`：`prepare_64_fill.py`（底稿）、`compare_orig_vs_64.py`（对照图）、`verify_and_mock.py`（校验 + 场景摆放示意）。

## 方法

1. 按 alpha 包围盒（阈值 128）裁掉空透明通道，补成正方，再按 **62×62 面积投票**降到 1:1 网格：每格取覆盖面积最大的源色，覆盖率 <50% 判透明。这样不产生混合色，硬边保持硬边。
2. 三条以源图为依据的修整（只在观测到问题时启用）：
   - **轮廓 50% 优先**：某格被 `#15111c` 覆盖 ≥50% 时强制取该色，避免 1 px 描边在 0.5× 缩放里断成虚线；
   - **针孔填充**：四邻全不透明的透明格取邻格主色，保证没有背景从裂缝漏出；
   - **孤立点合并**：无同色 8 邻格的像素并入邻格主色，水晶族（`#382340`–`#f6bcf8`）除外，保留单像素高光。
3. Picxel：`external_pixel.py build --sizes 64 --prepared-dir prepared --background none`，锁 16 色 —— 取四张并集去掉只出现 17 px 的锈色高光 `#7b564e`。

## 数值

| 素材 | 源内容 | 缩放 | 64 内容 bbox | 充盈率（宽/高） | 色数 | 修整（轮廓/针孔/孤立点） |
| --- | --- | --- | --- | --- | --- | --- |
| foreground_0 | 108×90 @ (10,19) | 0.574 | (1,6)–(63,58) | 96.9% / 81.2% | 14 | 0 / 0 / 20 |
| foreground_1 | 106×108 @ (11,10) | 0.574 | (2,1)–(62,63) | 93.8% / 96.9% | 14 | 2 / 0 / 15 |
| foreground_2 | 126×104 @ (1,12) | 0.492 | (1,6)–(63,58) | 96.9% / 81.2% | 13 | 0 / 1 / 31 |
| foreground_3 | 116×82 @ (6,23) | 0.535 | (1,10)–(63,54) | 96.9% / 68.8% | 14 | 1 / 0 / 28 |

原图内容占画布 84%–98%（宽度方向），转换后统一为 94%–97%；高度方向的剩余透明是剪影本身的比例差，不做拉伸。

## 校验

- 64×64、alpha 仅 0/255、四角透明（`kind: item` 的检查项）、14–15 色且全部落在锁定色板内；成品 PNG 与所选网格逐字节一致，输入哈希未变。
- 目视：1 px 暗轮廓连续、水晶高光成组；`foreground_3` 锈管的滴落细节、`foreground_2` 水晶小面在 64 下被简化（已写入 `select --note`）。
- 剩余孤立像素只在 `foreground_2` 出现 4 个，均为水晶高光，肉眼确认保留。

## 显示分辨率对照（1920×1080 设计画布）

| 版本 | 源分辨率 | 显示倍数 | 贴图屏幕占位 | 内容屏幕尺寸（左上角） | 占画布宽 |
| --- | --- | --- | --- | --- | --- |
| 现有 128 素材 | 128×128 | 2× | 256×256 | 216×180 | 11.3% |
| 64 素材 @2× | 64×64 | 2× | 128×128 | 124×104 | 6.5% |
| 64 素材 @3× | 64×64 | 3× | 192×192 | 186×156 | 9.7% |
| 64 素材 @3.5× | 64×64 | 3.5× | 224×224 | 217×182 | 11.3% |
| 64 素材 @4× | 64×64 | 4× | 256×256 | 248×208 | 12.9% |

64 素材按「128 屏幕像素」展示时只能是 2×，线性只有现有素材的 57%（面积约 33%），这就是截图里显小的原因。
3×（192 屏幕像素）只有现有体量的 86%，所以仍看得出偏小；3.5×（224 屏幕像素）才与现有素材等大
（217×182 vs 216×180）；4× 反而比现在大 15%。

3.5× 的 offset：f0 `[-3.5,-21]`、f1 `[-217,-3.5]`、f2 `[-3.5,-203]`、f3 `[-220.5,-189]`。
代价是非整数倍率：最近邻放大后像素块在 3–4 px 之间摆动，内容原点出现 0.5 px 半像素偏移，
与项目「1 源像素 = 2 屏幕像素」的约定偏离最大。整数档只有 2×（一半大、2 px 块）和 4×（基本持平、4 px 块）干净。

## 角落对齐（修正记录）

第一版截图用「旧 offset +（旧内容原点 − 新内容原点）× 倍数」推导，等于只对齐了内容的**内侧原点**，
右侧与下侧两角因此离屏幕边还差 92–104 px。正确做法是对齐**外缘**：

```text
offset.x = -used.left * scale      # 左角
offset.x = -used.right * scale     # 右角
offset.y = -used.top * scale       # 上角
offset.y = -used.bottom * scale    # 下角
```

`used` 是 64 贴图的不透明包围盒（源像素）。修正后实测（1920×1080）：

| 素材 | corner | 2× offset | 2× 屏幕范围 | 3× offset | 3× 屏幕范围 | 4× offset | 4× 屏幕范围 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| foreground_0 | [0,0] | [-2,-12] | (0,0) 124×104 | [-3,-18] | (0,0) 186×156 | [-4,-24] | (0,0) 248×208 |
| foreground_1 | [1,0] | [-124,-2] | (1800,0) 120×124 | [-186,-3] | (1740,0) 180×186 | [-248,-4] | (1680,0) 240×248 |
| foreground_2 | [0,1] | [-2,-116] | (0,976) 124×104 | [-3,-174] | (0,924) 186×156 | [-4,-232] | (0,872) 248×208 |
| foreground_3 | [1,1] | [-126,-108] | (1796,992) 124×88 | [-189,-162] | (1734,948) 186×132 | [-252,-216] | (1672,904) 248×176 |

四个外缘分别落在 0 / 1920 / 1080 上，与现有 128 素材的贴边方式一致。

## 场景内截图（2026-11-24）

- 脚本：`scripts/tests/foreground64_capture.gd` + `scenes/tests/foreground64_capture.tscn`。进战斗后修改
  `horizon.config.foreground` 四行（贴图 / 倍数 / offset）再 `configure_view()` 重排；`--shipped` 拍现有素材，
  `--scale=N` 选倍数，`--view=WxH` 选画布；生产配置未被改动。
- 引擎 `user://` 必须可写：运行前把 `$env:APPDATA` 指到 `temp/godot_user`，否则沙箱拒绝写入会让引擎直接崩溃。
- 截图：`artifacts/previews/foreground_corners/in_scene_64_at128/` 下的 `shipped_clear.png`、
  `foreground64_s2_clear.png`、`foreground64_s3_clear.png`、`foreground64_s3.5_clear.png`、
  `foreground64_s4_clear.png`（各有 `_hud` 版本）与对应 `report_*.json`；
  对照图 `scene_compare_scales.png`（四角四档并排）、`scene_full_compare.png`（整屏四档）、
  `scene_measure_topleft.png`（左上角实测轮廓，绿框=本档实际、黄虚线=现有素材范围）。

复现：

```powershell
$env:APPDATA = "$PWD\temp\godot_user"   # user:// 写入工作区，避免沙箱拒绝
python -B scripts/tools/run_godot_background.py --godot <godot.exe> `
  --log artifacts/previews/foreground_corners/scene64_s4.log --timeout 300 `
  -- --path . --log-file temp\godot_scene64_s4.log `
  --scene res://scenes/tests/foreground64_capture.tscn --fixed-fps 30 `
  -- --capture-dir=<绝对输出目录> --view=1920x1080 --scale=4
```

审阅素材副本放在 `assets/sprites/background/cavern/foreground64_review/`（Godot 看不到 `artifacts/`，
所以需要这份可见副本；它不是生产资源，未被任何配置文件引用）。

## 复现

```powershell
python -B artifacts/previews/foreground_corners/scripts/prepare_64_fill.py 0.5
python -B .agents/skills/picxel-external-images/scripts/external_pixel.py build `
  artifacts/previews/foreground_corners/64_v1/refs `
  -o artifacts/previews/foreground_corners/64_v1/work `
  --sizes 64 --prepared-dir artifacts/previews/foreground_corners/64_v1/prepared --background none
```
