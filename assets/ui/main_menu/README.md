# 主菜单素材

当前资源尺寸、显示倍率及裁切规则统一见根目录的[美术清单](../../../art_asset_resolution_and_scale_audit.md)。背景与中文／英文标题仍由本目录提供；按钮皮肤（`button.normal`／`button.hover`／`button.focus`）和 4 枚入口图标（`icon.menu_*`，各 36×36）已并入 `assets/ui/shared/ui_icon_sheet.png`，本目录不再保留单独文件。

`menu_button_theme.tres` 只管字体与颜色；normal／hover／focus 皮肤由 `MainMenuUIController._place_menu_button_styles()` 在运行时从 UI 图集建 `StyleBoxTexture`（9 宫格 6px，内容边距 28／10）（设置页 neutral iron 控件按 2 倍像素重拼），按压状态沿用 normal；图标为按钮内独立 `TextureRect`，尺寸与位置由 `MainMenuUIController._place_menu_icon()` 按图集的 menu 尺寸（36）摆放。标题保留整数像素浮动，语言和布局变化后重新居中。纹理采用最近邻，关闭Mipmaps和Repeat，保留透明通道；不同窗口通过项目全局画布适配。

图集分区、源文件与显示尺寸见 `assets/ui/shared/ui_icon_sheet.json`。2026-12-02 供图原件与按分区 1:1 裁出的 9 枚图标保存在 `artifacts/sources/ui_icons_r05/`。运行 `python scripts/tools/build_ui_icon_sheet.py` 可重新打包，预览输出到 `artifacts/previews/ui_icon_sheet_r07/`。
