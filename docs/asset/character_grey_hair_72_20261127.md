# 灰发人物（新角色）尺寸决议：72px 源 / 2× 显示

确认日期：2026-11-27。确认方式：用户审阅 64 / 72 / 96 三种源尺寸在 1× 与 2× 下的实机场景合成图后，明确回复「**72×2 是我想要的效果**」。

本页是决议记录，后续这个角色的任何动画帧、表情、换装都按这一档执行。

## 1. 决议

| 项 | 值 |
| --- | --- |
| **源尺寸** | **72×72**（内容包围盒 41×62） |
| **显示倍率** | **2.0**（1 源像素 = 2×2 屏幕像素） |
| **屏幕尺寸** | **82×124 px** |
| 折算身高 | ≈ **2.48 m**（按场景 50 px/m） |
| 像素密度 | **25 源像素/米**，与场景道具（`prop_rock` 等）同级 |
| 色数 | 11（≤16） |
| alpha | 只有 0 / 255 |

## 2. 为什么不是 96

同一张素材在 96 原生下的两种显示：

| 组合 | 屏幕高 | 用户判断 |
| --- | --- | --- |
| 96 @1× | 84 px | 偏小 |
| 96 @2× | 168 px | 偏大 |
| **72 @2×** | **124 px** | **采用** |
| 64 @2× | 112 px | 备选，略小于目标 |

对比参照：现有主角 `novice_96` 可见躯体 76 px（≈1.52 m，1 源像素 = 1 屏幕像素）。

注意口径：**72 @1× 只有 62 px，比 96 @1× 更小**。这套素材是「降原生、抬倍率」的路线，
屏幕尺寸靠 2× 补回来，代价是颗粒变粗到道具级（25 src/m，1 源像素铺 2×2 屏幕像素）。
在 72@2× 下它与自然散件的颗粒一致，这也解释了为什么它和那批石头并置时不再显得突兀。

## 3. 还原链路（可复现）

原始输入只有一份 384×384 的预览图（`scaled_1000009489.gif` 经宿主落成 JPEG，棋盘格已烘进像素），
384 = 96×4，因此**这张图的真实原生尺寸是 96**，72 是它的忠实减法，不是从更小的图放大：

1. 24×24 棋盘格（`#fafafa` / `#e5e6ea`）按格位期望色 + 低彩度判背景，得到 66.9% 背景蒙版；
2. 4px 网格（重建误差在 4× 最低）→ 96×96 母版，内容 55×84，量化 26 色（`.tmp/style_audit/char_grey_hair_96_q.png`）；
3. 母版放大 **12×** 到 1152（= 72×16 = 64×18），用 Picxel `--preserve-canvas` 让 72 档按 16×16 块投票，整数对齐；
4. 输出 72×72，内容 41×62，11 色。

复现命令（`<skill>` = `.agents/skills/picxel-external-images`）：

```powershell
python -B <skill>/scripts/external_pixel.py build `
  artifacts/previews/char_grey_hair_scales/r01/refs `
  -o artifacts/previews/char_grey_hair_scales/r01/work `
  --sizes 72 64 --preserve-canvas `
  --prepared-dir artifacts/previews/char_grey_hair_scales/r01/prepared `
  --background none
```

## 4. 资产位置

| 用途 | 路径 |
| --- | --- |
| **采用版 72px** | [artifacts/previews/char_grey_hair_scales/r01/work/成品图/char_grey_hair-72.png](../../artifacts/previews/char_grey_hair_scales/r01/work/成品图/char_grey_hair-72.png) |
| 备选 64px | `artifacts/previews/char_grey_hair_scales/r01/work/成品图/char_grey_hair-64.png` |
| 11 色色板 | `artifacts/previews/char_grey_hair_scales/r01/work/char_grey_hair.pal` |
| 96 母版（还原源） | `.tmp/style_audit/char_grey_hair_96_q.png` |
| 场景效果图（采用版） | [scene_mock_72x2_in_scene.png](../../artifacts/previews/char_grey_hair_scales/r01/scene_mock_72x2_in_scene.png) |
| 尺寸阶梯对照 | [char_size_ladder.png](../../artifacts/previews/char_grey_hair_scales/r01/char_size_ladder.png) |
| 逐件检查记录 | [character_scale_check.md](../../.tmp/style_audit/character_scale_check.md) |

色板（11 色，动画帧必须复用，否则会跳色）：

```
#191014 #c9b7ae #7a828d #595f6b #32262a #9c9fa7
#3f3433 #545052 #635b5c #29242f #5c666f
```

## 5. 约束与未完成

1. **这张素材的真实细节上限就是 96**。想要「更大且更细」（例如 1× 就 112 px、仍 50 src/m），
   必须按 128 或 192 重画，不能从这张 384 预览里放大出来。
2. **动画帧缺失**：宿主只落了一帧 384×384 静图，本地与聊天记录目录里都没有可用的 GIF/帧序列
   （已搜 桌面 / 下载 / 图片 / 文档 / 微信 / QQ 临时目录，以及文件名 `*1000009489*`，均无命中）。
   要做 idle / move / attack，需要重新提供原始 GIF 或拆好的帧图。
3. 帧序列就位后按同一流程处理：每帧从对应高清源算，prepared 画布仍用 96×12 = 1152，
   `--sizes 72 --preserve-canvas`，色板沿用上表 11 色，避免逐帧跳色。
4. 角色接入前还要定：碰撞圆半径（现在主角是 12）、帧锚点（现在 96 帧的内容底边在 y=90）、
   以及 2× 显示是否只对这一件破例（世界道具统一 2×，主角是 1×）。
