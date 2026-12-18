# Spec：FunkinPreloader 合并 boot 序列 + 设置界面 HaxeUI 重写

## 任务 1：把 InitState 的分帧 boot 加载屏合并进 FunkinPreloader

### 背景结论（源码已核实）
- 启动顺序（`export/release/windows/haxe/ApplicationMain.hx` + flixel 6.1.1 `FlxBasePreloader`）：
  lime 库在 `app.preloader.load()` 同步加载 → `FunkinPreloader` 显示并逐帧回调 `update(percent)` →
  `immediatelyStartGame()` 设 `_loaded=true` → 淡出后 `Main.main()` → FlxGame → InitState。
- preloader 阶段**可用**：openfl `Assets`、`Sys/FileSystem`、funkin `Save`（SSJ 纯文件 IO）。
  **不可用**：FlxG（未初始化，文档类 Main 尚未创建）。
- boot 步骤依赖审计（逐一 grep 验证）：
  - 无 FlxG 依赖，可移入 preloader：`Save.load()`、`PolymodHandler.loadEnabledMods()`（读 Save.instance）、
    `PolymodHandler.scanPsychMods()`、SongEventRegistry/SongRegistry/LevelRegistry、9 个数据注册表、
    `CharacterDataParser.loadCharacterCache()`、`NoteKindManager.initialize()`、
    `ModuleHandler.loadModuleCache()+callOnCreate()`（项目无 Module 脚本，安全）。
  - 必须留在 InitState（需 FlxG）：`PsychLuaManager.loadGlobals()`（publishGlobals 读 FlxG.sound）、
    `PsychGlobalScopeProbe/PsychSetPropertyProbe`（FlxSprite）、`ModuleHandler.buildModuleCallbacks()`（FlxG.signals）、
    `Cursor.hide()`（FlxG.mouse）、`FunkinMemory.initialCache()`（FlxG.bitmap）。
- `initialCache` 的重活是 PNG/OGG 解码；`permanentCacheTexture` 走 `FlxGraphic.fromAssetKey` → openfl 位图缓存。
  在 preloader 阶段用 `Assets.getBitmapData/getSound` 预热同一批资源，InitState 的回填只剩缓存命中。

### 改动

**A. `source/funkin/ui/transition/preload/FunkinPreloader.hx`**
1. 文件级新增 `typedef BootStep = { label:String, run:Void->Void }`。
2. 新增 static 字段（供 enum 的 getProgressLeftText 读取）：`bootStepLabel/bootStepNumber/bootStepTotal`；
   实例字段 `bootSteps:Array<BootStep>`、`bootLabelArmed:Bool`。
3. enum `FunkinPreloaderState` 新增值 `LoadingMods`：
   - `ParsingSongs` 两处 `currentState = Complete` 改为转 `LoadingMods`；
   - `TOTAL_STEPS` 11→12；
   - `getProgressLeftText` 新增分支：`'${bootStepLabel} \n${bootStepNumber}/$steps $suffix'`。
4. `updateState` 新增 `case LoadingMods`（分帧，复刻原 InitState 语义）：
   - 首次进入构建步骤队列；每帧先上屏下一步名字（arm 一帧返回），下一帧执行该阻塞步骤，返回 `done/total`；
   - 全部完成 → `Complete`。
5. `buildBootSteps()`（顺序与原 InitState 一致）：
   1) 加载存档（`Save.load()`） 2) 加载模组（loadEnabledMods + scanPsychMods）
   3) 解析歌曲与关卡数据 4) 解析样式与舞台数据（9 注册表）
   5) 解析角色与模块（CharacterDataParser + NoteKindManager + ModuleHandler.loadModuleCache/callOnCreate）
   6) 预解码界面资源（`warmOpenflAssets()`）。
6. `warmOpenflAssets()`：镜像 `FunkinMemory.initialCache` 的筛选条件（ui/*.png、countdown/*.ogg、
   healthBar/menuDesat/notes/noteSplashes/noteStrumline/NOTE_hold_assets/fonts/*、cancelMenu 等显式列表），
   用 `Assets.getBitmapData/getSound` 预热 openfl 缓存。
7. 补充 import（Save、PolymodHandler、ModuleHandler、各 Registry、CharacterDataParser、NoteKindManager、Paths、Assets、AssetType）。

**B. `source/funkin/InitState.hx`（瘦身为薄壳）**
- `create()`：setupShit → Preferences.init → PlayerSettings.init →
  `PsychLuaManager.loadGlobals()` → 两个探针 → `ModuleHandler.buildModuleCallbacks()` →
  `Cursor.hide()` → `FunkinMemory.initialCache()` → `startGame()`。
- 删除：`BootStep` typedef、boot 字段×8（bootSteps/bootStepsTotal/bootSpinner/bootLabel/bootBar/bootBarBG/bootDelayFrames/bootLabelArmed）、
  `beginBootSequence()`、`update()` override、`finishBoot()`；清理相关 import 与注释。

**C. `source/Main.hx`**
- 删除 `Save.load()`（preloader 已更早加载；`_instance ??=` 语义下避免二次读盘）；
  更新 L86-88 注释（mod 加载现在位于 FunkinPreloader 的分帧 boot 阶段）。

### 验证
- `haxe --no-output d:\funkincn\funkin\export\release\windows\haxe\release.hxml` → EXIT=0。
- 人工重建运行：VFD 屏显示真实 boot 步骤与进度 → 淡出 → 飞行 logo → 标题界面，无第二块加载屏。

## 任务 2：设置界面整体改为 HaxeUI（haxeui-flixel）

### 现状盘点（source/funkin/ui/options/，16 文件）
OptionsState（主入口）、PreferencesMenu、AudioMenu、GraphicsMenu、ControlsMenu、OffsetMenu、
SaveDataMenu、ModMenu、ColorsMenu、DeveloperMenu、NumberCodeSubState、
items/EnumPreferenceItem、items/NumberPreferenceItem、items/CheckboxPreferenceItem、
MenuItemEnums、FunkinSoundTray（声音托盘，**不改**）。

### 技术方案
- 渲染：haxeui-flixel（项目已有依赖，ChartEditor 在用；`FEATURE_HAXEUI` 已启用，
  Main.initHaxeUI 已完成 Toolkit.init + dark 主题 + VcrCnFont 注册）。
- 结构：新建 `OptionsUIState`（extends MusicBeatState，持 HaxeUI Screen/根组件）作为主框架：
  左列分类列表（音频/图形/控制/校准偏移/偏好/存档/模组/颜色/开发者），右区为当前页 HaxeUI 面板；
  ESC/返回键、菜单音效、节拍行为沿用 MusicBeatState。
- 每个旧页面改写为返回一个 HaxeUI 根组件的面板构建器（不依赖 FlxSprite 菜单）：
  - AudioMenu/GraphicsMenu/PreferencesMenu/ColorsMenu：Slider/DropDown/CheckBox 绑定 Preferences/SaveValues 原字段；
  - ControlsMenu：操作分类 → 每个动作一行显示当前键位，点行进入"按任意键"绑定态（复用原输入捕获代码）；
  - OffsetMenu：数值调节（NumberCodeSubState 逻辑保留）；
  - SaveDataMenu/ModMenu/DeveloperMenu：列表 + 按钮。
- 兼容约束：**Save 数据字段与 Preferences API 不变**（只换 UI 层）；中文文案；移动端不做额外适配（桌面优先）。
- 分阶段交付（每阶段过类型检查）：2a 主框架+Audio/Graphics/Preferences → 2b ControlsMenu → 2c Offset/SaveData/Colors/Developer/Mod。

### 验证
- 每阶段 `haxe --no-output` 类型检查 EXIT=0；
- 重建运行：从主菜单进设置，各页可调、可保存（重启后生效）、ESC 返回层级正确。
