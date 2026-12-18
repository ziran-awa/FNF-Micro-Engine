# Tasks

## 任务 1：FunkinPreloader 合并 boot 序列
- [x] 1.1 FunkinPreloader.hx：新增 BootStep typedef、boot 字段、import
- [x] 1.2 FunkinPreloader.hx：enum 加 LoadingMods、TOTAL_STEPS→12、getProgressLeftText 分支、ParsingSongs 转移点
- [x] 1.3 FunkinPreloader.hx：updateState case LoadingMods（arm+分帧执行）+ buildBootSteps()
- [x] 1.4 ~~warmOpenflAssets()~~ 否决：flixel 6 `FlxG.assets.getBitmapData` 默认 useCache=false，openfl 层预热无法被 initialCache 命中；预解码收益不成立，boot 步骤收敛为 5 个
- [x] 1.5 InitState.hx：create() 瘦身（loadGlobals/探针/buildModuleCallbacks/Cursor.hide/initialCache/startGame）
- [x] 1.6 InitState.hx：删除 boot UI 与 boot 序列（typedef/字段/beginBootSequence/update/finishBoot）+ 清 import
- [x] 1.7 Main.hx：删 Save.load()、更新注释
- [x] 1.8 类型检查（EXIT=0）

## 任务 2：设置界面 HaxeUI 重写
- [x] 2.1 读 options 各页面源码，整理每页偏好项 → 控件映射清单
- [x] 2.2 新建 OptionsState（HaxeUI 版，类名保持入口不变）：侧栏分类 + 页面容器 + ESC 返回主菜单（实现形态为单文件编程式构建，非 XML）
- [x] 2.3 图形/音频页 → HaxeUI（HorizontalSlider/DropDown，含输出设备「(不可用)」还原）
- [x] 2.4 偏好设置页 → HaxeUI（17 项偏好逐字段绑定 Preferences，文案与旧版一致）
- [x] 2.5 键位页 → HaxeUI（本地 COLUMNS/controlGroups 常量、绑定捕获态、冲突组交换、防解绑、FlxG.gamepads 设备切换）
- [x] 2.6 开发人员页/存档数据页 → HaxeUI；延迟调整保留 FlxG 实现，新建 OffsetCalibrationHostState 宿主（drumsBG/HSV 背景/onExit 返回设置）；`???` 走 NumberCodeSubState.openLinkUI()
- [x] 2.7 删除旧菜单：PreferencesMenu/AudioMenu/GraphicsMenu/DeveloperMenu/ControlsMenu/SaveDataMenu/MenuItemEnums；OffsetMenu 宿主引用改指 OffsetCalibrationHostState；恢复 OptionsMenuPageName 枚举（OffsetMenu/ColorsMenu/ModMenu 泛型依赖）
- [x] 2.8 类型检查（EXIT=0）
