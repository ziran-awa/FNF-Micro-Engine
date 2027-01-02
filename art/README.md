# art/

原版 Funkin 美术源文件（Funkin.art 子模块）已全部移除，这里只保留自制内容：

- `icons/` —— 自制图标（由 `iconOG.png` 缩放）：
  - 桌面端：`icon16/32/64/128/256.png`（及 `_noalpha` 版）
  - Android：`android/` 自适应图标（由 `tools/gen_android_icons.py` 生成）
  - iOS：`ios/AppIcon-*.png`（无 alpha，由 `iconOG.png` 生成）
- `subtitles/` —— 视频过场的中文本地化字幕（`.ass`）
- `touchHereToPlay.png` —— 自制文字占位图。`FunkinPreloader.hx` 的 `@:bitmap` 引用这个路径（仅 HTML5 构建启用），原版图片已移除

引用这些文件的位置：`project.hxp` 的 `configureIcons()` / `addAssetLibrary("art", ...)`，`tools/basegame_pack.py`（内容包图标用 `icons/ios/AppIcon-120.png`）。
